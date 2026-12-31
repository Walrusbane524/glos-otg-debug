#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
#
# Analisa os snapshots coletados e gera:
#   $SESSAO/findings.tsv        codigo, severidade, texto PT, texto EN
#   $SESSAO/snapshot_status.tsv snapshot, modo, status, udc_state, gadget, vbus, notas
# e imprime o relatorio em portugues (ASCII) no stdout.
#
# Uso: sh analyze.sh DIR_DA_SESSAO
set -u
LC_ALL=C

SESSION="${1:-}"
if [ -z "$SESSION" ] || [ ! -d "$SESSION" ]; then
    echo "uso: analyze.sh DIR_DA_SESSAO" >&2
    exit 2
fi
SNAPS="$SESSION/snapshots"
FINDINGS="$SESSION/findings.tsv"
STATUS="$SESSION/snapshot_status.tsv"
: > "$FINDINGS"
: > "$STATUS"
TMP_STATUSES="$SESSION/.statuses.tmp"

getf() {
    [ -f "$1" ] || return 0
    awk -v k="$2" 'index($0, k "=") == 1 {print substr($0, length(k) + 2); exit}' "$1"
}
getline1() {
    [ -r "$1" ] || return 0
    sed -n '1{p; q;}' "$1" 2>/dev/null
}
add_finding() {
    _ac=$1
    _as=$2
    _apt=$3
    _aen=$4
    if awk -F '\t' -v c="$_ac" '$1 == c {found = 1} END {exit !found}' "$FINDINGS" 2>/dev/null; then
        return 0
    fi
    printf '%s\t%s\t%s\t%s\n' "$_ac" "$_as" "$_apt" "$_aen" >> "$FINDINGS"
}
status_of_snap() {
    awk -F '\t' -v n="$1" '$1 == n {print $3; exit}' "$STATUS"
}

