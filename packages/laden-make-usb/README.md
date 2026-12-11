# laden-make-usb

Makes a Laden OS stick (32 or 64 GB) that boots like the normal ISO and keeps your
files, settings and installed apps in an encrypted partition.

    sudo laden-make-usb laden-os-1.0.5-redteam-x86_64.iso /dev/sdX            # new stick, erases it
    sudo laden-make-usb --update laden-os-1.0.6-redteam-x86_64.iso /dev/sdX   # new release, keeps your storage

From the repo without installing: `sudo bash packages/laden-make-usb/laden-make-usb ISO /dev/sdX`.

* Refuses non-removable disks, disks that hold the running system, and mounted sticks.
* Shows model and size and wants you to type `ERASE sdX` (or `UPDATE sdX`).
* Layout: the ISO (BIOS + UEFI boot) in the first 10 GiB (`--iso-space`), then a LUKS2
  partition `LADEN_PERSIST` with ext4 `LADEN_COW` inside, to the end of the stick.
  Because the ISO area is fixed, `--update` rewrites only that area and puts partition 3
  back in the table with the same start and size; the encrypted data is never touched.
* Boot menu: "Laden OS (persistent)" asks for the password (US keyboard layout).
  Enter without a password, a wrong password three times, or a stick without the
  partition starts the normal live system (nothing saved).
* What persists: everything written in the live system (home folder, settings, apps
  installed with pacman/flatpak) is stored as an overlay on top of the ISO's system in
  `persistent_laden/x86_64` on the encrypted partition.
* Limits: kernel and boot files come from the ISO, so kernel/base updates do not stick
  (`pacman -Syu` in the persistent session is not supported); a new release is
  `--update` with the new ISO. After an update, packages you installed yourself stay,
  but if they depend on library versions that changed in the new ISO they may need
  reinstalling.
* The password is never stored or logged. If you forget it, the stored files are lost.
