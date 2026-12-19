#!/bin/bash
# SPDX-License-Identifier: MIT
# Resume run-vm-tests.sh after the install: installed-disk checks, then boot the disk. Usage: resume-installed.sh OUTDIR bios|uefi ISO
#   run-vm-tests.sh OUTDIR bios|uefi ISO [install]
# 1. boots the ISO, waits for the live desktop, screenshots it, runs checks.sh (live)
# 2. Alt+T / Alt+Q screenshots (plain WezTerm, LCP) for the new live user
# 3. with "install": drives Calamares (Erase disk, user "tester", random throwaway
#    password in OUTDIR/test-password), runs checks.sh inside the installed disk
#    (chroot from the live ISO), reboots from disk, screenshots the Plasma Login
#    greeter, logs in, screenshots the desktop and Alt+T / Alt+Q again.
# Screen coordinates are for the 1280x800 virtio screen of scripts/vm-0.2.sh.
set -euo pipefail
OUT=$1 FW=$2 ISO=$(readlink -f "$3")
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
V="python3 $ROOT/scripts/vmctl.py $OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$OUT/run.log"; }
start_vm() { nohup bash "$ROOT/scripts/vm-0.2.sh" "$OUT" "$FW" "$@" >>"$OUT/qemu.log" 2>&1 & sleep 3; }
stop_vm() { $V hmp quit >/dev/null 2>&1 || true; sleep 3; }
shot() { $V shot "$1" >/dev/null; log "screenshot $OUT/$1.png"; }
vsh() { $V sh "$1" "${2:-120}"; }
P=$(cat "$OUT/test-password")
log "resume: checks inside the installed disk"
vsh "set -e; root=\$(lsblk -lnpo NAME,PARTLABEL /dev/vda | awk '\$2==\"LADEN_ROOT\"{print \$1}'); echo root=\$root; echo parttype=\$(sfdisk --part-type /dev/vda \${root##*vda} | tr A-Z a-z); if [[ \$(blkid -o value -s TYPE \$root) == btrfs ]]; then mount -o subvol=@ \$root /mnt; else mount \$root /mnt; fi; cp /tmp/checks.sh /mnt/tmp/; cp -L /etc/resolv.conf /mnt/etc/resolv.conf 2>/dev/null || true; for fs in proc sys dev run; do mount --rbind /\$fs /mnt/\$fs; done; chroot /mnt bash /tmp/checks.sh tester installed; umount -lR /mnt/{proc,sys,dev,run}; rm -f /mnt/tmp/checks.sh; umount -l /mnt||: " 900 | grep -E '^(PASS|FAIL|INFO|os-release|root=|parttype=)' | tee "$OUT/checks-installed.txt"
grep -qi 'parttype=4f68bce3-e8cd-4db1-96e7-fbcaf984b709' "$OUT/checks-installed.txt" && echo "PASS root GPT type Linux root (x86-64)" | tee -a "$OUT/checks-installed.txt" || echo "FAIL root GPT type" | tee -a "$OUT/checks-installed.txt"
vsh "systemctl poweroff" 10 >/dev/null 2>&1 || true
for _ in $(seq 30); do pgrep -f "laden-vm-$(basename "$OUT") " >/dev/null || break; sleep 2; done
stop_vm
log "boot installed disk"
start_vm disk
sleep 75; shot greeter
$V click 640 600; sleep 2; shot greeter-login
$V type "$P"; $V key ret; sleep 30; shot installed-desktop
$V click 1268 16; sleep 2; shot installed-desk-z
$V click 171 16; sleep 15; shot installed-chromium-launcher
$V click 1206 16; sleep 2; shot installed-desk-x
$V key alt-t; sleep 6; shot installed-alt-t
$V key alt-q; sleep 8; shot installed-alt-q
stop_vm
log "done"