# ---------------------------------------------------------------------------
# 1) Avalia cada snapshot (lado do dispositivo)
UDHCPC_SEEN=0
for _snap in "$SNAPS"/*; do
    [ -d "$_snap" ] || continue
    _name=${_snap##*/}
    _f="$_snap/facts"
    [ -f "$_f" ] || continue
    _mode=$(getline1 "$_snap/mode")
    [ -n "$_mode" ] || _mode=$(getf "$_f" gadget_mode)
    [ -n "$_mode" ] || _mode=desconhecido

    _support=$(getf "$_f" support_usb_mode)
    _support_mtp=$(getf "$_f" support_mtp)
    _support_net=$(getf "$_f" support_network)
    _udc_list=$(getf "$_f" udc_list)
    _udc_state=$(getf "$_f" udc_state)
    _gmode=$(getf "$_f" gadget_mode)
    _bound=$(getf "$_f" gadget_bound)
    _online=$(getf "$_f" usb_online)
    _gudc=$(getf "$_f" gadget_udc)
    _udc_first=$(getf "$_f" udc_name)
    _fallback=$(getf "$_f" serial_fallback)
    _has_mtp=$(getf "$_f" gadget_has_mtp)
    _has_ncm=$(getf "$_f" gadget_has_ncm)
    _umtprd=$(getf "$_f" umtprd_running)
    _ffs_mounted=$(getf "$_f" ffs_mounted)
    _ffs_visible=$(getf "$_f" ffs_visible)
    _ffs_ep1=$(getf "$_f" ffs_ep1)
    _usb0=$(getf "$_f" iface_usb0)
    _admin_up=$(getf "$_f" usb0_admin_up)
    _carrier=$(getf "$_f" usb0_carrier)
    _ips=$(getf "$_f" usb0_ips)
    _udhcpd=$(getf "$_f" udhcpd_running)
    _udhcpc=$(getf "$_f" udhcpc_running)
    _dropbear=$(getf "$_f" dropbear_running)
    _listen=$(getf "$_f" dropbear_listen)
    _musb_host=$(getf "$_f" musb_host_log)
    if [ "$_mode" = network ] && [ "$_udhcpc" = 1 ]; then
        UDHCPC_SEEN=1
    fi

    _status=""
    _notes=""
    if [ -f "$_snap/tentativa_falhou" ]; then
        _status=TROCA_FALHOU
        _notes=$(getline1 "$_snap/tentativa_falhou")
    elif [ "$_support" != 1 ] || \
         { [ "$_mode" = mtp ] && [ "$_support_mtp" != 1 ]; } || \
         { [ "$_mode" = network ] && [ "$_support_net" != 1 ]; }; then
        _status=SISTEMA_ANTIGO
        _notes="scripts atuais de USB ausentes"
    elif [ -z "$_udc_list" ]; then
        _status=UDC_AUSENTE
        _notes="sem UDC em /sys/class/udc"
    elif [ "$_mode" = mtp ]; then
        if [ "$_has_mtp" != 1 ]; then
            _status=MTP_NAO_CONFIGURADO
            if [ "$_fallback" = 1 ]; then
                _notes="gadget sem ffs.mtp; log indica fallback serial-only"
            elif [ "$_gmode" = network ]; then
                _notes="gadget ativo esta em modo rede"
            else
                _notes="gadget sem ffs.mtp"
            fi
        elif [ "$_umtprd" != 1 ]; then
            _status=UMTPRD_PARADO
            _notes="gadget com ffs.mtp, mas umtprd nao esta rodando"
        elif [ "$_ffs_mounted" != 1 ] || { [ "$_ffs_visible" != 0 ] && [ "$_ffs_ep1" != 1 ]; }; then
            _status=FUNCTIONFS_INCOMPLETO
            _notes="ffs_mounted=${_ffs_mounted:-?} ep1=${_ffs_ep1:-?}"
        elif [ "$_bound" != 1 ]; then
            _status=GADGET_NAO_VINCULADO
            _notes="gadget_udc=${_gudc:-vazio} udc=${_udc_first:-vazio}"
        elif [ "$_udc_state" != configured ]; then
            _status=NAO_ENUMERADO
            _notes="udc_state=${_udc_state:-?} vbus=${_online:--}"
            if [ "$_musb_host" = 1 ] && [ "$_udc_state" = "not attached" ]; then
                _notes="$_notes; MUSB em modo host (ID/PH8)"
            fi
        else
            _status=MTP_OK
            if [ "$_ffs_visible" = 0 ]; then
                _notes="endpoints de /dev/ffs-mtp nao visiveis como player (diretorio root-only); mount e umtprd presentes"
            fi
        fi
    elif [ "$_mode" = network ]; then
        if [ "$_has_ncm" != 1 ]; then
            _status=REDE_NAO_CONFIGURADA
            _notes="gadget sem ncm.usb0 (gadget_mode=${_gmode:-?})"
        elif [ "$_bound" != 1 ]; then
            _status=GADGET_NAO_VINCULADO
            _notes="gadget_udc=${_gudc:-vazio} udc=${_udc_first:-vazio}"
        elif [ "$_udc_state" != configured ]; then
            _status=NAO_ENUMERADO
            _notes="udc_state=${_udc_state:-?} vbus=${_online:--}"
            if [ "$_musb_host" = 1 ] && [ "$_udc_state" = "not attached" ]; then
                _notes="$_notes; MUSB em modo host (ID/PH8)"
            fi
        elif [ "$_usb0" != 1 ]; then
            _status=USB0_AUSENTE
            _notes="gadget NCM configurado, mas /sys/class/net/usb0 nao existe"
        elif [ "$_admin_up" = 0 ]; then
            _status=USB0_DOWN
            _notes="usb0 existe, mas esta com link administrativo down"
        elif [ "$_carrier" = 0 ]; then
            _status=REDE_SEM_CARRIER
            _notes="usb0 up, mas carrier=0 (host nao vinculou o driver NCM ou cabo so-carga)"
        else
            case " $_ips " in
                *" 192.168.36.1 "*|*" 192.168.36.1/"*)
                    if [ "$_udhcpd" != 1 ]; then
                        _status=UDHCPD_PARADO
                        _notes="usb0 com IP, mas udhcpd nao esta rodando"
                    elif [ "$_dropbear" != 1 ]; then
                        _status=DROPBEAR_PARADO
                        _notes="usb0 com IP, mas dropbear nao esta rodando"
                    elif [ "$_listen" != 1 ]; then
                        _status=SSH_SEM_ESCUTA
                        _notes="dropbear rodando, mas porta 22 sem LISTEN"
                    else
                        _status=REDE_OK
                    fi
                    ;;
                *)
                    _status=IP_USB0_AUSENTE
                    _notes="usb0 sem 192.168.36.1 (ips=${_ips:-nenhum})"
                    ;;
            esac
        fi
    else
        _status=DESCONHECIDO
        _notes="modo alvo desconhecido: $_mode"
    fi

    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$_name" "$_mode" "$_status" "${_udc_state:--}" "${_gmode:-?}" \
        "${_online:--}" "$_notes" >> "$STATUS"
done

