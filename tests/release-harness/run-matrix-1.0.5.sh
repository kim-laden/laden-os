#!/bin/bash
# SPDX-License-Identifier: MIT
# 1.0.5 release matrix (QEMU only, file-backed images): credential scan; install tests
# BIOS/UEFI x host CPU/Nehalem (Nehalem boots the "older PCs without AVX2" entry);
# persistent USB tests on one 16 GB sparse image; Install-entry boots & installs.
#   run-matrix-1.0.5.sh ISO OUTDIR
set -uo pipefail
ISO=$(readlink -f "$1"); OUT=$(readlink -f "$2"); H=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"; S=$OUT/summary.txt; : >"$S"
note() { echo "[$(date +%T)] $*" | tee -a "$S"; }
note "ISO $ISO $(stat -c %s "$ISO") bytes sha256 $(sha256sum "$ISO" | cut -d' ' -f1)"
( bash "$H/credential-scan.sh" "$ISO" >"$OUT/credential-scan.txt" 2>&1; echo "exit $?" >>"$OUT/credential-scan.txt" ) &
scanpid=$!
CLEANUP_DISK=1 bash "$H/run-vm-tests.sh" "$OUT/vm-bios-host" bios "$ISO" install >"$OUT/vm-bios-host.log" 2>&1 &
p1=$!
CLEANUP_DISK=1 bash "$H/run-vm-tests.sh" "$OUT/vm-uefi-host" uefi "$ISO" install >"$OUT/vm-uefi-host.log" 2>&1 &
p2=$!
wait $p1 $p2 2>/dev/null; note "host-CPU install runs finished"
LADEN_VM_CPU=Nehalem GENERIC=1 CLEANUP_DISK=1 bash "$H/run-vm-tests.sh" "$OUT/vm-bios-nehalem" bios "$ISO" install >"$OUT/vm-bios-nehalem.log" 2>&1 &
p3=$!
LADEN_VM_CPU=Nehalem GENERIC=1 CLEANUP_DISK=1 bash "$H/run-vm-tests.sh" "$OUT/vm-uefi-nehalem" uefi "$ISO" install >"$OUT/vm-uefi-nehalem.log" 2>&1 &
p4=$!
wait $p3 $p4 2>/dev/null; note "Nehalem install runs finished"
STICK_SIZE=16G MAKE_IN_VM=1 NEHALEM=1 CLEANUP_DISK=1 bash "$H/run-usb-tests.sh" "$OUT/usb16" "$ISO" >"$OUT/usb16.log" 2>&1
note "usb16 run finished"
INSTALL_ENTRY=1 CLEANUP_DISK=1 bash "$H/run-vm-tests.sh" "$OUT/vm-bios-installentry" bios "$ISO" install >"$OUT/vm-bios-installentry.log" 2>&1 &
p5=$!
INSTALL_ENTRY=1 CLEANUP_DISK=1 bash "$H/run-vm-tests.sh" "$OUT/vm-uefi-installentry" uefi "$ISO" install >"$OUT/vm-uefi-installentry.log" 2>&1 &
p6=$!
wait $p5 $p6 $scanpid 2>/dev/null
for d in vm-bios-host vm-uefi-host vm-bios-nehalem vm-uefi-nehalem vm-bios-installentry vm-uefi-installentry; do
  for f in checks-live checks-installed checks-firstboot-tune; do
    [[ -f $OUT/$d/$f.txt ]] && note "$d $f: $(grep -c ^PASS "$OUT/$d/$f.txt") PASS, $(grep -c ^FAIL "$OUT/$d/$f.txt") FAIL"
  done
done
[[ -f $OUT/usb16/results.txt ]] && note "usb16: $(grep -c ^PASS "$OUT/usb16/results.txt") PASS, $(grep -c ^FAIL "$OUT/usb16/results.txt") FAIL"
note "credential scan: $(tail -n 3 "$OUT/credential-scan.txt" | tr '
' ' ')"
note "matrix done"
