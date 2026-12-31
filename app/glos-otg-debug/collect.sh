#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
#
# Coleta um retrato somente-leitura do OTG (UDC, gadget configfs, MTP,
# rede USB, PMIC/reguladores, DT, scripts e logs). Nao altera o sistema.
#
# Uso: sh collect.sh DIR_DO_SNAPSHOT [ROTULO]
# GLOS_OTG_SYSROOT prefixa /sys, /proc, /etc, /run, /dev e /var (testes).
set -u
LC_ALL=C

ROOT="${GLOS_OTG_SYSROOT:-}"
[ "$ROOT" = "/" ] && ROOT=""
ROOT="${ROOT%/}"

SNAP="${1:-}"
LABEL="${2:-snapshot}"
if [ -z "$SNAP" ]; then
    echo "uso: collect.sh DIR_DO_SNAPSHOT [ROTULO]" >&2
    exit 2
fi
mkdir -p "$SNAP" || exit 1
RAW="$SNAP/raw.txt"
FACTS="$SNAP/facts"
DMESG="$SNAP/dmesg-usb.txt"
: > "$RAW"
: > "$FACTS"
: > "$DMESG"

rp() { printf '%s%s' "$ROOT" "$1"; }
sec() { printf '\n===== %s =====\n' "$*" >> "$RAW"; }
log() { printf '%s\n' "$*" >> "$RAW"; }
fact() {
    _fk=$1
    _fv=$(printf '%s' "${2:-}" | tr '\r\n\t' '   ' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    printf '%s=%s\n' "$_fk" "$_fv" >> "$FACTS"
}
getval() {
    [ -f "$1" ] || return 0
    sed -n '1{s/\r$//; s/^[[:space:]]*//; s/[[:space:]]*$//; p; q;}' "$1" 2>/dev/null
}
dt_text() {
    [ -r "$1" ] || return 0
    tr '\0' ' ' < "$1" 2>/dev/null | tr '\r\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//'
}
# Procura no PATH e devolve o caminho absoluto. Chamar o caminho absoluto evita
# que um BusyBox com shell "standalone" execute o applet embutido em vez do
# comando do PATH (importante em testes e em wrappers).
find_tool() {
    _ft_name=$1
    case "$_ft_name" in
        */*) command -v "$_ft_name" 2>/dev/null && return 0; return 1 ;;
    esac
    _ft_oldifs=$IFS
    IFS=:
    for _ft_dir in $PATH; do
        [ -n "$_ft_dir" ] || _ft_dir=.
        if [ -x "$_ft_dir/$_ft_name" ] && [ ! -d "$_ft_dir/$_ft_name" ]; then
            IFS=$_ft_oldifs
            printf '%s' "$_ft_dir/$_ft_name"
            return 0
        fi
    done
    IFS=$_ft_oldifs
    return 1
}
has_cmd() { find_tool "$1" >/dev/null 2>&1; }
run_tool() {
    _rt_name=$1
    shift
    _rt_bin=$(find_tool "$_rt_name" 2>/dev/null) || return 127
    "$_rt_bin" "$@"
}

tail_file() {
    _tf=$1
    _tn=$2
    _tt=$3
    sec "$_tt"
    log "arquivo: ${_tf#"$ROOT"}"
    if [ -r "$_tf" ]; then
        tail -n "$_tn" "$_tf" >> "$RAW" 2>&1 || true
    else
        log "(ausente ou sem permissao)"
    fi
}

proc_running() {
    _pr=$1
    for _pc in "$(rp /proc)"/[0-9]*/comm; do
        [ -f "$_pc" ] || continue
        if [ "$(getval "$_pc")" = "$_pr" ]; then
            return 0
        fi
    done
    return 1
}

pidfile_state() {
    _pf=$1
    if [ -f "$_pf" ]; then
        _pp=$(getval "$_pf")
        if [ -n "$_pp" ] && [ -d "$(rp "/proc/$_pp")" ]; then
            printf 'vivo'
        else
            printf 'obsoleto'
        fi
    else
        printf 'ausente'
    fi
}

flag01() { # flag01 arquivo padrao -> imprime 1/0
    if [ -r "$1" ] && grep -q "$2" "$1" 2>/dev/null; then
        printf '1'
    else
        printf '0'
    fi
}

# ---------------------------------------------------------------------------
sec "CABECALHO"
log "snapshot: $LABEL"
log "app: glos-otg-debug ${APP_VERSION:-dev}"
log "data_utc: $(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || true)"
log "data_local: $(date '+%Y-%m-%d %H:%M:%S %z' 2>/dev/null || true)"
log "uid: $(id -u 2>/dev/null || true)  usuario: $(id -un 2>/dev/null || true)"
_un=$(uname -a 2>/dev/null || true)
log "uname: ${_un:-indisponivel}"
fact app_version "${APP_VERSION:-dev}"
fact kernel "$(uname -r 2>/dev/null || true)"

sec "CMDLINE DO KERNEL"
if [ -r "$(rp /proc/cmdline)" ]; then
    tr '\r\n' '  ' < "$(rp /proc/cmdline)" >> "$RAW"
    log ""
else
    log "(ausente)"
fi

OS_REL="$(rp /etc/os-release)"
OS_PRETTY=""
OS_VERSION=""
sec "SISTEMA (os-release)"
if [ -r "$OS_REL" ]; then
    cat "$OS_REL" >> "$RAW" 2>&1 || true
    OS_PRETTY=$(sed -n 's/^PRETTY_NAME=//p' "$OS_REL" | head -n 1 | tr -d '"')
    OS_VERSION=$(sed -n 's/^VERSION_ID=//p' "$OS_REL" | head -n 1 | tr -d '"')
else
    log "(ausente)"
fi
fact os_pretty "$OS_PRETTY"
fact os_version "$OS_VERSION"

# ---------------------------------------------------------------------------
sec "CPU (resumo)"
if [ -r "$(rp /proc/cpuinfo)" ]; then
    grep -E '^(processor|model name|Hardware|Revision|Features)[[:space:]]*:' \
        "$(rp /proc/cpuinfo)" 2>/dev/null | head -n 40 >> "$RAW" || true
else
    log "(ausente)"
fi

# ---------------------------------------------------------------------------
sec "DEVICE TREE (hardware)"
DT="$(rp /sys/firmware/devicetree/base)"
[ -d "$DT" ] || DT="$(rp /proc/device-tree)"
MODEL=""
COMPAT=""
if [ -d "$DT" ]; then
    log "base: ${DT#"$ROOT"}"
    MODEL=$(dt_text "$DT/model")
    COMPAT=$(dt_text "$DT/compatible")
    log "model: $MODEL"
    log "compatible: $COMPAT"
    log "--- propriedades em nos usb/otg/axp/pmic/vbus ---"
    _dt_files=$(find "$DT" -maxdepth 5 -type f 2>/dev/null | \
        grep -E '/(usb|otg|axp|pmic|usbphy|reg[_-]?drivevbus|reg[_-]?usb)' | head -n 80)
    if [ -n "$_dt_files" ]; then
        printf '%s\n' "$_dt_files" | while IFS= read -r _df; do
            [ -n "$_df" ] || continue
            _drel=${_df#"$ROOT"}
            _dval=$(dt_text "$_df" | cut -c1-200)
            printf '%s = %s\n' "$_drel" "$_dval" >> "$RAW"
        done
    else
        log "(nenhuma propriedade encontrada)"
    fi
else
    log "(device tree nao encontrado)"
fi

DT_DR=""
for _df in $(find "$DT" -maxdepth 5 -type f -name dr_mode 2>/dev/null | head -n 5); do
    DT_DR=$(dt_text "$_df")
    [ -n "$DT_DR" ] && break
done
DT_PMIC=""
for _df in $(find "$DT" -maxdepth 5 -type f -name compatible 2>/dev/null | head -n 100); do
    _dv=$(dt_text "$_df")
    case "$_dv" in
        *axp*) DT_PMIC=$_dv; break ;;
    esac
done
DT_USB0=""
for _df in $(find "$DT" -maxdepth 6 -type f 2>/dev/null | grep -E 'usb0|vbus' | head -n 20); do
    _db=${_df##*/}
    case " $DT_USB0 " in
        *" $_db "*) ;;
        *) DT_USB0="$DT_USB0${DT_USB0:+ }$_db" ;;
    esac