# ---------------------------------------------------------------------------
# 2) Agrega fatos entre snapshots
OLD=0
UDC_ABSENT=0
ANY_ONLINE=0
ZERO_ONLINE=0
UNKNOWN_ONLINE=0
ENUM_FAIL_ONLINE=0
ANY_OK=0
FALLBACK_SEEN=0
REAPPLY_MTP=0
REAPPLY_REDE=0
DMESG_PROBE=""
FIRST_UDC_SNAP=""
MUSB_HOST_SEEN=0
MUSB_HOST_NOT_ATTACHED=0
ANY_UDC_ATTACHED=0
MUSB_HOST_EV=""
MODEL_SEEN=""
COMPAT_SEEN=""

for _snap in "$SNAPS"/*; do
    [ -d "$_snap" ] || continue
    _name=${_snap##*/}
    _f="$_snap/facts"
    [ -f "$_f" ] || continue
    [ -f "$_snap/tentativa_falhou" ] && continue
    _st=$(status_of_snap "$_name")
    _online=$(getf "$_f" usb_online)
    [ -n "$MODEL_SEEN" ] || MODEL_SEEN=$(getf "$_f" model)
    [ -n "$COMPAT_SEEN" ] || COMPAT_SEEN=$(getf "$_f" compatible)
    _ust=$(getf "$_f" udc_state)
    case "$_ust" in
        ""|"not attached"|not_attached) ;;
        *) ANY_UDC_ATTACHED=1 ;;
    esac
    if [ "$(getf "$_f" musb_host_log)" = 1 ]; then
        MUSB_HOST_SEEN=1
        if [ "$_ust" = "not attached" ]; then
            MUSB_HOST_NOT_ATTACHED=1
            [ -n "$MUSB_HOST_EV" ] || MUSB_HOST_EV=$(getf "$_f" musb_host_evidence)
        fi
    fi
    case "$_st" in
        SISTEMA_ANTIGO) OLD=1 ;;
        UDC_AUSENTE) UDC_ABSENT=1 ;;
        MTP_OK|REDE_OK) ANY_OK=1 ;;
    esac
    if [ "$_st" = MTP_NAO_CONFIGURADO ] && [ "$(getf "$_f" serial_fallback)" = 1 ]; then
        FALLBACK_SEEN=1
    fi
    case "$_online" in
        1) ANY_ONLINE=1 ;;
        0) ZERO_ONLINE=$((ZERO_ONLINE + 1)) ;;
        *) UNKNOWN_ONLINE=$((UNKNOWN_ONLINE + 1)) ;;
    esac
    if [ "$_st" = NAO_ENUMERADO ] && [ "$_online" = 1 ]; then
        ENUM_FAIL_ONLINE=$((ENUM_FAIL_ONLINE + 1))
    fi
    if [ "$_st" = UDC_AUSENTE ] && [ -z "$DMESG_PROBE" ]; then
        DMESG_PROBE=$(getf "$_f" dmesg_probe_error)
        FIRST_UDC_SNAP=$_name
    fi
done

# 3) Causas globais, em ordem de prioridade
if [ "$OLD" = 1 ]; then
    add_finding SISTEMA_ANTIGO P1 \
        "O goodluckOS instalado nao tem os scripts atuais de USB (usb-mode.sh e S30usb-gadget com MTP e rede NCM). Atualize o sistema para uma versao com App Installer e USB Network." \
        "The installed goodluckOS lacks the current USB scripts (usb-mode.sh and S30usb-gadget with MTP and NCM). Update to a build with App Installer and USB Network."
fi

if [ "$UDC_ABSENT" = 1 ]; then
    _ev=""
    if [ -n "$DMESG_PROBE" ]; then
        _ev=" Trecho do dmesg: $DMESG_PROBE"
    elif [ "$FIRST_UDC_SNAP" != "" ]; then
        _ev=" O dmesg pode nao estar legivel como player; veja /var/log/messages ou o console serial."
    fi
    add_finding UDC_AUSENTE P1 \
        "Nenhum controlador USB Device foi registrado (/sys/class/udc vazio): o driver MUSB/PHY nao probeou. Isso e anterior ao MTP/rede e aponta para DT, PMIC/VBUS ou driver do kernel.$_ev" \
        "No USB Device Controller was registered (/sys/class/udc is empty): the MUSB/PHY driver did not probe. This happens before MTP/network and points to DT, PMIC/VBUS or the kernel driver.$_ev"
fi

