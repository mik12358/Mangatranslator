# Mangatranslator

A macOS app that translates manga PDFs from English into Italian, entirely on your Mac and for free, and saves the result as CBZ files ready for [Komga](https://komga.org).

For each page:

1. **PDFKit** renders the page as an image (2400 px on the long side, adjustable).
2. **Apple Vision** reads the English text, line by line.
3. Nearby lines are grouped into speech balloons and sent to **Ollama** one page at a time, together with the previous page's lines so the dialogue stays consistent.
4. The English text is covered with the balloon's background colour, and the Italian text is lettered in its place with CoreText at the largest size that fits.
5. The pages are saved as `Title [ITA].cbz`, with a `ComicInfo.xml` that tells Komga the book is in Italian and, optionally, that it reads right to left.

No data leaves the Mac.

## Requirements

- macOS 27 or later on Apple silicon.
- [Ollama](https://ollama.com). If it is not running, the app starts it.
- An Ollama model. The default is `qwen3:8b` (about 5 GB), which suits a Mac with 16 GB of memory. If you also use Ollama for something else, avoid having two large models loaded at the same time. The app can download the model with its **Download** button.

## Building

Building needs Xcode 27 (CI uses Xcode 27.3).

```bash
git clone https://github.com/mik12358/Mangatranslator.git
cd Mangatranslator
./scripts/build-app.sh
open build
```

The script creates `build/Mangatranslator.app`, signed ad hoc (no Developer ID). The first time, open it with Control-click → **Open**.

To try it without building the bundle, run `swift run Mangatranslator`.

Every push is built on GitHub: CI compiles the app with Xcode 27.3 and runs the tests. For pushes to `main` it also attaches a zip of the app to the run.

## Using the app

1. Drop PDFs, or folders that contain them, onto the window.
2. Choose the destination folder. Usually this is a folder of your Komga library, which can be an SMB or NFS share mounted on the Mac. If you choose nothing, each CBZ is saved next to its PDF.
3. Click **Translate**. The right-hand pane shows the last page, original and translated.
4. In Komga, scan the library.

Books that are already translated are skipped; you can change this in Settings. Each CBZ is written to a temporary file and renamed only when it is complete, so an interrupted run never leaves a half-written file in the library.

In Settings (⌘,) you can change the font, all caps, page size, JPEG quality, the Ollama address and the model.

## Limitations

- It works best on balloons with a plain background (white or a flat colour). Text over artwork is covered line by line and lettered with an outline: it is readable, but not as clean as hand retouching.
- Hand-drawn sound effects are not recognised as text and stay in English.
- Vision reads the all-caps lettering of English manga well, but very stylised fonts can produce errors. The model is told to correct obvious OCR mistakes.
- A page usually takes a few seconds; translation is the slow part.

## Project layout

- `Sources/MangaCore`: portable code (CBZ writer, line grouping, prompt building and parsing, Ollama client). It builds and is tested on Linux too.
- `Sources/Mangatranslator`: the app (PDFKit, Vision, CoreText, SwiftUI).
- `Tests/MangaCoreTests`: tests for the core.
