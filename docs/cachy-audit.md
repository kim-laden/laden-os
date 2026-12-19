# CachyOS trace audit and Laden rolling-repo plan

Date: 2026-12-11 (Europe/Oslo). Read-only audit; this file is the only thing written. Not committed.

Question from Laden: "how can we get rid of the cachy stamp lts and everything to replace with laden? is it
dependencies? ... i need the laden os to be a complete thing", then "lets make rolling dependencies a thing, the best
of what we need": base on Arch core/extra/multilib plus a curated, signed Laden repo on top.

## What was audited

- Build workdir: `build/release-1.0.5-redteam-20261211-142502/` (its `work/x86_64/airootfs` is the extracted rootfs,
  `out/PACKAGES-*.txt` is the 1,293-package list, `pkgcache/` the exact packages).
- The 1.0.4 release folder named in the brief no longer exists on ladenx (`build/release-1.0.4-*` is gone and no
  `laden-os-1.0.4*.iso` was found). 1.0.5 has the same package set apart from the persistent-USB work, so findings carry over.
  The 1.0.4 package list in git (`profile/laden-os-1.0-redteam/packages.x86_64`) has the same cachyos-* lines.
- Source: `rg -il cachy` over the repo (excluding `build/`, `repo/`, `third_party/`), the profile, `packages/`, `rebrand/`.
- Running system (ladenx): `fastfetch`, `/etc`, `pacman -Qi/-Sl`. `/boot` is root-only, so `limine.conf` was not read.
- Package origin per ISO package: matched name + version against the sync databases on ladenx (`pacman -Sl`).

## Headline findings

1. The kernel is already Laden. The ISO ships only `linux-laden` / `linux-laden-headers` 1:7.3.8-1
   (`uname -r` = `7.3.8-1-laden`, `/laden/boot/x86_64/vmlinuz-linux-laden`, `/proc/version` = `linux-laden@laden`).
   It is the CachyOS source compiled from `packages/linux-laden/PKGBUILD` and signed by Laden. No `linux-cachyos*`
   package is on the ISO. Syslinux, systemd-boot, os-release, lsb-release, issue and the boot menus are already clean.
   The ISO has no GRUB and no Plymouth package; Plymouth and Limine theming are applied on the installed system by hooks.
2. The "lts" with the Cachy stamp exists on ladenx only: `linux-cachyos-lts` 6.18.67-1 (+headers), kept as the fallback
   kernel (`BOOT_ORDER="*, *lts, *fallback, Snapshots"`, README of linux-laden, `install-linux-laden.sh`).
   It is not on the ISO, so a user of the ISO never sees it.
3. The real dependency on CachyOS is the package supply, not the kernel. Of 1,293 packages on the ISO:

   | origin | count |
   |---|---|
   | CachyOS repos (cachyos-v3 49, cachyos-core-v3 135, cachyos-extra-v3 650, cachyos 40) | about 874 |
   | Arch core/extra/multilib | about 354 |
   | laden (own) | 21 |
   | blackarch | 43 |

   Of the ~874 Cachy packages, only 9 do not exist in Arch at all (cachyos-ananicy-rules, cachyos-keyring,
   cachyos-mirrorlist, cachyos-v3-mirrorlist, cachyos-settings, chwd, ckbcomp, limine-entry-tool, mkinitcpio-openswap).
   The other ~865 are Arch packages rebuilt for x86-64-v3 (version `x.y-N.1`, arch `x86_64_v3`): glibc, gcc, mesa,
   systemd-adjacent libs, Qt, KDE Frameworks, ffmpeg, python, and so on. This is what carries the "Cachy" Packager
   field (881 `var/lib/pacman/local/*/desc` files say `CachyOS <admin@cachyos.org>`).
