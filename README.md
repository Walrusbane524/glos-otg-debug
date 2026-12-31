# goodluckOS OTG Debug

An app installable through the goodluckOS **App Installer** to diagnose, on the
R36S (GA36-MB board, Allwinner A23/A33), why **MTP** and **USB network over
OTG** fail. It collects the device-side state, tests both modes with
`usb-mode.sh`, writes a plain-text log that is easy to copy with an SD card
reader, and generates an English issue draft for goodluckOS.

Current version: **1.0.3**.

> **Validation scope:** the scripts are validated in a simulated system
> (`/sys`, `/proc`, `/etc`, logs and fake commands), with `dash` and BusyBox
> applets, and the package is validated by the real goodluckOS App Installer
> reader (commit `078c829`). Versions 1.0.0 through 1.0.2 ran on a physical
> R36S (GA36-MB A33). The 1.0.1 log showed VBUS present and MUSB stuck in host
> mode (`MUSB_MODO_HOST`), pointing to PH8 without `bias-pull-up` in the A33
> DTS. After applying the DTS patch and reflashing the boot image, the 1.0.2
> log showed UDC `configured`, `MTP_OK` and `REDE_OK`, with MTP and SSH over
> the USB network working on the device.

## Why it exists

On the OTG port, goodluckOS offers a serial console + **MTP** (`umtprd` over
FunctionFS) or a serial console + **USB NCM network** (`usb0` on
`192.168.36.1`, `udhcpd` and Dropbear on port 22). Both depend on the same
hardware path (PMIC/VBUS, MUSB controller, PHY, ID pin, D+/D-) and on
board-specific scripts. On units with hardware differences (PMIC variants,
A23 vs A33 SoC, OTG wiring, charge-only cable), one or both fail without making
it clear where the problem is.

The app collects evidence along that whole path, exercises both modes and
separates device failures from those that can only be seen on the PC.

## Installing through the App Installer

1. Download `glos-otg-debug.zip` from the Releases page.
2. Copy the zip (do not extract) into the `apps` folder of the **HOME**
   partition on the R36S SD card.
3. On the console, open **System > App Installer**.
4. On the zips tab, select `glos-otg-debug.zip` and confirm.
5. The app appears on the launcher's **Apps** row as **OTG Debug**.

The package follows the App Installer format (`glos-otg-debug/app.puppy`,
`icon.png`, scripts and `LICENSE`), with a single folder and an INI
`app.puppy`. It is only text and shell; no ARM binary or extra libraries are
needed.

### Building the zip from source

```sh
make package        # builds dist/glos-otg-debug.zip, dist/update.zip and the .sha256 files
```

Requirements: `zip`, `sha256sum`.

- `glos-otg-debug.zip` is the fresh-install package for the App Installer.
- `update.zip` has the same contents (never includes `data/`) and can be
  extracted over an existing install without deleting local files;
  `tests/update_zip_test.py` validates that update.

## How to use

1. **Before opening the app**, connect a data cable from the R36S **OTG
   (USB-C)** port to a powered PC.
2. On the launcher, open **Apps > OTG Debug** (the app is a terminal app and
   runs automatically; no navigation needed).
3. The app waits 5 seconds for you to connect the cable, captures the initial
   state, switches to the other mode, waits for the PC to enumerate, restores
   the initial mode and captures again. It takes about **50 to 60 seconds** in
   total (including 5 s initial, up to 17 s in MTP, 6 s in network and a 20 s
   final countdown).
4. When finished, the screen shows the main causes, the snapshots and where
   the log was saved. **START + SELECT** closes the app immediately (and
   shortens the final wait); otherwise it returns to the launcher by itself
   after about 20 seconds.

Ideally run it once with the R36S in **Files (MTP)** and, if desired, again
with **Network** in *System Settings > USB*. The active test itself already
exercises both modes and restores the selected one.

### Where the log is (to copy with an SD card reader)

Everything is stored on the HOME partition, outside the app folder:

```
/home/player/glos-otg-debug/
├── latest.txt          report + active test actions + raw snapshots
├── issue.md            English issue draft (for goodluckOS)
└── history/
    └── otg-debug-YYYYMMDD-HHMMSS.txt   last 20 logs
```

To transfer without relying on MTP/network: power off the R36S, remove the SD
card, put it in the PC reader, open the **HOME** partition and copy the
`glos-otg-debug` folder. On Windows, `latest.txt` opens in Notepad.

## What the diagnostic answers

The report (`latest.txt`) contains a prioritized list:

- **P1** — likely cause or main blocker;
- **P2** — condition that limits the test or a secondary problem;
- **P3 / OK** — something that passed on the device side (the PC still needs
  to be checked).

And a snapshot table, for example:

```
00-inicial     alvo=mtp     resultado=NAO_ENUMERADO   udc=powered     gadget=mtp     vbus=1
10-network     alvo=network resultado=REDE_OK         udc=configured  gadget=network vbus=1
20-restaurado  alvo=mtp     resultado=NAO_ENUMERADO   udc=powered     gadget=mtp     vbus=1
```

Main codes and hypotheses:

| Code | Meaning |
|---|---|
| `SEM_VBUS` | No snapshot saw `usb_online=1`. Charge-only cable, PC powered off, USB-C–USB-C cable (GA36-MB usually delivers no VBUS in that case; use a USB-A–USB-C data cable) or divergent VBUS detection (PMIC/OTG). |
| `MUSB_MODO_HOST` | The kernel log has `VBUS_ERROR in a_wait_vrise` (a failing host session attempt), the UDC is `not attached` and no snapshot succeeded (`MTP_OK`/`REDE_OK`) or showed an attached UDC (`powered`, `default`, `addressed`, `configured`, `suspended`, `attached`). If any snapshot shows the UDC attached, the failure is treated as an enumeration/service problem, not host mode. The `MUSB HDRC host driver` line alone does **not** indicate host mode: dual-role MUSB also logs it at boot on a working device. On GA36-MB A33 the DT (`ga36mb-a33.dtsi`) lacked PH8 (`usb0_id_det-gpios`) configured as `gpio_in` with `bias-pull-up`, as exists in `ga36mb-a23.dtsi`; the controller treated the console as a host and the MTP/network gadget never attached. Confirmed and fixed with the DTS patch. |
| `VBUS_SEM_ENUMERACAO` | VBUS is present and the gadget is bound, but the UDC never reached `configured` (without MUSB stuck in host mode). Suspects: D+/D-, ID pin, USB PHY or cable. |
| `UDC_AUSENTE` | `/sys/class/udc` is empty: the MUSB/PHY driver did not probe. Points to DT, PMIC/VBUS or kernel; the `dmesg` excerpt appears in the report when readable. |
| `MTP_FALLBACK_SERIAL` | The gadget log shows goodluckOS gave up on MTP after 15 s without enumeration and kept only the serial console. If `MUSB_MODO_HOST` appears earlier, the fallback is a consequence of it. |
| `MTP_NAO_CONFIGURADO` / `REDE_NAO_CONFIGURADA` | The gadget has no `ffs.mtp` / `ncm.usb0`. |
| `GADGET_NAO_VINCULADO` | Gadget built but `UDC` is empty or points to another controller. |
| `UMTPRD_PARADO` / `FUNCTIONFS_INCOMPLETO` | The MTP daemon is not running, or the FunctionFS mount/endpoints are missing. When `/dev/ffs-mtp` is mounted without read permission for `player` (FunctionFS default root-only mode), the endpoints cannot be verified and the app does not report that failure; the mount and `umtprd` are checked. |
| `REDE_USB0_AUSENTE`, `REDE_USB0_DOWN`, `REDE_SEM_CARRIER`, `REDE_SEM_IP`, `REDE_UDHCPD_PARADO`, `REDE_DROPBEAR_PARADO`, `REDE_SSH_SEM_ESCUTA` | USB network-specific failures, in the order the script creates them. `REDE_SEM_CARRIER` (P2) means `usb0` is up but has no link to the host: the UDC enumerated, but the PC did not activate NCM (driver/cable/port). |
| `REAPLICAR_MTP` / `REAPLICAR_REDE` | The mode failed at boot but passed after re-applying `usb-mode.sh`; suggests boot state/init ordering, not hardware. |
| `SISTEMA_ANTIGO` | goodluckOS lacks the current scripts (`usb-mode.sh` / `S30usb-gadget` with MTP and NCM). |
| `RESTAURACAO_FALHOU` | The app could not restore the initial mode; re-apply it in *System Settings > USB*. |
| `TESTE_ATIVO_FALHOU` | The mode switch through `usb-mode.sh` (doas) returned an error or was not permitted. |

