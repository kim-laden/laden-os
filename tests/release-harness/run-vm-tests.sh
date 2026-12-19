#!/bin/bash
# SPDX-License-Identifier: MIT
# Laden OS release VM test (QEMU/KVM, file-backed qcow2 only, never a host disk).
#   run-vm-tests.sh OUTDIR bios|uefi ISO [install]
# 1. boots the ISO, waits for the live desktop, screenshots it, runs checks.sh (live)
# 2. Alt+T / Alt+Q screenshots (plain WezTerm, LCP) for the new live user
# 3. with "install": drives Calamares (Erase disk, user "tester", random throwaway
#    password in OUTDIR/test-password), runs checks.sh inside the installed disk
#    (chroot from the live ISO), reboots from disk, screenshots the Plasma Login
#    greeter, logs in, screenshots the desktop and Alt+T / Alt+Q again.
# Screen coordinates are for the 1280x800 virtio screen of scripts/vm-0.2.sh.
set -euo pipefail
OUT=$1 FW=$2 ISO=$(readlink -f "$3") INSTALL=${4:-}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
V="python3 $ROOT/scripts/vmctl.py $OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$OUT/run.log"; }
start_vm() { nohup bash "$ROOT/scripts/vm-0.2.sh" "$OUT" "$FW" "$@" >>"$OUT/qemu.log" 2>&1 & sleep 3; }
stop_vm() { $V hmp quit >/dev/null 2>&1 || true; sleep 3; }
shot() { $V shot "$1" >/dev/null; log "screenshot $OUT/$1.png"; }
vsh() { $V sh "$1" "${2:-120}"; }

log "boot $FW live: $ISO"
start_vm live "$ISO"
# Menu order: live, Install, safe/persistent, persistent/safe, generic live, generic Install, generic persistent.
# GENERIC=1 (e.g. with LADEN_VM_CPU=Nehalem): "older PCs without AVX2" live (5th entry).
# INSTALL_ENTRY=1: the "Install Laden OS" entry (2nd; with GENERIC=1 the generic one, 6th).
n=0; [[ ${GENERIC:-0} == 1 ]] && n=4; [[ ${INSTALL_ENTRY:-0} == 1 ]] && n=$((n + 1))
if [[ $FW == uefi ]]; then
  # OVMF prints nothing on serial here: poll the screen until the systemd-boot menu is up
  for ((t = 0; t < 120; t++)); do
    $V shot _probe >/dev/null 2>&1 || true
    tesseract "$OUT/_probe.png" - 2>/dev/null | grep -q 'Laden' && break; sleep 0.5
  done; mv -f "$OUT/_probe.png" "$OUT/boot-menu.png"; log "screenshot $OUT/boot-menu.png"
else $V wait 'Automatic boot in' 120 >/dev/null || true; sleep 2; shot boot-menu; fi
for ((i = 0; i < n; i++)); do $V key down; done
sleep 1; shot boot-menu-selected; $V key ret
$V wait 'login:' 300 >/dev/null
sleep 45
shot live-desktop
B=$(base64 -w0 "$HERE/checks.sh")
vsh "echo $B | base64 -d > /tmp/checks.sh; bash /tmp/checks.sh live" 300 | grep -E '^(PASS|FAIL|INFO|os-release)' | tee "$OUT/checks-live.txt"
if [[ ${INSTALL_ENTRY:-0} == 1 ]]; then
  # "Install Laden OS" entry: installer opens by itself, full screen; no persistent unlock
  ok=0; for _ in $(seq 24); do vsh "pgrep -x calamares" 10 | grep -q '^[0-9]' && { ok=1; break; }; sleep 5; done
  sleep 10; shot installer-autostart
  vsh "grep -o 'laden.install=1' /proc/cmdline; ls /dev/mapper | grep -c laden-persist; findmnt -no SOURCE /run/archiso/cowspace" 30 | tee "$OUT/install-entry.txt"
  (( ok )) && grep -q 'laden.install=1' "$OUT/install-entry.txt" && echo "PASS install entry: installer started automatically" | tee -a "$OUT/checks-live.txt" || echo "FAIL install entry: installer not started" | tee -a "$OUT/checks-live.txt"
  grep -q '^cowspace' "$OUT/install-entry.txt" && echo "PASS install entry: persistent storage not unlocked" | tee -a "$OUT/checks-live.txt" || echo "FAIL install entry: persistent storage state" | tee -a "$OUT/checks-live.txt"
  US='u=$(id -u live); runuser -u live -- env XDG_RUNTIME_DIR=/run/user/$u DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$u/bus WAYLAND_DISPLAY=wayland-0'
  for f in boot-menu boot-menu-selected; do tesseract "$OUT/$f.png" - 2>/dev/null > "$OUT/$f.ocr.txt"; done
  grep -qE 'Install Laden [O0]S' "$OUT/boot-menu.ocr.txt" && echo "PASS boot menu shows Install Laden OS ($FW)" | tee -a "$OUT/checks-live.txt" || echo "FAIL boot menu: Install Laden OS not found by OCR ($FW)" | tee -a "$OUT/checks-live.txt"
