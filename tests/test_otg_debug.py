#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado
"""Testes de cenario do glos-otg-debug em sysroot simulado.

Cada cenario monta /sys, /proc, /etc, /run, /dev e logs falsos, poem comandos
falsos (ip, dmesg, netstat, ps, doas) no PATH e executa run.sh de ponta a ponta.
Roda com dash (PATH do host) e com applets BusyBox (como no goodluckOS).
"""
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
APP = ROOT / "app" / "glos-otg-debug"
BUSYBOX = shutil.which("busybox")


def write(root, rel, text, mode=0o644):
    p = root / rel.lstrip("/")
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text, encoding="utf-8")
    p.chmod(mode)
    return p


def symlink(root, rel, target):
    p = root / rel.lstrip("/")
    p.parent.mkdir(parents=True, exist_ok=True)
    if p.is_symlink() or p.exists():
        if p.is_dir() and not p.is_symlink():
            shutil.rmtree(p)
        else:
            p.unlink()
    p.symlink_to(target)


def rm(root, rel):
    p = root / rel.lstrip("/")
    if p.is_symlink() or p.is_file():
        p.unlink()
    elif p.is_dir():
        shutil.rmtree(p)


class Env:
    def __init__(self, base, busybox_dir):
        self.base = Path(base)
        self.root = self.base / "root"
        self.fakebin = self.base / "fakebin"
        self.out = self.base / "out"
        self.home = self.base / "home"
        self.busybox_dir = busybox_dir
        for d in (self.root, self.fakebin, self.home, self.root / "test"):
            d.mkdir(parents=True, exist_ok=True)
        self._common()

    def tool(self, name, body):
        p = self.fakebin / name
        p.write_text("#!/bin/sh\n" + body, encoding="utf-8")
        p.chmod(0o755)

    def _common(self):
        r = self.root
        write(r, "etc/os-release",
              'PRETTY_NAME="goodluckOS 0.2"\nVERSION_ID="0.2"\n')
        write(r, "etc/player-flags/usb-mode", "mtp\n")
        write(r, "usr/local/bin/usb-mode.sh", "#!/bin/sh\n# usb mode switcher\n", 0o755)
        write(r, "etc/init.d/S30usb-gadget",
              "#!/bin/sh\n# serial + ffs.mtp OR ncm.usb0 / usb0\n", 0o755)
        write(r, "etc/doas.conf",
              "permit nopass player as root cmd /usr/local/bin/usb-mode.sh\n")
        write(r, "etc/umtprd/umtprd.conf", 'interface "MTP"\n')
        write(r, "proc/cmdline", "console=ttyS0,115200 root=/dev/mmcblk0p2\n")
        write(r, "proc/cpuinfo",
              "processor\t: 0\nmodel name\t: ARMv7 Processor rev 5 (v7l)\n"
              "Hardware\t: Allwinner sun8i Family\n")
        write(r, "proc/mounts",
              "proc /proc proc rw 0 0\nconfigfs /sys/kernel/config configfs rw 0 0\n")
        write(r, "proc/net/dev",
              "Inter-|   Receive                                                |  Transmit\n"
              " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n"
              "    lo: 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\n")
        write(r, "proc/net/route", "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT\n")
        write(r, "proc/net/tcp", "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode\n")
        write(r, "sys/firmware/devicetree/base/model", "GA36-MB A33")
        write(r, "sys/firmware/devicetree/base/compatible",
              "ga36mb,ga36mb-a33-handheld allwinner,sun8i-a33")
        write(r, "sys/firmware/devicetree/base/soc/pmic@3a3/compatible",
              "x-powers,axp223")
        write(r, "sys/firmware/devicetree/base/soc/usb@1c19000/dr_mode", "otg")
        write(r, "sys/firmware/devicetree/base/soc/usbphy@1c19400/status", "okay")
        write(r, "sys/firmware/devicetree/base/soc/usbphy@1c19400/usb0_id_det-gpios", "x")
        write(r, "sys/firmware/devicetree/base/soc/usbphy@1c19400/usb0_vbus-supply", "x")
        write(r, "sys/class/regulator/regulator.0/name", "usb0-vbus\n")
        write(r, "sys/class/regulator/regulator.0/state", "enabled\n")
        write(r, "sys/class/regulator/regulator.0/type", "voltage\n")
        write(r, "sys/class/regulator/regulator.0/microvolts", "5000000\n")
        write(r, "sys/class/power_supply/axp20x-usb/type", "USB\n")
        write(r, "sys/class/power_supply/axp20x-usb/online", "1\n")
        write(r, "sys/class/power_supply/axp20x-usb/uevent",
              "POWER_SUPPLY_NAME=axp20x-usb\nPOWER_SUPPLY_TYPE=USB\nPOWER_SUPPLY_ONLINE=1\n")
        write(r, "sys/class/udc/musb-hdrc.1.auto/state", "configured\n")
        write(r, "sys/class/udc/musb-hdrc.1.auto/function",
              "acm_usb0,ffs.mtp\n")
        write(r, "sys/class/udc/musb-hdrc.1.auto/current_speed", "high-speed\n")
        write(r, "sys/class/udc/musb-hdrc.1.auto/maximum_speed", "high-speed\n")
        write(r, "sys/class/udc/musb-hdrc.1.auto/soft_connect", "connect\n")
        write(r, "sys/class/udc/musb-hdrc.1.auto/uevent", "DRIVER=musb-hdrc\n")
        (r / "sys/class/udc/musb-hdrc.1.auto/device").mkdir(parents=True, exist_ok=True)
        symlink(r, "sys/class/udc/musb-hdrc.1.auto/device/driver", "../../../../bus/platform/drivers/musb-hdrc")
        (r / "sys/bus/platform/drivers/musb-hdrc").mkdir(parents=True, exist_ok=True)
        (r / "sys/module/musb_hdrc").mkdir(parents=True, exist_ok=True)
        (r / "sys/module/phy_sun4i_usb").mkdir(parents=True, exist_ok=True)
        # gadget base
        g = "sys/kernel/config/usb_gadget/g1"
        write(r, g + "/UDC", "musb-hdrc.1.auto\n")
        write(r, g + "/idVendor", "0x1d6b\n")
        write(r, g + "/idProduct", "0x0104\n")
        write(r, g + "/bcdDevice", "0x0100\n")
        write(r, g + "/bcdUSB", "0x0200\n")
        write(r, g + "/bDeviceClass", "0xef\n")
        write(r, g + "/bDeviceSubClass", "0x02\n")
        write(r, g + "/bDeviceProtocol", "0x01\n")
        write(r, g + "/strings/0x409/manufacturer", "goodluckOS\n")
        write(r, g + "/strings/0x409/product", "GA36MB\n")
        (r / g / "functions").mkdir(parents=True, exist_ok=True)
        (r / g / "configs/c.1/strings/0x409").mkdir(parents=True, exist_ok=True)
        # fake tools de teste
        self.tool("ip", """
case " $* " in
  *" -4 -o addr show dev usb0 "*) cat "$GLOS_TEST_ROOT/test/ip-addr" 2>/dev/null ;;
  *) cat "$GLOS_TEST_ROOT/test/ip-link" 2>/dev/null ;;
esac
exit 0
""")
        self.tool("dmesg", 'cat "$GLOS_TEST_ROOT/test/dmesg" 2>/dev/null\nexit 0\n')
        self.tool("ps", 'cat "$GLOS_TEST_ROOT/test/ps" 2>/dev/null\nexit 0\n')
        self.tool("netstat", 'cat "$GLOS_TEST_ROOT/test/netstat" 2>/dev/null\nexit 0\n')
        self.tool("lsmod", "echo 'Module                  Size  Used by'\nexit 0\n")
        self.tool("doas", "exit 1\n")
        write(r, "test/dmesg",
              "[    0.80] musb-hdrc musb-hdrc.1.auto: MUSB HDRC host driver\n"
              "[    0.81] usbcore: registered new interface driver musb-hdrc\n")
        write(r, "test/ps", "")
        write(r, "test/netstat", "Active Internet connections (only servers)\n")
        write(r, "test/ip-addr", "")
        write(r, "test/ip-link", "1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536\n")
        # UDC sem processador ainda; cada modo configura
        self.make_mtp()

    # -- estados de modo ---------------------------------------------------
    def make_mtp(self, udc_state="configured"):
        r = self.root
        g = r / "sys/kernel/config/usb_gadget/g1"
        rm(r, "sys/class/net/usb0")
        rm(r, "proc/303")
        rm(r, "proc/304")
        rm(r, "run/udhcpd.pid")
        write(r, "test/netstat", "Active Internet connections (only servers)\n")
        write(r, "test/ip-addr", "")
        rm(r, "sys/kernel/config/usb_gadget/g1/configs/c.1/ncm.usb0")
        rm(r, "sys/kernel/config/usb_gadget/g1/functions/ncm.usb0")
        rm(r, "sys/kernel/config/usb_gadget/g1/os_desc")
        write(r, g.relative_to(r).as_posix() + "/configs/c.1/strings/0x409/configuration",
              "Serial + MTP\n")
        write(r, g.relative_to(r).as_posix() + "/UDC", "musb-hdrc.1.auto\n")
        (g / "functions/ffs.mtp").mkdir(parents=True, exist_ok=True)
        symlink(r, g.relative_to(r).as_posix() + "/configs/c.1/ffs.mtp",
                "../../../functions/ffs.mtp")
        for i in range(4):
            write(r, "dev/ffs-mtp/ep%d" % i, "")
        write(r, "proc/mounts",
              "proc /proc proc rw 0 0\nconfigfs /sys/kernel/config configfs rw 0 0\n"
              "mtp /dev/ffs-mtp functionfs rw,relatime 0 0\n")
        write(r, "proc/202/comm", "umtprd\n")
        write(r, "run/umtprd.pid", "202\n")
        write(r, "sys/class/udc/musb-hdrc.1.auto/state", udc_state + "\n")
        write(r, "sys/class/udc/musb-hdrc.1.auto/function", "acm_usb0,ffs.mtp\n")
        rm(r, "tmp/usb-gadget.log")

    def make_network(self, udc_state="configured", offline_services=()):
        r = self.root
        g = r / "sys/kernel/config/usb_gadget/g1"
        rm(r, "sys/kernel/config/usb_gadget/g1/configs/c.1/ffs.mtp")
        rm(r, "sys/kernel/config/usb_gadget/g1/functions/ffs.mtp")
        rm(r, "dev/ffs-mtp")
        rm(r, "proc/202")
        rm(r, "run/umtprd.pid")
        write(r, "proc/mounts",
              "proc /proc proc rw 0 0\nconfigfs /sys/kernel/config configfs rw 0 0\n")
        (g / "functions/ncm.usb0").mkdir(parents=True, exist_ok=True)
        symlink(r, g.relative_to(r).as_posix() + "/configs/c.1/ncm.usb0",
                "../../../functions/ncm.usb0")
        write(r, g.relative_to(r).as_posix() + "/configs/c.1/strings/0x409/configuration",
              "Serial + Network\n")
        write(r, g.relative_to(r).as_posix() + "/UDC", "musb-hdrc.1.auto\n")
        write(r, "os_desc_unused", "")
        rm(r, "os_desc_unused")
        write(r, "sys/class/udc/musb-hdrc.1.auto/state", udc_state + "\n")
        write(r, "sys/class/udc/musb-hdrc.1.auto/function", "acm_usb0,ncm.usb0\n")
        # usb0 e servidores
        write(r, "sys/class/net/usb0/operstate", "unknown\n")
        write(r, "sys/class/net/usb0/carrier", "1\n")
        write(r, "sys/class/net/usb0/flags", "0x1003\n")
        write(r, "sys/class/net/usb0/speed", "480\n")
        write(r, "sys/class/net/usb0/address", "02:00:00:00:00:01\n")
        write(r, "test/ip-addr",
              "2: usb0    inet 192.168.36.1/24 scope global usb0\\       valid_lft forever preferred_lft forever\n")
        write(r, "test/ip-link",
              "1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536\n"
              "2: usb0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UNKNOWN\n")
        write(r, "etc/udhcpd.conf",
              "interface usb0\nstart 192.168.36.2\nend 192.168.36.2\n")
        write(r, "etc/init.d/S50dropbear", "#!/bin/sh\ndropbear\n", 0o755)
        write(r, "proc/303/comm", "udhcpd\n")
        write(r, "run/udhcpd.pid", "303\n")
        write(r, "proc/304/comm", "dropbear\n")
        write(r, "test/netstat",
              "Active Internet connections (only servers)\n"
              "tcp        0      0 0.0.0.0:22              0.0.0.0:*               LISTEN\n")
        write(r, "proc/net/tcp",
              "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode\n"
              "   0: 00000000:0016 00000000:0000 0A 00000000:00000000 00:00000000 00000000     0        0 1\n")
        if "udhcpd" in offline_services:
            rm(r, "proc/303")
        if "dropbear" in offline_services:
            rm(r, "proc/304")
        if "listen" in offline_services:
            write(r, "test/netstat", "Active Internet connections (only servers)\n")
            write(r, "proc/net/tcp",
                  "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode\n")

    def install_switcher(self, fail_always=False, fail_restore=False):
        if fail_always:
            self.tool("doas", 'echo "doas: operation not permitted" >&2\nexit 1\n')
            return
        switch = """#!/bin/sh
m="$1"
r="$GLOS_TEST_ROOT"
g="$r/sys/kernel/config/usb_gadget/g1"
case "$m" in
  network)
    echo network > "$r/etc/player-flags/usb-mode"
    rm -f "$g/configs/c.1/ffs.mtp"
    mkdir -p "$g/functions/ncm.usb0"
    ln -sf ../../../functions/ncm.usb0 "$g/configs/c.1/ncm.usb0"
    echo "Serial + Network" > "$g/configs/c.1/strings/0x409/configuration"
    rm -rf "$r/dev/ffs-mtp" "$r/proc/202" "$r/run/umtprd.pid"
    echo "mtp /dev/ffs-mtp functionfs rw 0 0" > "$r/proc/mounts.tmp"
    grep -v 'ffs-mtp' "$r/proc/mounts" > "$r/proc/mounts.tmp" || true
    mv "$r/proc/mounts.tmp" "$r/proc/mounts"
    echo configured > "$r/sys/class/udc/musb-hdrc.1.auto/state"
    echo "acm_usb0,ncm.usb0" > "$r/sys/class/udc/musb-hdrc.1.auto/function"
    mkdir -p "$r/sys/class/net/usb0" "$r/proc/303" "$r/proc/304"
    echo 0x1003 > "$r/sys/class/net/usb0/flags"
    echo 1 > "$r/sys/class/net/usb0/carrier"
    echo unknown > "$r/sys/class/net/usb0/operstate"
    echo "2: usb0    inet 192.168.36.1/24 scope global usb0" > "$r/test/ip-addr"
    echo udhcpd > "$r/proc/303/comm"
    echo 303 > "$r/run/udhcpd.pid"
    echo dropbear > "$r/proc/304/comm"
    echo "tcp 0 0 0.0.0.0:22 0.0.0.0:* LISTEN" > "$r/test/netstat"
    ;;
  mtp)
    echo mtp > "$r/etc/player-flags/usb-mode"
    rm -f "$g/configs/c.1/ncm.usb0"
    rm -rf "$g/functions/ncm.usb0" "$r/sys/class/net/usb0" "$r/proc/303" "$r/proc/304" "$r/run/udhcpd.pid"
    mkdir -p "$g/functions/ffs.mtp"
    ln -sf ../../../functions/ffs.mtp "$g/configs/c.1/ffs.mtp"
    echo "Serial + MTP" > "$g/configs/c.1/strings/0x409/configuration"
    echo "proc /proc proc rw 0 0" > "$r/proc/mounts"
    echo "configfs /sys/kernel/config configfs rw 0 0" >> "$r/proc/mounts"
    echo "mtp /dev/ffs-mtp functionfs rw 0 0" >> "$r/proc/mounts"
    mkdir -p "$r/dev/ffs-mtp" "$r/proc/202"
    for i in 0 1 2 3; do : > "$r/dev/ffs-mtp/ep$i"; done
    echo umtprd > "$r/proc/202/comm"
    echo 202 > "$r/run/umtprd.pid"
    echo configured > "$r/sys/class/udc/musb-hdrc.1.auto/state"
    echo "acm_usb0,ffs.mtp" > "$r/sys/class/udc/musb-hdrc.1.auto/function"
    echo "Active Internet connections (only servers)" > "$r/test/netstat"
    : > "$r/test/ip-addr"
    ;;
  *) exit 2 ;;
esac
exit 0
"""
        write(self.root, "test/switch.sh", switch)
        wrapper = 'm=""\nfor a in "$@"; do m=$a; done\n'
        if fail_restore:
            wrapper += ('if [ "$m" = mtp ] && [ -f "$GLOS_TEST_ROOT/test/fail-restore" ]; then\n'
                        '  echo "falha simulada ao restaurar" >&2\n  exit 1\nfi\n')
        wrapper += 'exec /bin/sh "$GLOS_TEST_ROOT/test/switch.sh" "$m"\n'
        self.tool("doas", wrapper)

    # -- execucao ----------------------------------------------------------
    def run(self, args=(), extra_env=None, timeout=40):
        env = dict(os.environ)
        env["HOME"] = str(self.home)
        env["GLOS_TEST_ROOT"] = str(self.root)
        env["GLOS_OTG_SYSROOT"] = str(self.root)
        env["LC_ALL"] = "C"
        env["GLOS_OTG_END_WAIT"] = "0"
        env["GLOS_OTG_SETUP_WAIT"] = "0"
        env["GLOS_OTG_WAIT_MTP"] = "0"
        env["GLOS_OTG_WAIT_NET"] = "0"
        fake = str(self.fakebin)
        if self.flavor == "busybox":
            assert self.busybox_dir, "busybox nao encontrado"
            env["PATH"] = fake + ":" + self.busybox_dir + ":/usr/bin:/bin"
            cmd = [str(Path(self.busybox_dir) / "busybox"), "sh", str(APP / "run.sh")]
        else:
            env["PATH"] = fake + ":/usr/bin:/bin"
            cmd = ["/usr/bin/dash", str(APP / "run.sh")]
        cmd += ["--out", str(self.out)] + list(args)
        if extra_env:
            env.update(extra_env)
        return subprocess.run(cmd, env=env, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True,
                              timeout=timeout)

    def findings(self):
        p = self.out / "latest.txt"
        text = p.read_text(encoding="utf-8")
        marker = "\nACOES DO TESTE ATIVO (usb-mode.sh)\n"
        m = text.find(marker)
        head = text[:m] if m >= 0 else text
        return head

    def latest(self):
        return (self.out / "latest.txt").read_text(encoding="utf-8")

    def issue(self):
        return (self.out / "issue.md").read_text(encoding="utf-8")


class OtgDebugTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp(prefix="otg-tests-")
        cls.bb_dir = None
        if BUSYBOX:
            cls.bb_dir = os.path.join(cls.tmp, "bb")
            os.makedirs(cls.bb_dir)
            subprocess.run([BUSYBOX, "--install", "-s", cls.bb_dir], check=True)
            # Algumas versoes do pacote busybox (Ubuntu) nao instalam o link
            # "busybox" entre os applets; garanta o comando e o sh usados aqui.
            for _applet in ("busybox", "sh"):
                _link = os.path.join(cls.bb_dir, _applet)
                if not os.path.lexists(_link):
                    os.symlink(os.path.abspath(BUSYBOX), _link)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def each_flavor(self):
        flavors = ["dash"] + (["busybox"] if BUSYBOX else [])
        for flavor in flavors:
            base = tempfile.mkdtemp(prefix="otg-case-", dir=self.tmp)
            env = Env(base, self.bb_dir if flavor == "busybox" else None)
            env.flavor = flavor
            yield env
            if env.out.exists():
                self.assertTrue((env.out / "latest.txt").is_file(), "latest.txt ausente")
                self.assertTrue((env.out / "issue.md").is_file(), "issue.md ausente")

    def test_healthy_mtp_passive(self):
        for env in self.each_flavor():
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("MTP_OK", head)
            self.assertNotIn("[P1]", head)
            self.assertIn("TESTE_ATIVO_PULADO", head)
            self.assertIn("00-inicial", head)
            latest = env.latest()
            self.assertIn("SNAPSHOT 00-inicial", latest)
            self.assertIn("ffs.mtp ->", latest)
            self.assertIn("umtprd=1", latest)
            issue = env.issue()
            self.assertIn("# goodluckOS USB OTG", issue)
            self.assertIn("GA36-MB A33", issue)
            self.assertIn("MTP: the gadget reached configured", issue)
            self.assertTrue((env.out / "history").is_dir())
            self.assertTrue(list((env.out / "history").glob("otg-debug-*.txt")))
            self.assertIn("latest.txt", res.stdout)

    def test_healthy_network_passive(self):
        for env in self.each_flavor():
            env.make_network()
            write(env.root, "etc/player-flags/usb-mode", "network\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("REDE_OK", head)
            self.assertNotIn("[P1]", head)
            self.assertIn("192.168.36.1", env.latest())
            self.assertIn("USB network: usb0 with 192.168.36.1", env.issue())

    def test_udc_absent(self):
        for env in self.each_flavor():
            rm(env.root, "sys/class/udc")
            (env.root / "sys/class/udc").mkdir(parents=True, exist_ok=True)
            write(env.root, "test/dmesg",
                  "[    0.80] usb_phy_generic: probe failed with error -517\n"
                  "[    0.81] musb-hdrc: probe deferred\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("UDC_AUSENTE", head)
            self.assertIn("probe failed with error -517", head)
            self.assertIn("[P1]", head)
            self.assertIn("No USB Device Controller was registered", env.issue())

    def test_no_vbus(self):
        for env in self.each_flavor():
            write(env.root, "sys/class/power_supply/axp20x-usb/online", "0\n")
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("SEM_VBUS", head)
            self.assertNotIn("VBUS_SEM_ENUMERACAO", head)
            self.assertNotIn("MTP_NAO_ENUMERA", head)
            self.assertNotIn("MUSB_MODO_HOST", head)
            self.assertIn("NAO_ENUMERADO", head)
            self.assertIn("No snapshot saw PC VBUS", env.issue())

    def test_vbus_without_enumeration(self):
        for env in self.each_flavor():
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "powered\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("VBUS_SEM_ENUMERACAO", head)
            self.assertNotIn("SEM_VBUS", head)
            self.assertIn("never reached 'configured'", env.issue())

    def test_host_driver_line_alone_is_not_host_mode(self):
        # O driver host do MUSB e registrado tambem no dual-role saudavel; sem
        # VBUS_ERROR in a_wait_vrise nao pode acusar MUSB_MODO_HOST.
        for env in self.each_flavor():
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertNotIn("MUSB_MODO_HOST", head)
            self.assertIn("VBUS_SEM_ENUMERACAO", head)
            self.assertIn("MUSB HDRC host driver", env.latest())

    def test_vbus_error_with_configured_udc_is_not_host_mode(self):
        # VBUS_ERROR no log nao basta para culpar modo host quando o UDC chegou
        # a configured; a falha real (umtprd parado) deve ser o diagnostico.
        for env in self.each_flavor():
            rm(env.root, "proc/202")
            self._set_musb_host_log(env)
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertNotIn("MUSB_MODO_HOST", head)
            self.assertNotIn("MUSB em modo host", head)
            self.assertIn("UMTPRD_PARADO", head)
            self.assertIn("udc=configured", head)
            self.assertNotIn("MUSB host-mode evidence", env.issue())

    def test_mixed_snapshots_with_udc_powered_is_not_host_mode(self):
        # Se um snapshot posterior mostra o UDC anexado (powered, default,
        # addressed, configured, suspended), nao e MUSB preso em modo host.
        for env in self.each_flavor():
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            self._set_musb_host_log(env)
            env.install_switcher()
            write(env.root, "test/switch.sh",
                  "#!/bin/sh\n"
                  "echo powered > \"$GLOS_TEST_ROOT/sys/class/udc/musb-hdrc.1.auto/state\"\n"
                  "exit 0\n")
            res = env.run([])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertNotIn("MUSB_MODO_HOST", head)
            self.assertIn("VBUS_SEM_ENUMERACAO", head)
            self.assertIn("00-inicial", head)
            self.assertIn("powered", head)

    def test_messages_host_driver_line_alone_is_not_host_mode(self):
        # /var/log/messages tambem pode ter so a linha do driver host no boot.
        for env in self.each_flavor():
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            write(env.root, "var/log/messages",
                  "Jan  1 00:00:01 r36s kernel: musb-hdrc musb-hdrc.1.auto: MUSB HDRC host driver\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertNotIn("MUSB_MODO_HOST", head)
            self.assertIn("VBUS_SEM_ENUMERACAO", head)

    def test_vbus_error_only_in_messages_is_host_mode(self):
        for env in self.each_flavor():
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            write(env.root, "var/log/messages",
                  "Jan  1 00:00:01 r36s kernel: musb-hdrc musb-hdrc.1.auto: MUSB HDRC host driver\n"
                  "Jan  1 00:00:05 r36s kernel: musb-hdrc musb-hdrc.1.auto: VBUS_ERROR in a_wait_vrise (81, <SessEnd), retry #1, port1 00000100\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("MUSB_MODO_HOST", head)
            self.assertIn("MUSB host-mode evidence in kernel log", env.issue())
            self.assertIn("VBUS_ERROR in a_wait_vrise", env.issue())

    def test_serial_fallback(self):
        for env in self.each_flavor():
            rm(env.root, "sys/kernel/config/usb_gadget/g1/configs/c.1/ffs.mtp")
            rm(env.root, "sys/kernel/config/usb_gadget/g1/functions/ffs.mtp")
            rm(env.root, "dev/ffs-mtp")
            write(env.root, "proc/mounts", "proc /proc proc rw 0 0\nconfigfs /sys/kernel/config configfs rw 0 0\n")
            rm(env.root, "proc/202")
            rm(env.root, "run/umtprd.pid")
            write(env.root, "tmp/usb-gadget.log",
                  "Starting USB Gadget (serial + mtp)...\n"
                  "state after 15s: not attached\nnot enumerated: serial only\n")
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("MTP_FALLBACK_SERIAL", head)
            self.assertIn("MTP_NAO_CONFIGURADO", head)
            self.assertNotIn("VBUS_SEM_ENUMERACAO", head)
            self.assertIn("fell back to the serial-only gadget", env.issue())

    def _set_musb_host_log(self, env):
        write(env.root, "test/dmesg",
              "[    2.75] musb-hdrc musb-hdrc.1.auto: MUSB HDRC host driver\n"
              "[    4.65] musb-hdrc musb-hdrc.1.auto: VBUS_ERROR in a_wait_vrise (81, <SessEnd), retry #1, port1 00000100\n"
              "[    5.10] musb-hdrc musb-hdrc.1.auto: VBUS_ERROR in a_wait_vrise (80, <SessEnd), retry #3, port1 00080108\n")

    def test_musb_host_mode_with_vbus_reports_id_pin(self):
        for env in self.each_flavor():
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            self._set_musb_host_log(env)
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("MUSB_MODO_HOST", head)
            self.assertIn("[P1]", head)
            self.assertNotIn("VBUS_SEM_ENUMERACAO", head)
            self.assertNotIn("MTP_NAO_ENUMERA", head)
            self.assertNotIn("SEM_VBUS", head)
            self.assertIn("MUSB em modo host (ID/PH8)", head)
            latest = env.latest()
            self.assertIn("MUSB HDRC host driver", latest)
            issue = env.issue()
            self.assertIn("The OTG controller (MUSB) stayed stuck in host mode", issue)
            self.assertIn("PH8", issue)
            self.assertIn("ga36mb-a33.dtsi", issue)
            self.assertIn("MUSB host-mode evidence in kernel log", issue)
            finding_line = [l for l in issue.splitlines()
                            if l.startswith("- [P1] MUSB_MODO_HOST")][0]
            self.assertNotIn("<SessEnd>", finding_line)

    def test_musb_host_mode_text_is_not_hardcoded_to_a33(self):
        for env in self.each_flavor():
            write(env.root, "sys/firmware/devicetree/base/model", "GA36-MB A23")
            write(env.root, "sys/firmware/devicetree/base/compatible",
                  "ga36mb,ga36mb-a23-handheld allwinner,sun8i-a23")
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            self._set_musb_host_log(env)
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("MUSB_MODO_HOST", head)
            issue = env.issue()
            self.assertIn("This board identifies as 'GA36-MB A23'", issue)
            self.assertNotIn("On this GA36-MB A33 the likely cause", issue)
            self.assertIn("Check the ID pin in this board's DTS", issue)

    def test_musb_host_mode_with_serial_fallback_keeps_root_cause_first(self):
        for env in self.each_flavor():
            rm(env.root, "sys/kernel/config/usb_gadget/g1/configs/c.1/ffs.mtp")
            rm(env.root, "sys/kernel/config/usb_gadget/g1/functions/ffs.mtp")
            rm(env.root, "dev/ffs-mtp")
            write(env.root, "proc/mounts", "proc /proc proc rw 0 0\nconfigfs /sys/kernel/config configfs rw 0 0\n")
            rm(env.root, "proc/202")
            rm(env.root, "run/umtprd.pid")
            write(env.root, "tmp/usb-gadget.log",
                  "Starting USB Gadget (serial + mtp)...\n"
                  "state after 15s: not attached\nnot enumerated: serial only\n")
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            self._set_musb_host_log(env)
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("MUSB_MODO_HOST", head)
            self.assertIn("MTP_FALLBACK_SERIAL", head)
            self.assertLess(head.index("MUSB_MODO_HOST"), head.index("MTP_FALLBACK_SERIAL"))
            self.assertNotIn("VBUS_SEM_ENUMERACAO", head)
            self.assertIn("this fallback is a consequence", env.issue())

    def test_mtp_daemon_and_functionfs_failures(self):
        for env in self.each_flavor():
            rm(env.root, "proc/202")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            self.assertIn("UMTPRD_PARADO", env.findings())
            self.assertIn("The MTP function exists but umtprd is not running", env.issue())
        for env in self.each_flavor():
            rm(env.root, "dev/ffs-mtp/ep1")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            self.assertIn("FUNCTIONFS_INCOMPLETO", env.findings())

    def test_network_failures(self):
        scenarios = [
            ("usb0_absent", lambda e: rm(e.root, "sys/class/net/usb0"), "REDE_USB0_AUSENTE"),
            ("usb0_down", lambda e: write(e.root, "sys/class/net/usb0/flags", "0x1002\n"), "REDE_USB0_DOWN"),
            ("no_ip", lambda e: write(e.root, "test/ip-addr", ""), "REDE_SEM_IP"),
            ("udhcpd_dead", lambda e: rm(e.root, "proc/303"), "REDE_UDHCPD_PARADO"),
            ("dropbear_dead", lambda e: rm(e.root, "proc/304"), "REDE_DROPBEAR_PARADO"),
            ("no_listen",
             lambda e: (write(e.root, "test/netstat", "Active Internet connections\n"),
                        write(e.root, "proc/net/tcp", "sl local_address rem_address st\n")),
             "REDE_SSH_SEM_ESCUTA"),
            ("no_ncm",
             lambda e: rm(e.root, "sys/kernel/config/usb_gadget/g1/configs/c.1/ncm.usb0"),
             "REDE_NAO_CONFIGURADA"),
        ]
        for name, mutate, code in scenarios:
            for env in self.each_flavor():
                env.make_network()
                write(env.root, "etc/player-flags/usb-mode", "network\n")
                mutate(env)
                res = env.run(["--passive"])
                self.assertEqual(res.returncode, 0, res.stdout)
                self.assertIn(code, env.findings(), "%s: %s" % (name, env.findings()))
                self.assertIn("[P1]", env.findings().split("ACOES")[0])
                self.assertIn("## Findings", env.issue())

    def test_no_support_old_os(self):
        for env in self.each_flavor():
            rm(env.root, "usr/local/bin/usb-mode.sh")
            write(env.root, "etc/init.d/S30usb-gadget", "#!/bin/sh\n# only serial\n")
            res = env.run([])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("SISTEMA_ANTIGO", head)
            self.assertIn("TESTE_ATIVO_PULADO", head)
            self.assertIn("lacks the current USB scripts", env.issue())
            self.assertIn("usb-mode.sh ausente", env.latest())

    def test_active_switch_and_restore_mtp_and_network(self):
        for initial in ("mtp", "network"):
            for env in self.each_flavor():
                if initial == "mtp":
                    env.make_mtp()
                else:
                    env.make_network()
                    write(env.root, "etc/player-flags/usb-mode", "network\n")
                env.install_switcher()
                res = env.run([])
                self.assertEqual(res.returncode, 0, res.stdout)
                head = env.findings()
                self.assertIn("MTP_OK", head)
                self.assertIn("REDE_OK", head)
                self.assertNotIn("[P1]", head)
                self.assertIn("10-" + ("network" if initial == "mtp" else "mtp"), head)
                self.assertIn("20-restaurado", head)
                self.assertEqual(
                    (env.root / "etc/player-flags/usb-mode").read_text().strip(), initial)
                self.assertIn("trocar modo para", env.latest())
                self.assertIn("restaurar modo " + initial, env.latest())

    def test_active_switch_failure(self):
        for env in self.each_flavor():
            env.install_switcher(fail_always=True)
            res = env.run([])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("TROCA_FALHOU", head)
            self.assertIn("TESTE_ATIVO_FALHOU", head)
            self.assertNotIn("RESTAURACAO_FALHOU", head)
            self.assertIn("doas: operation not permitted", env.latest())

    def test_reapply_resolves_boot_failure(self):
        for env in self.each_flavor():
            write(env.root, "sys/class/udc/musb-hdrc.1.auto/state", "not attached\n")
            env.install_switcher()
            res = env.run([])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("REAPLICAR_MTP", head)
            self.assertIn("MTP_OK", head)
            self.assertIn("REDE_OK", head)
            self.assertNotIn("VBUS_SEM_ENUMERACAO", head)
            self.assertIn("MTP failed in the first snapshot", env.issue())
            self.assertIn("NAO_ENUMERADO", head)

    def test_passive_marker(self):
        for env in self.each_flavor():
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("TESTE_ATIVO_PULADO", head)
            self.assertNotIn("RESTAURACAO_FALHOU", head)
            self.assertIn("The active mode-switch test did not run", env.issue())

    def test_restore_failure_is_reported(self):
        for env in self.each_flavor():
            env.install_switcher(fail_restore=True)
            write(env.root, "test/fail-restore", "1\n")
            res = env.run([])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("RESTAURACAO_FALHOU", head)
            self.assertIn("TESTE_ATIVO_FALHOU", head)
            self.assertIn("TROCA_FALHOU", head)
            self.assertIn("could not restore the initial USB mode", env.issue())
            self.assertIn("falha simulada ao restaurar", env.latest())
            self.assertEqual(
                (env.root / "etc/player-flags/usb-mode").read_text().strip(), "network")
            self.assertIn("O modo USB inicial nao foi restaurado", res.stdout)

    def test_power_supply_decoy_is_ignored(self):
        for env in self.each_flavor():
            # Nome com "usb" e ordenado antes de axp20x-usb, mas type nao e USB.
            write(env.root, "sys/class/power_supply/aaa-usb-battery/type", "Battery\n")
            write(env.root, "sys/class/power_supply/aaa-usb-battery/online", "0\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertNotIn("SEM_VBUS", head)
            self.assertIn("MTP_OK", head)
            self.assertIn("supply: name=axp20x-usb type=USB online=1", env.latest())

    def test_network_no_carrier(self):
        for env in self.each_flavor():
            env.make_network()
            write(env.root, "etc/player-flags/usb-mode", "network\n")
            write(env.root, "sys/class/net/usb0/carrier", "0\n")
            res = env.run(["--passive"])
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertIn("REDE_SEM_CARRIER", head)
            self.assertIn("[P2]", head)
            self.assertNotIn("REDE_OK", head)
            self.assertNotIn("[P1]", head)
            self.assertIn("usb0 exists and is up but has no carrier", env.issue())

    def test_functionfs_hidden_from_player_is_not_failure(self):
        for env in self.each_flavor():
            ffs = env.root / "dev" / "ffs-mtp"
            ffs.chmod(0o000)
            try:
                res = env.run(["--passive"])
            finally:
                ffs.chmod(0o755)
            self.assertEqual(res.returncode, 0, res.stdout)
            head = env.findings()
            self.assertNotIn("FUNCTIONFS_INCOMPLETO", head)
            self.assertIn("MTP_OK", head)
            self.assertIn("endpoints de /dev/ffs-mtp nao visiveis como player", env.latest())
            self.assertIn("endpoints visiveis: 0", env.latest())


if __name__ == "__main__":
    unittest.main(verbosity=2)