In addition, the raw log includes: device tree model/compatible, PMIC,
regulators, `power_supply`, UDC, configfs tree, processes, interfaces, routes,
`/proc/net/*`, scripts and the logs `/tmp/usb-gadget.log`, `/tmp/umtprd.log`,
`/var/log/messages` and `dmesg` (when permitted for user `player`).

### PC-side checklist

The R36S cannot see the other side of the cable. `issue.md` includes fields
for you to fill in:

- cable/adapter used (must be a data cable; OTG adapter if applicable);
- Linux: `lsusb -t` and `dmesg -w` when connecting — the gadget should appear
  as `1d6b:0104` (Serial + MTP or Serial + Network);
- Linux in network mode: `ip -br addr` should show the PC USB interface on
  `192.168.36.x`; test `ping 192.168.36.1` and `ssh root@192.168.36.1`;
- Windows: Device Manager (MTP/Portable Device or NCM adapter);
- whether it ever worked on another goodluckOS version or the stock firmware.

## Filing an issue on goodluckOS

1. Run the app and copy the `glos-otg-debug` folder from the card.
2. Read `latest.txt`; check that there is nothing you do not want to publish
   (the file contains hardware configuration and logs, **not** ROMs or
   personal files; the USB adapter MAC may appear).
3. Open `issue.md`, fill in the PC checklist and review the English text.
4. Open an issue at <https://github.com/CodeZombie/goodluckOS/issues> and
   attach `latest.txt`.

The app **sends nothing over the network**; `issue.md` is only a local draft.

## Command-line options (serial console / SSH)

> **Warning for the USB serial console (`ttyGS0`) and SSH over `usb0`:** the
> active test calls `usb-mode.sh`, which restarts the gadget and unbinds USB.
> The very connection from which the app was started drops in the middle of
> the test (`usb0` disappears when switching to MTP; the serial console
> disappears along with the gadget). On those channels use `--passive`, which
> only reads the current state. If you really need the active test outside the
> launcher, run it detached so it does not die with SIGHUP and read the result
> from the SD card afterwards:
>
> ```sh
> setsid sh run.sh --no-wait >/tmp/otg-debug-run.log 2>&1 &
> ```
>
> The app handles `INT/TERM/HUP` with a short best-effort restore, but the
> dropped connection may leave the intermediate mode; if that happens,
> re-apply it in *System Settings > USB*. The intended path is opening from
> the launcher (`TERMINAL=1`, `tty1`), where the screen does not depend on
> USB.

Running inside the app folder (or via `sh /home/player/apps/glos-otg-debug/run.sh`):

```sh
sh run.sh                 # collect + active test of both modes + restore
sh run.sh --passive       # only collect current state; does not call usb-mode.sh
sh run.sh --no-wait       # do not wait at the end (good for scripts)
sh run.sh --wait 30       # wait 30 s at the end
sh run.sh --out /path     # another output folder
sh run.sh --help
```

Equivalent environment variables: `GLOS_OTG_END_WAIT`, `GLOS_OTG_SETUP_WAIT`,
`GLOS_OTG_WAIT_MTP` (default 17 s), `GLOS_OTG_WAIT_NET` (default 6 s),
`GLOS_OTG_OUT`. The active test uses `doas /usr/local/bin/usb-mode.sh <mode>`
like System Settings; if `doas` does not allow it, the app records the failure
and continues with the current mode.