4. Policy problem, independent of looks. The CachyOS Repository Usage Policy (wiki.cachyos.org/policy/repository_policy,
   sections 6 and 7) defines redistribution as including packages obtained from the CachyOS repository in a
   distributed OS image, or shipping utilities or documents that enable their repo, and says redistribution in other
   distributions is "STRICTLY PROHIBITED". Laden's own `NOTICE` already says "do not point end-user pacman at CachyOS
   mirrors for a public distro release", yet the ISO's `/etc/pacman.conf` enables `[cachyos]`, `[cachyos-v3]`,
   `[cachyos-core-v3]`, `[cachyos-extra-v3]` and the ISO bundles ~874 of their binaries plus `cachyos-keyring` and
   the mirrorlists. The community forum reads the text more loosely (rebuilding from their source and hosting yourself is fine),
   but the written policy is strict. This is not legal advice; it is the main reason to do the work before wider promotion.
   Their Trademark Policy also asks forks to remove the CachyOS name and logo, while allowing "based on" statements and
   keeping CachyOS package names.
5. Hardware reach: all v3 rebuilds and linux-laden need an x86-64-v3 CPU (AVX2, BMI2). `laden-installer` already
   refuses older CPUs. This conflicts with the "same stick boots on another computer" goal of the persistent USB.
   Stock Arch generic packages run on every x86-64 machine.

## 1. Trace table

Visibility: **High** = a normal user sees it in the GUI or normal commands; **Med** = visible with `pacman`, config files or
a boot menu; **Low** = only found by grepping files or package metadata.