done
fact model "$MODEL"
fact compatible "$COMPAT"
fact dt_dr_mode "$DT_DR"
fact dt_pmic "$DT_PMIC"
fact dt_usb0_props "$DT_USB0"

# ---------------------------------------------------------------------------
REG_COUNT=0
REG_USB_VBUS_STATE=""
sec "REGULADORES"
for _r in "$(rp /sys/class/regulator)"/regulator.*; do
    [ -d "$_r" ] || continue
    REG_COUNT=$((REG_COUNT + 1))
    _rn=$(getval "$_r/name")
    _rs=$(getval "$_r/state")
    _rt=$(getval "$_r/type")
    _ru=$(getval "$_r/microvolts")
    log "regulator: name=$_rn state=$_rs type=$_rt microvolts=$_ru"
    case "$_rn" in
        *vbus*usb*|*usb*vbus*|*drive*vbus*|*vbus*drive*)
            REG_USB_VBUS_STATE=$_rs ;;
    esac
done
[ "$REG_COUNT" -gt 0 ] || log "(nenhum regulador em /sys/class/regulator)"
fact regulator_count "$REG_COUNT"
fact reg_usb_vbus_state "$REG_USB_VBUS_STATE"

# ---------------------------------------------------------------------------
PS_COUNT=0
USB_ONLINE=""
USB_POWER_TYPE=""
USB_POWER_NAME=""
USB_POWER_FALLBACK_NAME=""
USB_POWER_FALLBACK_TYPE=""
USB_POWER_FALLBACK_ONLINE=""
sec "POWER SUPPLY"
for _p in "$(rp /sys/class/power_supply)"/*; do
    [ -d "$_p" ] || continue
    PS_COUNT=$((PS_COUNT + 1))
    _pn=${_p##*/}
    _pte=$(getval "$_p/type")
    _pon=$(getval "$_p/online")
    _ppr=$(getval "$_p/present")
    _pst=$(getval "$_p/status")
    log "supply: name=$_pn type=$_pte online=$_pon present=$_ppr status=$_pst"
    if [ -r "$_p/uevent" ]; then
        sed 's/^/  /' "$_p/uevent" >> "$RAW" 2>/dev/null || true
    fi
    case "$_pn" in
        *[Uu][Ss][Bb]*)
            case "$_pte" in
                [Uu][Ss][Bb])
                    if [ -z "$USB_POWER_NAME" ]; then
                        USB_POWER_NAME=$_pn
                        USB_POWER_TYPE=$_pte
                        USB_ONLINE=$_pon
                    fi
                    ;;
                "")
                    if [ -z "$USB_POWER_FALLBACK_NAME" ]; then
                        USB_POWER_FALLBACK_NAME=$_pn
                        USB_POWER_FALLBACK_TYPE=$_pte
                        USB_POWER_FALLBACK_ONLINE=$_pon
                    fi
                    ;;
            esac
            ;;
    esac
