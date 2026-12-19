#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Offline test for laden-tune. Runs the real script against a fake root, a fake /sys and /proc and stub
# commands (systemctl, powerprofilesctl, flatpak, limine-update, runuser, sysctl ...). Needs no root,
# touches nothing outside a temp dir. Usage: tests/firstboot-tune/test-laden-tune.sh [path/to/laden-tune]
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
TUNE=${1:-$HERE/../../packages/laden-firstboot-tune/laden-tune}
TUNE=$(readlink -f "$TUNE")
PP=$(dirname "$TUNE")/laden-power-profile
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
PASS=0 FAIL=0
ok() { PASS=$((PASS + 1)); echo "PASS $*"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $*"; }
chk() { local n=$1; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else bad "$n"; fi; }
# shellcheck disable=SC2329  # used through chk
has() { grep -qE -- "$2" "$1" 2>/dev/null; }
# shellcheck disable=SC2329
hasnt() { ! grep -qE -- "$2" "$1" 2>/dev/null; }

mkstubs() { # DIR: stub commands. State lives in $T/state.
  local d=$1
  mkdir -p "$d"
  cat >"$d/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >>"$T/calls.log"
args=() global=0
for a in "$@"; do case $a in --global) global=1 ;; --now | --no-block | --quiet | -q) ;; *) args+=("$a") ;; esac; done
set -- "${args[@]}"
cmd=$1; shift
pre=""; [[ $global == 1 ]] && pre="g-"
case $cmd in
  is-enabled) [[ -e $T/state/enabled/$pre$1 ]] ;;
  is-active) [[ -e $T/state/active/$1 ]] ;;
  enable) for u in "$@"; do mkdir -p "$T/state/enabled"; : >"$T/state/enabled/$pre$u"; done
          [[ $(printf '%s ' "$@") == *scx_loader* ]] && : >"$T/state/active/scx_loader.service"
          true ;;
  disable) for u in "$@"; do rm -f "$T/state/enabled/$u" "$T/state/active/$u"; done ;;
  *) ;;
esac
EOF
  cat >"$d/powerprofilesctl" <<'EOF'
#!/usr/bin/env bash
echo "powerprofilesctl $*" >>"$T/calls.log"
case $1 in
  list) printf '  performance:\n    Driver: amd_pstate\n\n* balanced:\n    Driver: amd_pstate\n\n  power-saver:\n    Driver: amd_pstate\n' ;;
  get) cat "$T/state/ppd" 2>/dev/null || echo balanced ;;
  set) echo "$2" >"$T/state/ppd"
       if [[ -n ${TEST_PPD_EPP:-} ]]; then
         case $2 in performance) e=performance ;; balanced) e=balance_performance ;; *) e=power ;; esac
         for f in "$T"/sys/devices/system/cpu/cpu[0-9]*/cpufreq/energy_performance_preference; do printf '%s' "$e" >"$f"; done
       fi ;;
esac
EOF
  cat >"$d/systemd-detect-virt" <<'EOF'
#!/usr/bin/env bash
echo "${TEST_VIRT:-none}"; [[ ${TEST_VIRT:-none} != none ]]
EOF
  cat >"$d/sysctl" <<'EOF'
#!/usr/bin/env bash
echo "sysctl $*" >>"$T/calls.log"
if [[ $1 == -n ]]; then cat "$T/state/sysctl.$2" 2>/dev/null || echo 100; exit 0; fi
if [[ $1 == -w ]]; then shift; for kv in "$@"; do echo "${kv#*=}" >"$T/state/sysctl.${kv%%=*}"; done; fi
EOF
  cat >"$d/flatpak" <<'EOF'