HAS_NO_VBUS=0
HAS_VBUS_ENUM=0
if [ "$ANY_ONLINE" = 0 ]; then
    if [ "$ZERO_ONLINE" -gt 0 ]; then
        add_finding SEM_VBUS P1 \
            "Nenhum snapshot detectou VBUS do PC (usb_online=0 em todos). Conecte um cabo de dados na porta OTG (USB-C) a um PC ligado e rode de novo. Em GA36-MB/R36S prefira cabo USB-A para USB-C de dados (cabo USB-C para USB-C ou so-carga costuma nao entregar VBUS nessa placa). Se o cabo ja estava conectado, a deteccao de VBUS (PMIC/OTG) pode estar divergente." \
            "No snapshot saw PC VBUS (usb_online=0 in all). Connect a data cable from the OTG (USB-C) port to a powered PC and run again. On GA36-MB/R36S prefer a USB-A to USB-C data cable (USB-C to USB-C or charge-only cables often deliver no VBUS on this board). If it was already connected, the PMIC/OTG VBUS detection may differ."
        HAS_NO_VBUS=1
    elif [ "$UNKNOWN_ONLINE" -gt 0 ]; then
        add_finding VBUS_DESCONHECIDO P2 \
            "O sistema nao expoe usb_online em /sys/class/power_supply; nao foi possivel confirmar se o PC esta alimentando a porta OTG. Confira cabo/porta e o log /var/log/messages." \
            "The system exposes no usb_online under /sys/class/power_supply; PC VBUS could not be confirmed. Check the cable/port and /var/log/messages."
    fi
fi

HAS_HOST_MODE=0
if [ "$MUSB_HOST_SEEN" = 1 ] && [ "$MUSB_HOST_NOT_ATTACHED" = 1 ] && \
   [ "$ANY_UDC_ATTACHED" = 0 ] && [ "$ANY_OK" = 0 ] && [ "$UDC_ABSENT" = 0 ]; then
    _hme_pt=""
    _hme_en=""
    _board_id=$(printf '%s %s' "$COMPAT_SEEN" "$MODEL_SEEN" | tr 'A-Z' 'a-z')
    case "$_board_id" in
        *a33*|*sun8i-a33*)
            _hme_pt=" Neste GA36-MB A33 a causa provavel e o DT do goodluckOS: o ga36mb-a33.dtsi nao configura PH8 (usb0_id_det-gpios) como gpio_in com bias-pull-up; o ga36mb-a23.dtsi tem esse ajuste. Proposta: no ga36mb-a33.dtsi criar usb0_id_det_pin (PH8, gpio_in, bias-pull-up) e usa-lo em &usbphy (pinctrl-names/pinctrl-0)."
            _hme_en=" On this GA36-MB A33 the likely cause is the goodluckOS DT: ga36mb-a33.dtsi does not configure PH8 (usb0_id_det-gpios) as gpio_in with bias-pull-up; ga36mb-a23.dtsi has that setting. Proposed fix: in ga36mb-a33.dtsi define usb0_id_det_pin (PH8, gpio_in, bias-pull-up) and reference it from &usbphy (pinctrl-names/pinctrl-0)."
            ;;
        *)
            _hme_pt=" Esta placa aparece como modelo '${MODEL_SEEN:-desconhecido}' (compatible: ${COMPAT_SEEN:-desconhecido}); no GA36-MB A33 a causa conhecida e o PH8 (usb0_id_det-gpios) sem gpio_in/bias-pull-up no ga36mb-a33.dtsi (o ga36mb-a23.dtsi tem). Confira o pino de ID no DTS desta placa."
            _hme_en=" This board identifies as '${MODEL_SEEN:-unknown}' (compatible: ${COMPAT_SEEN:-unknown}); on GA36-MB A33 the known cause is PH8 (usb0_id_det-gpios) without gpio_in/bias-pull-up in ga36mb-a33.dtsi (ga36mb-a23.dtsi has it). Check the ID pin in this board's DTS."
            ;;
    esac
    if [ -n "$MUSB_HOST_EV" ]; then
        _hme_pt="$_hme_pt Evidencia no log do kernel: $MUSB_HOST_EV"
        _hme_en="$_hme_en The kernel log line is quoted in the Environment section."
    fi
    add_finding MUSB_MODO_HOST P1 \
        "O controlador OTG (MUSB) ficou preso em modo host, nao como periferico: o log tem 'VBUS_ERROR in a_wait_vrise' e o UDC ficou 'not attached'. Nesse papel o gadget MTP/rede nunca anexa, mesmo com VBUS presente.$_hme_pt" \
        "The OTG controller (MUSB) stayed stuck in host mode, not peripheral: the log shows 'VBUS_ERROR in a_wait_vrise' and the UDC stayed 'not attached'. In this role the MTP/network gadget never attaches, even with VBUS present.$_hme_en"
    HAS_HOST_MODE=1