done
if [ -z "$USB_POWER_NAME" ] && [ -n "$USB_POWER_FALLBACK_NAME" ]; then
    USB_POWER_NAME=$USB_POWER_FALLBACK_NAME
    USB_POWER_TYPE=$USB_POWER_FALLBACK_TYPE
    USB_ONLINE=$USB_POWER_FALLBACK_ONLINE
fi
[ "$PS_COUNT" -gt 0 ] || log "(nenhuma fonte em /sys/class/power_supply)"
fact power_supply_count "$PS_COUNT"
fact usb_power_name "$USB_POWER_NAME"
fact usb_power_type "$USB_POWER_TYPE"
fact usb_online "$USB_ONLINE"

# ---------------------------------------------------------------------------
UDC_DIR="$(rp /sys/class/udc)"
UDC_LIST=""
for _u in "$UDC_DIR"/*; do
    [ -e "$_u" ] || continue
    _un=${_u##*/}
    UDC_LIST="$UDC_LIST${UDC_LIST:+ }$_un"
done
UDC_FIRST=${UDC_LIST%% *}
UDC_STATE=""
UDC_FUNCTION=""
UDC_SPEED=""
UDC_MAXSPEED=""
UDC_DRIVER=""
sec "UDC (USB Device Controller)"
if [ -n "$UDC_LIST" ]; then
    log "udc(s): $UDC_LIST"
    for _a in state function current_speed maximum_speed soft_connect; do
        _v=$(getval "$UDC_DIR/$UDC_FIRST/$_a")
        log "$UDC_FIRST/$_a: $_v"
        case "$_a" in
            state) UDC_STATE=$_v ;;
            function) UDC_FUNCTION=$_v ;;
            current_speed) UDC_SPEED=$_v ;;
            maximum_speed) UDC_MAXSPEED=$_v ;;
        esac
    done
    if [ -r "$UDC_DIR/$UDC_FIRST/uevent" ]; then
        sed 's/^/  /' "$UDC_DIR/$UDC_FIRST/uevent" >> "$RAW" 2>/dev/null || true
    fi
    _drv=$(readlink "$UDC_DIR/$UDC_FIRST/device/driver" 2>/dev/null || true)
    UDC_DRIVER=${_drv##*/}
    log "driver do UDC: ${UDC_DRIVER:-desconhecido}"
else
    log "(nenhum UDC em /sys/class/udc)"
fi
fact udc_list "$UDC_LIST"
fact udc_name "$UDC_FIRST"
fact udc_state "$UDC_STATE"
fact udc_function "$UDC_FUNCTION"
fact udc_current_speed "$UDC_SPEED"
fact udc_maximum_speed "$UDC_MAXSPEED"
fact udc_driver "$UDC_DRIVER"

MUSB_DRV_DIR=0
[ -d "$(rp /sys/bus/platform/drivers/musb-hdrc)" ] && MUSB_DRV_DIR=1
fact musb_driver_dir "$MUSB_DRV_DIR"
MODS=""
for _m in musb_hdrc sunxi_sram phy_sun4i_usb axp20x_usb_power usb_f_fs usb_f_ncm usb_f_acm libcomposite; do
    if [ -d "$(rp "/sys/module/$_m")" ]; then
        MODS="$MODS${MODS:+ }$_m"
    fi
done
fact modules_loaded "$MODS"
sec "MODULOS USB"
log "modulos carregados: ${MODS:-nenhum}"
log "driver musb-hdrc em /sys/bus/platform/drivers: $MUSB_DRV_DIR"
if has_cmd lsmod; then
    run_tool lsmod 2>/dev/null | grep -E '^(musb|sunxi|phy_sun4i|axp20x|usb_f_|libcomposite)' >> "$RAW" || true
fi

# ---------------------------------------------------------------------------
G="$(rp /sys/kernel/config/usb_gadget/g1)"
GADGET_PRESENT=0
GADGET_UDC=""
GADGET_MODE="none"
HAS_MTP=0
HAS_NCM=0
HAS_ACM=0
GADGET_BOUND=0
GADGET_CONFIG=""
OS_DESC_USE=""
sec "GADGET CONFIGFS (g1)"
if [ -d "$G" ]; then
    GADGET_PRESENT=1
    GADGET_UDC=$(getval "$G/UDC")
    log "gadget: $G"
    log "UDC vinculado: ${GADGET_UDC:-(vazio)}"
    for _k in idVendor idProduct bcdDevice bcdUSB bDeviceClass bDeviceSubClass bDeviceProtocol; do
        log "$_k: $(getval "$G/$_k")"
    done
    for _s in "$G/strings"/*; do
        [ -d "$_s" ] || continue
        log "strings/${_s##*/}: manufacturer=$(getval "$_s/manufacturer") product=$(getval "$_s/product")"
    done
    for _c in "$G/configs"/*; do
        [ -d "$_c" ] || continue
        _cn=${_c##*/}
        _cs=$(getval "$_c/strings/0x409/configuration")
        [ -n "$_cs" ] && GADGET_CONFIG=$_cs
        log "config $_cn: configuration=$_cs"
        for _x in "$_c"/*; do
            [ -e "$_x" ] || [ -L "$_x" ] || continue
            _xb=${_x##*/}
            if [ -L "$_x" ]; then
                log "  $_xb -> $(readlink "$_x" 2>/dev/null || true)"
            elif [ -f "$_x" ]; then
                case "$_xb" in
                    ffs.mtp|ncm.usb0|acm.usb0) ;;
                    *) _xv=$(getval "$_x"); [ -n "$_xv" ] && log "  $_xb = $_xv" ;;
                esac
            fi
        done
    done
    if [ -e "$G/configs/c.1/ffs.mtp" ] || [ -L "$G/configs/c.1/ffs.mtp" ]; then HAS_MTP=1; fi
    if [ -e "$G/configs/c.1/ncm.usb0" ] || [ -L "$G/configs/c.1/ncm.usb0" ]; then HAS_NCM=1; fi
    if [ -e "$G/configs/c.1/acm.usb0" ] || [ -L "$G/configs/c.1/acm.usb0" ]; then HAS_ACM=1; fi
    if [ "$HAS_MTP" = 1 ]; then
        GADGET_MODE=mtp
    elif [ "$HAS_NCM" = 1 ]; then
        GADGET_MODE=network
    else
        GADGET_MODE=none
    fi
    if [ -n "$GADGET_UDC" ] && [ -n "$UDC_FIRST" ] && [ "$GADGET_UDC" = "$UDC_FIRST" ]; then
        GADGET_BOUND=1
    fi
    OS_DESC_USE=$(getval "$G/os_desc/use")
    log "os_desc/use: ${OS_DESC_USE:-(vazio)}"
    log "configs/c.1/os_desc: $(readlink "$G/os_desc/c.1" 2>/dev/null || echo '(sem link)')"
    log "funcoes: $(ls "$G/functions" 2>/dev/null | tr '\n' ' ')"
