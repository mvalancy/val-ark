# esptool

Writes firmware to Espressif chips (the ESP32 family and ESP8266) over a USB cable, and
reads it back. If you have the firmware as a `.bin` file, this one program is all you
need: no compiler, no board core, no internet.

## Install

- Linux: `esptool-v<version>-linux-amd64.tar.gz` (or `-linux-aarch64`).
- macOS: `esptool-v<version>-macos-arm64.tar.gz`.
- Windows: `esptool-v<version>-windows-amd64.zip`. Unpack it; `esptool.exe` is in the
  folder inside.

```
tar xzf esptool-v*-linux-amd64.tar.gz
sudo cp esptool-linux-amd64/esptool /usr/local/bin/
esptool version
```

It takes a moment to start. The same folder holds `espefuse` and `espsecure` (chip
security settings; leave them alone unless you know you need them).

## First steps offline

Plug the board in, then:

```
esptool flash-id                                   # finds the board, names the chip
esptool read-flash 0 ALL backup.bin                # optional: keep what is on it now
esptool --port /dev/ttyUSB0 write-flash 0x0 firmware.bin
```

- `0x0` is the address for firmware that comes as **one** merged file (often called a
  "factory" image). Firmware in several files has an address for each, given by the
  project that built it: `esptool write-flash <address> <file> <address> <file> ...`
- Without `--port`, esptool tries every serial port until it finds an Espressif chip.
  Ports look like `/dev/ttyUSB0` or `/dev/ttyACM0` on Linux, `/dev/cu.usbserial-...` on
  macOS, `COM3` on Windows.
- `--baud 460800` (before the command name) is faster than the default 115200.
- `esptool erase-flash` wipes the whole chip.
- Older instructions say `esptool.py write_flash`. Here it is `esptool write-flash`:
  no `.py`, and `-` where there was `_`.

## If it does not connect

- Linux, "permission denied" on the port: `sudo usermod -a -G dialout $USER`, then log
  out and in.
- Stuck at "Connecting...": hold the board's BOOT button, press and let go of EN
  (reset), then let go of BOOT, and try again.
- Windows and macOS may need a driver for the board's USB-serial chip before a port
  shows up. That driver is not in this folder.

## From Python

`esptool-<version>.tar.gz`, on the second esptool card, is the source package for
`pip`. pip must also find esptool's other packages (pyserial, cryptography and more),
so on a machine with nothing installed, use the ready-to-run build above.

## Other boards

esptool is for Espressif chips only. Arduino AVR boards, RP2040 and others are uploaded
with **arduino-cli** (its own card), which needs a core for the board first.
