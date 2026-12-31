# Changelog

## 1.0.3 - 2026-12-31

- Fix potential false positive for `MUSB_MODO_HOST`: the
  `MUSB HDRC host driver` line also appears at boot on a healthy device
  (MUSB dual-role); the decisive evidence is now
  `VBUS_ERROR in a_wait_vrise` **and** UDC `not attached`, with no snapshot
  OK and no snapshot with an attached UDC (`powered`, `default`, `addressed`,
  `configured`, `suspended`, `attached`). If the UDC became attached,
  the failure is reported as the actual service problem (e.g. `UMTPRD_PARADO`),
  not as host mode. The host-mode evidence in `issue.md` is only included when
  the `MUSB_MODO_HOST` finding exists.
- Validation on a physical R36S GA36-MB A33 after the DTS patch
  (`PH8` as `gpio_in` + `bias-pull-up`) and the new boot image: the 1.0.2 log
  shows `MTP_OK` in both MTP snapshots, `REDE_OK` in network mode (usb0 with
  carrier=1, 192.168.36.1, udhcpd/udhcpc/dropbear) and UDC `configured`; SSH
  authenticated over the USB network and the owner confirmed MTP and SSH work.
- New test scenarios (25 total): `MUSB HDRC host driver` in dmesg or
  `/var/log/messages` without `VBUS_ERROR in a_wait_vrise` does not report
  `MUSB_MODO_HOST`; `VBUS_ERROR` only in `/var/log/messages` reports it;
  `VBUS_ERROR` with UDC `configured` and umtprd stopped reports
  `UMTPRD_PARADO`, not `MUSB_MODO_HOST`; mixed snapshots where a later one
  shows UDC `powered` do not report host mode. The harness default dmesg now
  includes the host driver line, as in the real kernel.
- Documentation translated to English (`README.md`, `LEIA-ME.txt`,
  `CHANGELOG.md`, `REVISAO.md`).

## 1.0.2 - 2026-12-31

- New diagnostic `MUSB_MODO_HOST` (P1): detects from the kernel log
  (`MUSB HDRC host driver` / `VBUS_ERROR in a_wait_vrise`) that the OTG
  controller came up in host mode. In that state the UDC stays `not attached`
  and the MTP/network gadget never attaches, even with VBUS present. The report
  points to the likely cause on GA36-MB A33: the DT (`ga36mb-a33.dtsi`) lacks
  PH8 (`usb0_id_det-gpios`) configured as `gpio_in` with `bias-pull-up`, as
  exists in `ga36mb-a23.dtsi`; `issue.md` includes the log evidence.
- Diagnosed from the second real log (R36S GA36-MB A33, app 1.0.1): VBUS
  present (`online=1 present=1`) and battery charging, but MUSB in host mode
  since boot, UDC `not attached` and serial-only fallback after 15 s. The
  active switch `mtp -> network -> mtp` worked (`rc=0`); it is not a cable
  failure.
- Corrects the 1.0.1 record: the first real log also showed MUSB in host mode
  (`MUSB HDRC host driver` and `VBUS_ERROR in a_wait_vrise`), not
  `b_idle`/`SessEnd`.
- Three new test scenarios (20 total): MUSB host with VBUS, MUSB host with
  serial fallback (root cause before the fallback), and model text not
  hardcoded to A33 (A23 does not get the A33 attribution); MUSB host detection
  scans the whole log (not just the tail) and is case-insensitive.

## 1.0.1 - 2026-12-31

- Fix false positive `FUNCTIONFS_INCOMPLETO` when the app runs as `player`:
  FunctionFS is mounted by root with mode `0500`, so the endpoints
  `/dev/ffs-mtp/ep*` are not visible to the user. The app records
  `ffs_visible=0` and validates only the mount, `umtprd` and the UDC in that
  case.
- `SEM_VBUS` now tells the user to use a USB-A to USB-C data cable on
  GA36-MB/R36S, where a USB-C to USB-C cable often delivers no VBUS.
- New test scenario with `/dev/ffs-mtp` without permission (17 scenarios).
- Diagnosed from a real R36S A33 log: no VBUS, UDC `not attached`, MUSB in
  host mode (`MUSB HDRC host driver`, `VBUS_ERROR in a_wait_vrise`);
  `umtprd`, MTP script, `udhcpd` and `dropbear` present.

## 1.0.0 - 2026-12-31

- First version of **OTG Debug** for goodluckOS/R36S (GA36-MB), installable
  through the App Installer.
- Read-only collection of the OTG path: device tree/PMIC, regulators,
  `power_supply`, UDC, gadget configfs, FunctionFS/umtprd, `usb0`, `udhcpd`,
  Dropbear, goodluckOS scripts and logs (`/tmp/usb-gadget.log`,
  `/tmp/umtprd.log`, `/var/log/messages`, `dmesg` when permitted).
- Active test of both modes with `doas usb-mode.sh`, with a POSIX watchdog,
  before/after snapshots and restore of the initial mode (including
  best-effort on `INT/TERM/HUP`).
- Prioritized diagnostic in Portuguese (P1/P2/P3), with hypotheses for VBUS,
  enumeration, missing UDC, serial fallback, daemons and network services.
- Reports in `HOME/glos-otg-debug/`: `latest.txt`, English `issue.md` and a
  history of the last 20 logs; nothing is sent over the network.
- `glos-otg-debug.zip` package validated by the rules and the real goodluckOS
  App Installer reader (commit `078c829`).
- After independent review: `usb0` without carrier diagnostic
  (`REDE_SEM_CARRIER`, P2), stricter selection of `usb_online` with multiple
  `power_supply` entries, output fallback outside the app folder, warning that
  the active test drops SSH/USB serial console, and timing/`REDE_OK` text fixes.