| # | Trace | Where / package | Why it is there | Visibility |
|---|---|---|---|---|
| 1 | Installer slide text "based on CachyOS and Arch Linux" | `packages/laden-calamares-config/files/branding/laden/show.qml:56` | Hand-written wording; conflicts with the "based on Arch Linux" rule | High (installer) |
| 2 | Gaming edition text "Proton-CachyOS" and packages `proton-cachyos-slr`, `wine-cachyos-opt` | `files/modules/laden-edition.conf:18,20`; `laden-gaming/PKGBUILD` optdepends; `metas/gen-metas.py` | Cachy-built Proton/Wine; no Arch equivalent in core/extra (AUR `proton-ge-custom`, Arch `wine`) | High (installer, Laden Apps) |
| 3 | `[cachyos]`, `[cachyos-v3]`, `[cachyos-core-v3]`, `[cachyos-extra-v3]` repos in the user's pacman.conf; `pacman -Syu` pulls from CachyOS | `profile/.../airootfs/etc/pacman.conf` (copied to installed systems by `target-prepare`) and build `pacman.conf` | Source of the 874 packages | Med (`pacman -Ss` shows `cachyos-extra-v3/...`) |
| 4 | Mirrorlists `cachyos-mirrorlist`, `cachyos-v3-mirrorlist` (+ `cachyos-v4-mirrorlist` copied by `shellprocess_initialize_pacman.conf`) | packages `cachyos-mirrorlist`, `cachyos-v3-mirrorlist`; `etc/pacman.d/` | Needed by 3 | Med |
| 5 | `etc/pacman.d/mirrorlist` first server is `https://archlinux.cachyos.org/repo/$repo/os/$arch` (an Arch mirror hosted by CachyOS) | ISO `etc/pacman.d/mirrorlist` (from `pacman-mirrorlist`/rate-mirrors step) | Mirror choice | Med; also a bandwidth/policy point |
| 6 | `cachyos-keyring`; `pacman-key --populate archlinux cachyos laden blackarch` | `packages.x86_64`; `etc/systemd/system/pacman-init.service`; `laden-calamares-config/files/lib/target-prepare:37`; `etc/calamares/scripts/create-pacman-keyring` | Needed to verify Cachy packages | Med |
| 7 | Package Packager field `CachyOS <admin@cachyos.org>`, `Installed From : cachyos*` | 881 local-db entries; `pacman -Qi` | Binaries are Cachy builds | Med (`pacman -Qi`) |
| 8 | `cachyos-settings` 1:1.4.9-1 and its files: `/usr/bin/cachyos-bugreport.sh`, `paste-cachyos`, `game-performance`, `eac-setup`, `dlss-swapper`, `/usr/lib/sysctl.d/70-cachyos-settings.conf`, `cachyos-iw-set-regdomain.*`, `cachyos-oomd-generator`, `/usr/share/icons/cachyos.svg`, `/etc/debuginfod/cachyos.urls` (points at debuginfod.cachyos.org), a GNOME login-screen gschema override | `packages.x86_64:36`; laden-desktop optdepends | CachyOS system tuning: zram, sysctl, udev IO schedulers, limits, audio PM, NetworkManager DNS, THP | Med (names show in `ls /usr/bin`, `systemctl`); icon already overridden by `laden-apply-branding` |
| 9 | `cachyos-ananicy-rules` (rules for ananicy-cpp) | pulled by cachyos-settings and `packages.x86_64` | Process priority rules | Low |
| 10 | `chwd` (CachyOS hardware detection) and its data dir `/var/lib/chwd/...` with cachy profile names; `/usr/lib/calamares/modules/chwd` | `packages.x86_64:chwd`; required by `laden-kernel-manager` | Dependency of the kernel manager; not used by Laden's own `target-hardware` | Low–Med |
| 11 | `limine-entry-tool` (CachyOS tool that writes Limine boot entries); `55-laden-limine-splash.hook` and `target-bootloader` already rename `CachyOS` to `Laden OS` | `packages.x86_64`; `files/lib/target-bootloader:24` | Boot entry generator for installed systems | Low (boot menu already says Laden OS) |
| 12 | `ckbcomp`, `mkinitcpio-openswap` | Required by `laden-calamares` (CachyOS Calamares fork) | Keyboard layout and hibernate-to-swap in the installer | Low |
| 13 | Calamares leftovers from the cachyos-calamares fork: `usr/share/calamares/branding/cachyos/branding.desc`, `etc/calamares/modules/*.conf` (pacstrap, netinstall.yaml, grubcfg, bootloader, plymouthcfg `cachyos-bootanimation`, unpackfs `vmlinuz-linux-cachyos`, shellprocess-before "Preparing your system for CachyOS", zfs `zpcachyos`, welcome `internetCheckUrl: cachyos.org`), `etc/calamares/scripts/*` (`cachyos-rate-mirrors`, `cachyos-snapper-support`, "Fresh CachyOS Installation") | package `laden-calamares` (rebuild of `CachyOS/cachyos-calamares` @199d715) | The active sequence in `settings.conf` uses only `laden-*` modules, so these files are inactive, but they ship | Low (only if someone opens the files); two active strings leak: `laden-welcome.conf` and `target-hardware` connectivity check to `https://cachyos.org` |
| 14 | Calamares binaries contain "cachy" strings (`netinstall`, `bootloader` module, `pacstrap/main.py`, `chwd/main.py`) | `laden-calamares` | Same fork | Low |
| 15 | `laden-update` / `laden-kernel-manager` / `laden-scheduler` are forks of cachy-update, cachyos-kernel-manager, scx-manager; `provides/conflicts/replaces=('cachy-update' ...)`, PKGBUILD URLs point to CachyOS GitHub, docs mention cachy-update | `packages/laden-*/PKGBUILD`, `laden-branding.patch` (200+ lines each), `/usr/share/doc/laden-update/README.md` | Forks; attribution is required by GPL | Low. Keep attribution; UI strings already patched |
| 16 | `NOTICE` says "Laden OS is based on CachyOS and Arch Linux" | `NOTICE` | Credits | Low-Med (public repo); wording differs from the "based on Arch Linux" rule |
| 17 | `linux-laden` PKGBUILD header and README credit CachyOS maintainers; source URL is CachyOS/linux release tarball; `update-from-cachyos.sh` downloads headers from `at.cachyos.org` | `packages/linux-laden/` | Source of the kernel; needed for GPL provenance | Low |
| 18 | Kernel fallback `linux-cachyos-lts` (+headers) on ladenx only; Limine entry `kernel-id=linux-cachyos-lts`; docs and meta lists mention it | ladenx `/boot/limine.conf` (not readable without root), `packages/install-linux-laden.sh`, `metas/gen-metas.py:21`, `laden-desktop` optdepends | Safe fallback kernel | **High on ladenx** (boot menu), none on ISO |
| 19 | Boot loader entries on ISO (syslinux, systemd-boot), os-release, lsb-release, /etc/issue, motd | ISO | Already Laden: `NAME="Laden OS"`, `ID=ladenos`, `ID_LIKE=arch`, `vmlinuz-linux-laden` | Clean |
| 20 | Plymouth, fastfetch logo | ladenx: theme `laden` active, fastfetch shows Laden OS logo and `7.3.3-1-laden`; ISO: plymouth not installed, `cachyos-bootanimation` only named in an inactive Calamares file | Already Laden | Clean on ladenx. **Not checked on a booted ISO:** the fastfetch config and logo the live user gets |
| 21 | Cachy-built toolchain strings: `gcc -v` / `x86_64-pc-linux-gnu-gcc` binaries contain "CachyOS" (version/pkgversion), `/usr/bin/inxi`, `fastfetch` binary, mariadb headers | CachyOS builds of gcc, inxi, fastfetch | Part of 874 | Low |
| 22 | Other ladenx-only traces (personal install, not on ISO): `/etc/os-release.cachyos-orig`, `/etc/fstab`, `/etc/limine-snapper-sync.conf`, `/etc/shellybuild.conf`, `cachyos-hooks`, `cachyos-snapper-support`, `cachyos-gaming-*`, `cachyos-rate-mirrors`, `python-cachy`, `proton-cachyos-*`, `wine-cachyos-opt` | `pacman -Qq` on ladenx | Original CachyOS install that became Laden | Med on ladenx; the Kingston "CachyOS" entries must stay untouched (standing rule) |
| 23 | Legacy copies in old profiles `profile/laden-os-0.2`, `laden-os-1.0` and old docs, grok-build prompts | repo | History | Low |