fi

if [ "$ENUM_FAIL_ONLINE" -gt 0 ] && [ "$ANY_OK" = 0 ] && [ "$HAS_HOST_MODE" = 0 ]; then
    add_finding VBUS_SEM_ENUMERACAO P1 \
        "Ha VBUS (usb_online=1) e o gadget foi vinculado, mas o UDC nao chegou a 'configured' em nenhum snapshot coletado. A suspeita principal e o caminho de dados/ID: D+/D-, pino de ID ou PHY USB, ou um cabo apenas de carga." \
        "VBUS is present (usb_online=1) and the gadget is bound, but the UDC never reached 'configured' in any collected snapshot. Main suspects are the data/ID path: D+/D-, the ID pin or the USB PHY, or a charge-only cable."
    HAS_VBUS_ENUM=1
fi

if [ -f "$SESSION/restore_failed" ]; then
    _restmode=$(getline1 "$SESSION/restore_failed")
    [ -n "$_restmode" ] || _restmode=inicial
    add_finding RESTAURACAO_FALHOU P1 \
        "O app nao conseguiu restaurar o modo USB inicial ($_restmode) depois do teste. Reaplique em System Settings > USB ou rode 'doas /usr/local/bin/usb-mode.sh mtp' (ou 'network') no console." \
        "The app could not restore the initial USB mode ($_restmode) after the test. Re-apply it in System Settings > USB or run 'doas /usr/local/bin/usb-mode.sh mtp' (or 'network') on the console."
fi

# Reaplicar o modo resolveu? (primeiro snapshot daquele modo falhou, um posterior passou)
for _m in mtp network; do
    case "$_m" in
        mtp) _ok=MTP_OK ;;
        *) _ok=REDE_OK ;;
    esac
    _first=$(awk -F '\t' -v m="$_m" '$2 == m && $3 != "TROCA_FALHOU" {print $3; exit}' "$STATUS")
    _okc=$(awk -F '\t' -v m="$_m" -v ok="$_ok" '$2 == m && $3 == ok {c++} END {print c + 0}' "$STATUS")
    case "$_first" in
        ""|"$_ok"|TROCA_FALHOU|SISTEMA_ANTIGO|UDC_AUSENTE) ;;
        *)
            if [ "$_okc" -gt 0 ]; then
                if [ "$_m" = mtp ]; then
                    add_finding REAPLICAR_MTP P2 \
                        "O modo MTP falhou no primeiro snapshot ($_first), mas passou depois de reaplicar usb-mode.sh (MTP_OK). O problema parece ser estado de boot/ordem de inicializacao, nao hardware." \
                        "MTP failed in the first snapshot ($_first) but passed after re-applying usb-mode.sh (MTP_OK). This looks like boot state/init ordering, not hardware."
                    REAPPLY_MTP=1
                else
                    add_finding REAPLICAR_REDE P2 \
                        "O modo rede falhou no primeiro snapshot ($_first), mas passou depois de reaplicar usb-mode.sh (REDE_OK). O problema parece ser estado de boot/ordem de inicializacao, nao hardware." \
                        "USB network failed in the first snapshot ($_first) but passed after re-applying usb-mode.sh (REDE_OK). This looks like boot state/init ordering, not hardware."
                    REAPPLY_REDE=1
                fi
            fi
            ;;
    esac
done

