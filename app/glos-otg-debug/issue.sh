#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
#
# Gera um rascunho de issue em ingles para o goodluckOS a partir da sessao.
# Uso: sh issue.sh DIR_DA_SESSAO ARQUIVO_SAIDA
set -u
LC_ALL=C

SESSION="${1:-}"
OUT="${2:-}"
if [ -z "$SESSION" ] || [ -z "$OUT" ]; then
    echo "uso: issue.sh DIR_DA_SESSAO ARQUIVO_SAIDA" >&2
    exit 2
fi
FINDINGS="$SESSION/findings.tsv"
STATUS="$SESSION/snapshot_status.tsv"
: >> "$FINDINGS"
: >> "$STATUS"

getf() {
    [ -f "$1" ] || return 0
    awk -v k="$2" 'index($0, k "=") == 1 {print substr($0, length(k) + 2); exit}' "$1"
}
FIRST_FACTS=""
for _s in "$SESSION"/snapshots/*; do
    if [ -f "$_s/facts" ]; then
        FIRST_FACTS="$_s/facts"
        break
    fi
done
if [ -z "$FIRST_FACTS" ]; then
    FIRST_FACTS=/dev/null
fi

MODEL=$(getf "$FIRST_FACTS" model)
COMPAT=$(getf "$FIRST_FACTS" compatible)
PMIC=$(getf "$FIRST_FACTS" dt_pmic)
OS_PRETTY=$(getf "$FIRST_FACTS" os_pretty)
OS_VERSION=$(getf "$FIRST_FACTS" os_version)
KERNEL=$(getf "$FIRST_FACTS" kernel)
FLAG=$(getf "$FIRST_FACTS" flag_mode)
UDC=$(getf "$FIRST_FACTS" udc_list)
UDC_STATE=$(getf "$FIRST_FACTS" udc_state)
GADGET_UDC=$(getf "$FIRST_FACTS" gadget_udc)
ONLINE=$(getf "$FIRST_FACTS" usb_online)
APPVER=$(getf "$FIRST_FACTS" app_version)
DMESG_PROBE=$(getf "$FIRST_FACTS" dmesg_probe_error)
MUSB_HOST=$(getf "$FIRST_FACTS" musb_host_log)
MUSB_HOST_EV=$(getf "$FIRST_FACTS" musb_host_evidence)

{
    printf '# goodluckOS USB OTG: MTP / USB network diagnostic report\n\n'
    printf 'Generated locally by glos-otg-debug %s. Nothing was uploaded automatically.\n\n' "${APPVER:-dev}"
    printf '## Environment\n\n'
    printf -- '- goodluckOS: %s%s\n' "${OS_PRETTY:-unknown}" "${OS_VERSION:+ (VERSION_ID=$OS_VERSION)}"
    printf -- '- Kernel: %s\n' "${KERNEL:-unknown}"
    printf -- '- Board model (device tree): %s\n' "${MODEL:-unknown}"
    printf -- '- DT compatible: %s\n' "${COMPAT:-unknown}"
    printf -- '- PMIC (device tree): %s\n' "${PMIC:-unknown}"
    printf -- '- Saved USB mode (/etc/player-flags/usb-mode): %s\n' "${FLAG:-unknown}"
    printf -- '- UDC: %s (state=%s, bound gadget UDC=%s)\n' "${UDC:-none}" "${UDC_STATE:--}" "${GADGET_UDC:--}"
    printf -- '- USB power supply online: %s\n' "${ONLINE:--}"
    if [ "$MUSB_HOST" = 1 ] && awk -F '\t' '$1 == "MUSB_MODO_HOST" {f = 1} END {exit !f}' "$FINDINGS" 2>/dev/null; then
        printf -- '- MUSB host-mode evidence in kernel log: `%s`\n' "${MUSB_HOST_EV:-VBUS_ERROR in a_wait_vrise}"
    fi
    if [ -n "$DMESG_PROBE" ]; then
        printf -- '- dmesg probe/error line: `%s`\n' "$DMESG_PROBE"
    fi
    printf '\n## Findings\n\n'
    for _sev in P1 P2 P3; do
        awk -F '\t' -v s="$_sev" '$2 == s {printf "- [%s] %s: %s\n", $2, $1, $4}' "$FINDINGS"
    done
    printf '\n## Test matrix (device side)\n\n'
    printf '| Snapshot | Target mode | Result | UDC state | Gadget mode | VBUS online | Note |\n'
    printf '|---|---|---|---|---|---|---|\n'
    awk -F '\t' '{
        note = $7
        gsub(/\|/, "/", note)
        if (length(note) > 140) note = substr(note, 1, 137) "..."
        printf "| %s | %s | %s | %s | %s | %s | %s |\n", $1, $2, $3, $4, $5, $6, note
    }' "$STATUS"
    printf '\nDevice-side column meanings:\n\n'
    printf -- '- `MTP_OK` / `REDE_OK`: gadget reached `configured` and the userspace parts are up (MTP: umtprd/FunctionFS; network: usb0 192.168.36.1, udhcpd, dropbear:22).\n'
    printf -- '- `NAO_ENUMERADO`: gadget was bound but the UDC never reached `configured`.\n'
    printf -- '- `UDC_AUSENTE`: no `/sys/class/udc` entry at all (MUSB/PHY did not probe).\n'
    printf -- '- `TROCA_FALHOU`: the app could not switch modes through `usb-mode.sh`; see raw log actions.\n'
    printf -- '- Other codes name the missing function/service; see the raw snapshot for details.\n'
    printf '\n## What the app did\n\n'
    printf -- '- Captured hardware, device tree, regulators, USB power supply, UDC, configfs gadget, FunctionFS, network interfaces, processes and logs.\n'
    printf -- '- In active mode, switched to the other USB mode with `usb-mode.sh`, waited, captured a second snapshot, then restored and captured a final snapshot.\n'
    printf -- '- Full raw capture and command output: `latest.txt` (same folder as this file).\n'
    printf '\n## Host-side checks (please fill in before filing)\n\n'
    printf -- '- [ ] Cable/adapter used (data cable? OTG adapter?): \n'
    printf -- '- [ ] Host OS and version: \n'
    printf -- '- [ ] Linux host, MTP mode: `lsusb -t` shows ... (expected gadget ID `1d6b:0104`, interface text "Serial + MTP"): \n'
    printf -- '- [ ] Linux host, network mode: `ip -br addr` shows ... (PC interface should get 192.168.36.x or share a subnet): \n'
    printf -- '- [ ] Windows Device Manager, MTP mode: Portable Device / MTP entry appears? (yes/no, error code): \n'
    printf -- '- [ ] Windows Device Manager, network mode: USB NCM / RNDIS adapter appears? (yes/no, driver name/error): \n'
    printf -- '- [ ] Tried another PC or another USB data cable with the same result? (yes/no): \n'
    printf -- '- [ ] Did either mode ever work on this unit with an older goodluckOS or stock firmware? \n'
    printf '\n## Raw log\n\n'
    printf 'Attach `latest.txt` from the same folder. On the console it lives at `/home/player/glos-otg-debug/latest.txt`; with a card reader, copy the `glos-otg-debug` folder from the HOME partition.\n'
} > "$OUT"
exit 0
