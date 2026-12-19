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
t "laden-update 4.4.7-6 (fail-safe)" bash -c "pacman -Q laden-update | grep -q ' 4.4.7-6$' && test -x /usr/lib/laden-update/laden-safe-pacman"
t "laden-desktop-settings -16" bash -c "pacman -Q laden-desktop-settings | grep -q ' 2026.11.09-16$'"
t "laden-menu -10" bash -c "pacman -Q laden-menu | grep -q ' 2026.11.09-10$'"
t "laden-pentest -4" bash -c "pacman -Q laden-pentest | grep -q ' 2026.11.09-4$'"
if [[ $mode == installed ]]; then   # target-finish removes the installer from the installed system
  t "installer removed from installed system" bash -c "! pacman -Q laden-calamares-config"
else
  t "laden_persist initcpio hook in the live image" test -f /etc/initcpio/hooks/laden_persist
  t "laden-calamares-config -17" bash -c "pacman -Q laden-calamares-config | grep -q ' 1.0.0-17$'"
  t "chcon shim for Calamares" test -x /usr/lib/laden-installer/shim/chcon
  t "live autologin via plasmalogin" grep -q 'User=live' /etc/plasmalogin.conf.d/00-laden-live.conf
  t "live display-manager -> plasmalogin" bash -c "readlink /etc/systemd/system/display-manager.service | grep -q plasmalogin.service"
fi
t "laden-tunnels -3 (no pacman -Sy)" bash -c "pacman -Q laden-tunnels | grep -q ' 1.0.0-3$' && ! grep -q 'pacman -Sy ' /usr/bin/laden-setup-rustdesk"
t "laden-branding -15" bash -c "pacman -Q laden-branding | grep -q ' 2026.11.09-15$'"
t "laden-desktop -7 (chromium, discover, compact pager)" bash -c "pacman -Q laden-desktop | grep -q ' 2026.11.09-7$'"
t "laden-keyring -3" bash -c "pacman -Q laden-keyring | grep -q ' 2026.11.09-3$'"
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
# 1.0.5: Arch + [laden] only (no CachyOS repos/packages), kernel by CPU level
t "pacman.conf: no cachyos repos" bash -c "! grep -qi cachyos /etc/pacman.conf && ! ls /etc/pacman.d | grep -qi cachy"
t "no cachyos-* packages installed" bash -c "! pacman -Qq | grep -qi cachyos"
t "NOTICE shipped" grep -q 'Laden OS is based on Arch Linux' /usr/share/licenses/laden-os/NOTICE
t "linux-lts fallback installed" pacman -Q linux-lts
t "kernel-manager without chwd" bash -c "! strings /usr/bin/laden-kernel-manager | grep -q 'chwd --list'"
t "chwd not installed" bash -c "! pacman -Q chwd"
if grep -qw avx2 /proc/cpuinfo && grep -qw bmi2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo && grep -qw movbe /proc/cpuinfo; then lvl=v3; else lvl=v1; fi
echo "INFO cpu level $lvl, running kernel $(uname -r)"
if [[ $mode == installed ]]; then
  if [[ $lvl == v3 ]]; then t "installed kernel linux-laden 7.3.8 (x86-64-v3 CPU)" bash -c "pacman -Q linux-laden | grep -q ' 1:7.3.8-1$'"
  else t "installed kernel linux-laden-generic, no linux-laden (pre-AVX2 CPU)" bash -c "pacman -Q linux-laden-generic && ! pacman -Q linux-laden"; fi
  echo "INFO /boot: $(ls /boot | tr '\n' ' ')"
  if timeout 300 pacman -Sy >/tmp/sy.log 2>&1; then
    tg=$(timeout 300 pacman -Su --print-format '%n %v' 2>&1); st=$?
    echo "$tg" | sed 's/^/INFO -Syu target: /' | head -n 40
    (( st == 0 )) && ! echo "$tg" | grep -qiE 'error|cachy' && ok "pacman -Syu dry-run resolves ($(echo "$tg" | grep -c . ) targets)" || bad "pacman -Syu dry-run"
  else bad "pacman -Sy (repos reachable)"; tail -n 3 /tmp/sy.log | sed 's/^/INFO /'; fi
else
  t "live: linux-laden + linux-laden-generic in the image" bash -c "pacman -Q linux-laden linux-laden-generic"
  if [[ $lvl == v1 ]]; then t "live on pre-AVX2 CPU runs the generic kernel" bash -c "uname -r | grep -q laden-generic"; fi
fi
echo "INFO cachy grep:"; grep -rIil cachy /etc /usr/share/laden /usr/share/calamares /usr/lib/laden /usr/lib/laden-installer /usr/share/licenses/laden-os /usr/bin 2>/dev/null | sed 's/^/INFO cachy-hit /' | head -n 60
if [[ $mode == installed ]]; then
  t "user $u exists" id "$u"
  t "display-manager.service -> plasmalogin" bash -c "readlink /etc/systemd/system/display-manager.service | grep -q plasmalogin.service"
  t "plasmalogin enabled" systemctl is-enabled plasmalogin
  t "sddm not enabled" bash -c "! systemctl is-enabled sddm"
  t "no live autologin left" bash -c "! grep -rqs 'User=live' /etc/sddm.conf.d /etc/plasmalogin.conf /etc/plasmalogin.conf.d"
  t "no live user" bash -c "! id live"
  t "fresh pacman keyring has blackarch" bash -c "pacman-key --list-keys 2>/dev/null | grep -qi blackarch"