else
    log "(gadget g1 ausente em /sys/kernel/config/usb_gadget)"
fi
if [ -r "$(rp /proc/mounts)" ]; then
    _cfgm=$(grep -E '[[:space:]]/sys/kernel/config[[:space:]]' "$(rp /proc/mounts)" 2>/dev/null | head -n 1 || true)
    log "mount configfs: ${_cfgm:-(nao montado)}"
fi
fact gadget_present "$GADGET_PRESENT"
fact gadget_udc "$GADGET_UDC"
fact gadget_mode "$GADGET_MODE"
fact gadget_has_mtp "$HAS_MTP"
fact gadget_has_ncm "$HAS_NCM"
fact gadget_has_acm "$HAS_ACM"
fact gadget_bound "$GADGET_BOUND"
fact gadget_configuration "$GADGET_CONFIG"
fact gadget_os_desc_use "$OS_DESC_USE"

# ---------------------------------------------------------------------------
FFS_MOUNTED=0
if [ -r "$(rp /proc/mounts)" ] && grep -q '[[:space:]]/dev/ffs-mtp[[:space:]]' "$(rp /proc/mounts)" 2>/dev/null; then
    FFS_MOUNTED=1
fi
EP0=0; EP1=0; EP2=0; EP3=0
# FunctionFS e montado por root com modo padrao 0500 (root-only). Como player,
# nao da para listar ep0..ep3; nesse caso os endpoints sao "nao verificaveis",
# nao ausentes (o mount e o umtprd continuam validos).
FFS_VISIBLE=1
if [ "$FFS_MOUNTED" = 1 ]; then
    if [ ! -x "$(rp /dev/ffs-mtp)" ]; then
        FFS_VISIBLE=0
    fi