else
$V key alt-t; sleep 6; shot live-alt-t
  vsh "ps -eo args | grep -E '^/usr/bin/wezterm-gui' | grep -v grep" 30 | tee "$OUT/alt-t-process.txt"
  vsh "pkill -f wezterm-gui; true" 20 >/dev/null; sleep 2
  $V key alt-q; sleep 8; shot live-alt-q
  vsh "ps -eo args | grep -E '^/usr/bin/wezterm-gui' | grep -v grep" 30 | tee "$OUT/alt-q-process.txt"
  vsh "pkill -f wezterm-gui; true" 20 >/dev/null; sleep 2
  $V click 18 16; sleep 3; $V click 73 285; sleep 2; shot live-menu-redteam; $V key esc
  # 1.0.4: default browser and X/Y/Z desktops in the live session (as the live user)
  US='u=$(id -u live); runuser -u live -- env XDG_RUNTIME_DIR=/run/user/$u DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$u/bus WAYLAND_DISPLAY=wayland-0'
  vsh "$US xdg-settings get default-web-browser; $US kreadconfig6 --file kdeglobals --group General --key BrowserApplication" 30 | tee "$OUT/browser-live.txt"
  vsh "$US qdbus6 org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.count; $US qdbus6 --literal org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.desktops" 30 | tee "$OUT/desktops-live.txt"
  $V click 1268 16; sleep 2; shot live-desk-z
  vsh "$US qdbus6 org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.current" 30 | tee "$OUT/desktop-after-click-z-live.txt"
  $V click 1206 16; sleep 2; shot live-desk-x
  vsh "$US qdbus6 org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.current" 30 | tee "$OUT/desktop-after-click-x-live.txt"
  vsh "$US xdg-mime query default x-scheme-handler/https; $US xdg-mime query default text/html" 30 | tee "$OUT/xdg-mime-live.txt"
fi

if [[ $INSTALL != install ]]; then stop_vm; log "done (live only)"; exit 0; fi

umask 077
[[ -f $OUT/test-password ]] || python3 -c 'import secrets,string; print("".join(secrets.choice(string.ascii_lowercase+string.digits) for _ in range(14)), end="")' >"$OUT/test-password"
umask 022
P=$(cat "$OUT/test-password")
log "Calamares"
if [[ ${INSTALL_ENTRY:-0} == 1 ]]; then
  shot inst-welcome
  # Fullscreen 1280x800 Calamares coordinates (calibrated on BIOS/UEFI)
  NX=1125 NY=778 EX=230 EY=70 UX=295 UY1=50 UY2=114 UY3=178 UY4=242 PX2=501 IX=1125 IY=778 CX=1103 CY=773
else
  $V click 57 75; sleep 1; $V key ret; sleep 25; shot inst-welcome
  NX=1000 NY=728 EX=334 EY=180 UX=423 UY1=160 UY2=224 UY3=288 UY4=352 PX2=629
  # The Calamares window is taller on BIOS (extra bootloader-location row), so the
  # Install button and the confirm dialog sit lower than on UEFI.
  if [[ $FW == bios ]]; then IX=993 IY=789 CX=713 CY=474; else IX=993 IY=745 CX=713 CY=465; fi
fi
for _ in 1 2 3 4 5; do $V click $NX $NY; sleep 3; done
shot inst-partitions
$V click $EX $EY; sleep 4; shot inst-erase
$V click $NX $NY; sleep 4
$V click $UX $UY1; $V type Tester
$V click $UX $UY2; $V key ctrl-a; $V type tester
$V click $UX $UY3; $V key ctrl-a; $V type laden104
$V click $UX $UY4; $V type "$P"
$V click $PX2 $UY4; $V type "$P"
sleep 1; shot inst-users
$V click $NX $NY; sleep 4; shot inst-summary
$V click $IX $IY; sleep 3; $V click $CX $CY
log "installing"
for _ in $(seq 120); do
  if vsh "grep -qE 'Starting job \"(umount|Unmounting file systems)' /root/.cache/calamares/session.log" 15 >/dev/null 2>&1; then break; fi
  sleep 10
done
sleep 20; shot inst-done
vsh "cat /root/.cache/calamares/session.log" 60 >"$OUT/calamares-session.log" || true
grep -E 'displaymanager|systemctl|WARNING|ERROR' "$OUT/calamares-session.log" | tail -20 | tee -a "$OUT/run.log" || true
log "checks inside the installed disk"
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
# laden-tune ran on that first boot: read its stamp and log from the live ISO on the same disk
if [[ ${FIRSTBOOT_TUNE_CHECK:-1} == 1 ]]; then bash "$HERE/check-firstboot-tune.sh" "$OUT" "$FW" "$ISO" || true; fi
if [[ ${CLEANUP_DISK:-0} == 1 ]]; then rm -f "$OUT/disk.qcow2"; fi
log "done"