Not found: any GRUB menu text (Laden ISO uses Syslinux and systemd-boot; installed systems use Limine/systemd-boot/GRUB
by the installer choice, and `grubcfg.conf` is inactive), any `[cachyos*]` text in `os-release`, `lsb-release` or `/etc/issue`,
any `linux-cachyos*` package on the ISO, and any fastfetch or neofetch logo referencing Cachy in the repo.

## 2. Why each piece is there, and the replacement options

Options: (a) stock Arch package; (b) rebuild from PKGBUILD in git under a Laden name, signed and hosted in [laden];
(c) keep the Cachy binary, override only the branding.

Option (c) is not recommended: it keeps the dependency, the policy exposure and the Packager field. It only hides the
problem.

### 2.1 The big block: ~865 Arch packages rebuilt for x86-64-v3 by CachyOS

- Why: performance (AVX2/BMI2 code, `-O3` in some cases) and the CachyOS repo habit of publishing `x86_64_v3` builds.
- (a) Stock Arch generic builds. Effort: low. Gains: zero third-party dependency, works on every x86-64 PC (needed for the
  portable USB), true rolling from Arch with Arch's own security timing, no policy issue. Cost: a few percent in some
  workloads that lack runtime CPU dispatch (ffmpeg, x264/x265, dav1d, zstd, openssl, numpy, Mesa and Chromium already
  dispatch at runtime, so they lose little). Arch has no official v3 yet (RFC 0002 is accepted; Arch staff said in
  Sept 2026 it is still being worked on after `buildbtw`).
- (b) Laden-built v3 subset. Effort: medium; ongoing: every time Arch bumps a soname the v3 package must be rebuilt in lockstep or
  users get a broken partial upgrade (the reason CachyOS runs a large build farm). Only worthwhile for a short list of hot-path
  packages with few reverse dependencies.
- ALHP (unofficial Arch v3 rebuild repo, documented in the Arch wiki) is another ready-made source, but it is again a third-party
  dependency with the same "not Laden" problem and its own redistribution terms (not checked here). Not recommended for the ISO.
- Recommendation: (a) for everything; (b) later for a short list (section 4, tier 2).

### 2.2 The nine Cachy-only packages

