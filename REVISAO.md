# REVISAO.md - glos-otg-debug 1.0.3

Date: 2026-12-31

## What was delivered

Terminal app installable through the goodluckOS App Installer to diagnose MTP
and USB network over OTG on the R36S (GA36-MB, A23/A33). Four POSIX scripts:

- `run.sh`: initial wait, snapshots, active test via `doas usb-mode.sh`,
  restore, pure-shell watchdog, report and history;
- `collect.sh`: read-only collection of DT/PMIC/regulators/power supply, UDC,
  configfs, FunctionFS/umtprd, `usb0`, `udhcpd`/Dropbear, scripts and logs;
- `analyze.sh`: cause rules (VBUS, enumeration, missing UDC, serial fallback,
  daemons/services, network carrier, re-apply) and P1/P2/P3 prioritization;
- `issue.sh`: English issue template with environment, findings, matrix and
  host checklist.

Packages in `dist/` (not versioned):
- `glos-otg-debug.zip` (install; `glos-otg-debug/` folder with 9 files) and
  `.sha256`;
- `update.zip` (same contents, no `data/`, safe to extract over an existing
  install) and `.sha256`.

SHA-256 of both zips (identical): `b72710ae13403717001a378fd1b2eccab16ded4d4a68b78a1af055c32780240d`.
Both pass the goodluckOS App Installer rules (pinned commit
`078c829924f59c08a37246c48005c432fcc035b1`), including the real C++ reader.
The zip is reproducible: `scripts/package.sh` fixes mtime (2026-12-31 00:00
UTC) and file order, so repeated builds produce the same SHA-256. There is no
separate binary: the app is only shell/text files; `LICENSE` (GPL-2.0-only)
lives at the repo root, inside the zip and as a release asset.

## Version 1.0.3 (post-patch log and host trigger fix)

The owner applied `goodluckos-a33-id-pinctrl.patch` to the A33 DTS (PH8 as
`gpio_in` with `bias-pull-up`), rebuilt and flashed the boot image (new
kernel: `#2 SMP PREEMPT Thu Dec 31 13:24:02 UTC 2026`), and sent the 1.0.2
`latest.txt` after the patch on 2026-12-31. Findings:

- `00-inicial` (MTP): `MTP_OK`, UDC `musb-hdrc.2.auto` in `configured`,
  `vbus=1`, `ffs-mtp` mounted, `umtprd` running. `20-restaurado` (MTP):
  `MTP_OK` again.
- `10-network`: `REDE_OK`, UDC `configured`, `usb0 presente=1 operstate=up
  carrier=1`, IPv4 `192.168.36.1/24`, `udhcpd=1`, `udhcpc=1`, `dropbear=1`
  listening on 22. Active switch `mtp -> network -> mtp` with `rc=0`.
- `dropbear` logged a successful root authentication from `192.168.36.2`; the
  owner confirmed that **MTP and SSH over the cable in network mode work**.
- No P1 in the report; only P3 `MTP_OK`/`REDE_OK`. Confirms the root cause
  (PH8 without `bias-pull-up`) and the patch.
- Nuance found in the post-patch boot: the `MUSB HDRC host driver` line still
  appears in dmesg even though the device works as a peripheral — dual-role
  MUSB registers the host driver at boot. What disappeared with the patch was
  `VBUS_ERROR in a_wait_vrise`. Version 1.0.2 did not report a false
  `MUSB_MODO_HOST` in this log because the `ANY_OK=0` gate suppressed it, but
  on a healthy device without a cable (or on a failure without `VBUS_ERROR`)
  the trigger based only on `MUSB HDRC host driver` could produce a false
  positive.

Changes in 1.0.3:
- `collect.sh`: `musb_host_log`/`musb_host_evidence` now require
  `VBUS_ERROR in a_wait_vrise` (no longer the host driver line), keeping
  `grep -Eiq` over the whole file.
- `analyze.sh`: `MUSB_MODO_HOST` text updated to "stayed stuck in host mode"
  and the rule now requires `VBUS_ERROR in a_wait_vrise` **with UDC
  `not attached`**, no OK snapshot and no snapshot with an attached UDC
  (`powered`, `default`, `addressed`, `configured`, `suspended`, `attached`).
  If any snapshot shows the UDC attached, the enumeration/service failure
  (e.g. `UMTPRD_PARADO`) is reported without the host attribution; the
  "MUSB em modo host (ID/PH8)" note only appears when UDC is `not attached`.
