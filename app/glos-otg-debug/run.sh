#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
#
# goodluckOS OTG Debug: testa MTP e rede USB (OTG) no R36S e grava um log
# facil de copiar pelo leitor de cartao SD (HOME/glos-otg-debug/).
#
# Uso: sh run.sh [--passive] [--out DIR] [--no-wait] [--wait N]
#                [--setup-wait N] [--mtp-wait N] [--net-wait N] [--no-color]
set -u
LC_ALL=C

APP_DIR=$(CDPATH= cd "$(dirname "$0")" && pwd) || exit 1
APP_VERSION="1.0.2"
export APP_VERSION
SYSROOT="${GLOS_OTG_SYSROOT:-}"
[ "$SYSROOT" = "/" ] && SYSROOT=""
SYSROOT="${SYSROOT%/}"
rp_app() { printf '%s%s' "$SYSROOT" "$1"; }

ACTIVE=1
OUT_ROOT="${GLOS_OTG_OUT:-${HOME:-/home/player}/glos-otg-debug}"
if [ -n "${GLOS_OTG_END_WAIT:-}" ]; then
    WAIT_END=$GLOS_OTG_END_WAIT
elif [ -t 0 ] && [ -t 1 ]; then
    WAIT_END=20
else
    WAIT_END=0
fi
if [ -n "${GLOS_OTG_SETUP_WAIT:-}" ]; then
    SETUP_WAIT=$GLOS_OTG_SETUP_WAIT
elif [ -t 0 ] && [ -t 1 ]; then
    SETUP_WAIT=5
else
    SETUP_WAIT=0
fi
WAIT_MTP="${GLOS_OTG_WAIT_MTP:-17}"
WAIT_NET="${GLOS_OTG_WAIT_NET:-6}"
COLOR=auto

usage() {
    cat <<'EOF'
goodluckOS OTG Debug - diagnostico de MTP e rede USB no R36S

Uso: sh run.sh [opcoes]
  --passive        so coleta o estado atual; nao troca o modo USB
  --out DIR        pasta de saida (padrao: $HOME/glos-otg-debug)
  --no-wait        nao espera antes de voltar ao launcher
  --wait N         segundos de espera no fim (padrao: 20 no console)
  --setup-wait N   segundos iniciais para conectar o cabo (padrao: 5 no console)
  --mtp-wait N     espera apos entrar em MTP (padrao: 17)
  --net-wait N     espera apos entrar em rede (padrao: 6)
  --no-color       sem cores ANSI
  -h, --help       esta ajuda

O teste ativo (padrao) exercita os dois modos via usb-mode.sh, restaura o
modo inicial e grava latest.txt, issue.md e history/ na pasta de saida.

Aviso: por SSH (usb0) ou pelo console serial USB (ttyGS0), o teste ativo
derruba a conexao quando o gadget e reiniciado. Nesses canais use --passive
ou rode destacado com setsid/nohup e leia o log pelo cartao SD.
EOF
}
is_num() {
    case "${1:-}" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

while [ $# -gt 0 ]; do
    case "$1" in
        --passive) ACTIVE=0; shift ;;
        --out)
            [ $# -ge 2 ] || { echo "falta valor para --out" >&2; exit 2; }
            OUT_ROOT=$2; shift 2 ;;
        --no-wait) WAIT_END=0; shift ;;
        --wait|--setup-wait|--mtp-wait|--net-wait)
            _opt=$1
            [ $# -ge 2 ] || { echo "falta valor para $_opt" >&2; exit 2; }
            is_num "$2" || { echo "valor invalido para $_opt: $2" >&2; exit 2; }
            case "$_opt" in
                --wait) WAIT_END=$2 ;;
                --setup-wait) SETUP_WAIT=$2 ;;
                --mtp-wait) WAIT_MTP=$2 ;;
                --net-wait) WAIT_NET=$2 ;;
            esac
            shift 2 ;;
        --no-color) COLOR=0; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "opcao desconhecida: $1 (use --help)" >&2; exit 2 ;;
    esac
