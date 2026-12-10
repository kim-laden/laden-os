#!/bin/bash
# SPDX-License-Identifier: MIT
# Laden OS release checks. Run as root inside a test VM through the serial console
# (run-vm-tests.sh copies it in). Read-only; prints one PASS/FAIL line per check.
#   bash checks.sh live              live ISO session
#   chroot /mnt bash /tmp/checks.sh tester installed
#                                    installed disk, mounted from the live ISO after Calamares
u=${1:-live}; mode=${2:-live}
ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; }
t() { local n=$1; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else bad "$n"; fi; }
. /etc/os-release; echo "os-release: $PRETTY_NAME ($mode)"
t "os-release 1.0.3" grep -q 'VERSION_ID="1.0.3"' /etc/os-release
t "pacman.conf has [blackarch]" grep -q '^\[blackarch\]' /etc/pacman.conf
t "blackarch keyring populated" bash -c "pacman-key --list-keys 2>/dev/null | grep -qi blackarch"
t "laden-update 4.4.7-5 (fail-safe)" bash -c "pacman -Q laden-update | grep -q ' 4.4.7-5$' && test -x /usr/lib/laden-update/laden-safe-pacman"
t "laden-desktop-settings -12" bash -c "pacman -Q laden-desktop-settings | grep -q ' 2026.11.09-12$'"
t "laden-menu -8" bash -c "pacman -Q laden-menu | grep -q ' 2026.11.09-8$'"
t "laden-pentest -3" bash -c "pacman -Q laden-pentest | grep -q ' 2026.11.09-3$'"
if [[ $mode == installed ]]; then   # target-finish removes the installer from the installed system
  t "installer removed from installed system" bash -c "! pacman -Q laden-calamares-config"
else
  t "laden-calamares-config -10" bash -c "pacman -Q laden-calamares-config | grep -q ' 1.0.0-10$'"
  t "chcon shim for Calamares" test -x /usr/lib/laden-installer/shim/chcon
  t "live autologin via plasmalogin" grep -q 'User=live' /etc/plasmalogin.conf.d/00-laden-live.conf
  t "live display-manager -> plasmalogin" bash -c "readlink /etc/systemd/system/display-manager.service | grep -q plasmalogin.service"
fi
t "laden-tunnels -2 (no pacman -Sy)" bash -c "pacman -Q laden-tunnels | grep -q ' 1.0.0-2$' && ! grep -q 'pacman -Sy ' /usr/bin/laden-setup-rustdesk"
t "laden-branding -11" bash -c "pacman -Q laden-branding | grep -q ' 2026.11.09-11$'"
t "laden-desktop -5 (plasma-login-manager)" bash -c "pacman -Q laden-desktop | grep -q ' 2026.11.09-5$'"
t "laden-keyring -2" bash -c "pacman -Q laden-keyring | grep -q ' 2026.11.09-2$'"
t "linux-laden 7.3.8" bash -c "pacman -Q linux-laden | grep -q ' 1:7.3.8-1$'"
t "sddm not installed" bash -c "! pacman -Q sddm"
t "no sandkasse tunnel files" bash -c "! ls /etc/systemd/system /usr/lib/systemd/system /usr/bin /usr/local/bin /etc 2>/dev/null | grep -qi sandkasse"
t "plasma-login-manager installed" pacman -Q plasma-login-manager
t "plasmalogin Laden art drop-in" grep -q 'wallpapers/LadenOS' /etc/plasmalogin.conf.d/10-laden-wallpaper.conf
for x in sherlock theharvester spiderfoot maigret recon-ng amass holehe; do
  t "OSINT $x on PATH" command -v $x
done
t "sherlock --help" timeout 60 sherlock --help
t "OSINT menu entries" bash -c "ls /usr/share/applications/laden-rt-{sherlock,theharvester,spiderfoot,maigret,recon-ng,amass,holehe}.desktop"
t "skel Alt+T plain wezterm" bash -c "grep -A1 'org.wezfurlong.wezterm.desktop' /etc/skel/.config/kglobalshortcutsrc | grep -q '_launch=Alt+T'"
t "skel Alt+Q lcp" bash -c "grep -A1 'lcp.desktop' /etc/skel/.config/kglobalshortcutsrc | grep -q 'Alt+Q'"
t "no Laden wezterm.lua in skel" test ! -e /etc/skel/.config/wezterm/wezterm.lua
if [[ $mode == installed ]]; then
  t "user $u exists" id "$u"
  t "display-manager.service -> plasmalogin" bash -c "readlink /etc/systemd/system/display-manager.service | grep -q plasmalogin.service"
  t "plasmalogin enabled" systemctl is-enabled plasmalogin
  t "sddm not enabled" bash -c "! systemctl is-enabled sddm"
  t "no live autologin left" bash -c "! grep -rqs 'User=live' /etc/sddm.conf.d /etc/plasmalogin.conf /etc/plasmalogin.conf.d"
  t "no live user" bash -c "! id live"
  t "fresh pacman keyring has blackarch" bash -c "pacman-key --list-keys 2>/dev/null | grep -qi blackarch"
fi