- `issue.sh`: host-mode evidence is printed only when the `MUSB_MODO_HOST`
  finding exists; fallback text lists only `VBUS_ERROR in a_wait_vrise`.
- Tests (25 total): harness default dmesg now includes `MUSB HDRC host driver`
  as in the real kernel; new scenarios ensure the host driver alone (in dmesg
  or `/var/log/messages`) does not report `MUSB_MODO_HOST`,
  `VBUS_ERROR` only in `/var/log/messages` does report it,
  `VBUS_ERROR` with UDC `configured` + umtprd stopped reports
  `UMTPRD_PARADO`, not `MUSB_MODO_HOST`, and mixed snapshots where a later one
  shows UDC `powered` are not treated as host mode; `test_no_vbus` also
  ensures `MUSB_MODO_HOST` is absent.
- Version/docs/CHANGELOG updated to 1.0.3 and documentation translated to
  English (`README.md`, `LEIA-ME.txt`, `CHANGELOG.md`, `REVISAO.md`).

## Version 1.0.2 (root cause from the second real R36S log)

The owner ran 1.0.1 on the same R36S GA36-MB A33 with a USB-A to USB-C data
cable on a powered PC and sent a new `latest.txt` on 2026-12-31. Findings:

- VBUS present now: `axp20x-usb online=1 present=1` in all three snapshots;
  battery `Charging`. The cable delivers power.
- Scripts and active switch still work: `umtprd` started, the switch
  `mtp -> network -> mtp` via `doas usb-mode.sh` returned `rc=0`; in network
  mode `usb0` exists (`admin_up=1`), but `operstate=down carrier=0`. The
  serial-only fallback happened 15 s after MTP failed to enumerate (a
  consequence).
- Root cause: MUSB came up in **host mode** since boot — `MUSB HDRC host
  driver`, `usb1` bus registered, `VBUS_ERROR in a_wait_vrise` at 4.65–5.11 s —
  and UDC `musb-hdrc.2.auto` stayed `not attached` in all three snapshots. The
  gadget never attaches because the controller is in the host role.
- Correction to the 1.0.1 record: the first log also already showed MUSB in
  host mode with `MUSB HDRC host driver` and `VBUS_ERROR in a_wait_vrise`; the
  `b_idle`/`SessEnd` description was wrong.
- Evidence in goodluckOS (shallow clone of `main` ce36b90, 2026-12-30):
  - `kernel/Dockerfile` uses Linux `v7.2.9` + `sunxi_defconfig` with
    `CONFIG_USB_MUSB_DUAL_ROLE`; shared `kernel/dts/ga36mb.dtsi` sets
    `dr_mode = "otg"` and `usb0_id_det-gpios = <&pio 7 8 GPIO_ACTIVE_HIGH>`
    (PH8).
  - `kernel/dts/ga36mb-a23.dtsi` defines `usb0_id_det_pin` (PH8, `gpio_in`,
    `bias-pull-up`), `pinctrl-names/pinctrl-0` on `&usbphy`,
    `x-powers,drive-vbus-en` on `&axp22x` and
    `usb0_vbus-supply = <&reg_drivevbus>`.
  - `kernel/dts/ga36mb-a33.dtsi` lacks the PH8 pinctrl/bias and the
    `usb0_vbus-supply`. PR #115 (A23 USB fix, tested on an A23 Xeno with a
    USB-A–USB-C cable) states the fix was A23-only and the A33 DTBs were
    unchanged; current `main` is still like that.
  - In mainline `drivers/phy/allwinner/phy-sun4i-usb.c`: with `dr_mode=otg`
    and `id_det_gpio`, `id_det=0` (GPIO read low) → host
    (`EXTCON_USB_HOST=!id_det`, PHY routed to EHCI/OHCI); `id_det=1` →
    peripheral/MUSB. PH8 is read as an input GPIO with no automatic bias;
    without `bias-pull-up` on A33 the pin stays low and MUSB remains host even
    with VBUS.
  - Issue `CodeZombie/goodluckOS#297` (opened 2026-12-31, no replies) reports
    OTG stopped on 0.2.1 on an A33 GA36-MB.