done

for _v in "$WAIT_END" "$SETUP_WAIT" "$WAIT_MTP" "$WAIT_NET"; do
    is_num "$_v" || { echo "valor de espera invalido: $_v" >&2; exit 2; }
done

if [ "$COLOR" = auto ]; then
    if [ -t 1 ]; then COLOR=1; else COLOR=0; fi
fi
if [ "$COLOR" = 1 ]; then
    B=$(printf '\033[1m')
    R=$(printf '\033[31m')
    G=$(printf '\033[32m')
    Y=$(printf '\033[33m')
    C=$(printf '\033[36m')
    N=$(printf '\033[0m')
else
    B=; R=; G=; Y=; C=; N=
fi
title() { printf '%s%s%s\n' "$B" "$*" "$N"; }
step() { printf '%s==>%s %s\n' "$C" "$N" "$*"; }
good() { printf '%sOK%s %s\n' "$G" "$N" "$*"; }
warn() { printf '%sAVISO%s %s\n' "$Y" "$N" "$*"; }
bad() { printf '%sERRO%s %s\n' "$R" "$N" "$*"; }

has_cmd() { command -v "$1" >/dev/null 2>&1; }

ensure_out() {
    for _cand in "$OUT_ROOT" "${HOME:-/home/player}/glos-otg-debug" "/tmp/glos-otg-debug-$(id -u 2>/dev/null || echo 0)"; do
        [ -n "$_cand" ] || continue
        mkdir -p "$_cand/history" 2>/dev/null || continue
        if ( : > "$_cand/.write-test" ) 2>/dev/null; then
            rm -f "$_cand/.write-test"
            OUT_ROOT=$_cand
            return 0
        fi
    done
    return 1
}
if ! ensure_out; then
    bad "nao consegui criar a pasta de saida ($OUT_ROOT)"
    exit 1
fi
OUT_ROOT="${OUT_ROOT%/}"
[ -n "$OUT_ROOT" ] || OUT_ROOT=/

TS=$(date '+%Y%m%d-%H%M%S' 2>/dev/null || echo 00000000-000000)
WORK="$OUT_ROOT/.work/session-$$"
mkdir -p "$WORK/snapshots" 2>/dev/null || { bad "nao consegui criar $WORK"; exit 1; }
ACTIONS="$WORK/actions.log"
: > "$ACTIONS"
INITIAL_MODE=""

action() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || true)" "$*" >> "$ACTIONS"
}
# Watchdog em shell POSIX: o BusyBox do goodluckOS nao traz o applet timeout.
# Roda o comando em segundo plano, mata com TERM e depois KILL se passar do limite.
RT_SEQ=0
run_t() {
    _secs=$1
    shift
    RT_SEQ=$((RT_SEQ + 1))
    _stop="$WORK/.rt-stop-$RT_SEQ"
    rm -f "$_stop" 2>/dev/null || true
    "$@" &
    _pid=$!
    (
        _i=0
        while [ "$_i" -lt "$_secs" ]; do
            [ -f "$_stop" ] && exit 0
            kill -0 "$_pid" 2>/dev/null || exit 0
            sleep 1
            _i=$((_i + 1))
        done
        [ -f "$_stop" ] && exit 0
        kill -TERM "$_pid" 2>/dev/null || true
        sleep 1
        [ -f "$_stop" ] && exit 0
        kill -KILL "$_pid" 2>/dev/null || true
    ) >/dev/null 2>&1 &
    _wd=$!
    wait "$_pid"
    _rc=$?
    : > "$_stop" 2>/dev/null || true
    kill "$_wd" 2>/dev/null || true
    rm -f "$_stop" 2>/dev/null || true
    return "$_rc"
}
switch_mode_cmd() {
    _m=$1
    _tmo=${2:-25}
    _um="$(rp_app /usr/local/bin/usb-mode.sh)"
    if has_cmd doas && [ -f "$_um" ]; then
        run_t "$_tmo" doas "$_um" "$_m"
    elif [ -x "$_um" ]; then
        run_t "$_tmo" "$_um" "$_m"
    elif has_cmd doas && has_cmd usb-mode.sh; then
        run_t "$_tmo" doas usb-mode.sh "$_m"
    elif has_cmd usb-mode.sh; then
        run_t "$_tmo" usb-mode.sh "$_m"
    else
        return 127
    fi
}
read_flag_mode() {
    _ff="$(rp_app /etc/player-flags/usb-mode)"
    if [ -r "$_ff" ]; then
        _fm=$(sed -n '1{s/\r$//; s/^[[:space:]]*//; s/[[:space:]]*$//; p; q;}' "$_ff" 2>/dev/null)
        case "$_fm" in
            mtp|network) printf '%s' "$_fm"; return 0 ;;
        esac
    fi
    return 0
}
mode_from_snapshot() {
    _f="$1/facts"
    _gm=$(awk -v k="gadget_mode" 'index($0, k "=") == 1 {print substr($0, length(k) + 2); exit}' "$_f" 2>/dev/null)
    case "$_gm" in
        mtp|network) printf '%s' "$_gm"; return 0 ;;
    esac
    printf 'mtp'
}
detect_initial_mode() {
    _fl=$(read_flag_mode)
    if [ -n "$_fl" ]; then
        printf '%s' "$_fl"
        return 0
    fi
    mode_from_snapshot "$1"
}
capture() {
    _name=$1
    _mode=$2
    _snap="$WORK/snapshots/$_name"
    mkdir -p "$_snap" 2>/dev/null || true
    if [ -n "$_mode" ]; then
        printf '%s\n' "$_mode" > "$_snap/mode"
    fi
    if ! sh "$APP_DIR/collect.sh" "$_snap" "$_name" >> "$WORK/collect.stderr" 2>&1; then
        action "ERRO: collect.sh falhou no snapshot $_name"
        printf 'erro ao coletar %s\n' "$_name" >> "$WORK/snapshots/$_name/raw.txt"
    fi
}
wait_for_mode() {
    _wm=$1
    if [ "$_wm" = mtp ]; then
        _ws=$WAIT_MTP
    else
        _ws=$WAIT_NET
    fi
    if [ "$_ws" -gt 0 ]; then
        step "Aguardando $_ws s para o PC enumerar (${_wm})..."
        sleep "$_ws"
    fi
}
restore_quick() {
    _rm=$1
    switch_mode_cmd "$_rm" 8 >/dev/null 2>&1
}

cleanup() {
    if [ -n "${WORK:-}" ] && [ -d "$WORK" ]; then
        rm -rf "$WORK" 2>/dev/null || true
    fi
}
on_signal() {
    if [ -n "${INITIAL_MODE:-}" ] && [ -f "$WORK/current_mode" ]; then
        _cm=$(sed -n '1p' "$WORK/current_mode" 2>/dev/null || true)
        if [ -n "$_cm" ] && [ "$_cm" != "$INITIAL_MODE" ]; then
            action "sinal recebido: tentando restaurar modo $INITIAL_MODE"
            restore_quick "$INITIAL_MODE" || true
        fi
    fi
    cleanup
    exit "${1:-130}"
}
trap cleanup EXIT
trap 'on_signal 130' INT
trap 'on_signal 143' TERM
trap 'on_signal 129' HUP

