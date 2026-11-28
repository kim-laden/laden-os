#!/bin/bash
# SPDX-License-Identifier: MIT
# Credential scan for a Laden OS 1.0.x ISO: extract the squashfs (rootless) to
# build/scan-root, run scripts/scan-secrets.py, accept only findings listed in
# scan-allowlist-1.0.txt, and check the image for host or service secrets.
# Never writes a block device. Usage: credential-scan.sh ISO
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); HERE=$(cd "$(dirname "$0")" && pwd)
ISO=$(readlink -f "$1")
[[ -f $ISO && ! -b $ISO && $ISO != /dev/* ]] || { echo "ISO must be a regular file" >&2; exit 2; }
UNSQ=$ROOT/build/host-tools/usr/bin/unsquashfs; SCAN=$ROOT/build/scan-root; STAGE=$ROOT/build/scan-stage
findmnt -R "$SCAN" >/dev/null 2>&1 && { echo "something is mounted on $SCAN" >&2; exit 2; }
[[ -d $SCAN || -d $STAGE ]] && unshare --map-auto --map-root-user rm -rf -- "$SCAN" "$STAGE"
mkdir -p "$STAGE"
xorriso -osirrox on -indev "$ISO" -extract /laden/x86_64/airootfs.sfs "$STAGE/airootfs.sfs" >/dev/null 2>&1
"$UNSQ" -q -d "$SCAN" -no-xattrs "$STAGE/airootfs.sfs" >/dev/null
find "$SCAN" -type f ! -perm -u=r -exec chmod u+r {} +
echo "ISO: $ISO"; echo "sha256: $(sha256sum "$ISO" | cut -d' ' -f1)"; echo "scanned: $(date -Is)"
fail=0; bad() { echo "FAIL: $*"; fail=1; }
raw=$(python3 "$ROOT/scripts/scan-secrets.py" "$SCAN")
echo "scan-secrets.py: $(grep -c . <<<"$raw") line(s)"
while IFS= read -r line; do
  case "$line" in ''|clean\ *|*' finding(s)') continue ;; esac
  rule=${line%% *}; rel=${line#* }; rel=${rel#"$SCAN"/}; ok=0
  while read -r arule glob; do
    [[ -z $arule || $arule == \#* ]] && continue
    # shellcheck disable=SC2053
    [[ $rule == "$arule" && $rel == $glob ]] && { ok=1; break; }
  done <"$HERE/scan-allowlist-1.0.txt"
  if ((ok)); then echo "reviewed upstream test material: $rule $rel"; else bad "unexpected finding: $rule $rel"; fi
done <<<"$raw"
[[ $(tr -d '[:space:]' <"$SCAN/etc/machine-id") == uninitialized ]] || bad "machine-id is not 'uninitialized'"
[[ -e $SCAN/home/laden ]] && bad "home/laden in image"
[[ -n $(ls -A "$SCAN/home" 2>/dev/null) ]] && bad "home is not empty: $(ls "$SCAN/home")"
[[ -n $(ls -A "$SCAN/root/.ssh" 2>/dev/null) ]] && bad "root/.ssh is not empty"   # an empty dir is created by the base image
for p in root/.gnupg root/.bash_history root/.config/gh etc/sudoers.d/10-laden-dev etc/ssh/sshd_config.d/99-laden-dev.conf var/lib/laden-os/service-identity.key; do
  [[ -e $SCAN/$p ]] && bad "$p present"
done
compgen -G "$SCAN/etc/ssh/ssh_host_*key" >/dev/null && bad "SSH host keys baked in"
[[ -n $(find "$SCAN" -name 'private-keys-v1.d' -o -name 'secring.gpg' -o -name 'id_ed25519' -o -name 'id_rsa' 2>/dev/null) ]] && bad "GnuPG/SSH private key store in image"
[[ -n $(ls -A "$SCAN/etc/pacman.d/gnupg" 2>/dev/null) ]] && bad "pacman keyring baked in (must be generated at boot)"
grep -q CacheDir "$SCAN/etc/pacman.conf" && bad "live pacman.conf has CacheDir"
grep -rqs 'BE87AF39CC3C4610DEA910EC106B6FC0D1FF397F' "$SCAN/usr/share/pacman/keyrings/laden-trusted" || bad "laden public key not in keyring package"
hp=$(grep -R -l '/home/laden' "$SCAN/etc" "$SCAN/usr/lib/laden-installer" "$SCAN/usr/lib/laden" 2>/dev/null)
[[ -n $hp ]] && bad "host path /home/laden in: $hp"
if ((fail)); then echo "RESULT: credential scan FAILED"; exit 1; fi
echo "RESULT: clean (only reviewed upstream test material)"