Changes in 1.0.2:
- `collect.sh`: records `musb_host_log` and `musb_host_evidence` from
  `/var/log/messages` and `dmesg` (`MUSB HDRC host driver` /
  `VBUS_ERROR in a_wait_vrise`).
- `analyze.sh`: emits `MUSB_MODO_HOST` (P1) when host evidence exists, no
  snapshot is OK and the UDC is present; suppresses generic
  `VBUS_SEM_ENUMERACAO`/`MTP_NAO_ENUMERA`, annotates `NAO_ENUMERADO` snapshots
  with "MUSB em modo host (ID/PH8)" and marks `MTP_FALLBACK_SERIAL` as a
  consequence. The text points to the likely cause in `ga36mb-a33.dtsi` (PH8
  without `bias-pull-up`) using `ga36mb-a23.dtsi` as reference.
- `issue.sh`: includes `MUSB host-mode evidence in kernel log` in the
  environment section.
- Three new test scenarios (20 total): MUSB host with VBUS, MUSB host with
  serial fallback (root cause before the fallback) and model text not
  hardcoded to A33 (A23 does not get the wrong attribution).
- Version/docs updated to 1.0.2.

Suggested fix for goodluckOS (not applied to the upstream repository; waiting
for issue/PR with the owner's feedback). In `kernel/dts/ga36mb-a33.dtsi`:

```dts
&pio {
    usb0_id_det_pin: usb0-id-det-pin {
        pins = "PH8";
        function = "gpio_in";
        bias-pull-up;
    };
};

&usbphy {
    pinctrl-names = "default";
    pinctrl-0 = <&usb0_id_det_pin>;
};
```

For gadget mode (MTP/network) the ID pinctrl is the minimum. If you also want
working OTG host mode on A33, mirror from A23 `x-powers,drive-vbus-en` on
`&axp22x` and `usb0_vbus-supply = <&reg_drivevbus>` on `&usbphy` (without
`drive-vbus-en` the PHY defers probe forever, as documented in PR #115).

## Version 1.0.1 (fix from the first physical R36S log)

The owner installed and ran 1.0.0 on a real R36S (GA36-MB A33, AXP223) and sent
`latest.txt`. Findings:

- `axp20x-usb` with `online=0 present=0` in all three snapshots; UDC
  `musb-hdrc.2.auto` in `not attached`; MUSB in `b_idle` with `SessEnd`;
  `dmesg` with `VBUS_ERROR` during boot. No PC VBUS reached OTG.
- MTP gadget, `umtprd`, NCM script, `udhcpd`, `udhcpc` and `dropbear` present
  and working; active switch `mtp -> network -> mtp` via `doas usb-mode.sh`
  returned `rc=0` both ways. The observed problem is not in the MTP/network
  scripts.
- App false positive: `/dev/ffs-mtp` is mounted by root with mode `0500`
  (FunctionFS default), so as `player` the app cannot see `ep0..ep3` and
  wrongly reported `FUNCTIONFS_INCOMPLETO` P1.

Fixes in 1.0.1:
- `collect.sh` records `ffs_visible=1/0` (read/search permission on the
  FunctionFS directory); `analyze.sh` only reports `FUNCTIONFS_INCOMPLETO`
  when the directory is accessible and the mount or `ep1` is missing. With
  hidden endpoints it validates mount + `umtprd` + UDC and notes the limitation
  in the snapshot; as root it still checks the endpoints.
- `SEM_VBUS` now recommends a USB-A to USB-C data cable on GA36-MB/R36S
  (USB-C to USB-C often delivers no VBUS on this board; reports in goodluckOS
  issues #128 and #160), besides checking cable/port/PC.
- `package.sh` also builds `update.zip` + `.sha256` (same contents, no `data/`;
  data preservation comes from non-destructive extraction);
  `update_zip_test.py` validates there is no `data/` in the package, that
  extracting over an existing install preserves `data/`, that the package
  contains the repository version (`VERSION`/`APP_VERSION` = 1.0.1) and that
  `run.sh --help` works.
- New test scenario with `/dev/ffs-mtp` without permission (17 scenarios).

## Verification performed (local evidence)

- `make verify-all` (1.0.3):
  - `dash -n` + `busybox sh -n` on the four scripts: ok;
  - `tests/check_version.py`: version 1.0.3 consistent in 4 files;
  - `tests/test_otg_debug.py`: 25 scenarios in a simulated sysroot, in
    `dash` and BusyBox variants, all ok; includes MUSB stuck in host
    (`VBUS_ERROR in a_wait_vrise`, with VBUS, with serial fallback and on an
    A23 board), `MUSB HDRC host driver` without `VBUS_ERROR` not being host
    (dmesg and `/var/log/messages`), `VBUS_ERROR` only in `/var/log/messages`,
    `VBUS_ERROR` with UDC `configured` + umtprd stopped not being host, mixed
    snapshots with a later UDC `powered` not being host, missing UDC, missing
    VBUS, `usb0` without carrier, fake `power_supply` with "usb" in the name
    and FunctionFS without permission for `player`;
  - `tests/app_zip_test.py`: strict rules, CRC, contents identical to the
    repository, permissions, 48x48 icon, simulated install, `--help`: ok for
    `glos-otg-debug.zip` and `update.zip`;
  - `tests/update_zip_test.py`: update over an install with `data/` preserved
    and version 1.0.3: ok;
  - `tests/app_installer_real_test.py`: real C++ reader accepted
    `glos-otg-debug.zip` and `update.zip` and rejected a corrupted-CRC copy: ok;
  - `scripts/package.sh`: reproducible zips; identical SHA-256
    `b72710ae13403717001a378fd1b2eccab16ded4d4a68b78a1af055c32780240d`.
- Checked in the goodluckOS code (shallow clone of `main` on 2026-12-31) that
  BusyBox `CONFIG_TIMEOUT` is disabled; that is why the `run.sh` watchdog does
  not use external `timeout`. Also checked that `CONFIG_IP`, `NETSTAT`, `PS`,
  `DMESG`, `LSMOD`, `NOHUP`, `SETSID` and `find -maxdepth` are enabled.
- `CONFIG_FEATURE_PREFER_APPLETS` is disabled on goodluckOS; the explicit path
  resolution in `find_tool` is extra defense and needed for tests with the
  standalone BusyBox from the development machine.
- goodluckOS issue #297 (opened 2026-12-31) reports OTG stopped on 0.2.1 on an
  A33 GA36-MB; both logs received are consistent with MUSB in host mode (the
  second one with VBUS present).
  goodluckOS 0.2.1 `os-release` still says `0.0.1` in the official repository.

## Independent review (Seer)

### 1.0.0 (completed 2026-12-31)

No blocking findings (no breaking P1); 1 P2 + 6 P3 handled and recorded in
commit `6d0c0b9`: warning that the active test drops SSH/USB serial console,
dropbear dependency in `REDE_OK`, 50–60 s timings, stricter selection of
`usb_online` (`type=USB`), distinction for missing `support_usb_mode`, output
fallback outside the app folder, `REDE_SEM_CARRIER` P2 and `udhcpc` wording.

### 1.0.1 (completed 2026-12-31)

No blocking findings (0 P1, 0 P2); 5 minor P3. Handling:

| Sev | Finding | Handling |
|---|---|---|
| P3 | `ffs_visible` required `-r` and `-x`; checking endpoints with `-e` only needs `-x` (search) | `collect.sh` now uses only `-x` on the FunctionFS directory; a searchable but unlistable directory remains verifiable |
| P3 | As `player` on a `0500` mount, `FUNCTIONFS_INCOMPLETO` is only reachable as root | Inherent limitation documented in `README.md`, `LEIA-ME.txt` and `REVISAO.md`; the change avoids the false P1 |
| P3 | `update.zip` is a byte-for-byte copy of the install zip | Accepted by the requirement ("same contents, no `data/`"); `update_zip_test.py` validates extraction preserving `data/`, and the real reader runs on both packages |
| P3 | `update_zip_test.py` read the version from the zip itself (tautological) | Now compares `VERSION`/`APP_VERSION` from the zip with `app/glos-otg-debug/app.puppy` in the repository (1.0.1) and `check_version.py` keeps validating all 4 files |
| P3 | Zip SHA-256 was not reproducible (mtime embedded by `zip -r`) | `package.sh` fixes mtime and file order; two builds produced the same SHA-256 (`cca88f85...`) |

### 1.0.2 (completed 2026-12-31)

No blocking findings (0 P1); 1 P2 + 3 P3 handled:

| Sev | Finding | Handling |
|---|---|---|
| P2 | A33/PH8 text in `analyze.sh` was unconditional; an A23 or other board with MUSB host would get the wrong A33 attribution | The finding now uses collected `model`/`compatible`: on A33 (model/compatible containing `a33`) it says "likely cause" and points to `ga36mb-a33.dtsi`; on another board it reports the real model, cites the known A33 case and asks to check the ID pin in that board's DTS. New A23 test ensures it does not attribute to A33. |
| P3 | `musb_host_log` detection only looked at the tail (100 lines of `/var/log/messages`, 120 of filtered dmesg); the boot line could leave the ring | `collect.sh` uses `grep -Eiq` on the whole `/var/log/messages` and the full dmesg (before filtering) for the flag and evidence. |
| P3 | `issue.sh` printed raw evidence with `<SessEnd>` in the EN finding line, where Markdown can swallow `<...>` as a tag | The EN finding now refers to the Environment section (which already backticks the evidence); new test verifies the `[P1] MUSB_MODO_HOST` line does not contain `<SessEnd>`. |
| P3 | Search for `MUSB HDRC host driver`/`VBUS_ERROR in a_wait_vrise` was case-sensitive | All searches now use `grep -Ei` (case-insensitive). |

### 1.0.3 (completed 2026-12-31)

No blocking findings (0 P1); 1 P2 + 4 P3 handled:

| Sev | Finding | Handling |
|---|---|---|
| P2 | `MUSB_MODO_HOST` did not require UDC `not attached` although the text/docs claimed it: `VBUS_ERROR` + UDC `configured` + umtprd dead produced a false host P1 pointing to the PH8/DT patch | `analyze.sh` now requires a snapshot with `musb_host_log=1` and UDC `not attached`, no OK snapshot and no snapshot with an attached UDC; the "MUSB em modo host" note only appears with UDC `not attached`; `issue.sh` only prints the host evidence when the finding exists. New regression test with `VBUS_ERROR` + UDC `configured` + umtprd stopped expects `UMTPRD_PARADO`, no `MUSB_MODO_HOST`. |
| P3 | `issue.sh` fallback for empty evidence still printed the old "MUSB HDRC host driver / VBUS_ERROR in a_wait_vrise" criterion | Fallback now lists only `VBUS_ERROR in a_wait_vrise` (and only when `MUSB_MODO_HOST` exists). |
| P3 | The new 1.0.3 test covered only dmesg; the `/var/log/messages` branch changed in `collect.sh` had no test | Added two tests: host-driver line alone in `/var/log/messages` (no `VBUS_ERROR`) does not report `MUSB_MODO_HOST`; `VBUS_ERROR` only in `/var/log/messages` does report it. |
| P3 | `ANY_UDC_ATTACHED` only recognized `configured`/`attached`; mixed snapshots with UDC `powered` still produced host P1 | Any non-empty UDC state other than `not attached` now counts as attached; new test with initial `not attached` + `VBUS_ERROR` and later snapshots `powered` expects no `MUSB_MODO_HOST` (25 scenarios). |
| P3 | CHANGELOG wording "with no snapshot OK or with UDC configured/attached" implied the opposite | Reworded to "with no snapshot OK and no snapshot with an attached UDC (`powered`, `default`, `addressed`, `configured`, `suspended`, `attached`)" in CHANGELOG, README, LEIA-ME and REVISAO. |

## Not verified on real hardware (explicit pending items)

- Post-patch validation on the physical R36S: confirmed by the 1.0.2
  `latest.txt` (2026-12-31) with `MTP_OK`/`REDE_OK`, UDC `configured` and
  authenticated SSH, and by the owner's report that MTP and SSH work. It is
  still recommended to repeat on another A33/A23 unit/revision if possible,
  and confirm the 1.0.3 app does not report `MUSB_MODO_HOST` on the fixed
  device.
- Also confirm FEL without a card on the same USB-A–USB-C cable (whether
  `1f3a:efe8` appears in `lsusb`) and test another port/cable/PC if needed.
- `doas /usr/local/bin/usb-mode.sh` as `player` already worked on the real
  device (both directions, `rc=0`), and 1.0.1 already ran on the physical
  R36S; real MTP/network enumeration after VBUS was not observed before the
  DTS patch (it is now confirmed by the post-patch log).
- Real permissions on `/sys/class/udc`, `/sys/class/net`, `/sys/kernel/config`,
  `/tmp/usb-gadget.log`, `/tmp/umtprd.log` and `/var/log/messages` for
  `player` (the real log showed reading logs and dmesg working for diagnosis).
- Behavior on a unit with hardware divergence (PMIC/SoC/OTG/cable) and
  practical usefulness of the diagnostic codes in that scenario.
- Accepted risks: the active test switches the USB mode twice and depends on
  `usb-mode.sh`; if the process is killed with SIGKILL or power is lost in the
  middle, the mode may remain in the intermediate state (the app warns to
  re-apply it in System Settings > USB). `issue.md` is a local draft and is
  not sent.

## Physical R36S feedback

Received 2026-12-31 (1.0.0): run on the R36S GA36-MB A33, from the launcher;
the log showed total absence of VBUS (`SEM_VBUS`) and revealed the FunctionFS
false positive fixed in 1.0.1. The log already indicated MUSB in host mode.

Received 2026-12-31 (1.0.1): same R36S GA36-MB A33 with a USB-A–USB-C data
cable on a powered PC; VBUS present (`online=1 present=1`), active switch ok,
but MUSB in host mode (`MUSB HDRC host driver`, `VBUS_ERROR in a_wait_vrise`)
and UDC `not attached` in all three snapshots, with serial fallback after 15 s.
Likely cause: PH8 (`usb0_id_det`) without `bias-pull-up` in the A33 DTS. Next
step: fix the DTS in goodluckOS, test 1.0.2 on the device and confirm
enumeration.

Received 2026-12-31 (1.0.2, before the DTS patch): the R36S GA36-MB A33 ran
1.0.2 and the report showed `MUSB_MODO_HOST` as the first P1, with evidence
`[2.731603] musb-hdrc musb-hdrc.2.auto: MUSB HDRC host driver` and the likely
cause in PH8/`ga36mb-a33.dtsi`; all three snapshots were `NAO_ENUMERADO` with
the note "MUSB em modo host (ID/PH8)", `vbus=1`, and `MTP_FALLBACK_SERIAL`
appeared as a consequence. The active switch `mtp -> network -> mtp` returned
`rc=0`. The 1.0.2 app behaved as expected; the next step was to apply the patch
to the A33 DTS, rebuild the boot image and confirm enumeration.

Reported 2026-12-31 (post-patch): after applying
`goodluckos-a33-id-pinctrl.patch` (PH8 as `gpio_in` with `bias-pull-up`) and
reflashing the boot image on the R36S GA36-MB A33, **MTP and SSH over the
cable in network mode worked**. This confirms the root cause (ID pin/PH8) and
the fix; the next 1.0.2 `latest.txt` should show UDC `configured` and
`MTP_OK`/`REDE_OK`. Pending: attach that log and propose the upstream patch
(issue #297 / PR in goodluckOS).

Reported and attached 2026-12-31 (1.0.2 post-patch): `latest.txt` shows
`MTP_OK` in 00-inicial and 20-restaurado, `REDE_OK` in 10-network, UDC
`configured` in all three snapshots, `usb0` up with carrier and
`192.168.36.1`, `dropbear` accepting login from `192.168.36.2`; the owner
confirmed MTP and SSH work. The log also showed that `MUSB HDRC host driver`
appears at boot in normal dual-role mode; 1.0.3 fixes the trigger to require
`VBUS_ERROR in a_wait_vrise`. Full 1.0.3 validation on hardware is still
pending (diagnostic-only change, no system files touched).