fi
if [ -e "$(rp /dev/ffs-mtp/ep0)" ]; then EP0=1; fi
if [ -e "$(rp /dev/ffs-mtp/ep1)" ]; then EP1=1; fi
if [ -e "$(rp /dev/ffs-mtp/ep2)" ]; then EP2=1; fi
if [ -e "$(rp /dev/ffs-mtp/ep3)" ]; then EP3=1; fi
fact ffs_mounted "$FFS_MOUNTED"
fact ffs_visible "$FFS_VISIBLE"
fact ffs_ep0 "$EP0"
fact ffs_ep1 "$EP1"
fact ffs_ep2 "$EP2"
fact ffs_ep3 "$EP3"

sec "MTP / FUNCTIONFS / PROCESSOS"
log "ffs-mtp montado: $FFS_MOUNTED; endpoints visiveis: $FFS_VISIBLE; endpoints: ep0=$EP0 ep1=$EP1 ep2=$EP2 ep3=$EP3"
if [ "$FFS_MOUNTED" = 1 ] && [ "$FFS_VISIBLE" = 0 ]; then
    log "endpoints de /dev/ffs-mtp nao sao legiveis por este usuario (diretorio root-only); checagem de ep0..ep3 limitada"
fi
for _e in "$(rp /dev/ffs-mtp)"/*; do
    [ -e "$_e" ] || continue
    log "  dev: ${_e##*/}"
done
if [ -r "$(rp /proc/mounts)" ]; then
    grep 'ffs-mtp' "$(rp /proc/mounts)" 2>/dev/null >> "$RAW" || true
fi

UMTPRD_RUNNING=0
proc_running umtprd && UMTPRD_RUNNING=1
UDHCPD_RUNNING=0
proc_running udhcpd && UDHCPD_RUNNING=1
UDHCPC_RUNNING=0
proc_running udhcpc && UDHCPC_RUNNING=1
DROPBEAR_RUNNING=0
proc_running dropbear && DROPBEAR_RUNNING=1
log "processos: umtprd=$UMTPRD_RUNNING udhcpd=$UDHCPD_RUNNING udhcpc=$UDHCPC_RUNNING dropbear=$DROPBEAR_RUNNING"
log "pidfiles: umtprd=$(pidfile_state "$(rp /run/umtprd.pid)") udhcpd=$(pidfile_state "$(rp /run/udhcpd.pid)") udhcpc=$(pidfile_state "$(rp /run/udhcpc.usb0.pid)")"
if has_cmd ps; then
    log "--- ps (processos USB relevantes) ---"
    run_tool ps 2>/dev/null | grep -E 'umtprd|udhcpd|udhcpc|dropbear|usb-gadget' >> "$RAW" || true
