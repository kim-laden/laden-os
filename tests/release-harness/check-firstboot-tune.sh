#!/bin/bash
# SPDX-License-Identifier: MIT
# After the first boot of the installed disk (run-vm-tests.sh has booted it and stopped the VM):
# boot the live ISO once more on the same disk, mount the installed root and check what laden-tune did
# (stamp, log, unit state, per-user KDE files, services, kernel command line). A VM has no battery,
# Bluetooth, WWAN or printer, and no NVIDIA GPU, so the expected result is the VM one.
#   check-firstboot-tune.sh OUTDIR bios|uefi ISO
# NOT yet run: written while builds and VMs were on hold. Same serial-shell pattern as resume-installed.sh.
set -uo pipefail
OUT=$1 FW=$2 ISO=$(readlink -f "$3")
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
V="python3 $ROOT/scripts/vmctl.py $OUT"
log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$OUT/run.log"; }
vsh() { $V sh "$1" "${2:-120}"; }
R=$OUT/checks-firstboot-tune.txt; : >"$R"
log "first-boot tune check: live ISO on the installed disk ($FW)"
nohup bash "$ROOT/scripts/vm-0.2.sh" "$OUT" "$FW" live "$ISO" >>"$OUT/qemu.log" 2>&1 &
sleep 3
if [[ $FW == uefi ]]; then
  for ((t = 0; t < 120; t++)); do
    $V shot _probe >/dev/null 2>&1 || true
    tesseract "$OUT/_probe.png" - 2>/dev/null | grep -q 'Laden' && break; sleep 0.5
  done; rm -f "$OUT/_probe.png"
else $V wait 'Automatic boot in' 120 >/dev/null || true; sleep 2; fi
$V key ret
if ! $V wait 'login:' 300 >/dev/null; then echo "FAIL live ISO did not come up for the first-boot check" | tee -a "$R"; $V hmp quit >/dev/null 2>&1; exit 0; fi
sleep 20
# shellcheck disable=SC2016  # runs on the VM, not here
vsh 'set -e; root=$(lsblk -lnpo NAME,PARTLABEL /dev/vda | awk "\$2==\"LADEN_ROOT\"{print \$1}"); if [[ $(blkid -o value -s TYPE $root) == btrfs ]]; then mount -o subvol=@ $root /mnt; else mount $root /mnt; fi; echo mounted' 120 | grep -q mounted || echo "FAIL could not mount the installed root" | tee -a "$R"
CHK=$(cat <<'EOF'
M=/mnt
ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; }
t() { local n=$1; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else bad "$n"; fi; }
u=tester; L=$M/var/log/laden-firstboot-tune.log
t "first boot: stamp written" test -s $M/var/lib/laden/firstboot-tune.done
t "first boot: stamp says no problems" grep -qx 'problems=0' $M/var/lib/laden/firstboot-tune.done
t "first boot: log written, mode first-boot" grep -q 'start (mode: first-boot' $L
t "first boot: no WARN in the log" bash -c "! grep -q WARN $L"
t "first boot: unit disabled itself" bash -c "! systemctl --root=$M is-enabled laden-firstboot-tune.service"
t "first boot: ran once only" bash -c "test \$(grep -c 'start (mode: first-boot' $L) = 1"
t "VM: power and scheduler skipped" bash -c "grep -q 'power: virtual machine' $L && grep -q 'sched: virtual machine' $L"
t "VM: scx_loader and scx.service not enabled" bash -c "! systemctl --root=$M is-enabled scx_loader.service && ! systemctl --root=$M is-enabled scx.service"
t "ananicy-cpp enabled" systemctl --root=$M is-enabled ananicy-cpp.service
t "gamemoded user service enabled" systemctl --root=$M --global is-enabled gamemoded.service
t "ModemManager off (no WWAN)" bash -c "! systemctl --root=$M is-enabled ModemManager.service"
t "bluetooth off (no adapter in the VM)" bash -c "! systemctl --root=$M is-enabled bluetooth.service"
t "no nvidia-drm on the kernel command line (no NVIDIA GPU)" bash -c "! grep -rq nvidia-drm $M/etc/default/limine $M/etc/kernel/cmdline"
t "swappiness 150 effective in the installed config" bash -c "grep -rh '^vm.swappiness' $M/usr/lib/sysctl.d $M/etc/sysctl.d | tail -n 1 | grep -q '= 150'"
t "baloo off for $u" grep -qx 'Indexing-Enabled=false' $M/home/$u/.config/baloofilerc
t "AnimationDurationFactor 0.5 for $u" grep -qx 'AnimationDurationFactor=0.5' $M/home/$u/.config/kdeglobals
t "blur/wobblywindows/squash/windowaperture off for $u" bash -c "for e in blur wobblywindows squash windowaperture; do grep -qx \"\${e}Enabled=false\" $M/home/$u/.config/kwinrc || exit 1; done"
t "skel has the same KDE defaults" bash -c "grep -qx 'AnimationDurationFactor=0.5' $M/etc/skel/.config/kdeglobals && grep -qx 'Indexing-Enabled=false' $M/etc/skel/.config/baloofilerc"
t "user files owned by $u" bash -c "test \$(chroot $M stat -c %U /home/$u/.config/kwinrc) = $u"
t "dry-run works on the installed system" chroot $M /usr/bin/laden-tune --dry-run
umount -l /mnt 2>/dev/null
EOF
)
B=$(printf '%s\n' "$CHK" | base64 -w0)
vsh "echo $B | base64 -d > /tmp/fbt.sh; bash /tmp/fbt.sh" 120 | grep -E '^(PASS|FAIL)' | tee -a "$R"
vsh "cat /mnt/var/log/laden-firstboot-tune.log" 30 >"$OUT/laden-firstboot-tune.log" 2>/dev/null || true
vsh "systemctl poweroff" 10 >/dev/null 2>&1 || true
sleep 5; $V hmp quit >/dev/null 2>&1 || true; sleep 3
log "first-boot tune check: $(grep -c ^PASS "$R") PASS, $(grep -c ^FAIL "$R") FAIL"
