# laden-firstboot-tune

`laden-tune` is a one-shot performance tuner for an installed Laden OS. It runs automatically on the
first boot after the install, detects the hardware, applies the tuning that fits it, writes a stamp and
disables its own unit. It never runs in the live ISO session.

Nothing is installed at first boot (it must work offline): everything it needs comes from the ISO.
When something is missing it logs it and skips that part.

## Run it

| Command | What it does |
|---|---|
| `laden-tune --dry-run` | detect and print what would be done; changes nothing (no root needed, works in the live session too) |
| `sudo laden-tune --rerun` | run again by hand; ignores the stamp; idempotent |
| `sudo laden-tune --rerun --only prism` | only some steps: `power,sched,ananicy,gamemode,cmdline,sysctl,kde,services,prism` |
| `laden-tune --status` | stamp and the last log lines |

Log: the journal (`journalctl -u laden-firstboot-tune`) and `/var/log/laden-firstboot-tune.log`.
Stamp: `/var/lib/laden/firstboot-tune.done`. Backups of edited boot files: `/var/lib/laden/firstboot-tune/backup-*`.

## How it is wired

* `laden-firstboot-tune.service` (oneshot, before the display manager). Conditions: no stamp,
  not `/run/archiso`, no `archisobasedir` on the kernel command line, so it cannot start in the live
  session or on a persistent USB stick, even if enabled.
* The package does not enable it. The installer enables it in the installed system only
  (`laden-calamares-config`: `modules/laden-services.conf`, services step).
* After a run without problems: stamp written and the unit disabled. With problems it is tried again
  on the next boot, at most 3 times, then stamped anyway (so a broken step cannot loop forever).
* Per-user files (KDE, Prism) are edited as that user (`runuser`), never by root following the
  user's symlinks.

## What it detects and does

| Step | Detects | Does |
|---|---|---|
| power | virtual machine; laptop (system battery or chassis type 8/9/10/11/14/30/31/32); AC adapter; cpufreq driver, pstate status, EPP | **Desktop:** `performance`. **Laptop with an AC adapter:** `performance` on AC, `balanced` on battery, through udev (`61-laden-power-profile.rules` -> `laden-power-profile.service` -> `/usr/lib/laden/laden-power-profile`; also at boot and on resume). It does not touch the profile while Laden game mode is on. Override in `/etc/laden/firstboot-tune.conf` (`AC_PROFILE=`, `BATTERY_PROFILE=`). **Laptop without AC info:** `balanced`. **VM:** skipped. Then **EPP** is checked against the profile on `amd-pstate-epp` and `intel_pstate` (active): performance -> `performance`, balanced -> `balance_performance`, power-saver -> `power`; if the daemon did not set it, it is written to all CPUs. Passive pstate / acpi-cpufreq: no EPP, the daemon uses governors (logged; `amd_pstate=active` is only suggested, never set) |
| sched | `scx_loader`, `scx_lavd`, kernel `sched_ext`, VM | writes `/etc/scx_loader/config.toml` (`scx_lavd`, Gaming mode; first line is a marker), enables `scx_loader.service`, disables `scx.service`. Skipped in a VM, without sched_ext, or when the packages are missing. A config without the marker (written by the Laden Scheduler app or by you) is never overwritten |
| ananicy | `ananicy-cpp` | enables `ananicy-cpp.service`; warns when `laden-ananicy-rules` is missing |
| gamemode | gamemode, multilib, flatpak apps | `systemctl --global enable gamemoded.service` (the installed user and later users); warns if multilib is on but `lib32-gamemode` is missing (it ships in the ISO); `flatpak override --talk-name=com.feralinteractive.GameMode` for `org.prismlauncher.PrismLauncher` and `org.vinegarhq.Sober`, only if installed (system or per user). No global override |
| cmdline | NVIDIA GPU on the PCI bus (vendor 0x10de, display class) | adds `nvidia-drm.modeset=1 nvidia-drm.fbdev=1` to `/etc/default/limine` and `/etc/kernel/cmdline` when an NVIDIA GPU is present, removes them when not. Files are backed up, then `limine-update` regenerates the entries; if it fails (or leaves no kernel entry) the old files and `limine.conf` are restored |
| sysctl | live values | swappiness 150 and vfs_cache_pressure 50 stay the defaults (shipped by `laden-settings`); if they are not in effect, `/etc/sysctl.d/71-laden-tune.conf` is written |
| kde | users (UID 1000-59999 with a shell and home) and `/etc/skel` | Baloo off (`baloofilerc`), `AnimationDurationFactor=0.5` (`kdeglobals`), effects `blur`, `wobblywindows`, `squash`, `windowaperture` off (`kwinrc [Plugins]`). Only these keys are written; panel and laden-menu layout are not touched |
| services | WWAN (wwan class, ww* interface, cdc-wdm, modem USB drivers), Bluetooth (hci, rfkill, USB e0/01/01), printer (USB class 07, lp) | ModemManager off unless a WWAN modem is found; bluetooth off only without an adapter; CUPS (socket, path, service, browsed) off only without printer hardware, otherwise left alone. What it switches off is remembered: `laden-tune --rerun` switches it back on when the hardware shows up later |
| prism | Prism Launcher config (native or flatpak) | `MaxMemAlloc` 4096 MiB from 11 GiB RAM, scaled down below (RAM x 4096/11264, in steps of 256, at least 1024); `MinMemAlloc` is lowered if it is above the max. Skipped while Prism is running |

## Scheduler interplay (laden-scheduler, laden-gaming-tweaks)

* The Laden Scheduler app (a fork of scx-manager) talks to `scx_loader` over D-Bus and rewrites
  `/etc/scx_loader/config.toml` itself; it also disables `scx.service`. The tuner only sets the
  initial default, and never overwrites a config that no longer has its marker line.
* Laden game mode (`laden-perf-helper`, from `laden-gaming-tweaks`) starts `scxctl start --sched lavd --mode gaming` only when
  no scheduler is running, and only stops one it started itself. With `scx_loader` already running
  `scx_lavd`, game mode leaves the scheduler alone, both when it starts and when it ends.
* Game mode sets the `performance` power profile and restores the old one at the end. The AC/battery
  switch does nothing while `/run/laden-perf` exists.

## Tests

`tests/firstboot-tune/test-laden-tune.sh` runs the real script against a fake root, fake /sys and
/proc and stub commands (no root, no VM, no changes outside a temp dir). Release-matrix checks:
`tests/release-harness/checks.sh` and `tests/release-harness/check-firstboot-tune.sh`.
