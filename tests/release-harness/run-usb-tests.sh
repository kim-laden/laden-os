#!/bin/bash
# SPDX-License-Identifier: MIT
# Laden OS persistent USB stick tests (QEMU/KVM only, the stick is a raw image file
# attached as -device usb-storage; never a host disk).
#   run-usb-tests.sh OUTDIR ISO
# 1. laden-make-usb --image ISO OUTDIR/stick.img ($STICK_SIZE sparse, random test password)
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
         # menu order (BIOS and UEFI): live, Install, [UEFI: safe,] persistent, [BIOS: safe,] generic live,
         # generic Install, generic persistent. Persistent: BIOS 3rd, UEFI 4th; generic persistent: 7th.
         if [[ $fw == uefi ]]; then
           for ((t = 0; t < 120; t++)); do
             V shot _probe >/dev/null 2>&1 || true
             tesseract "$D/_probe.png" - 2>/dev/null | grep -q 'Laden' && break; sleep 0.5
           done; rm -f "$D/_probe.png"
         else V wait 'Automatic boot in' 120 >/dev/null || true; sleep 2; fi
         local n; if [[ ${3:-} == generic ]]; then n=6; elif [[ $fw == uefi ]]; then n=3; else n=2; fi
         for ((i = 0; i < n; i++)); do V key down; done
         sleep 1; V shot "$name-menu" >/dev/null; V key ret; }
