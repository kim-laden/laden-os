#!/bin/bash
# SPDX-License-Identifier: MIT
# Laden OS persistent USB stick tests (QEMU/KVM only, the stick is a raw image file
# attached as -device usb-storage; never a host disk).
#   run-usb-tests.sh OUTDIR ISO
# 1. laden-make-usb --image ISO OUTDIR/stick.img (32 GiB sparse, random test password)
# 2. BIOS, persistent entry, password: create ~/persist-test.txt, change the art to "Next",
#    pacman -S cowsay; power off
# 3. BIOS again and UEFI ("another place"): all three still there
# 4. UEFI wrong password x3 and BIOS empty password (cancel): normal live boot, nothing persisted
# 5. laden-make-usb --update with the same ISO, then persistent boot (UEFI): still there
# 6. ISO as CD with the persistent entry and no stick: normal live boot (missing partition);
#    laden-make-usb refuses the virtio "system" disk and asks for ERASE on the USB stick
set -uo pipefail
OUT=$(readlink -f "$1"); ISO=$(readlink -f "$2")
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$OUT"; cd "$OUT"
STICK=$OUT/stick.img
log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$OUT/run.log"; }
res() { echo "$1 $2" | tee -a "$OUT/results.txt"; }
V() { python3 "$ROOT/scripts/vmctl.py" "$D" "$@"; }
vsh() { V sh "$1" "${2:-120}"; }
start() { for _ in $(seq 60); do pgrep -f "qemu-system.*$OUT/" >/dev/null || break; sleep 2; done
         D=$OUT/$1; mkdir -p "$D"; rm -f "$D"/serial-*.log; nohup bash "$ROOT/scripts/vm-usb.sh" "$D" "${@:2}" >>"$D/qemu.log" 2>&1 & sleep 2; }
stop() { vsh "sync; systemctl poweroff" 10 >/dev/null 2>&1 || true
         for _ in $(seq 40); do pgrep -f "laden-vm-$(basename "$D")( |$)" >/dev/null || return 0; sleep 2; done
         V hmp quit >/dev/null 2>&1 || true
         for _ in $(seq 30); do pgrep -f "laden-vm-$(basename "$D")( |$)" >/dev/null || { sleep 1; return 0; }; sleep 2; done
         pkill -f "laden-vm-$(basename "$D")( |$)" || true; sleep 5; }
US='u=$(id -u live); runuser -u live -- env XDG_RUNTIME_DIR=/run/user/$u DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$u/bus WAYLAND_DISPLAY=wayland-0'
# pick the "persistent" menu entry (BIOS: 2nd, UEFI: 3rd)
menu() { local fw=$1 name=$2
         if [[ $fw == uefi ]]; then V wait 'BdsDxe: starting' 120 >/dev/null; sleep 3; V key down; V key down
         else V wait 'Automatic boot in' 120 >/dev/null; sleep 1; V key down; fi
         sleep 1; V shot "$name-menu" >/dev/null; V key ret; }
# answer the password prompt: pw | wrong | cancel
unlock() { local how=$1 name=$2
  V wait 'Waiting for the persistent storage password' 120 >/dev/null || { log "no persistent prompt"; return 1; }
  sleep 3; V shot "$name-prompt" >/dev/null
  case $how in
    pw) V type "$(cat "$OUT/test-password")"; V key ret ;;
    wrong) for i in 1 2 3; do V type "wrongpass$i"; V key ret; sleep 6; done; V shot "$name-wrong3" >/dev/null ;;
    cancel) V key ret ;;
  esac; }
desk() { V wait 'login:' 300 >/dev/null; sleep 45; V shot "$1-desktop" >/dev/null; }
state() { vsh "echo cow=\$(findmnt -no SOURCE /run/archiso/cowspace); ls -l /home/live/persist-test.txt 2>&1 | sed 's/.*persist/persist/'; cat /home/live/persist-test.txt 2>/dev/null; grep -h '^Image=' /home/live/.config/plasma-org.kde.plasma.desktop-appletsrc 2>/dev/null | sort -u; pacman -Q cowsay 2>&1" 60 | tee "$OUT/$1-state.txt"; }
ok_state() { grep -q 'cow=/dev/mapper/laden-persist' "$OUT/$1-state.txt" && grep -q 'persist-test.txt' "$OUT/$1-state.txt" && grep -q 'Image=.*wallpapers/Next' "$OUT/$1-state.txt" && grep -q '^cowsay ' "$OUT/$1-state.txt"; }
normal_state() { grep -q 'cow=cowspace' "$OUT/$1-state.txt" && ! grep -q 'persist-test.txt$' "$OUT/$1-state.txt" && ! grep -q '^cowsay ' "$OUT/$1-state.txt"; }

: >"$OUT/results.txt"
umask 077; [[ -f $OUT/test-password ]] || python3 -c 'import secrets,string; print("".join(secrets.choice(string.ascii_lowercase+string.digits) for _ in range(12)), end="")' >"$OUT/test-password"; umask 022
P=$(cat "$OUT/test-password")