# 4) Achados por modo
for _m in mtp network; do
    if [ "$_m" = mtp ]; then _ok=MTP_OK; else _ok=REDE_OK; fi
    if awk -F '\t' -v m="$_m" -v ok="$_ok" '$2 == m && $3 == ok {found = 1} END {exit !found}' "$STATUS"; then
        _n=$(awk -F '\t' -v m="$_m" -v ok="$_ok" '$2 == m && $3 == ok {c++} END {print c + 0}' "$STATUS")
        if [ "$_m" = mtp ]; then
            add_finding MTP_OK P3 \
                "MTP: o gadget chegou a configured no lado do dispositivo em $_n snapshot(s). Se o PC ainda nao ve o R36S, o problema esta no PC/cabo/driver; rode a checklist do PC abaixo." \
                "MTP: the gadget reached configured on the device side in $_n snapshot(s). If the PC still does not see the R36S, the remaining problem is on the PC/cable/driver; use the host checklist below."
        else
            if [ "$UDHCPC_SEEN" = 1 ]; then
                _udh_pt="; udhcpc (internet compartilhada do PC) ativo"
                _udh_en="; udhcpc (PC internet sharing) running"
            else
                _udh_pt=""
                _udh_en=""
            fi
            add_finding REDE_OK P3 \
                "Rede USB: usb0 com 192.168.36.1, udhcpd e dropbear ativos em $_n snapshot(s)$_udh_pt. Se o PC nao obtem IP ou nao acessa 192.168.36.1, o problema esta no PC/cabo/driver." \
                "USB network: usb0 with 192.168.36.1, udhcpd and dropbear active in $_n snapshot(s)$_udh_en. If the PC does not get an IP or cannot reach 192.168.36.1, the remaining problem is on the PC/cable/driver."
        fi
    fi

    awk -F '\t' -v m="$_m" '$2 == m {print $3}' "$STATUS" | sort -u > "$TMP_STATUSES"
    while IFS= read -r _st; do
        [ -n "$_st" ] || continue
        # Se reaplicar o modo resolveu, a causa do primeiro snapshot ja esta em
        # REAPLICAR_*; nao repetir como P1 de falha permanente do modo.
        if [ "$_st" != TROCA_FALHOU ]; then
            if [ "$_m" = mtp ] && [ "$REAPPLY_MTP" = 1 ]; then continue; fi
            if [ "$_m" = network ] && [ "$REAPPLY_REDE" = 1 ]; then continue; fi
        fi
        case "$_st" in
            TROCA_FALHOU)
                add_finding TESTE_ATIVO_FALHOU P2 \
                    "O teste ativo nao conseguiu trocar o modo USB via usb-mode.sh (veja ACOES DO TESTE ATIVO no log). Confira o modo em System Settings > USB e rode de novo pelo launcher (tela do console) sem --passive." \
                    "The active test could not switch the USB mode through usb-mode.sh (see active-test actions in the log). Check the mode in System Settings > USB and run again from the launcher (console screen) without --passive."
                ;;
            SISTEMA_ANTIGO|UDC_AUSENTE) ;;
            NAO_ENUMERADO)
                if [ "$_m" = mtp ] && [ "$REAPPLY_MTP" = 1 ]; then
                    :
                elif [ "$_m" = network ] && [ "$REAPPLY_REDE" = 1 ]; then
                    :
                elif [ "$HAS_HOST_MODE" = 0 ] && [ "$HAS_NO_VBUS" = 0 ] && [ "$HAS_VBUS_ENUM" = 0 ] && [ "$ENUM_FAIL_ONLINE" -gt 0 ]; then
                    if [ "$_m" = mtp ]; then
                        add_finding MTP_NAO_ENUMERA P1 \
                            "O gadget MTP foi montado e vinculado, mas o UDC nao chegou a 'configured'. Ha VBUS, entao a suspeita e o caminho de dados/ID (D+/D-, pino de ID, PHY) ou o cabo." \
                            "The MTP gadget was built and bound but the UDC never reached 'configured'. VBUS is present, so the data/ID path (D+/D-, ID pin, PHY) or the cable is suspect."
                    else
                        add_finding REDE_NAO_ENUMERA P1 \
                            "O gadget de rede NCM foi montado e vinculado, mas o UDC nao chegou a 'configured'. Ha VBUS, entao a suspeita e o caminho de dados/ID (D+/D-, pino de ID, PHY) ou o cabo." \
                            "The NCM network gadget was built and bound but the UDC never reached 'configured'. VBUS is present, so the data/ID path (D+/D-, ID pin, PHY) or the cable is suspect."
                    fi
                fi
                ;;
            MTP_NAO_CONFIGURADO)
                if [ "$FALLBACK_SEEN" = 1 ]; then
                    add_finding MTP_FALLBACK_SERIAL P1 \
                        "O goodluckOS reduziu o gadget ao console serial depois de o MTP nao enumerar em 15s (log do gadget). O MTP nao ficou ativo para o teste; os dados de MTP do PC nao chegaram a ser exercitados. Se MUSB_MODO_HOST aparece acima, ele e a causa anterior: o fallback e consequencia." \
                        "goodluckOS fell back to the serial-only gadget after MTP did not enumerate within 15s (gadget log). MTP stayed off during the test, so MTP data transfer was never exercised. If MUSB_MODO_HOST is listed above, that is the earlier cause: this fallback is a consequence."
                else
                    add_finding MTP_NAO_CONFIGURADO P1 \
                        "O gadget USB nao tem a funcao MTP (ffs.mtp): o modo ativo nao e MTP ou o script nao a criou. Se o modo esta em Files (MTP), o bind/fallback do boot falhou." \
                        "The USB gadget has no MTP function (ffs.mtp): the active mode is not MTP or the script failed to create it. If the mode is set to Files (MTP), the boot bind/fallback failed."
                fi
                ;;
            GADGET_NAO_VINCULADO)
                add_finding GADGET_NAO_VINCULADO P1 \
                    "O gadget foi montado, mas nao foi vinculado ao UDC (UDC vazio ou diferente do controlador). O bind falhou, ou o FunctionFS do MTP nao escreveu os descritores a tempo." \
                    "The gadget was built but was not bound to the UDC (empty UDC or a different controller). The bind failed, or MTP FunctionFS did not write descriptors in time."
                ;;
            UMTPRD_PARADO)
                add_finding UMTPRD_PARADO P1 \
                    "A funcao MTP existe, mas o umtprd nao esta rodando (ou morreu). Sem o umtprd o FunctionFS nao responde ao PC." \
                    "The MTP function exists but umtprd is not running (or died). Without umtprd, FunctionFS does not answer the PC."
                ;;
            FUNCTIONFS_INCOMPLETO)
                add_finding FUNCTIONFS_INCOMPLETO P1 \
                    "O umtprd esta rodando, mas o FunctionFS nao esta montado ou faltam endpoints (/dev/ffs-mtp/ep1). Veja /tmp/umtprd.log e o log do gadget." \
                    "umtprd is running but FunctionFS is not mounted or endpoints are missing (/dev/ffs-mtp/ep1). Check /tmp/umtprd.log and the gadget log."
                ;;
            REDE_NAO_CONFIGURADA)
                add_finding REDE_NAO_CONFIGURADA P1 \
                    "O gadget USB nao tem a funcao de rede NCM (ncm.usb0). O modo rede nao foi montado; pode ser um build antigo ou falha no script do gadget." \
                    "The USB gadget has no NCM network function (ncm.usb0). Network mode was not built; this may be an older build or a gadget script failure."
                ;;
            USB0_AUSENTE)
                add_finding REDE_USB0_AUSENTE P1 \
                    "O gadget NCM esta configurado e enumerado, mas a interface usb0 nao existe no kernel. O driver NCM do gadget pode nao estar disponivel ou o bind nao criou a funcao." \
                    "The NCM gadget is configured and enumerated, but interface usb0 does not exist in the kernel. The gadget NCM driver may be missing or the bind did not create it."
                ;;
            USB0_DOWN)
                add_finding REDE_USB0_DOWN P1 \
                    "A interface usb0 existe, mas esta com link administrativo down. O script S30usb-gadget nao executou 'ip link set usb0 up' ou falhou antes disso." \
                    "Interface usb0 exists but is administratively down. S30usb-gadget did not run 'ip link set usb0 up' or failed before it."
                ;;
            REDE_SEM_CARRIER)
                add_finding REDE_SEM_CARRIER P2 \
                    "usb0 existe e esta up, mas sem carrier (usb0_carrier=0): do lado do dispositivo o link NCM nao foi ativado pelo PC. O UDC chegou a configured, entao confira no PC o driver NCM (especialmente no Windows), outro cabo de dados/porta ou se o PC desligou a porta." \
                    "usb0 exists and is up but has no carrier (usb0_carrier=0): on the device side the NCM link was not brought up by the PC. The UDC reached configured, so check the NCM driver on the PC (especially on Windows), another data cable/port, or whether the PC suspended the port."
                ;;
            IP_USB0_AUSENTE)
                add_finding REDE_SEM_IP P1 \
                    "A interface usb0 existe, mas nao tem o IP 192.168.36.1. O PC nao conseguira acessar SSH nem compartilhar internet por esse endereco." \
                    "Interface usb0 exists but has no 192.168.36.1 address. The PC cannot reach SSH or share internet through that address."
                ;;
            UDHCPD_PARADO)
                add_finding REDE_UDHCPD_PARADO P1 \
                    "O udhcpd (DHCP que entrega 192.168.36.2 ao PC) nao esta rodando. O PC pode ate criar a interface, mas nao recebe IP." \
                    "udhcpd (the DHCP server that leases 192.168.36.2 to the PC) is not running. The PC may create the interface but will not get an IP."
                ;;
            DROPBEAR_PARADO)
                add_finding REDE_DROPBEAR_PARADO P1 \
                    "O dropbear (SSH) nao esta rodando. O IP da placa existe, mas o login root@192.168.36.1 nao funciona." \
                    "dropbear (SSH) is not running. The interface address exists, but root@192.168.36.1 login will fail."
                ;;
            SSH_SEM_ESCUTA)
                add_finding REDE_SSH_SEM_ESCUTA P1 \
                    "O dropbear esta rodando, mas nao ha LISTEN na porta 22. Confira S50dropbear e se o servico esta em outra porta." \
                    "dropbear is running but nothing listens on port 22. Check S50dropbear and whether it listens on another port."
                ;;
            MTP_OK|REDE_OK)
                ;;
            *)
                add_finding DIAGNOSTICO_DESCONHECIDO P2 \
                    "Resultado nao reconhecido para o modo $_m: $_st. Veja o snapshot bruto no log." \
                    "Unrecognised result for $_m: $_st. See the raw snapshot in the log."
                ;;
        esac
    done < "$TMP_STATUSES"