# answer the password prompt: pw | wrong | cancel
unlock() { local how=$1 name=$2
  PROMPT_SEEN=1
  V wait 'Waiting for the persistent storage password' 120 >/dev/null || { log "no persistent prompt"; PROMPT_SEEN=0; return 1; }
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

# STICK_SIZE: size of the sparse test stick (default 16G).
# MAKE_IN_VM=1: run laden-make-usb inside the live ISO (booted as CD with the stick attached
#   as USB storage) instead of on the host with losetup; for hosts without loop devices.
STICK_SIZE=${STICK_SIZE:-16G}; MAKE_IN_VM=${MAKE_IN_VM:-0}
make_in_vm() { local confirm=$1 kind=$2
  start make-$kind bios cd "$ISO" "$STICK"; V wait 'login:' 300 >/dev/null; sleep 20
  # the ISO is copied to the throwaway virtio disk because laden-make-usb takes an ISO file
  vsh "set -e; mkfs.ext4 -qF /dev/vda; mkdir -p /mnt/w; mount /dev/vda /mnt/w; dd if=/dev/sr0 of=/mnt/w/laden.iso bs=4M status=none; ls -l /mnt/w/laden.iso | awk '{print \"iso bytes \" \$5}'" 900
  local pw=""; [[ $kind == new ]] && pw="$P\n$P\n"
  vsh "u=\$(lsblk -dnpo NAME,TRAN | awk '\$2==\"usb\"{print \$1}' | head -1); u=\${u#/dev/}; printf \"$confirm\n$pw\" | laden-make-usb $([[ $kind == update ]] && echo --update) /mnt/w/laden.iso /dev/\$u 2>&1 | grep -v -E 'copied|records|^[0-9]+ bytes'; sync" 1800
  stop; }

: >"$OUT/results.txt"
umask 077; [[ -f $OUT/test-password ]] || python3 -c 'import secrets,string; print("".join(secrets.choice(string.ascii_lowercase+string.digits) for _ in range(12)), end="")' >"$OUT/test-password"; umask 022
P=$(cat "$OUT/test-password")

log "1. laden-make-usb --image"
rm -f "$STICK"; truncate -s "$STICK_SIZE" "$STICK"
if [[ $MAKE_IN_VM == 1 ]]; then
  make_in_vm "ERASE \$u" new >"$OUT/make-usb.log"
else
  printf 'ERASE stick.img\n%s\n%s\n' "$P" "$P" | sudo bash "$ROOT/packages/laden-make-usb/laden-make-usb" --image "$ISO" "$STICK" 2>&1 | grep -v -E 'copied|records|^[0-9]+ bytes' >"$OUT/make-usb.log"
fi
sfdisk -d "$STICK" >>"$OUT/make-usb.log"
p3=$(sfdisk -d "$STICK" | awk '/stick.img3/{gsub(",","");print $4}'); end=$(( $(stat -c %s "$STICK") / 512 ))
grep -q 'Done. Boot the stick' "$OUT/make-usb.log" && [[ -n $p3 ]] && res PASS "laden-make-usb new $STICK_SIZE stick (ISO + LUKS2 LADEN_PERSIST from sector $p3 to the end, $end sectors)" || res FAIL "laden-make-usb new stick"

log "2. BIOS persistent: make changes"
for try in 1 2; do start bios1 bios "$STICK"; menu bios bios1; unlock pw bios1; [[ $PROMPT_SEEN == 1 ]] && break; log "retry bios1: persistent prompt not shown"; stop; done; desk bios1-before
vsh "$US bash -c 'echo \"made on BIOS \$(date -Is)\" > ~/persist-test.txt'; $US plasma-apply-wallpaperimage /usr/share/wallpapers/Next; pacman -Sy --noconfirm cowsay >/tmp/pac.log 2>&1; tail -2 /tmp/pac.log" 300 | tee "$OUT/bios1-changes.txt"
sleep 5; V shot bios1-changed-desktop >/dev/null
state bios1; ok_state bios1 && res PASS "BIOS persistent unlock + changes (file, art, cowsay)" || res FAIL "BIOS persistent changes"
stop

log "3a. BIOS persistent again"
for try in 1 2; do start bios2 bios "$STICK"; menu bios bios2; unlock pw bios2; [[ $PROMPT_SEEN == 1 ]] && break; log "retry bios2: persistent prompt not shown"; stop; done; desk bios2-persisted
state bios2; ok_state bios2 && res PASS "BIOS reboot: file, art and cowsay persisted" || res FAIL "BIOS reboot persisted"
stop
log "3b. UEFI persistent (another place)"
for try in 1 2; do start uefi1 uefi "$STICK"; menu uefi uefi1; unlock pw uefi1; [[ $PROMPT_SEEN == 1 ]] && break; log "retry uefi1: persistent prompt not shown"; stop; done; desk uefi1-persisted
state uefi1; ok_state uefi1 && res PASS "UEFI boot of the same stick: file, art and cowsay persisted" || res FAIL "UEFI persisted"
stop

for m in bios1/bios1-menu uefi1/uefi1-menu; do
  tesseract "$OUT/$m.png" - 2>/dev/null > "$OUT/${m#*/}.ocr.txt"
  grep -qE 'Install Laden [O0]S' "$OUT/${m#*/}.ocr.txt" && res PASS "16 GB stick boot menu shows Install Laden OS (${m%%/*})" || res FAIL "stick boot menu: Install Laden OS not found by OCR (${m%%/*})"
done
log "4a. UEFI wrong password x3"
for try in 1 2; do start uefi2 uefi "$STICK"; menu uefi uefi2; unlock wrong uefi2; [[ $PROMPT_SEEN == 1 ]] && break; log "retry uefi2: persistent prompt not shown"; stop; done; desk uefi2-wrongpw
state uefi2; [[ $PROMPT_SEEN == 1 ]] && normal_state uefi2 && res PASS "UEFI wrong password x3 -> normal live boot" || res FAIL "UEFI wrong password fallback (prompt seen: $PROMPT_SEEN)"
stop
log "4b. BIOS cancel (empty password)"
for try in 1 2; do start bios3 bios "$STICK"; menu bios bios3; unlock cancel bios3; [[ $PROMPT_SEEN == 1 ]] && break; log "retry bios3: persistent prompt not shown"; stop; done; desk bios3-cancel
state bios3; [[ $PROMPT_SEEN == 1 ]] && normal_state bios3 && res PASS "BIOS cancelled unlock -> normal live boot" || res FAIL "BIOS cancel fallback (prompt seen: $PROMPT_SEEN)"
stop

log "5. --update keeps the storage"
if [[ $MAKE_IN_VM == 1 ]]; then
  make_in_vm "UPDATE \$u" update >"$OUT/update-usb.log"
else
  printf 'UPDATE stick.img\n' | sudo bash "$ROOT/packages/laden-make-usb/laden-make-usb" --update --image "$ISO" "$STICK" 2>&1 | grep -v -E 'copied|records|^[0-9]+ bytes' >"$OUT/update-usb.log"
fi
grep -q 'keeps its persistent storage' "$OUT/update-usb.log" && res PASS "laden-make-usb --update (partition 3 kept)" || res FAIL "laden-make-usb --update"
for try in 1 2; do start uefi3 uefi "$STICK"; menu uefi uefi3; unlock pw uefi3; [[ $PROMPT_SEEN == 1 ]] && break; log "retry uefi3: persistent prompt not shown"; stop; done; desk uefi3-after-update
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

if [[ ${NEHALEM:-0} == 1 ]]; then
  log "7. Nehalem CPU (no AVX2): persistent generic entry, BIOS and UEFI"
  for fw in bios uefi; do
    for try in 1 2; do LADEN_VM_CPU=Nehalem start neh-$fw $fw "$STICK"; menu $fw neh-$fw generic; unlock pw neh-$fw; [[ $PROMPT_SEEN == 1 ]] && break; log "retry neh-$fw: persistent prompt not shown"; stop; done; desk neh-$fw-persisted
    vsh "uname -r" 30 | tee "$OUT/neh-$fw-uname.txt"
    state neh-$fw; ok_state neh-$fw && grep -q laden-generic "$OUT/neh-$fw-uname.txt" && res PASS "Nehalem $fw: generic kernel, persistent storage unlocked, changes there" || res FAIL "Nehalem $fw persistent"
    stop
  done
fi

if [[ ${CLEANUP_DISK:-0} == 1 ]]; then rm -f "$OUT/stick.img" "$OUT"/make-*/disk.qcow2; fi