fi
# 1.0.5: first-boot performance tuner (laden-tune). Live: installed but dormant. Installed: enabled, not run yet
# (the first boot has not happened inside the chroot); the real first boot is checked by check-firstboot-tune.sh.
t "laden-firstboot-tune installed" bash -c "pacman -Q laden-firstboot-tune && test -x /usr/bin/laden-tune && test -x /usr/lib/laden/laden-power-profile"
t "tuner deps in the image: scx-tools scx-scheds ananicy-cpp laden-ananicy-rules gamemode lib32-gamemode power-profiles-daemon" pacman -Q scx-tools scx-scheds ananicy-cpp laden-ananicy-rules gamemode lib32-gamemode power-profiles-daemon
t "laden-tune --dry-run runs and changes nothing" bash -c "laden-tune --dry-run | grep -q 'dry-run: done' && ! test -e /var/lib/laden/firstboot-tune.done"
t "laden-power-profile udev rule shipped" test -f /usr/lib/udev/rules.d/61-laden-power-profile.rules
if [[ $mode == installed ]]; then
  t "installed: laden-firstboot-tune.service enabled, not run yet" bash -c "systemctl is-enabled laden-firstboot-tune.service && ! test -e /var/lib/laden/firstboot-tune.done"
  if ! lspci -n 2>/dev/null | grep -qi ' 03[0-9a-f][0-9a-f]: 10de:'; then
    t "installed: no NVIDIA GPU, so no nvidia-drm on the kernel command line" bash -c "! grep -rq nvidia-drm /etc/default/limine /etc/kernel/cmdline"
  fi
else
  t "live: laden-firstboot-tune.service is NOT enabled" bash -c "! systemctl is-enabled laden-firstboot-tune.service"
  t "live: laden-tune refuses to run (nothing done, no stamp)" bash -c "laden-tune 2>&1 | grep -q 'live ISO session' && ! test -e /var/lib/laden/firstboot-tune.done"
  t "live: unit conditions block it" bash -c "grep -q '^ConditionPathExists=!/run/archiso' /usr/lib/systemd/system/laden-firstboot-tune.service && test -d /run/archiso"
fi

# 1.0.5 refinements: downgrade-free edition packages, zram sysctls, 200M journald, Chromium flags,
# KDE Wallet off, EasyEffects + plugins + presets, libva-utils, mokutil + shim sync hook, services.
t "laden-apps -2 (not downgraded)" bash -c "pacman -Q laden-apps | grep -q ' 1.0.0-2$'"
t "laden-settings -2" bash -c "pacman -Q laden-settings | grep -q ' 1.4.9-2$'"
t "zram sysctls in /etc/sysctl.d/99-laden-zram.conf" bash -c "grep -qx 'vm.swappiness = 150' /etc/sysctl.d/99-laden-zram.conf && grep -qx 'vm.watermark_boost_factor = 0' /etc/sysctl.d/99-laden-zram.conf && grep -qx 'vm.watermark_scale_factor = 125' /etc/sysctl.d/99-laden-zram.conf && grep -qx 'vm.page-cluster = 0' /etc/sysctl.d/99-laden-zram.conf && grep -qx 'vm.vfs_cache_pressure = 50' /etc/sysctl.d/99-laden-zram.conf && grep -qx 'vm.dirty_background_ratio = 5' /etc/sysctl.d/99-laden-zram.conf && grep -qx 'vm.dirty_ratio = 10' /etc/sysctl.d/99-laden-zram.conf"
t "journald capped at 200M (/etc/systemd/journald.conf.d/size.conf)" grep -qx 'SystemMaxUse=200M' /etc/systemd/journald.conf.d/size.conf
t "Chromium Wayland + VA-API flags in /etc/skel" bash -c "grep -qx -- '--ozone-platform-hint=auto' /etc/skel/.config/chromium-flags.conf && grep -q 'AcceleratedVideoDecodeLinuxGL' /etc/skel/.config/chromium-flags.conf"
t "libva-utils installed" pacman -Q libva-utils
t "KDE Wallet disabled in /etc/skel/.config/kwalletrc" bash -c "grep -qx 'Enabled=false' /etc/skel/.config/kwalletrc && grep -qx 'apiEnabled=false' /etc/skel/.config/kwalletrc"
t "EasyEffects + lsp-plugins-lv2 + calf installed" pacman -Q easyeffects lsp-plugins-lv2 calf
t "EasyEffects Laptop Speakers & Flat presets + autostart in /etc/skel" bash -c "test -f '/etc/skel/.local/share/easyeffects/output/Laptop Speakers.json' && test -f /etc/skel/.local/share/easyeffects/output/Flat.json && test -f /etc/skel/.config/autostart/easyeffects-service.desktop && test -x /usr/lib/laden/laden-easyeffects-start"
t "mokutil + 99-limine-shim-sync.hook + limine-shim-sync shipped" bash -c "pacman -Q mokutil && test -f /etc/pacman.d/hooks/99-limine-shim-sync.hook && test -x /usr/bin/limine-shim-sync"
if [[ $mode == installed ]]; then
  t "installed: fstrim.timer, ananicy-cpp, power-profiles-daemon enabled" bash -c "systemctl is-enabled fstrim.timer && systemctl is-enabled ananicy-cpp && systemctl is-enabled power-profiles-daemon"
  if systemd-detect-virt --quiet 2>/dev/null; then
    t "installed VM: no amd_pstate on kernel command line" bash -c "! grep -rq 'amd_pstate=' /etc/default/limine /etc/kernel/cmdline"
  fi
fi