done
rm -f "$TMP_STATUSES"

if [ -f "$SESSION/teste_ativo_pulado" ]; then
    _why=$(getline1 "$SESSION/teste_ativo_pulado")
    case "$_why" in
        --passive)
            _why_pt="modo passivo (--passive)"
            _why_en="passive mode (--passive)"
            ;;
        no-usb-mode-script)
            _why_pt="usb-mode.sh ausente neste goodluckOS"
            _why_en="usb-mode.sh missing in this goodluckOS"
            ;;
        facts-incompletos)
            _why_pt="coleta inicial incompleta (support_usb_mode ausente)"
            _why_en="incomplete initial collection (support_usb_mode missing)"
            ;;
        *)
            _why_pt=${_why:-modo passivo (--passive)}
            _why_en=${_why:-passive mode}
            ;;
    esac
    add_finding TESTE_ATIVO_PULADO P2 \
        "O teste ativo de troca de modo nao rodou ($_why_pt). O diagnostico cobre apenas o modo atual; rode sem --passive pelo launcher (tela do console) para exercitar MTP e rede." \
        "The active mode-switch test did not run ($_why_en). The diagnosis covers only the current mode; run without --passive from the launcher (console screen) to exercise both MTP and network."
fi

if [ ! -s "$FINDINGS" ]; then
    add_finding SEM_CAUSA_CLARA P3 \
        "Nenhuma falha obvia no lado do dispositivo foi encontrada com os dados coletados. Rode a checklist do PC e anexe o latest.txt." \
        "No obvious device-side failure was found in the collected data. Use the host checklist and attach latest.txt."
