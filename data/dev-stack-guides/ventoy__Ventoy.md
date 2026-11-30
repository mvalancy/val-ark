# Ventoy

Turns a USB stick into a boot menu. Install Ventoy on the stick once, then just copy ISO
files onto it; at boot you pick which one to start. One stick can carry every installer
and rescue system the Ark holds.

## Make the stick

This erases the USB stick. Check twice that you picked the right drive.

Windows: unpack `ventoy-<version>-windows.zip`, run `Ventoy2Disk.exe`, choose the stick, press **Install**.

Linux: plug the stick in and find its device name with `lsblk` (for example `/dev/sdb`:
the whole disk, not a partition such as `/dev/sdb1`). The size and the model tell you
which line is the stick.

```
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINT
tar xzf ventoy-*-linux.tar.gz
cd ventoy-*/
sudo sh Ventoy2Disk.sh -i /dev/sdX
```

The script takes any disk you name, the computer's own included. It asks twice before
erasing: read the device name it shows. `-i` stops if the stick already has Ventoy on it.
The same package holds the tools for ARM64 Linux, and the script picks them itself (not
tried here). `sudo bash VentoyWeb.sh` in the same
folder gives a point-and-click page instead: open `http://127.0.0.1:24680` in a browser
on that computer.

There is no macOS installer. `ventoy-<version>-livecd.iso` is a small boot disc that can
install Ventoy from any PC.

## First steps offline

- The stick now shows up as a normal drive named `Ventoy`. Copy `.iso` files onto it, in
  any folders you like.
- Boot a PC from the stick (the boot menu key is often F12, F10 or Esc) and choose an ISO.
- To add or remove systems later, just copy or delete files. No need to reinstall.
- Update Ventoy on a stick without losing its files: `sudo sh Ventoy2Disk.sh -u /dev/sdX`.

## A rescue stick

The Ark keeps rescue systems in its `installers/rescue/` folder. Copy these onto the stick:

- `systemrescue-<version>-amd64.iso`: a repair system (ddrescue, testdisk, gparted, smartctl).
- `clonezilla-live-<version>-amd64.iso`: copy a whole disk to an image file, and back.
- `memtest.iso`: the RAM tester. Unzip `mt86plus_<version>_x86_64.iso.zip` to get it.

Any other ISO from the Ark's OS installers can sit beside them. If one image will not
start from the Ventoy menu, write that image to a stick of its own (Rufus, balenaEtcher
or `dd`).

If a PC refuses to boot the stick, Secure Boot is the usual reason. On its first boot on
such a PC Ventoy shows a blue key screen, once per PC. The steps are usually: **Enroll key
from disk**, then `VTOYEFI`, then `ENROLL_THIS_KEY_IN_MOKMANAGER.cer`, then **Continue**,
**Yes**, **Reboot**. Or switch Secure Boot off in the PC's setup. On a Windows PC with
BitLocker that can bring up the recovery-key prompt: have the recovery key first.