fi
fact umtprd_running "$UMTPRD_RUNNING"
fact udhcpd_running "$UDHCPD_RUNNING"
fact udhcpc_running "$UDHCPC_RUNNING"
fact dropbear_running "$DROPBEAR_RUNNING"

# ---------------------------------------------------------------------------
NET_DIR="$(rp /sys/class/net)"
IFACES=""
for _n in "$NET_DIR"/*; do
    [ -e "$_n" ] || continue
    _nn=${_n##*/}
    IFACES="$IFACES${IFACES:+ }$_nn"
done
fact iface_list "$IFACES"
USB0=0
USB0_OPERSTATE=""
USB0_CARRIER=""
USB0_SPEED=""
USB0_ADDRESS=""
USB0_UP=""
if [ -d "$NET_DIR/usb0" ]; then
    USB0=1
    USB0_OPERSTATE=$(getval "$NET_DIR/usb0/operstate")
    USB0_CARRIER=$(getval "$NET_DIR/usb0/carrier")
    USB0_SPEED=$(getval "$NET_DIR/usb0/speed")
    USB0_ADDRESS=$(getval "$NET_DIR/usb0/address")
    _flags=$(getval "$NET_DIR/usb0/flags")
    _hex=${_flags#0x}
    case "$_hex" in
        ''|*[!0-9a-fA-F]*) ;;
        *) USB0_UP=$(( (0x$_hex) & 1 )) ;;
    esac
fi
USB0_IPS=""
if has_cmd ip; then
    _ipout=$(run_tool ip -4 -o addr show dev usb0 2>/dev/null || true)
    if [ -n "$_ipout" ]; then
        USB0_IPS=$(printf '%s\n' "$_ipout" | awk '{for (i = 1; i <= NF; i++) if ($i == "inet") {print $(i + 1); break}}' | tr '\n' ' ')
    fi
fi
sec "REDE USB (usb0)"
log "interfaces: ${IFACES:-nenhuma}"
log "usb0 presente: $USB0 operstate=${USB0_OPERSTATE:--} carrier=${USB0_CARRIER:--} admin_up=${USB0_UP:--} speed=${USB0_SPEED:--} mac=${USB0_ADDRESS:--}"
log "usb0 IPv4: ${USB0_IPS:-nenhum}"
if has_cmd ip; then
    log "--- ip -o link ---"
    run_tool ip -o link 2>&1 >> "$RAW" || true
    log "--- ip -4 addr ---"
    run_tool ip -4 addr show 2>&1 >> "$RAW" || true
    log "--- ip route ---"
    run_tool ip route 2>&1 >> "$RAW" || true
else
    log "(comando ip ausente)"
fi
if [ -r "$(rp /proc/net/dev)" ]; then
    log "--- /proc/net/dev ---"
    cat "$(rp /proc/net/dev)" >> "$RAW" 2>&1 || true
fi
if [ -r "$(rp /proc/net/route)" ]; then
    log "--- /proc/net/route ---"
    cat "$(rp /proc/net/route)" >> "$RAW" 2>&1 || true
fi

DROPBEAR_LISTEN=0
if has_cmd netstat; then
    _ns=$(run_tool netstat -lnt 2>/dev/null || true)
    if [ -n "$_ns" ]; then
        log "--- netstat -lnt ---"
        printf '%s\n' "$_ns" >> "$RAW"
        if printf '%s\n' "$_ns" | grep -Eq '[:.]22[[:space:]].*LISTEN'; then
            DROPBEAR_LISTEN=1
        fi
    fi
fi
if [ "$DROPBEAR_LISTEN" = 0 ]; then
    for _t in tcp tcp6; do
        _pf="$(rp "/proc/net/$_t")"
        if [ -r "$_pf" ] && awk '$2 ~ /:0016$/ && $4 == "0A" {found = 1} END {exit !found}' "$_pf" 2>/dev/null; then
            DROPBEAR_LISTEN=1
        fi
    done