| Package | Why | Decision | How |
|---|---|---|---|
| `cachyos-keyring`, `cachyos-mirrorlist`, `cachyos-v3-mirrorlist` | Needed to use the Cachy repos | **Drop** | Gone once repos are removed |
| `cachyos-settings` | Tuning bundle (zram, sysctl, udev, limits, oomd, NM DNS, THP, audio PM, regdomain) plus helper scripts | **Carry as `laden-settings`** (fork, option b) | Fork from `CachyOS/CachyOS-Settings` (license listed GPL-1.0-only in the package: check file headers before publishing), rename units and scripts, drop `paste-cachyos`, `cachyos-bugreport.sh`, `dlss-swapper`, the debuginfod URL file and the GNOME gschema. Keep `game-performance` (rename or leave generic). It depends on `cachyos-ananicy-rules`. Alternative: drop and ship only a small `laden-tuning` of the 10 settings you actually want |
| `cachyos-ananicy-rules` | Priority rules for ananicy-cpp (ananicy-cpp itself is in Arch extra) | **Carry as `laden-ananicy-rules`** (fork, GPL) or drop with `ananicy-cpp` | Small, data only |
| `chwd` | Hardware profile detection; only reason it is installed is `laden-kernel-manager` depends on it | **Drop** | Remove the dependency in `laden-kernel-manager/PKGBUILD` (the manager only needs it for a kernel-from-profile helper; Laden's `target-hardware` handles drivers) |
| `limine-entry-tool` | Writes Limine entries and keeps them in sync with kernels | **Carry** (rebuild from its GitHub source, keep the name; it is not a CachyOS-branded name) | ladenx actually has `limine-mkinitcpio-hook` installed (it provides/replaces); pick one and keep it in [laden] |
| `ckbcomp`, `mkinitcpio-openswap` | Calamares dependencies | **Carry** unchanged (tiny, scripts) | Or drop the dependency in `laden-calamares` if the keyboard step and hibernate are not needed |

### 2.3 Kernel

- Current state: option (b) is already done and live. `packages/linux-laden` = CachyOS `linux-cachyos` PKGBUILD processed by
  `laden-ize.py`, same sources, patches, config, clang ThinLTO, 1000 Hz, EEVDF + sched_ext, x86-64-v3 (Rust enabled).
  `update-from-cachyos.sh` rebases to the newest CachyOS commit; `check-new-cachyos-kernel` reports new versions
  (exit 10). Build is about 1 hour on the Predator at 16 jobs. The Cachy AutoFDO/Propeller profiles are not
  reproduced (README).
- Licensing: GPL-2.0-only. You must offer the corresponding source. The PKGBUILD, config and patch files are in git. Host
  the exact source tarball hash or a `.src.tar.zst` next to each published binary (see section 4, source offer).
  Credit lines in the PKGBUILD header are required.
- Naming: "linux-laden" is a Laden name. Trademark policy 3.1 allows CachyOS package names for community packages
  built from their sources, so no change is needed to stay within it, but the Laden name is cleaner.
- Fallback kernel options:
  - (a) stock Arch `linux-lts` (6.18.67-1 in core now): zero build cost, Arch security updates, no Cachy name, works with DKMS NVIDIA.
    Recommended.
  - (b) `linux-laden-lts` from the CachyOS lts PKGBUILD: adds another ~1 h build per release, one more thing to keep in step.
  - `linux-zen` (7.3.8.zen1-1 in extra): not an LTS; skip unless Laden wants a second tuned kernel.
- On ladenx, replace `linux-cachyos-lts` with `linux-lts` as a separate, explicit step (never `pacman -Rns`; leave the Kingston entries and ESP alone).

### 2.4 Gaming extras (Proton-CachyOS, Wine-CachyOS)

- Why: Cachy builds of Proton/Wine with patches, on top of Steam.
- Options: (a) drop; use Steam's own Proton, Arch `wine`, and AUR `proton-ge-custom-bin` (user-chosen, not in the image);
  (b) rebuild from CachyOS's `proton-cachyos` and `wine-cachyos` PKGBUILDs: heavy builds (multi-GB, many hours, big
  maintenance); (c) keep as optional installs from [laden] only if rebuilt.
- Recommendation: (a) for the standard images; list Proton-GE as a Laden Apps choice. Revisit (b) only if Laden wants it as a
  headline feature.

### 2.5 Calamares

- `laden-calamares` is a rebuild of the CachyOS fork; the Laden sequence is already its own, so the Cachy modules are dead weight.
- Options: (a) stock Arch has no `calamares` in core/extra (it is AUR); (b) keep the fork in git and strip the dead modules in
  the PKGBUILD (`rm` the cachyos conf/scripts/branding, apply a patch): small and clean. Recommended: (b). Keep GPL attribution in
  `NOTICE`/`copyright`.

### 2.6 BlackArch (not Cachy, but the same kind of dependency)

43 packages come from the third-party `[blackarch]` repo and keyring. Same completeness argument. Options: keep as an opt-in repo
(documented, off by default), or rebuild the needed 43 from the BlackArch PKGBUILDs into a [laden-pentest] set. Decision for Laden.

