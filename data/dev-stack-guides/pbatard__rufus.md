# Rufus

Writes an ISO file to a USB stick so a PC can boot from it. Windows only. It is one
`.exe`: nothing to install, and it needs no internet to write a file you already have.

## Which file

- `rufus-<version>.exe`: the normal one, for 64-bit Windows.
- `rufus-<version>p.exe`: the same program under the "portable" name. It keeps its
  settings in a `rufus.ini` file beside it. Handy on a USB stick of tools.
- `rufus-<version>_arm64.exe`: for Windows on ARM.

There is no Linux or macOS version. On those, use Ventoy (Linux), balenaEtcher or `dd`.

## Write an ISO

This erases the USB stick. Unplug other USB drives first so you cannot pick the wrong one.

- Start Rufus. Windows asks for permission to change the computer: say yes.
- **Device**: choose the stick. Check its size.
- Press **SELECT** and pick the ISO file (copied from the Ark).
- Press **START**.
- For many Linux ISOs Rufus asks how to write: **ISO Image mode** (the default) or
  **DD Image mode**. Try ISO mode first. If the stick then does not boot, write it again
  in DD mode, which copies the image byte for byte.
- Wait for **READY**, close Rufus, and eject the stick.

By default Rufus lists removable drives only (USB hard drives appear if that option is
switched on). It is not for a PC's built-in disks.

## First steps offline

- SystemRescue: its makers say to use partition scheme **MBR**, target system
  **BIOS or UEFI**, file system **FAT32**, and ISO mode.
- Clonezilla live: select the ISO and press START.
- Memtest86+: unzip `mt86plus_<version>_x86_64.iso.zip` first, select `memtest.iso`.
  If Rufus asks, choose DD Image mode: this image must be written byte for byte.
- A Windows 7 PC needs Rufus 3.22, which the Ark does not hold.

Then boot the PC from the stick: the boot menu key is often F12, F10 or Esc.
