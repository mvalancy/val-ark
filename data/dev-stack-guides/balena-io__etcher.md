# balenaEtcher

Writes an image file (`.iso`, `.img`, also zipped) to a USB stick or SD card, and reads
it back to check it. It has three buttons and hides your computer's own disks, so it is
hard to wipe the wrong drive. Windows, macOS and Linux (x86_64).

## Install

Windows: run `balenaEtcher-<version>.Setup.exe`, or unpack `balenaEtcher-win32-x64-<version>.zip`.

macOS (Apple Silicon): open `balenaEtcher-<version>-arm64.dmg` and drag the app to Applications.

Linux x86_64, Debian or Ubuntu:

```
sudo apt install ./balena-etcher_*_amd64.deb
```

`apt` wants the package's dependencies: with no internet, point it at the Ark's offline
APT sets, or unpack `balenaEtcher-linux-x64-<version>.zip` and run the program inside.
Fedora and others: `sudo yum localinstall balena-etcher-*.x86_64.rpm`.

There is no Linux ARM64 build. On an ARM64 Linux box use Raspberry Pi Imager or `dd`.

## First steps offline

This erases the USB stick.

- **Flash from file**: pick the ISO or image (copied from the Ark).
- **Select target**: tick the stick. Check its size.
- **Flash!** Wait for the write and the check to finish, then unplug the stick.

Etcher copies the image byte for byte, like `dd`. That is right for SystemRescue,
Clonezilla live, Memtest86+ (`memtest.iso`, after unzipping) and Linux installer ISOs.
It warns about Windows installer ISOs, which need Rufus or Ventoy instead.

On macOS, if the stick does not show up, erase it once in Disk Utility, then try again.