## 3. Target model: Laden rolling repo

```
[laden]      curated Laden builds, signed with the Laden key        (top of pacman.conf)
[core]       Arch
[extra]      Arch
[multilib]   Arch
[blackarch]  optional, off by default (decision)
```

- Rolling: everything from Arch moves with Arch. Laden builds only what Arch does not provide, or what it deliberately tunes.
- Rule for [laden]: only carry a package if (1) it is Laden's own software or branding, or (2) there is a measured benefit, or (3) it is
  Cachy-only functionality Laden wants. Everything else comes from Arch.
- Partial-upgrade safety: Laden packages that link against Arch libraries (`laden-calamares`, `laden-kernel-manager`, `laden-scheduler`,
  `laden-update`) must be rebuilt when their libs change soname. The rebuild job (below) runs `checkupdates`/`pacman -Si` against
  Arch and flags those, then rebuilds. Kernel, branding, settings and metas do not have this issue.
- Optional second tier: `[laden-v3]` for a short list of v3 rebuilds (pacman supports `Architecture = x86_64 x86_64_v3`). Off by
  default and only enabled by `laden-installer`/`laden-update` when the CPU reports AVX2; the plain `[laden]` repo stays generic so a
  USB stick boots anywhere.

## 4. Recommended plan (ranked)

Estimates are working time, not wall-clock for builds. Dates are not committed to.

| Rank | Step | Effort | Notes |
|---|---|---|---|
| 1 | Text purge in Laden-owned files: `show.qml:56` to "based on Arch Linux", Gaming description, `internetCheckUrl` and `target-hardware` check URL to `archlinux.org`/`laden.no`, `NOTICE` wording stays factual ("derived in part from CachyOS"), mirrorlist first server, remove `cachyos` from `pacman-key --populate` after step 3 | 0.5 day | No dependency changes, safe to ship in 1.0.5 |
| 2 | Add `packages/` PKGBUILD folders for the Cachy-only pieces (`laden-settings`, `laden-ananicy-rules`, `limine-entry-tool`, `ckbcomp`, `mkinitcpio-openswap`) and strip dead Calamares modules; drop the `chwd` dependency from `laden-kernel-manager` | 2 days | Build and sign on ladenx into [laden] |
| 3 | Switch the image to Arch-only + [laden]: new `pacman.conf` (ISO and installed), drop `cachyos-*` packages from `packages.x86_64`, `laden-calamares-config` and `target-prepare`; rebuild ISO; run the full release harness (BIOS + UEFI, install test, credential scan) | 1 day + 1 day testing | This is the step that removes the Cachy dependency and the Packager field. ISO size and boot RAM shift slightly; compare. Also lifts the v3 requirement for the live ISO if the kernel is the only v3 piece left (decision 2) |
| 4 | Rolling/upstream automation (below) | 2–3 days | Includes the weekly "what changed upstream" report |
| 5 | Fallback kernel `linux-lts` (stock) in the image and installer; ladenx migration to it | 0.5 day | ladenx change needs Laden's explicit yes |
| 6 | Migration package for existing installs (ladenx and anyone on 1.0.x): `laden-repo-migrate` that rewrites pacman.conf and tells the user to run one full `pacman -Syuu` | 1 day | Never `-Sy` alone. Version suffixes `-1.1` vs `-1` mean pacman will not downgrade unless `-Suu` is used |
| 7 | Optional [laden-v3] hot-path set (about 20–40 packages: mesa, ffmpeg, x264/x265, dav1d, zstd, openssl, python, sqlite, qt6-base) | 3–5 days setup, then ongoing | Only if measurements justify it. Needs lockstep rebuilds |
| 8 | Optional: carry Proton/Wine/BlackArch sets | days to weeks | See 2.4 and 2.6 |

### How updates keep flowing (git + scripts)

Keep everything in the repo (public source, so GPL source offers are easy):