#!/usr/bin/env bash
echo "flatpak $*" >>"$T/calls.log"
[[ $1 == override ]] || exit 0
scope=--system; for a in "$@"; do case $a in --user|--system) scope=$a ;; esac; done
app=${@: -1}; bus=
for a in "$@"; do [[ $a == --talk-name=* ]] && bus=${a#--talk-name=}; done
if [[ $scope == --system ]]; then f=$ROOT/var/lib/flatpak/overrides/$app; else f=$ROOT/home/laden/.local/share/flatpak/overrides/$app; fi
mkdir -p "$(dirname "$f")"; printf '[Session Bus Policy]\n%s=talk\n' "$bus" >>"$f"
EOF
  cat >"$d/limine-update" <<'EOF'
#!/usr/bin/env bash
echo "limine-update" >>"$T/calls.log"
[[ -e $T/state/limine-fail ]] && { echo "limine-update: simulated failure"; exit 1; }
cmd=$(sed -nE 's/^KERNEL_CMDLINE\[default\]\+?="(.*)"$/\1/p' "$ROOT/etc/default/limine")
printf 'interface_branding: Laden OS\n/+Laden OS\n//linux-laden\n    protocol: linux\n    cmdline: %s\n' "$cmd" >"$ROOT/boot/limine.conf"
EOF
  cat >"$d/runuser" <<'EOF'
#!/usr/bin/env bash
echo "runuser $*" >>"$T/calls.log"
[[ $1 == -u ]] && shift 2
[[ $1 == -- ]] && shift
exec "$@"
EOF
  cat >"$d/pgrep" <<'EOF'
#!/usr/bin/env bash
[[ -e $T/state/prism-running ]]
EOF
  for c in scx_loader scx_lavd; do printf '#!/bin/sh\nexit 0\n' >"$d/$c"; done
  chmod +x "$d"/*
}

# new_machine NAME: fresh T (fake root + sys + proc + stubs), a generic desktop; scenarios tweak it
new_machine() {
  export T=$W/$1 ROOT=$W/$1/root
  rm -rf "$T"
  mkdir -p "$T"/{root,sys,proc,state,run}
  export LADEN_TUNE_ROOT=$ROOT LADEN_TUNE_SYS=$T/sys LADEN_TUNE_PROC=$T/proc LADEN_TUNE_RUN=$T/run
  mkstubs "$T/bin"
  export PATH=$T/bin:$ORIG_PATH
  mkdir -p "$ROOT"/{etc/default,etc/kernel,etc/skel,etc/sysctl.d,boot,usr/lib/systemd/system,usr/lib/systemd/user,usr/lib/laden,home/laden,var/lib/laden}
  install -m755 "$PP" "$ROOT/usr/lib/laden/laden-power-profile"
  printf 'root:x:0:0::/root:/bin/bash\nladen:x:1000:1000::/home/laden:/bin/bash\nnobody:x:65534:65534::/:/usr/bin/nologin\n' >"$ROOT/etc/passwd"
  printf 'quiet nowatchdog splash loglevel=3 rw root=UUID=abc\n' >"$ROOT/etc/kernel/cmdline"
  printf 'TARGET_OS_NAME="Laden OS"\nESP_PATH="/boot"\nKERNEL_CMDLINE[default]+="quiet nowatchdog splash loglevel=3 rw root=UUID=abc"\nBOOT_ORDER="*, *fallback, Snapshots"\n' >"$ROOT/etc/default/limine"
  printf 'interface_branding: Laden OS\n/+Laden OS\n//linux-laden\n    protocol: linux\n    cmdline: quiet rw root=UUID=abc\n' >"$ROOT/boot/limine.conf"
  printf '[options]\n[core]\n[extra]\n[multilib]\n' >"$ROOT/etc/pacman.conf"
  local u f
  for u in ananicy-cpp scx_loader scx ModemManager bluetooth cups.socket cups.service cups.path cups-browsed power-profiles-daemon; do
    case $u in *.*) f=$u ;; *) f=$u.service ;; esac
    : >"$ROOT/usr/lib/systemd/system/$f"
  done
  : >"$ROOT/usr/lib/systemd/user/gamemoded.service"
  mkdir -p "$ROOT/etc/ananicy.d/00-default" "$ROOT/usr/lib32"
  : >"$ROOT/usr/lib32/libgamemode.so.0"
  mkdir -p "$T/state/enabled" "$T/state/active"
  for u in ModemManager.service bluetooth.service cups.socket scx.service; do : >"$T/state/enabled/$u"; : >"$T/state/active/$u"; done
  printf 'processor\t: 0\nvendor_id\t: GenuineIntel\nmodel name\t: Test CPU\nprocessor\t: 1\n' >"$T/proc/cpuinfo"
  printf 'MemTotal:       16000000 kB\n' >"$T/proc/meminfo"
  printf 'BOOT_IMAGE=/vmlinuz root=/dev/sda2\n' >"$T/proc/cmdline"
  mkdir -p "$T"/sys/{class/power_supply,class/dmi/id,bus/pci/devices,kernel/sched_ext,class/bluetooth,class/rfkill,bus/usb/devices}
  echo 3 >"$T/sys/class/dmi/id/chassis_type"
  echo disabled >"$T/sys/kernel/sched_ext/state"
  cpu_driver intel_pstate powersave performance
}
cpu_driver() { # DRIVER GOVERNOR EPP
  local c ps=intel_pstate
  [[ $1 == amd* ]] && ps=amd_pstate
  for c in 0 1; do
    mkdir -p "$T/sys/devices/system/cpu/cpu$c/cpufreq"
    echo "$1" >"$T/sys/devices/system/cpu/cpu$c/cpufreq/scaling_driver"
    echo "$2" >"$T/sys/devices/system/cpu/cpu$c/cpufreq/scaling_governor"
    echo "$3" >"$T/sys/devices/system/cpu/cpu$c/cpufreq/energy_performance_preference"
    echo "default performance balance_performance balance_power power" >"$T/sys/devices/system/cpu/cpu$c/cpufreq/energy_performance_available_preferences"
  done
  mkdir -p "$T/sys/devices/system/cpu/$ps"
  echo active >"$T/sys/devices/system/cpu/$ps/status"
}
pci() { mkdir -p "$T/sys/bus/pci/devices/$1"; echo "$2" >"$T/sys/bus/pci/devices/$1/vendor"; echo "$3" >"$T/sys/bus/pci/devices/$1/class"; }
ps_dev() { # NAME TYPE [ONLINE] [SCOPE]
  mkdir -p "$T/sys/class/power_supply/$1"
  echo "$2" >"$T/sys/class/power_supply/$1/type"
  if [[ -n ${3:-} ]]; then echo "$3" >"$T/sys/class/power_supply/$1/online"; fi
  if [[ -n ${4:-} ]]; then echo "$4" >"$T/sys/class/power_supply/$1/scope"; fi
  return 0
}
tune() { "$TUNE" "$@" >"$T/out.txt" 2>&1; echo $? >"$T/rc"; }
tree_hash() { (cd "$T" && find root sys state -type f ! -path 'root/var/log/*' ! -path 'root/var/lib/laden/*' -print0 | sort -z | xargs -0 sha256sum | sha256sum); }
ORIG_PATH=$PATH

echo "== A: AMD laptop (the laden2 type), AC online, iGPU only, Bluetooth, 14 GB, Prism and flatpaks present"
new_machine A
echo 10 >"$T/sys/class/dmi/id/chassis_type"
printf 'processor\t: 0\nvendor_id\t: AuthenticAMD\nmodel name\t: AMD Ryzen 3 5300U\nprocessor\t: 1\n' >"$T/proc/cpuinfo"
printf 'MemTotal:       13900000 kB\n' >"$T/proc/meminfo"
cpu_driver amd-pstate-epp powersave balance_performance
pci 0000:00:01.0 0x1002 0x030000
ps_dev BAT0 Battery
ps_dev AC Mains 1
ps_dev hid-mouse Battery "" Device
mkdir -p "$T/sys/class/bluetooth/hci0"
mkdir -p "$ROOT/home/laden/.config" "$ROOT/home/laden/.local/share/PrismLauncher" "$ROOT/var/lib/flatpak/app/org.prismlauncher.PrismLauncher" "$ROOT/home/laden/.local/share/flatpak/app/org.vinegarhq.Sober"
printf '[General]\nMaxMemAlloc=8192\nMinMemAlloc=512\nLanguage=en_US\n' >"$ROOT/home/laden/.local/share/PrismLauncher/prismlauncher.cfg"
printf '[KDE]\nSingleClick=false\n\n[Plugins]\nblurEnabled=true\nkwin4_effect_fadeEnabled=true\n' >"$ROOT/home/laden/.config/kdeglobals"
cp "$ROOT/home/laden/.config/kdeglobals" "$ROOT/home/laden/.config/kwinrc"
sed -i 's/root=UUID=abc/root=UUID=abc nvidia-drm.modeset=1 nvidia-drm.fbdev=1/' "$ROOT/etc/default/limine" "$ROOT/etc/kernel/cmdline"
before=$(tree_hash)
tune --dry-run
chk "A dry-run exits 0" test "$(cat "$T/rc")" = 0
chk "A dry-run changed nothing" test "$(tree_hash)" = "$before"
chk "A dry-run made no state-changing calls" bash -c "! grep -E '^(systemctl (enable|disable)|powerprofilesctl set|sysctl -w|limine-update|flatpak override|runuser)' '$T/calls.log'"
chk "A dry-run says laptop + amd-pstate-epp" bash -c "grep -q 'form factor  : laptop' '$T/out.txt' && grep -q 'cpufreq=amd-pstate-epp' '$T/out.txt'"
chk "A dry-run lists the nvidia removal" bash -c "grep -q 'would edit .*etc/default/limine' '$T/out.txt'"
tune
chk "A first-boot run exits 0" test "$(cat "$T/rc")" = 0
L=$ROOT/var/log/laden-firstboot-tune.log
chk "A log file written" test -s "$L"
chk "A no WARN/failed in the log" hasnt "$L" 'WARN|failed'
chk "A AC/battery switch marker created" test -e "$ROOT/etc/laden/tune/power-auto"
chk "A profile performance on AC" test "$(cat "$T/state/ppd")" = performance
chk "A EPP forced to performance on all CPUs (daemon stub did not)" bash -c "grep -qx performance '$T/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference' && grep -qx performance '$T/sys/devices/system/cpu/cpu1/cpufreq/energy_performance_preference'"
chk "A scx_loader config: lavd, Gaming, marker line" bash -c "grep -q '^default_sched = \"scx_lavd\"' '$ROOT/etc/scx_loader/config.toml' && grep -q '^default_mode = \"Gaming\"' '$ROOT/etc/scx_loader/config.toml' && head -1 '$ROOT/etc/scx_loader/config.toml' | grep -q laden-firstboot-tune"
chk "A scx_loader enabled, scx.service disabled" bash -c "test -e '$T/state/enabled/scx_loader.service' && test ! -e '$T/state/enabled/scx.service'"
chk "A ananicy-cpp enabled" test -e "$T/state/enabled/ananicy-cpp.service"
chk "A gamemoded user service enabled (global)" test -e "$T/state/enabled/g-gamemoded.service"
chk "A flatpak override Prism (system install)" has "$ROOT/var/lib/flatpak/overrides/org.prismlauncher.PrismLauncher" 'com.feralinteractive.GameMode=talk'
chk "A flatpak override Sober (user install)" has "$ROOT/home/laden/.local/share/flatpak/overrides/org.vinegarhq.Sober" 'com.feralinteractive.GameMode=talk'
chk "A nvidia args removed from /etc/default/limine" hasnt "$ROOT/etc/default/limine" 'nvidia-drm'
chk "A nvidia args removed from /etc/kernel/cmdline" hasnt "$ROOT/etc/kernel/cmdline" 'nvidia-drm'
chk "A rest of the cmdline kept + amd_pstate=active added on AMD" has "$ROOT/etc/kernel/cmdline" '^quiet nowatchdog splash loglevel=3 rw root=UUID=abc amd_pstate=active$'
chk "A limine.conf regenerated without nvidia" bash -c "grep -q 'root=UUID=abc' '$ROOT/boot/limine.conf' && ! grep -q nvidia '$ROOT/boot/limine.conf'"
chk "A backup of the cmdline files kept" bash -c "ls '$ROOT'/var/lib/laden/firstboot-tune/backup-*/limine >/dev/null"
chk "A sysctl drop-in written (live value was 100)" has "$ROOT/etc/sysctl.d/71-laden-tune.conf" 'vm.swappiness = 150'
chk "A baloo off (user)" test "$(awk -F= '/^Indexing-Enabled/{print $2}' "$ROOT/home/laden/.config/baloofilerc")" = false
chk "A baloo off (skel)" test "$(awk -F= '/^Indexing-Enabled/{print $2}' "$ROOT/etc/skel/.config/baloofilerc")" = false
chk "A AnimationDurationFactor 0.5 (user), existing kdeglobals kept" bash -c "grep -qx 'AnimationDurationFactor=0.5' '$ROOT/home/laden/.config/kdeglobals' && grep -qx 'SingleClick=false' '$ROOT/home/laden/.config/kdeglobals'"
chk "A 4 effects off (user kwinrc), other keys kept" bash -c "f='$ROOT/home/laden/.config/kwinrc'; for e in blur wobblywindows squash windowaperture; do grep -qx \"\$e\"Enabled=false \"\$f\" || exit 1; done; grep -qx 'kwin4_effect_fadeEnabled=true' \"\$f\""
chk "A animation + effects also in /etc/skel" bash -c "grep -qx 'AnimationDurationFactor=0.5' '$ROOT/etc/skel/.config/kdeglobals' && grep -qx windowapertureEnabled=false '$ROOT/etc/skel/.config/kwinrc'"
chk "A no panel or menu config touched" bash -c "! find '$ROOT/home' '$ROOT/etc/skel' -name '*appletsrc*' | grep -q ."
chk "A ModemManager off (no WWAN)" test ! -e "$T/state/enabled/ModemManager.service"
chk "A bluetooth kept (hci0 present)" test -e "$T/state/enabled/bluetooth.service"
chk "A CUPS off (no printer)" test ! -e "$T/state/enabled/cups.socket"
chk "A Prism MaxMemAlloc 4096 (14 GB RAM)" test "$(awk -F= '/^MaxMemAlloc/{print $2}' "$ROOT/home/laden/.local/share/PrismLauncher/prismlauncher.cfg")" = 4096
chk "A Prism other keys kept" has "$ROOT/home/laden/.local/share/PrismLauncher/prismlauncher.cfg" '^Language=en_US$'
chk "A stamp written" test -s "$ROOT/var/lib/laden/firstboot-tune.done"
chk "A unit disabled itself" has "$T/calls.log" 'systemctl disable laden-firstboot-tune.service'
snap=$(tree_hash)
tune
chk "A second normal run is a no-op" bash -c "grep -q 'already done' '$T/out.txt'"
chk "A second normal run changed nothing" test "$(tree_hash)" = "$snap"
tune --rerun
chk "A --rerun is idempotent (tree unchanged)" test "$(tree_hash)" = "$snap"
chk "A --rerun has no WARN" hasnt "$T/out.txt" 'WARN|failed'
chk "A --rerun wrote the flatpak override only once" test "$(grep -c 'GameMode=talk' "$ROOT/var/lib/flatpak/overrides/org.prismlauncher.PrismLauncher")" = 1
sed -i 's/MaxMemAlloc=4096/MaxMemAlloc=1234/' "$ROOT/home/laden/.local/share/PrismLauncher/prismlauncher.cfg"
: >"$T/state/prism-running"
tune --rerun --only prism
chk "A Prism running: its config is left alone" has "$ROOT/home/laden/.local/share/PrismLauncher/prismlauncher.cfg" 'MaxMemAlloc=1234'
rm -f "$T/state/prism-running"
tune --rerun --only prism
chk "A Prism closed: --rerun --only prism fixes it" has "$ROOT/home/laden/.local/share/PrismLauncher/prismlauncher.cfg" 'MaxMemAlloc=4096'

echo "== A2: laden-power-profile on AC / battery / game mode"
echo 0 >"$T/sys/class/power_supply/AC/online"
"$ROOT/usr/lib/laden/laden-power-profile"
chk "A2 battery -> balanced" test "$(cat "$T/state/ppd")" = balanced
echo 1 >"$T/sys/class/power_supply/AC/online"
"$ROOT/usr/lib/laden/laden-power-profile"
chk "A2 AC -> performance" test "$(cat "$T/state/ppd")" = performance
mkdir -p "$T/run/laden-perf"
echo 0 >"$T/sys/class/power_supply/AC/online"
"$ROOT/usr/lib/laden/laden-power-profile"
chk "A2 game mode active: profile untouched" test "$(cat "$T/state/ppd")" = performance
rmdir "$T/run/laden-perf"

echo "== B: Intel desktop, NVIDIA GPU, printer, no Bluetooth, 8 GB"
new_machine B
export TEST_PPD_EPP=1
printf 'MemTotal:        8000000 kB\n' >"$T/proc/meminfo"
pci 0000:01:00.0 0x10de 0x030200
pci 0000:00:02.0 0x8086 0x030000
mkdir -p "$T/sys/bus/usb/devices/1-2:1.0"
echo 07 >"$T/sys/bus/usb/devices/1-2:1.0/bInterfaceClass"
P=$ROOT/home/laden/.var/app/org.prismlauncher.PrismLauncher/data/PrismLauncher
mkdir -p "$P"
printf '[General]\nMaxMemAlloc=16384\nMinMemAlloc=9000\n' >"$P/prismlauncher.cfg"
tune
chk "B exits 0, no WARN" bash -c "test \$(cat '$T/rc') = 0 && ! grep -qE 'WARN|failed' '$T/out.txt'"
chk "B desktop: performance, no AC switch marker" bash -c "test \$(cat '$T/state/ppd') = performance && test ! -e '$ROOT/etc/laden/tune/power-auto'"
chk "B EPP already matches, tuner leaves it" has "$T/out.txt" 'EPP is performance'
chk "B nvidia args added to /etc/default/limine" has "$ROOT/etc/default/limine" 'KERNEL_CMDLINE\[default\]\+="quiet nowatchdog splash loglevel=3 rw root=UUID=abc nvidia-drm.modeset=1 nvidia-drm.fbdev=1"$'
chk "B nvidia args added to /etc/kernel/cmdline" has "$ROOT/etc/kernel/cmdline" 'root=UUID=abc nvidia-drm.modeset=1 nvidia-drm.fbdev=1$'
chk "B limine.conf regenerated with the nvidia args" has "$ROOT/boot/limine.conf" 'nvidia-drm.modeset=1'
chk "B Bluetooth off (no adapter)" test ! -e "$T/state/enabled/bluetooth.service"
chk "B CUPS kept (USB printer)" test -e "$T/state/enabled/cups.socket"
chk "B Prism flatpak config: 8 GB -> 2816 MiB" test "$(awk -F= '/^MaxMemAlloc/{print $2}' "$P/prismlauncher.cfg")" = 2816
chk "B Prism MinMemAlloc lowered to the max" has "$P/prismlauncher.cfg" '^MinMemAlloc=2816$'
chk "B no flatpak override (none installed)" bash -c "! grep -q 'flatpak override' '$T/calls.log'"
mkdir -p "$T/sys/bus/usb/devices/1-3:1.0"
echo e0 >"$T/sys/bus/usb/devices/1-3:1.0/bInterfaceClass"
echo 01 >"$T/sys/bus/usb/devices/1-3:1.0/bInterfaceSubClass"
tune --rerun
chk "B --rerun with a USB Bluetooth dongle re-enables bluetooth" test -e "$T/state/enabled/bluetooth.service"
unset TEST_PPD_EPP

echo "== C: virtual machine"
new_machine C
export TEST_VIRT=kvm
tune
chk "C VM: power and sched skipped, nothing started" bash -c "grep -q 'power: virtual machine' '$T/out.txt' && grep -q 'sched: virtual machine' '$T/out.txt' && ! grep -q 'powerprofilesctl set' '$T/calls.log' && ! grep -q 'enable.*scx_loader' '$T/calls.log'"
chk "C VM: ananicy and gamemode still enabled" bash -c "test -e '$T/state/enabled/ananicy-cpp.service' && test -e '$T/state/enabled/g-gamemoded.service'"
unset TEST_VIRT

echo "== D: live ISO session"
new_machine D
mkdir -p "$ROOT/run/archiso"
tune
chk "D live (/run/archiso): nothing done, no stamp, no log, no calls" bash -c "grep -q 'live ISO session' '$T/out.txt' && test ! -e '$ROOT/var/lib/laden/firstboot-tune.done' && test ! -e '$ROOT/var/log/laden-firstboot-tune.log' && test ! -s '$T/calls.log'"
rmdir "$ROOT/run/archiso"
echo 'BOOT_IMAGE=/vmlinuz archisobasedir=laden archisosearchuuid=x' >"$T/proc/cmdline"
tune
chk "D live (archisobasedir on the cmdline): nothing done" bash -c "grep -q 'live ISO session' '$T/out.txt' && test ! -e '$ROOT/var/lib/laden/firstboot-tune.done'"
tune --dry-run
chk "D dry-run is allowed in the live session" has "$T/out.txt" 'dry-run: done'

echo "== E: limine-update fails"
new_machine E
pci 0000:01:00.0 0x10de 0x030000
: >"$T/state/limine-fail"
cp "$ROOT/etc/default/limine" "$T/limine.orig"
cp "$ROOT/boot/limine.conf" "$T/limine.conf.orig"
tune
chk "E failed regenerate: files restored" bash -c "cmp -s '$T/limine.orig' '$ROOT/etc/default/limine' && cmp -s '$T/limine.conf.orig' '$ROOT/boot/limine.conf'"
chk "E failure: no stamp on try 1" test ! -e "$ROOT/var/lib/laden/firstboot-tune.done"
tune
tune
chk "E stamp after the 3rd failed try (no endless retry)" test -e "$ROOT/var/lib/laden/firstboot-tune.done"
chk "E stamp records the problem" has "$ROOT/var/lib/laden/firstboot-tune.done" 'problems=[1-9]'

echo "== F: foreign scx config, missing packages"
new_machine F
mkdir -p "$ROOT/etc/scx_loader"
printf 'default_sched = "scx_bpfland"\ndefault_mode = "Auto"\n' >"$ROOT/etc/scx_loader/config.toml"
tune
chk "F scx_loader config from the Scheduler app is left alone" has "$ROOT/etc/scx_loader/config.toml" 'scx_bpfland'
new_machine F2
rm -f "$T/bin/scx_loader" "$T/bin/scx_lavd" "$T/bin/flatpak" "$ROOT/usr/lib/systemd/system/scx_loader.service"
tune
chk "F2 no scx-tools: skipped, nothing installed" bash -c "grep -q 'sched: scx-tools' '$T/out.txt' && ! grep -qi pacman '$T/calls.log'"
chk "F2 lib32-gamemode present: no warning" hasnt "$T/out.txt" 'lib32-gamemode is missing'
new_machine F3
rm -f "$ROOT/usr/lib32/libgamemode.so.0"
tune
chk "F3 multilib on, lib32-gamemode missing: warns, installs nothing" bash -c "grep -q 'lib32-gamemode is missing' '$T/out.txt' && ! grep -qi pacman '$T/calls.log'"

echo "== G: CLI"
new_machine G
chk "G --help prints usage" bash -c "'$TUNE' --help | grep -q -- '--dry-run'"
chk "G unknown option fails" bash -c "! '$TUNE' --nope"
chk "G unknown step fails" bash -c "! '$TUNE' --dry-run --only nonsense"
tune --status
chk "G --status before the first run" has "$T/out.txt" 'not done yet'


echo "== H: AMD Zen 2 / Renoir (no EPP -> amd_pstate=guided)"
new_machine H
cat >"$T/proc/cpuinfo" <<'CPU'
processor	: 0
vendor_id	: AuthenticAMD
cpu family	: 23
model		: 96
model name	: AMD Ryzen 5 PRO 4650U with Radeon Graphics
flags		: fpu vme de pse tsc msr pae mce cx8 avx2
CPU
rm -rf "$T/sys/devices/system/cpu/amd_pstate" "$T/sys/devices/system/cpu/cpufreq" "$T/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_available_preferences"
tune --only cmdline
chk "H Zen 2 / Renoir gets amd_pstate=guided in /etc/default/limine" has "$ROOT/etc/default/limine" 'amd_pstate=guided'
chk "H Zen 2 / Renoir gets amd_pstate=guided in /etc/kernel/cmdline" has "$ROOT/etc/kernel/cmdline" 'amd_pstate=guided'
chk "H Zen 2 / Renoir has no nvidia-drm" hasnt "$ROOT/etc/kernel/cmdline" 'nvidia-drm'

echo
echo "laden-tune tests: $PASS passed, $FAIL failed"
exit $((FAIL > 0))
