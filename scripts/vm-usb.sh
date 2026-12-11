#!/bin/bash
# SPDX-License-Identifier: MIT
# QEMU/KVM VM that boots a Laden OS USB stick IMAGE (raw file) attached as USB storage
# (-device usb-storage, removable). File-backed only; never a host block device.
#   vm-usb.sh DIR bios|uefi STICK.img                 boot the stick
#   vm-usb.sh DIR bios|uefi cd ISO [BLANK.img]        boot the ISO as CD, optional blank USB stick
#                                                     and a virtio "system" disk (DIR/disk.qcow2)
# Control it with scripts/vmctl.py DIR ...
set -euo pipefail
DIR=$1 FW=$2 A=$3; B=${4:-}; C=${5:-}
mkdir -p "$DIR"
chk() { local f; f=$(readlink -f "$1"); [[ -f $f && ! -b $f && $f != /dev/* ]] || { echo "$1 must be a regular file" >&2; exit 2; }; echo "$f"; }
fw=()
if [[ $FW == uefi ]]; then
  [[ -f $DIR/vars.fd ]] || cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "$DIR/vars.fd"
  fw=(-drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd -drive if=pflash,format=raw,file="$DIR/vars.fd")
fi
media=(); mode=usb
if [[ $A == cd ]]; then
  mode=cd; ISO=$(chk "$B")
  media=(-drive file="$ISO",media=cdrom,readonly=on,if=none,id=cd0 -device ide-cd,drive=cd0,bootindex=0)
  [[ -f $DIR/disk.qcow2 ]] || qemu-img create -q -f qcow2 "$DIR/disk.qcow2" 40G
  media+=(-drive file="$DIR/disk.qcow2",if=none,id=d0,format=qcow2 -device virtio-blk-pci,drive=d0)
  if [[ -n $C ]]; then STICK=$(chk "$C"); media+=(-drive file="$STICK",if=none,id=u0,format=raw -device usb-storage,bus=xhci.0,drive=u0,removable=on); fi
else
  STICK=$(chk "$A")
  media=(-drive file="$STICK",if=none,id=u0,format=raw -device usb-storage,bus=xhci.0,drive=u0,removable=on,bootindex=0)
fi
rm -f "$DIR"/{qmp,serial,mon}.sock
exec nice -n 19 ionice -c3 qemu-system-x86_64 -machine q35,accel=kvm,vmport=off -cpu "${LADEN_VM_CPU:-host}" -m 6144 -smp 4 \
  -device qemu-xhci,id=xhci -device usb-tablet,bus=xhci.0 "${media[@]}" \
  -nic user,model=virtio-net-pci -vga virtio -display none \
  -chardev socket,id=s0,path="$DIR/serial.sock",server=on,wait=off,logfile="$DIR/serial-$mode.log",logappend=on -serial chardev:s0 \
  -qmp unix:"$DIR/qmp.sock",server,nowait -monitor unix:"$DIR/mon.sock",server,nowait \
  -name "laden-vm-$(basename "$DIR")" "${fw[@]}"