log "1. laden-make-usb --image"
rm -f "$STICK"; truncate -s 32G "$STICK"
printf 'ERASE stick.img\n%s\n%s\n' "$P" "$P" | sudo bash "$ROOT/packages/laden-make-usb/laden-make-usb" --image "$ISO" "$STICK" 2>&1 | grep -v -E 'copied|records|^[0-9]+ bytes' >"$OUT/make-usb.log"
sfdisk -d "$STICK" >>"$OUT/make-usb.log"
grep -q 'Done. Boot the stick' "$OUT/make-usb.log" && grep -q 'stick.img3 : start=    20971520' "$OUT/make-usb.log" && res PASS "laden-make-usb new stick (ISO + LUKS2 LADEN_PERSIST at 10 GiB)" || res FAIL "laden-make-usb new stick"

log "2. BIOS persistent: make changes"
start bios1 bios "$STICK"; menu bios bios1; unlock pw bios1; desk bios1-before
vsh "$US bash -c 'echo \"made on BIOS \$(date -Is)\" > ~/persist-test.txt'; $US plasma-apply-wallpaperimage /usr/share/wallpapers/Next; pacman -Sy --noconfirm cowsay >/tmp/pac.log 2>&1; tail -2 /tmp/pac.log" 300 | tee "$OUT/bios1-changes.txt"
sleep 5; V shot bios1-changed-desktop >/dev/null
state bios1; ok_state bios1 && res PASS "BIOS persistent unlock + changes (file, art, cowsay)" || res FAIL "BIOS persistent changes"
stop

log "3a. BIOS persistent again"
start bios2 bios "$STICK"; menu bios bios2; unlock pw bios2; desk bios2-persisted
state bios2; ok_state bios2 && res PASS "BIOS reboot: file, art and cowsay persisted" || res FAIL "BIOS reboot persisted"
stop
log "3b. UEFI persistent (another place)"
start uefi1 uefi "$STICK"; menu uefi uefi1; unlock pw uefi1; desk uefi1-persisted
state uefi1; ok_state uefi1 && res PASS "UEFI boot of the same stick: file, art and cowsay persisted" || res FAIL "UEFI persisted"
stop

log "4a. UEFI wrong password x3"
start uefi2 uefi "$STICK"; menu uefi uefi2; unlock wrong uefi2; desk uefi2-wrongpw
state uefi2; normal_state uefi2 && res PASS "UEFI wrong password x3 -> normal live boot" || res FAIL "UEFI wrong password fallback"
stop
log "4b. BIOS cancel (empty password)"
start bios3 bios "$STICK"; menu bios bios3; unlock cancel bios3; desk bios3-cancel
state bios3; normal_state bios3 && res PASS "BIOS cancelled unlock -> normal live boot" || res FAIL "BIOS cancel fallback"
stop

log "5. --update keeps the storage"
printf 'UPDATE stick.img\n' | sudo bash "$ROOT/packages/laden-make-usb/laden-make-usb" --update --image "$ISO" "$STICK" 2>&1 | grep -v -E 'copied|records|^[0-9]+ bytes' >"$OUT/update-usb.log"
grep -q 'keeps its persistent storage' "$OUT/update-usb.log" && res PASS "laden-make-usb --update (partition 3 kept)" || res FAIL "laden-make-usb --update"
start uefi3 uefi "$STICK"; menu uefi uefi3; unlock pw uefi3; desk uefi3-after-update
state uefi3; ok_state uefi3 && res PASS "UEFI after --update: file, art and cowsay still there" || res FAIL "after --update persisted"
stop

log "6. missing partition + device checks (ISO as CD, blank USB stick, virtio system disk)"
truncate -s 32G "$OUT/blank.img"
start cd1 bios cd "$ISO" "$OUT/blank.img"; menu bios cd1
V wait 'No persistent storage partition' 120 >/dev/null && res PASS "persistent entry without the partition -> normal live boot (message shown)" || res FAIL "missing partition fallback"
desk cd1-nopartition
vsh "echo cow=\$(findmnt -no SOURCE /run/archiso/cowspace)" 30 | tee "$OUT/cd1-state.txt"
grep -q 'cow=cowspace' "$OUT/cd1-state.txt" || res FAIL "missing partition: cow not tmpfs"
vsh "dd if=/dev/zero of=/tmp/x.iso bs=1M count=1 status=none; printf 'CD001' | dd of=/tmp/x.iso bs=1 seek=32769 conv=notrunc status=none; laden-make-usb /tmp/x.iso /dev/vda </dev/null 2>&1 | tail -1" 60 | tee "$OUT/cd1-refuse.txt"
grep -q 'refusing /dev/vda: not a removable/USB device' "$OUT/cd1-refuse.txt" && res PASS "laden-make-usb refuses the virtio system disk" || res FAIL "laden-make-usb refuse system disk"
vsh "u=\$(lsblk -dnpo NAME,TRAN | awk '\$2==\"usb\"{print \$1}' | head -1); echo usb=\$u; printf 'no\n' | laden-make-usb /tmp/x.iso \$u 2>&1 | grep -E 'Device|Model|Size|ERASE|confirmed|refusing'" 60 | tee "$OUT/cd1-usb.txt"
grep -q 'not confirmed; nothing changed' "$OUT/cd1-usb.txt" && grep -q "Type 'ERASE sd" "$OUT/cd1-usb.txt" && res PASS "laden-make-usb accepts the USB stick, shows model/size, needs ERASE confirmation" || res FAIL "laden-make-usb USB confirmation"
stop
rm -f "$OUT/blank.img"
log "done"