# ---------------------------------------------------------------------------
title "goodluckOS OTG Debug $APP_VERSION"
printf 'Saida: %s/latest.txt e %s/issue.md\n' "$OUT_ROOT" "$OUT_ROOT"
printf 'Coloque o R36S em Files (MTP) ou Network em System Settings > USB antes de abrir; o app testa os dois.\n'
printf '\n'
step "Conecte o cabo OTG (USB-C do R36S) ao PC e aguarde."
if [ "$SETUP_WAIT" -gt 0 ]; then
    _i=$SETUP_WAIT
    while [ "$_i" -gt 0 ]; do
        printf '\r  Iniciando a coleta em %2ss... ' "$_i"
        sleep 1
        _i=$((_i - 1))
    done
    printf '\n'
fi
printf '\n'

step "Coletando estado inicial..."
capture "00-inicial" ""
INITIAL_MODE=$(detect_initial_mode "$WORK/snapshots/00-inicial")
printf '%s\n' "$INITIAL_MODE" > "$WORK/snapshots/00-inicial/mode"
printf '%s\n' "$INITIAL_MODE" > "$WORK/initial_mode"
action "snapshot 00-inicial (modo alvo: $INITIAL_MODE)"
good "estado inicial coletado (modo $INITIAL_MODE)"

if [ "$ACTIVE" != 1 ]; then
    printf '%s\n' '--passive' > "$WORK/teste_ativo_pulado"
    action "TESTE ATIVO PULADO: --passive"
    warn "Modo passivo: o outro modo USB nao sera testado."
else
    _sup=$(awk -v k="support_usb_mode" 'index($0, k "=") == 1 {v = substr($0, length(k) + 2); found = 1; exit} END {if (found) print v; else print "MISSING"}' "$WORK/snapshots/00-inicial/facts" 2>/dev/null)
    if [ "$_sup" = MISSING ]; then
        printf '%s\n' 'facts-incompletos' > "$WORK/teste_ativo_pulado"
        action "TESTE ATIVO PULADO: coleta inicial incompleta (support_usb_mode ausente)"
        warn "facts da coleta inicial nao registrou support_usb_mode; teste ativo nao executado."
    elif [ "$_sup" != 1 ]; then
        printf '%s\n' 'no-usb-mode-script' > "$WORK/teste_ativo_pulado"
        action "TESTE ATIVO PULADO: /usr/local/bin/usb-mode.sh ausente"
        warn "usb-mode.sh nao existe neste sistema; so o estado atual sera analisado."
    else
        if [ "$INITIAL_MODE" = network ]; then
            OTHER=mtp
        else
            OTHER=network
        fi
        printf '%s\n' "$OTHER" > "$WORK/current_mode"

        step "Teste ativo: trocando para $OTHER..."
        action "trocar modo para $OTHER"
        if switch_mode_cmd "$OTHER" 25 > "$WORK/switch1.out" 2>&1; then RC1=0; else RC1=$?; fi
        printf '  [rc=%s]\n' "$RC1" >> "$ACTIONS"
        if [ -s "$WORK/switch1.out" ]; then sed 's/^/  /' "$WORK/switch1.out" >> "$ACTIONS"; fi

        if [ "$RC1" = 0 ]; then
            good "usb-mode.sh retornou 0"
            wait_for_mode "$OTHER"
            capture "10-$OTHER" "$OTHER"
            action "snapshot 10-$OTHER (modo alvo: $OTHER)"
        else
            warn "usb-mode.sh retornou $RC1 ao trocar para $OTHER"
            mkdir -p "$WORK/snapshots/10-$OTHER"
            printf 'usb-mode.sh retornou rc=%s ao trocar para %s\n' "$RC1" "$OTHER" > "$WORK/snapshots/10-$OTHER/tentativa_falhou"
            capture "10-$OTHER" "$OTHER"
            action "snapshot 10-$OTHER marcado como troca falha (rc=$RC1)"
        fi

        step "Restaurando modo inicial ($INITIAL_MODE)..."
        action "restaurar modo $INITIAL_MODE"
        if switch_mode_cmd "$INITIAL_MODE" 25 > "$WORK/switch2.out" 2>&1; then RC2=0; else RC2=$?; fi
        printf '  [rc=%s]\n' "$RC2" >> "$ACTIONS"
        if [ -s "$WORK/switch2.out" ]; then sed 's/^/  /' "$WORK/switch2.out" >> "$ACTIONS"; fi

        if [ "$RC2" = 0 ]; then
            good "modo inicial restaurado ($INITIAL_MODE)"
            wait_for_mode "$INITIAL_MODE"
            capture "20-restaurado" "$INITIAL_MODE"
            action "snapshot 20-restaurado (modo alvo: $INITIAL_MODE)"
            rm -f "$WORK/current_mode"
        else
            warn "nao consegui restaurar o modo inicial ($INITIAL_MODE)"
            mkdir -p "$WORK/snapshots/20-restaurado"
            printf 'usb-mode.sh retornou rc=%s ao restaurar %s\n' "$RC2" "$INITIAL_MODE" > "$WORK/snapshots/20-restaurado/tentativa_falhou"
            capture "20-restaurado" "$INITIAL_MODE"
            _now=$(read_flag_mode)
            if [ "$RC1" = 0 ] || { [ -n "$_now" ] && [ "$_now" != "$INITIAL_MODE" ]; }; then
                printf '%s\n' "$INITIAL_MODE" > "$WORK/restore_failed"
            fi
            action "FALHA ao restaurar modo inicial $INITIAL_MODE (rc=$RC2; flag atual=${_now:-ilegivel})"
        fi
    fi