fi
IP_FORWARD=$(getval "$(rp /proc/sys/net/ipv4/ip_forward)")
sec "SERVIDORES DA REDE USB"
log "dropbear rodando: $DROPBEAR_RUNNING; escutando na porta 22: $DROPBEAR_LISTEN; ip_forward=${IP_FORWARD:--}"
for _f in /etc/udhcpd.conf /etc/udhcpc /usr/share/udhcpc/usb0.script /etc/init.d/S50dropbear; do
    _rp="$(rp "$_f")"
    if [ -r "$_rp" ]; then
        log "--- ${_f} ---"
        head -n 60 "$_rp" >> "$RAW" 2>&1 || true
    fi
done
if [ -r "$(rp /usr/share/udhcpc/usb0.script)" ]; then
    log "script usb0.script: presente"
else
    log "script usb0.script: ausente"
fi
if [ -e "$(rp /etc/init.d/S50dropbear)" ]; then
    log "init S50dropbear: presente"
else
    log "init S50dropbear: ausente"
fi
fact iface_usb0 "$USB0"
fact usb0_operstate "$USB0_OPERSTATE"
fact usb0_carrier "$USB0_CARRIER"
fact usb0_speed "$USB0_SPEED"
fact usb0_address "$USB0_ADDRESS"
fact usb0_admin_up "$USB0_UP"
fact usb0_ips "$USB0_IPS"
fact dropbear_listen "$DROPBEAR_LISTEN"
fact ip_forward "$IP_FORWARD"

# ---------------------------------------------------------------------------
SM="$(rp /usr/local/bin/usb-mode.sh)"
S30="$(rp /etc/init.d/S30usb-gadget)"
SUPPORT_USB_MODE=0
[ -f "$SM" ] && SUPPORT_USB_MODE=1
SUPPORT_MTP=0
SUPPORT_NET=0
if [ -r "$S30" ]; then
    grep -q 'ffs\.mtp' "$S30" && SUPPORT_MTP=1
    grep -q 'ncm\.usb0' "$S30" && SUPPORT_NET=1
fi
FLAG_MODE="missing"
FLAG_FILE="$(rp /etc/player-flags/usb-mode)"
if [ -r "$FLAG_FILE" ]; then
    _fm=$(getval "$FLAG_FILE")
    [ -n "$_fm" ] && FLAG_MODE=$_fm
fi
UMTPRD_CONF=0
[ -f "$(rp /etc/umtprd/umtprd.conf)" ] && UMTPRD_CONF=1
DOAS_USB_MODE=0
if [ -r "$(rp /etc/doas.conf)" ] && grep -q 'usb-mode\.sh' "$(rp /etc/doas.conf)" 2>/dev/null; then
    DOAS_USB_MODE=1
fi
sec "SCRIPTS E CONFIGURACAO DO GOODLUCKOS"
log "usb-mode.sh: $SUPPORT_USB_MODE (arquivo: ${SM#"$ROOT"})"
log "S30usb-gadget: $([ -r "$S30" ] && echo presente || echo ausente); suporta MTP: $SUPPORT_MTP; suporta rede NCM: $SUPPORT_NET"
log "modo salvo em /etc/player-flags/usb-mode: $FLAG_MODE"
log "umtprd.conf: $UMTPRD_CONF; doas permite usb-mode.sh: $DOAS_USB_MODE"
if [ -r "$SM" ]; then
    log "permite executar usb-mode.sh via doas? $DOAS_USB_MODE"
    grep -n 'usb-mode' "$(rp /etc/doas.conf)" 2>/dev/null | sed 's/^/  doas.conf:/' >> "$RAW" || true
fi
fact support_usb_mode "$SUPPORT_USB_MODE"
fact support_mtp "$SUPPORT_MTP"
fact support_network "$SUPPORT_NET"
fact flag_mode "$FLAG_MODE"
fact umtprd_conf "$UMTPRD_CONF"
fact doas_usb_mode "$DOAS_USB_MODE"

# ---------------------------------------------------------------------------
tail_file "$(rp /tmp/usb-gadget.log)" 120 "LOG /tmp/usb-gadget.log"
GLOG="$(rp /tmp/usb-gadget.log)"
SERIAL_FALLBACK=0
if [ -r "$GLOG" ] && grep -Eq 'serial only|not enumerated|bind failed' "$GLOG" 2>/dev/null; then
    SERIAL_FALLBACK=1
fi
fact serial_fallback "$SERIAL_FALLBACK"
tail_file "$(rp /tmp/umtprd.log)" 100 "LOG /tmp/umtprd.log"