```
packages/<name>/PKGBUILD, patches/, config, upstream.conf     # tracked in git
packages/<name>/upstream.conf                                 # kind=arch|cachyos|github|aur, ref, last built version
scripts/laden-pkg-check      # one run: for each upstream.conf compare upstream version vs what [laden] has
scripts/laden-pkg-rebase     # per package: fetch upstream PKGBUILD, apply Laden patch series / laden-ize.py, updpkgsums
scripts/laden-pkg-build      # clean chroot build (devtools `pkgctl build` or `makechrootpkg`), `makepkg --sign`, source tarball
scripts/laden-repo-stage     # repo-add --sign into repo/x86_64 (staging), verify signatures, list diff vs published
scripts/laden-repo-publish   # rsync to laden.no/repo/x86_64 after Laden approves, with dry-run and a rollback copy
```

- Reuse what exists: `check-new-cachyos-kernel`, `update-from-cachyos.sh`, `laden-ize.py`, `build-repo.sh`, `publish-local-repo.sh`.
- Upstream sources: for Arch-derived packages use official git (`pkgctl repo clone` or
  `gitlab.archlinux.org/archlinux/packaging/packages/<pkg>`); for CachyOS-derived ones use their GitHub PKGBUILD at a pinned commit
  (`UPSTREAM_COMMIT`, as the kernel does now); for fork packages (`laden-update`, scheduler, kernel-manager) track the GitHub release tag.
- Trigger: a systemd user timer on ladenx (daily) runs `laden-pkg-check`. It writes a report and, when something is new, opens the
  build as a low-priority unit (the kernel recipe in the linux-laden README: `systemd-run --user ... Nice=19 IOSchedulingClass=idle`).
  The Kali VPS (2 CPU, 8 GB) is too small for the kernel (ThinLTO needs a lot of RAM); it can host small package builds or just the
  check job. GitHub Actions free runners are also too slow and memory-limited for the kernel; they could run the check job only.
- Signing: stays on ladenx (key `BE87AF39CC3C4610DEA910EC106B6FC0D1FF397F`). No key or token goes to the server or to CI. CI/VPS only
  report; ladenx signs.
- Publishing: stage first, then Laden approves, then publish through the established ladenx → box → laden.no route with sha256 checks at
  each hop and a rollback script, as for ISO releases. Never auto-publish.
- Source offer (GPL): publish `.src.tar.zst` for each binary package under `laden.no/repo/src/` (makepkg `--source` with `SRCPKGDEST`), and keep
  the PKGBUILD tree in git. Note in `NOTICE`.
- Release gating: the ISO build script takes packages only from [laden] + Arch; the scanner and release harness stay as they are,
  with a new check that fails the build if any `cachyos` repo section or package appears (add to `tests/test_profile_hygiene.py`).

## 5. Keep or drop, piece by piece

| Piece | Verdict |
|---|---|
| `linux-laden` (+headers) | **Carry**. Already done. Add the automation |
| Fallback kernel | **Stock `linux-lts`**, drop `linux-cachyos-lts` |
| v3 rebuilds of ~865 Arch packages | **Drop** (use stock Arch). Optional short [laden-v3] list later |
| `cachyos-settings` | **Carry as `laden-settings`** (curated; drop helper scripts and CachyOS names) |
| `cachyos-ananicy-rules` | **Carry as `laden-ananicy-rules`**, or drop with ananicy-cpp |
| `chwd` | **Drop** (remove from `laden-kernel-manager` dependencies) |
| `limine-entry-tool` | **Carry** |
| `ckbcomp`, `mkinitcpio-openswap` | **Carry** (tiny) or drop the Calamares dependency |
| `cachyos-keyring`, mirrorlists, `[cachyos*]` repos | **Drop** |
| Calamares fork | **Carry**, strip dead Cachy modules, keep attribution |
| `laden-update`, `laden-kernel-manager`, `laden-scheduler` | **Carry** (already forks) |
| Proton-CachyOS, Wine-CachyOS | **Drop** from images (stock Wine, Steam Proton, Proton-GE as user choice) |
| `cachyos-hooks`, `cachyos-snapper-support`, `cachyos-rate-mirrors`, gaming-meta, `python-cachy` | **Drop** on ladenx (not on the ISO); replace with `rate-mirrors`, `snapper`, `laden-gaming` |
| BlackArch repo | **Decision** (see below) |

## 6. Tradeoffs in short

- Build time: kernel ~1 h each release (already automated in README form); ordinary Laden packages minutes; a v3 hot-path set is the only
  place builds grow, and each Arch soname change makes it rebuild.