## Safety and limits

- The app runs as `player`; the only privileged action is calling
  `usb-mode.sh` through `doas`, exactly as System Settings does. No kernel, DT
  or system files are changed.
- Mode switching uses a POSIX shell watchdog (goodluckOS BusyBox has no
  `timeout` applet), with `TERM` and then `KILL`, so it does not hang if
  `usb-mode.sh` hangs.
- When the active test ends, the app tries to restore the initial mode. If you
  close it midway (START+SELECT) or power is lost, check *System Settings >
  USB* and re-apply the desired mode. Signal `INT/TERM/HUP` triggers a short
  best-effort restore.
- `dmesg` may not be readable as `player`; in that case the log records the
  limitation and recommends `/var/log/messages` or the serial console.
- The device-side result does not prove that the PC enumerated. `MTP_OK` /
  `REDE_OK` mean the gadget reached `configured` and the services came up; if
  the PC does not see it, the remaining problem is host/cable/driver.
- `REDE_OK` is strict like the current goodluckOS: it requires `usb0` with
  carrier, IP `192.168.36.1`, `udhcpd` running and `dropbear` listening on port
  22. If a future build removes or changes SSH, the `analyze.sh` code must
  follow so it does not report `REDE_DROPBEAR_PARADO`/`REDE_SSH_SEM_ESCUTA`.
- If `HOME` is not writable, the app tries `/tmp/glos-otg-debug-<uid>` instead
  of writing inside the app folder (which the App Installer preserves across
  updates and would mix logs with app data); in that case copy the log before
  rebooting.
- FunctionFS is mounted by root with mode `0500`; running as `player`, the app
  cannot list `/dev/ffs-mtp/ep*`. It records `ffs_visible=0` and does not treat
  that as `FUNCTIONFS_INCOMPLETO` (it checks the mount, `umtprd` and the UDC
  state). Running as root, the endpoints are checked normally.
- The app does not promise an automatic "fix" for hardware differences: it
  collects evidence, tests re-applying the mode and generates material to fix
  the problem or file an issue with useful data.

## Development and tests

```sh
make test               # scenarios in a simulated sysroot (dash + BusyBox)
make test-zip           # validates both zips, the update and the real App Installer reader
make check-version      # consistent version across run.sh, app.puppy and docs
make verify-all         # all of the above + packaging
```

- `tests/test_otg_debug.py` builds `/sys`, `/proc`, `/etc`, `/run`, `/dev` and
  fake commands, and runs `run.sh` end to end. It covers healthy MTP and
  network, missing UDC, missing VBUS, VBUS without enumeration, serial
  fallback, MUSB stuck in host (`VBUS_ERROR in a_wait_vrise`, with VBUS, with
  serial fallback and on an A23 board), `MUSB HDRC host driver` without
  `VBUS_ERROR` not being host, umtprd/FunctionFS failures, network failures,
  old goodluckOS, active switch both ways, switch failure, restore failure and
  the case where re-applying the mode fixes it.
- `tests/app_zip_test.py` reproduces the strict App Installer rules and checks
  contents, permissions, 48×48 icon and execution of the extracted app.
- `tests/app_installer_real_test.py` downloads `app-installer.cpp` from the
  pinned commit, checks its SHA-256, compiles the real reader and tests the zip
  (and a corrupted-CRC zip). Requires `g++` and `zlib1g-dev`; offline, use
  `--source PATH`.
- Requirements for `make verify-all`: `python3`, `dash`, `busybox`, `zip`,
  `sha256sum`, `g++` and `zlib1g-dev`; the real reader test accesses GitHub
  (or use `INSTALLER_SRC=/path/to/app-installer.cpp`).

### Layout

```
app/glos-otg-debug/   app.puppy, icon.png, run.sh, collect.sh, analyze.sh, issue.sh
scripts/              package.sh, make_icon.py
tests/                scenarios, zip rules, real reader, check_version.py
```

## License

GPL-2.0-only. See `LICENSE`.
