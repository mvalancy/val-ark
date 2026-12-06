# croc

Sends files from one computer to another. The sender gets a short code phrase, the
receiver enters it, and the transfer is encrypted end to end. No accounts, no shared folders.

Normally the two sides meet through a public relay on the internet. Offline, run your own
relay on the LAN and point both sides at it.

## Install

- Linux: `croc_v<version>_Linux-64bit.tar.gz` (or `Linux-ARM64`).
- macOS: `croc_v<version>_macOS-ARM64.tar.gz`.
- Windows: `croc_v<version>_Windows-64bit.zip`.

```
tar xzf croc_v*_Linux-64bit.tar.gz croc
sudo mv croc /usr/local/bin/
croc --version
```

## Run a relay on the LAN

On one machine that stays on:

```
croc relay
```

It listens on TCP ports 9009 to 9013. Leave it running.

The Ark can be that machine: add `croc` to `VALARK_SERVICES` in its `.env` (see the Community
guide), and `scripts/services/croc.sh creds` on the Ark prints its address and relay password.
Then give croc that password on both sides: `CROC_PASS=<password>` before `croc` on Linux and
macOS (it stays out of `ps`), or `--pass <password>` after `--relay` on Windows.

## First steps offline

Send, pointing at your relay:

```
croc --relay <relay address>:9009 send bigfile.iso
```

croc prints a code phrase. Receive on the other machine, naming the same relay. On Linux and
macOS the code goes in the `CROC_SECRET` environment variable: current croc (11.x) refuses a
code typed on the command line there, even though the sender prints it that way.

```
CROC_SECRET='<code phrase>' croc --relay <relay address>:9009
```

On Windows: `croc --relay <relay address>:9009 <code phrase>`.

Folders work the same way: `croc --relay <relay address>:9009 send myfolder/`

Both sides must name the same relay, and the receiver must be able to reach it on the
ports above.