fi

# ---------------------------------------------------------------------------
# 5) Relatorio em portugues (ASCII)
printf 'goodluckOS OTG Debug - diagnostico\n'
printf '===================================\n'
printf 'Causas provaveis e observacoes (P1 antes de P2/P3):\n'
for _sev in P1 P2 P3; do
    awk -F '\t' -v s="$_sev" '$2 == s {printf "  [%s] %s: %s\n", $2, $1, $3}' "$FINDINGS"
done
printf '\nSnapshots (lado do dispositivo):\n'
awk -F '\t' '{
    printf "  %-16s alvo=%-7s resultado=%-24s udc=%-10s gadget=%-7s vbus=%s\n", $1, $2, $3, $4, $5, $6
    if ($7 != "") printf "    nota: %s\n", $7
}' "$STATUS"
printf '\nChecklist do PC (o R36S nao consegue ver o host):\n'
printf '  - Use cabo de dados (nao so carga) na porta OTG USB-C do R36S e uma porta USB do PC.\n'
printf '  - Linux: "lsusb -t" e "dmesg -w" ao conectar. O gadget deve aparecer como 1d6b:0104 (Serial + MTP ou Serial + Network).\n'
printf '  - Linux, modo rede: "ip -br addr" deve mostrar a interface USB do PC em 192.168.36.x; teste "ping 192.168.36.1" e "ssh root@192.168.36.1".\n'
printf '  - Windows: veja o Gerenciador de Dispositivos (MTP/Portable Device ou adaptador USB NCM). Em modo rede, instale o driver NCM se aparecer desconhecido.\n'
printf '  - Teste outro PC e outro cabo; anote o que aparece em cada um no issue.md.\n'
printf '\nOs logs completos estao em latest.txt; o rascunho de issue em ingles esta em issue.md.\n'
exit 0
