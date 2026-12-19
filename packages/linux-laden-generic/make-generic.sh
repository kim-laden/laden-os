#!/usr/bin/env bash
# Generate linux-laden-generic/PKGBUILD from ../linux-laden/PKGBUILD.
# Same Laden-ized CachyOS source, patches and config; only the CPU level
# (x86-64 v1: any 64-bit PC, no AVX2 needed) and the package name change.
# uname -r: <ver>-<rel>-laden-generic. Re-run after every linux-laden update.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); src=$here/../linux-laden
sed -e 's/^_pkgsuffix=laden$/_pkgsuffix=laden-generic/' \
    -e 's/^pkgbase=linux-laden$/pkgbase=linux-laden-generic/' \
    -e 's/^: "${_processor_opt:=GENERIC_V3}"/: "${_processor_opt:=GENERIC_V1}"/' \
    -e "s/^pkgdesc='Laden OS kernel: \(.*\), x86-64-v3, built from CachyOS sources'/pkgdesc='Laden OS kernel, generic x86-64 (any 64-bit CPU): \1, built from CachyOS sources'/" \
    "$src/PKGBUILD" > "$here/PKGBUILD"
for k in pkgbase=linux-laden-generic _pkgsuffix=laden-generic '_processor_opt:=GENERIC_V1' 'generic x86-64'; do
  grep -q -- "$k" "$here/PKGBUILD" || { echo "make-generic: '$k' not applied (upstream PKGBUILD moved?)" >&2; exit 1; }
done
cp "$src/config" "$src/dkms-clang.patch" "$here/"
cp "$src/UPSTREAM_COMMIT" "$here/"
echo "linux-laden-generic PKGBUILD regenerated from linux-laden"
