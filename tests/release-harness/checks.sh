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
t "os-release 1.0.5" grep -q 'VERSION_ID="1.0.5"' /etc/os-release
t "pacman.conf has [blackarch]" grep -q '^\[blackarch\]' /etc/pacman.conf
t "blackarch keyring populated" bash -c "pacman-key --list-keys 2>/dev/null | grep -qi blackarch"
t "laden-update 4.4.7-5 (fail-safe)" bash -c "pacman -Q laden-update | grep -q ' 4.4.7-5$' && test -x /usr/lib/laden-update/laden-safe-pacman"
t "laden-desktop-settings -13" bash -c "pacman -Q laden-desktop-settings | grep -q ' 2026.11.09-13$'"
t "laden-menu -9" bash -c "pacman -Q laden-menu | grep -q ' 2026.11.09-9$'"
t "laden-pentest -3" bash -c "pacman -Q laden-pentest | grep -q ' 2026.11.09-3$'"
if [[ $mode == installed ]]; then   # target-finish removes the installer from the installed system
  t "installer removed from installed system" bash -c "! pacman -Q laden-calamares-config"
else
  t "laden_persist initcpio hook in the live image" test -f /etc/initcpio/hooks/laden_persist
  t "laden-calamares-config -12" bash -c "pacman -Q laden-calamares-config | grep -q ' 1.0.0-12$'"
  t "chcon shim for Calamares" test -x /usr/lib/laden-installer/shim/chcon
  t "live autologin via plasmalogin" grep -q 'User=live' /etc/plasmalogin.conf.d/00-laden-live.conf
  t "live display-manager -> plasmalogin" bash -c "readlink /etc/systemd/system/display-manager.service | grep -q plasmalogin.service"
fi
t "laden-tunnels -2 (no pacman -Sy)" bash -c "pacman -Q laden-tunnels | grep -q ' 1.0.0-2$' && ! grep -q 'pacman -Sy ' /usr/bin/laden-setup-rustdesk"
t "laden-branding -13" bash -c "pacman -Q laden-branding | grep -q ' 2026.11.09-13$'"
t "laden-desktop -6 (chromium, discover, compact pager)" bash -c "pacman -Q laden-desktop | grep -q ' 2026.11.09-6$'"
t "laden-keyring -2" bash -c "pacman -Q laden-keyring | grep -q ' 2026.11.09-2$'"
t "linux-laden 7.3.8" bash -c "pacman -Q linux-laden | grep -q ' 1:7.3.8-1$'"
t "sddm not installed" bash -c "! pacman -Q sddm"
t "no sandkasse tunnel files" bash -c "! ls /etc/systemd/system /usr/lib/systemd/system /usr/bin /usr/local/bin /etc 2>/dev/null | grep -qi sandkasse"
t "plasma-login-manager installed" pacman -Q plasma-login-manager
t "plasmalogin Laden art drop-in" grep -q 'wallpapers/LadenOS' /etc/plasmalogin.conf.d/10-laden-wallpaper.conf
# 1.0.4: top panel as on ladenx, Chromium instead of Firefox, X/Y/Z desktops
t "firefox not installed" bash -c "! pacman -Q firefox"
t "chromium installed" pacman -Q chromium
t "kdeplasma-addons (Laden Dashboard) installed" test -f /usr/share/plasma/plasmoids/org.kde.plasma.kickerdash/metadata.json
t "discover installed" pacman -Q discover
t "compact pager 3.14 installed" bash -c "pacman -Q plasma6-applets-compact-pager | grep -q ' 3.14-' && test -f /usr/share/plasma/plasmoids/com.github.tilorenz.compact_pager/metadata.json"
t "mimeapps: chromium default browser" bash -c "grep -q '^x-scheme-handler/https=chromium.desktop' /etc/xdg/mimeapps.list && grep -q '^text/html=chromium.desktop' /etc/xdg/mimeapps.list"
t "kdeglobals BrowserApplication chromium" grep -q '^BrowserApplication=chromium.desktop' /etc/xdg/kdeglobals
t "kwinrc 3 desktops X/Y/Z" bash -c "grep -q '^Number=3' /etc/xdg/kwinrc && grep -q '^Name_1=X' /etc/xdg/kwinrc && grep -q '^Name_3=Z' /etc/xdg/kwinrc"
L=/usr/share/plasma/layout-templates/org.laden.desktop.defaultPanel/contents/layout.js
t "panel layout: compact pager, no stock pager/showdesktop/systemsettings" bash -c "grep -q compact_pager $L && ! grep -q 'org.kde.plasma.pager\"' $L && ! grep -q showdesktop $L && ! grep -q systemsettings $L"
t "menu favourites: chromium, no firefox" bash -c "grep -q chromium.desktop /usr/share/laden/menu/launchers.js && ! grep -q firefox.desktop /usr/share/laden/menu/launchers.js"
# 1.0.5: persistent USB stick
t "laden-make-usb installed" bash -c "pacman -Q laden-make-usb && test -x /usr/bin/laden-make-usb"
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