- Security updates: stock Arch packages arrive as soon as Arch publishes them (better than Cachy's delayed v3 rebuilds). Laden-built
  kernel must be rebuilt on every CachyOS/kernel.org release and CVE; automation and a daily check cover this. The stock `linux-lts`
  fallback gets Arch's updates for free.
- Licensing: kernel GPL-2.0-only; Calamares, kernel-manager, scheduler, update are GPL-3.0-or-later; offer source for every
  binary published in [laden], keep credits. The CachyOS trademark policy lets Laden say "based on" truthfully; Laden's own wording
  rule is "based on Arch Linux" in UI. Bundling CachyOS repo packages in the ISO is what the CachyOS Repository Usage Policy forbids.
- Hardware reach: stock Arch packages remove the CPU restriction (the live USB boots on any x86-64 machine). `linux-laden`
  stays v3-only unless Laden also builds a generic variant (see decision 2).

## 7. Open decisions for Laden

1. **Performance vs independence.** Keep CachyOS-grade kernel performance under the Laden name (`linux-laden`, current) and stock
   Arch for everything else, or go fully stock Arch kernel (`linux` or `linux-zen`)? Recommended: keep `linux-laden`.
2. **v3 or generic?** Is "Laden OS needs a 2013+ CPU" acceptable, or must the live/persistent USB run on any x86-64 machine?
   If any machine: ship a generic kernel too (a second `linux-laden` variant with `GENERIC` instead of `GENERIC_V3`, about 1 more
   hour per release) or fall back to `linux-lts` on old CPUs.
3. **Fallback kernel:** stock `linux-lts` (recommended) or `linux-laden-lts` built from Cachy's LTS PKGBUILD.
4. **Cachy-only extras to keep:** the tuning in `cachyos-settings` (renamed to `laden-settings`), ananicy rules, and
   `limine-entry-tool`. Which of the zram, sysctl, I/O scheduler and audio-PM tweaks does Laden want by default?
5. **Gaming edition:** drop Proton-CachyOS and Wine-CachyOS from the image, or commit to building them?
6. **BlackArch:** keep as an opt-in third-party repo, or mirror and rebuild the needed 43 packages in [laden]?
7. **Credit wording:** "based on Arch Linux" in the UI and a factual "contains code from CachyOS" in `NOTICE`/credits (recommended), or
   keep the "based on CachyOS and Arch Linux" line.
8. **Build place and approval gate:** ladenx daily timer with manual publish approval (recommended), or also a second builder.
9. **Existing installs:** let `laden-update` migrate ladenx and 1.0.x users automatically (one `pacman -Syuu`), or only new installs?
   ladenx changes (removing `cachyos-*`, `linux-cachyos-lts`) need Laden's explicit yes and must not touch the Kingston entries.
10. **Publishing timing:** do 1.0.5 with only the text purge (rank 1), or hold the release until rank 3 is done.

## 8. Things not verified

- `/boot/limine.conf` on ladenx (root only) and the exact boot menu texts for the LTS entry.
- The live user's fastfetch config and logo on a booted ISO.
- Whether the 1.0.4 ISO differs from 1.0.5 beyond the version and persistent-USB work; the 1.0.4 build folder is gone.
- CachyOS-Settings file-level licenses (the package says GPL-1.0-only) before forking.
- Legal reading of the Repository Usage Policy; ALHP terms; Arch's v3 schedule (no official date).

## Note for future kernel rebuilds: pahole (2026-12-11)

linux-laden and linux-laden-generic PKGBUILDs still have `makedepends+=('pahole>=1:1.32-2')`
on the LTO path (the `--lang_exclude` fix for merged LTO compile units, needed for BTF).
Only CachyOS ships pahole 1:1.32-2; Arch extra has 1:1.32-1. A kernel rebuild in the
clean Arch-only chroot (scripts/laden-pkg-build) will therefore fail at dependency
resolution until one of these is done: package a Laden pahole with that fix in [laden],
wait for Arch to ship it, or drop the version and check that BTF still generates.
The run-time `depends` on it was removed from the headers packages (1:7.3.8-2 are repacks
of -1 with only that dependency dropped: scripts/laden-repack-headers-7.3.8-2); nvidia DKMS
built for all three kernels with Arch's pahole during the 1.0.5 ISO build.