sec "LOG /var/log/messages (linhas USB relevantes)"
MSGS="$(rp /var/log/messages)"
MSGS_HOST=0
if [ -r "$MSGS" ]; then
    _ml=$(grep -iE 'usb|musb|gadget|umtprd|ffs|ncm|usb0|udc|axp|vbus|otg|dropbear|udhcp' "$MSGS" 2>/dev/null | tail -n 100 || true)
    if [ -n "$_ml" ]; then
        printf '%s\n' "$_ml" >> "$RAW"
    else
        log "(sem linhas relevantes)"
    fi
    # Olha o arquivo inteiro, nao so a cauda: a linha do boot pode ter saido da
    # ultima lista de 100 linhas relevantes.
    if grep -Eiq 'VBUS_ERROR in a_wait_vrise' "$MSGS" 2>/dev/null; then
        MSGS_HOST=1
    fi
else
    log "(ausente ou sem permissao)"
fi

sec "DMESG (linhas USB relevantes)"
DMESG_READABLE=0
DMESG_HOST=0
DMESG_HOST_EV=""
_dmesg_bin=$(find_tool dmesg 2>/dev/null || true)
if [ -n "$_dmesg_bin" ]; then
    _dout="$SNAP/.dmesg-full"
    _derr="$SNAP/.dmesg-err"
    "$_dmesg_bin" > "$_dout" 2> "$_derr"
    _drc=$?
    if [ "$_drc" = 0 ]; then
        DMESG_READABLE=1
        # Flag no dmesg inteiro (o ring pode ser maior que a cauda exibida).
        if grep -Eiq 'VBUS_ERROR in a_wait_vrise' "$_dout" 2>/dev/null; then
            DMESG_HOST=1
            DMESG_HOST_EV=$(grep -Ei 'VBUS_ERROR in a_wait_vrise' "$_dout" 2>/dev/null | head -n 1 | cut -c1-200 || true)
        fi
        grep -iE 'usb|musb|gadget|ffs|ncm|udc|axp|vbus|otg|phy|sunxi' "$_dout" 2>/dev/null | tail -n 120 > "$DMESG" || true
        if [ -s "$DMESG" ]; then
            sed 's/^/  /' "$DMESG" >> "$RAW"
        else
            log "(sem linhas USB no dmesg)"
        fi
    else
        log "dmesg indisponivel (rc=$_drc): $(head -n 2 "$_derr" 2>/dev/null | tr '\n' ' ')"
    fi
    rm -f "$_dout" "$_derr"
else
    log "(comando dmesg ausente)"
fi
DMESG_LINES=0
DMESG_PROBE=""
if [ -s "$DMESG" ]; then
    DMESG_LINES=$(wc -l < "$DMESG" | tr -d ' ')
    DMESG_PROBE=$(grep -iE 'probe.*(fail|defer)|deferr|probe with driver|(usb|musb|phy|axp|vbus).*(error|failed)|(error|failed).*(usb|musb|phy|axp|vbus)' "$DMESG" 2>/dev/null | head -n 1 | cut -c1-220 || true)
fi
fact dmesg_readable "$DMESG_READABLE"
fact dmesg_usb_lines "$DMESG_LINES"
fact dmesg_probe_error "$DMESG_PROBE"

# Papel do controlador OTG. No modo dual-role o driver host ("MUSB HDRC host
# driver") tambem e registrado no boot mesmo quando o aparelho funciona como
# periferico; por isso a evidencia de host preso e o "VBUS_ERROR in
# a_wait_vrise" (tentativa de sessao host que falha) somado ao UDC
# "not attached" e nenhum snapshot OK.
MUSB_HOST_LOG=0
MUSB_HOST_EVIDENCE=""
if [ "$MSGS_HOST" = 1 ]; then
    MUSB_HOST_LOG=1
    MUSB_HOST_EVIDENCE=$(grep -Ei 'VBUS_ERROR in a_wait_vrise' "$MSGS" 2>/dev/null | head -n 1 | cut -c1-200 || true)
fi
if [ "$DMESG_HOST" = 1 ]; then
    MUSB_HOST_LOG=1
    if [ -z "$MUSB_HOST_EVIDENCE" ]; then
        MUSB_HOST_EVIDENCE=$DMESG_HOST_EV
    fi
fi
fact musb_host_log "$MUSB_HOST_LOG"
fact musb_host_evidence "$MUSB_HOST_EVIDENCE"

sec "FIM DO SNAPSHOT"
log "rotulo: $LABEL"
exit 0
