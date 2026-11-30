# arduino-cli

Compiles Arduino sketches and uploads them to a board, from the command line. It does
what the Arduino IDE does, as one program with no window.

Alone it cannot build anything. For each family of boards it needs a **core**: the board
files and the compiler for that chip. It downloads cores from the internet, and
the Ark does not mirror them yet (see "Cores" below). To write a ready-made `.bin`
file to an ESP32 you need no core at all: use the **esptool** card.

## Install

- Linux: `arduino-cli_<version>_Linux_64bit.tar.gz` (or `Linux_ARM64`).
- macOS: `arduino-cli_<version>_macOS_ARM64.tar.gz`.
- Windows: `arduino-cli_<version>_Windows_64bit.msi` (an installer), or the `.zip`, which
  holds `arduino-cli.exe`.

```
tar xzf arduino-cli_*_Linux_64bit.tar.gz arduino-cli
sudo mv arduino-cli /usr/local/bin/
arduino-cli version
```

## First steps offline (on a machine that has a core)

```
arduino-cli core list                  # the cores this machine has
arduino-cli board list                 # the boards plugged in, and their ports
arduino-cli sketch new Blink           # makes Blink/Blink.ino, an empty sketch
arduino-cli compile --fqbn arduino:avr:uno Blink
arduino-cli upload -p /dev/ttyACM0 --fqbn arduino:avr:uno Blink
```

`--fqbn` names the board (here an Arduino Uno); `arduino-cli board listall` shows the
names your cores know. `-p` is the port from `board list` (`COM3` on Windows). On Linux,
"permission denied" on the port means your user is not in the `dialout` group:
`sudo usermod -a -G dialout $USER`, then log out and in (on Arch-family systems the
group is `uucp`).

## Cores: not mirrored yet

`arduino-cli core install arduino:avr` reads a list of cores (`package_index.json`) and
then downloads the core and its compiler. The Ark does not hold those files yet (issue
#382), so with no internet that command fails. Until it does, carry them over:

- On a machine with internet: `arduino-cli core update-index`, then
  `arduino-cli core install arduino:avr` (and any other core you need).
- Copy its data folder to the same place on the offline machine: `~/.arduino15` on
  Linux, `~/Library/Arduino15` on macOS, `%LOCALAPPDATA%\Arduino15` on Windows.
- Both machines must have the same system and CPU type: the compilers in that folder
  are programs built for one kind of machine.
- Check on the offline machine with `arduino-cli core list`.

Libraries live in the sketchbook folder (`~/Arduino` on Linux, `Documents/Arduino` on
macOS and Windows). Copy that too if your sketches use any.

## How a mirror would plug in

Nothing to do today; this is for when the files exist. Both settings go in
`arduino-cli.yaml` (`arduino-cli config init` writes it and prints where).

- `board_manager.additional_urls` takes a `file:///...` path or a LAN address of a
  package index, not only an internet one.
- `directories.downloads` (default: `staging` inside the data folder) is where
  downloaded archives are kept. An archive already there, with the right checksum, is
  not downloaded again.
