# pandoc

Turns a document in one format into another: Markdown, HTML, Word (.docx), EPUB, LaTeX
and dozens more, in either direction. Write your notes as plain text, then make a web
page, a Word file, an e-book or a PDF from them. It is one program and it works with
no internet.

## Install

- Linux: `pandoc-<version>-linux-amd64.tar.gz` (or `-linux-arm64`).
- macOS: `pandoc-<version>-arm64-macOS.pkg` (an installer), or the `.zip` to unpack by hand.
- Windows: `pandoc-<version>-windows-x86_64.msi` (an installer), or the `.zip`, which
  holds `pandoc.exe` and the manual (`MANUAL.html`).

```
tar xzf pandoc-*-linux-amd64.tar.gz
sudo cp pandoc-*/bin/pandoc /usr/local/bin/
pandoc --version
```

## First steps offline

```
pandoc notes.md -o notes.docx
pandoc notes.md -s -o notes.html
pandoc notes.md -o notes.epub
pandoc report.docx -o report.md
```

pandoc reads the formats from the file names. `-s` makes a complete page, not a
fragment. To see everything it can read and write:

```
pandoc --list-input-formats
pandoc --list-output-formats
```

## Make a PDF

pandoc does not write PDFs alone: it hands the pages to a second program. Install
**typst** from its own card on this page, then name it:

```
pandoc notes.md -o notes.pdf --pdf-engine=typst
```

Without `--pdf-engine`, pandoc looks for LaTeX (`pdflatex`), which is large and is not
in this folder.

## What still reaches for the internet

- A picture given as a web address in your notes: pandoc tries to fetch it. Keep
  pictures as files next to the notes.
- `--mathjax` and `--katex` make web pages that load their maths script from the
  internet. Use `--mathml`: the browser draws the maths itself.

Everything else here runs on the machine alone. To make one HTML file you can copy
anywhere, add `--embed-resources -s` (pictures must already be local files).
