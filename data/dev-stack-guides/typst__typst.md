# typst

Typesets documents. You write plain text with a little markup in a `.typ` file, and
typst lays out the pages and writes a PDF: reports, letters, papers, books. It does
the job LaTeX does, as one small program that starts at once.

## Install

- Linux: `typst-x86_64-unknown-linux-musl.tar.xz` (or `typst-aarch64-unknown-linux-musl`).
- macOS: `typst-aarch64-apple-darwin.tar.xz`.
- Windows: `typst-x86_64-pc-windows-msvc.zip`. Unpack it; `typst.exe` is inside.
- `typst-documentation.pdf` is the whole manual, to read offline.

```
tar xJf typst-x86_64-unknown-linux-musl.tar.xz
sudo cp typst-*/typst /usr/local/bin/
typst --version
```

## First steps offline

Save this as `hello.typ`:

```
= My report

Some *bold* text, and a list:
- one
- two

$ a^2 + b^2 = c^2 $
```

```
typst compile hello.typ      # writes hello.pdf
typst watch hello.typ        # writes it again each time you save
typst fonts                  # lists the fonts it can use
```

Notes in Markdown? Install **pandoc** from its own card on this page:
`pandoc notes.md -o notes.pdf --pdf-engine=typst`

## Fonts

The fonts for a plain document are built into the program (Libertinus Serif, New
Computer Modern, DejaVu Sans Mono), so the first PDF needs nothing else. typst also
uses the fonts installed on the computer. For any other font, put its `.ttf` or
`.otf` files in a folder and add `--font-path <folder>`.

## Not offline yet: @preview packages

A package or template from Typst Universe is used with a line like `#import "@preview/name:1.0.0"`.
typst downloads that package the first time, and so does `typst init @preview/...`.
The Ark does not mirror these packages yet, so with no internet that step fails.

- A document with no `@preview` line always works.
- To bring a package over: compile the document once on a machine with internet, then
  copy typst's package folder to the same place on the offline machine. On Linux it is
  `~/.cache/typst/packages` (under `$XDG_CACHE_HOME` instead, when that is set), on
  macOS `~/Library/Caches/typst/packages`, on Windows `%LOCALAPPDATA%\typst\packages`.
  Or copy it anywhere and add `--package-cache-path <folder>`.
