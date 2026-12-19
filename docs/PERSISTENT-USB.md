# Laden OS persistent USB stick (since 1.0.5)

A 32 or 64 GB stick that boots Laden OS like the normal ISO and keeps your files,
settings and installed apps in an encrypted partition, so the same stick gives you the
same desktop on another PC.

## Make a stick

    sudo laden-make-usb laden-os-1.0.5-redteam-x86_64.iso /dev/sdX

(from the repo: `sudo bash packages/laden-make-usb/laden-make-usb ISO /dev/sdX`)

* Find the stick with `lsblk -o NAME,SIZE,TRAN,MODEL` (TRAN `usb`). Give the whole
  stick (`/dev/sdb`), not a partition. Unmount it first (eject in Dolphin, keep it plugged in).
* It refuses disks that are not removable/USB, disks that hold the running system and
  mounted sticks; it shows model and size and wants `ERASE sdX` typed.
* Then it asks for the storage password twice. The boot prompt uses the US keyboard
  layout, so letters and digits are safest.

## Boot

Choose **Laden OS 1.0.5 (persistent)** in the boot menu (BIOS: 2nd entry, UEFI: 3rd)
and type the password. Enter without a password (cancel), a wrong password three times
or a stick without the partition starts the normal live system, with a message; nothing
is saved in that case. The normal entries are unchanged.

## How it works

* Layout: partitions 1-2 are the ISO exactly as `dd` would write it (BIOS and UEFI
  boot), in a fixed 10 GiB area. Partition 3 fills the rest: LUKS2 (label
  `LADEN_PERSIST`, argon2id) with ext4 (`LADEN_COW`) inside.
* The ISO's initramfs has a small hook (`laden_persist`, after `archiso`). With
  `laden_persist=LADEN_PERSIST` on the kernel command line it finds the partition,
  asks for the password, opens it as `/dev/mapper/laden-persist` and hands it to
  archiso as `cow_device`. archiso then keeps the overlay's upper layer in
  `persistent_laden/x86_64` on that partition instead of in RAM.
* Everything the live system writes (home folder, settings, `/etc`, packages installed
  with pacman or Flatpak) lands in that layer and is encrypted on the stick.
* The password is only read at the prompt and piped to cryptsetup; it is never stored.

## Update to a new release

    sudo laden-make-usb --update laden-os-1.0.6-redteam-x86_64.iso /dev/sdX

Rewrites only the 10 GiB ISO area and puts partition 3 back in the table with the same
start and size; the encrypted partition is not touched. `cow_directory` is fixed
(`persistent_laden`), so the new release finds the same data.

## Limits

* Kernel, initramfs and boot files always come from the ISO: kernel/base updates do not
  stick, and `pacman -Syu` in the persistent session is not supported (it can mix new
  packages with the old ISO kernel). Get a new release with `--update` instead.
* After `--update`, files and settings stay. Packages you installed yourself stay too,
  but files from the old release that you changed shadow the new release's versions,
  and self-installed packages may need reinstalling if their libraries changed.
* The pacman keyring is rebuilt at every boot (tmpfs), as on the normal live system.
* Pull the stick only after shutdown has finished; ext4 journals, but unwritten data
  can be lost.
* Forgotten password = lost data. There is no recovery key.