fi

# ---------------------------------------------------------------------------
step "Analisando os dados..."
if ! sh "$APP_DIR/analyze.sh" "$WORK" > "$WORK/analysis-pt.txt" 2> "$WORK/analyze.err"; then
    printf 'ANALISE_FALHOU\tP1\tA analise automatica falhou; veja os snapshots brutos no log.\tAutomatic analysis failed; see the raw snapshots in the log.\n' > "$WORK/findings.tsv"
    printf 'A analise automatica falhou; os snapshots brutos estao abaixo.\n' > "$WORK/analysis-pt.txt"
    action "ERRO: analyze.sh falhou"
fi
[ -f "$WORK/findings.tsv" ] || : > "$WORK/findings.tsv"
[ -f "$WORK/snapshot_status.tsv" ] || : > "$WORK/snapshot_status.tsv"

LATEST_TMP="$WORK/latest.tmp"
{
    printf 'goodluckOS OTG Debug %s\n' "$APP_VERSION"
    printf 'Gerado: %s\n' "$(date '+%Y-%m-%d %H:%M:%S %z' 2>/dev/null || true)"
    printf 'Pasta no cartao: HOME/glos-otg-debug (este arquivo: latest.txt)\n'
    printf 'Para levar embora: remova o cartao SD e copie a pasta glos-otg-debug da particao HOME.\n'
    printf 'Conteudo: diagnostico, acoes do teste ativo e snapshots brutos.\n\n'
    cat "$WORK/analysis-pt.txt" 2>/dev/null || true
    printf '\n\n'
    printf '========================================================================\n'
    printf 'ACOES DO TESTE ATIVO (usb-mode.sh)\n'
    printf '========================================================================\n'
    if [ -s "$ACTIONS" ]; then cat "$ACTIONS"; else printf '(sem acoes)\n'; fi
    if [ -s "$WORK/collect.stderr" ]; then
        printf '\n--- erros de coleta ---\n'
        cat "$WORK/collect.stderr"
    fi
    if [ -s "$WORK/analyze.err" ]; then
        printf '\n--- erros da analise ---\n'
        cat "$WORK/analyze.err"
    fi
    for _snap in "$WORK/snapshots"/*; do
        [ -d "$_snap" ] || continue
        printf '\n\n########################################################################\n'
        printf 'SNAPSHOT %s (modo alvo: %s)\n' "${_snap##*/}" "$(sed -n '1p' "$_snap/mode" 2>/dev/null || echo '?')"
        printf '########################################################################\n'
        if [ -r "$_snap/raw.txt" ]; then
            cat "$_snap/raw.txt"
        else
            printf '(snapshot ausente)\n'
        fi
    done
} > "$LATEST_TMP"

ISSUE_TMP="$WORK/issue.tmp"
: > "$ISSUE_TMP"
if ! sh "$APP_DIR/issue.sh" "$WORK" "$ISSUE_TMP" 2> "$WORK/issue.err"; then
    {
        printf '# USB OTG diagnostic report\n\n'
        printf 'Automatic issue template generation failed. See latest.txt and issue.err in the session log.\n\n'
        printf '## Findings\n\n'
        if [ -s "$WORK/findings.tsv" ]; then
            awk -F '\t' '{printf "- [%s] %s\n", $2, $4}' "$WORK/findings.tsv"
        fi
    } > "$ISSUE_TMP"
fi

if cp "$LATEST_TMP" "$OUT_ROOT/latest.txt.tmp" 2>/dev/null && mv "$OUT_ROOT/latest.txt.tmp" "$OUT_ROOT/latest.txt" 2>/dev/null; then
    :
else
    cp "$LATEST_TMP" "$OUT_ROOT/latest.txt" 2>/dev/null || true
fi
cp "$OUT_ROOT/latest.txt" "$OUT_ROOT/history/otg-debug-$TS.txt" 2>/dev/null || true
if cp "$ISSUE_TMP" "$OUT_ROOT/issue.md.tmp" 2>/dev/null && mv "$OUT_ROOT/issue.md.tmp" "$OUT_ROOT/issue.md" 2>/dev/null; then
    :
else
    cp "$ISSUE_TMP" "$OUT_ROOT/issue.md" 2>/dev/null || true
fi
sync 2>/dev/null || true
ls -1t "$OUT_ROOT/history"/otg-debug-*.txt 2>/dev/null | awk 'NR > 20 {print}' | while IFS= read -r _old; do
    rm -f "$_old" 2>/dev/null || true
done

# ---------------------------------------------------------------------------
printf '\n'
title "Resultado"
_n1=$(awk -F '\t' '$2 == "P1" {c++} END {print c + 0}' "$WORK/findings.tsv" 2>/dev/null || echo 0)
if [ "$_n1" -gt 0 ]; then
    awk -F '\t' '$2 == "P1" {print "  [P1] " $3; n++; if (n >= 3) exit}' "$WORK/findings.tsv"
else
    awk -F '\t' '$2 == "P2" {print "  [P2] " $3; n++; if (n >= 3) exit}' "$WORK/findings.tsv"
fi
awk -F '\t' '$2 == "P3" {print "  [OK] " $3; n++; if (n >= 2) exit}' "$WORK/findings.tsv"
printf '\nSnapshots:\n'
awk -F '\t' '{printf "  %-16s %-7s %s\n", $1, $2, $3}' "$WORK/snapshot_status.tsv"
if [ -f "$WORK/restore_failed" ]; then
    warn "O modo USB inicial nao foi restaurado. Reaplique em System Settings > USB."
fi
printf '\nLog salvo em:\n  %s/latest.txt\n' "$OUT_ROOT"
printf 'Rascunho de issue (ingles):\n  %s/issue.md\n' "$OUT_ROOT"
printf 'No PC, com o cartao no leitor: abra a particao HOME e copie a pasta glos-otg-debug.\n'

if [ -t 0 ] && [ -t 1 ] && [ "$WAIT_END" -gt 0 ]; then
    _i=$WAIT_END
    while [ "$_i" -gt 0 ]; do
        printf '\r  Voltando ao launcher em %2ss (START+SELECT fecha agora)... ' "$_i"
        sleep 1
        _i=$((_i - 1))
    done
    printf '\n'
fi
exit 0
