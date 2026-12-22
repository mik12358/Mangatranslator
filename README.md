# Mangatranslator

A macOS app that translates manga PDFs between languages (English into Italian by default), entirely on your Mac and for free, and saves the result as CBZ files ready for [Komga](https://komga.org).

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
- An Ollama model. The default is `gemma4:12b-it-qat` (about 7 GB), which suits a Mac with 16 GB of memory. If you also use Ollama for something else, avoid having two large models loaded at the same time: the app shows the models in memory and can unload them. It can also download the model with its **Download** button, which shows a progress bar and can be cancelled.

## Installing a release

Download the zip from [Releases](https://github.com/mik12358/Mangatranslator/releases), unzip it and move `Mangatranslator.app` to Applications. The app is not notarized, so macOS blocks it the first time. Open it once, then go to System Settings › Privacy & Security and click **Open Anyway**. Alternatively, run `xattr -dr com.apple.quarantine /Applications/Mangatranslator.app`.

## Building

Building needs Xcode 27 (CI uses Xcode 27.3).

```bash
git clone https://github.com/mik12358/Mangatranslator.git
cd Mangatranslator
./scripts/build-app.sh
open build
```

The script creates `build/Mangatranslator.app`, signed ad hoc (no Developer ID).

To try it without building the bundle, run `swift run Mangatranslator`.

Every push is built on GitHub: CI compiles the app with Xcode 27.3 and runs the tests. For pushes to `main` it also attaches a zip of the app to the run.

## Using the app

1. **Ollama.** Click **Start Ollama** when you need it: the app does not start it by itself, unless you turn on automatic start in Settings. The Ollama panel has **Start Ollama** and **Stop Ollama** buttons, the model menu, and the models loaded in memory with an **Unload** button.
2. **Choose the languages.** Use the From and To menus. The source languages are those that Apple Vision can read on your Mac. Japanese, Chinese and Korean are experimental, because original manga are often lettered vertically: try a sample first.
3. **Add books.** Drop PDFs, or folders that contain them, onto the window. Adding starts nothing. The list, with each book's pages and state, is kept when you quit and comes back the next time.
4. **Choose the library folder.** Usually this is a folder of your Komga library, which can be an SMB or NFS share mounted on the Mac. If you choose nothing, each CBZ is saved next to its PDF.
5. **Choose the pages.** Each book can be set to all pages, a page range, or a sample (5%, 10%, 25% or a custom percentage of pages spread through the book). Use the menu on the book's row or the context menu, which also works on several selected books.
6. **Translate.** Click **Translate Selected** or **Translate All**.
   - **Progress:** the panel shows the book, the page, the current stage and the time left.
   - **Activity:** the panel lists what happened, including pages without text, retried replies and balloons left in English.
   - **Preview:** shows the translated pages next to the originals. Browse them with ◀ ▶, the arrow keys or the page strip, during the translation and afterwards; **Review** on a book's row opens its pages.
   - **Balloons:** point at a balloon to see the text that was read and its translation. Sounds (grunts, sighs, laughs such as "AUHH…") are left as they are and outlined in purple; this can be turned off in Settings.
   - **Gauges:** RAM, CPU and GPU gauges show how hard the Mac is working.
7. **Komga.** Scan the library.

Partial translations (page ranges and samples) go to the samples folder (default `~/Documents/Mangatranslator Samples`) and are named after the model, for example `Vol 01 [ITA sample 10% gemma4-12b-it-qat].cbz`. They never go to the library.

Books that are already translated are skipped; you can change this in Settings. Each CBZ is written to a temporary file and renamed only when it is complete, so an interrupted run never leaves a half-written file in the library.

**Translating with an external LLM** (for example Claude). A large model that sees the whole book keeps names and voices consistent.
1. Choose **Export for External LLM…** from a book's context menu. The app reads the text and writes a Markdown file with instructions, an optional glossary, and every balloon with an ID such as `[p012-b03]` and a length hint. Only the text leaves the Mac, never the images.
2. Give the file to the LLM. The request asks it for a downloadable Markdown reply with:
   - a header line naming the book;
   - a Notes section (characters, forms of address, chosen terms);
   - the translation.

   The request also gives rules for consistent agreement, tenses and forms of address. Long books can be split into parts; give all the parts in the same conversation.
3. **Import the reply.** Drop the reply file on the window, use **File › Import Translation…** (⌘I), or **Import…** on the book's row.
   - This works days later too, after quitting the app: the app recognises the book among all those exported on this Mac (from the reply's first line, its file name or its balloon IDs) and adds it back to the list if needed.
   - **Translate › Exports** (⇧⌘E) lists the exported books, the lines received so far, and has **Show Files**, **Import…**, **Add to List** and **Delete**.
   - Lines without a valid ID are ignored, and the app reports how many balloons it found.
   - If the LLM splits its reply into several files, import or drop them all, together or one at a time: they are added up. While balloons are missing, the app asks whether to wait for the rest or apply now, and the book's row shows how many were received.
   - Missing balloons are translated with the local model; this can be turned off in Settings.
   - The reply's notes are saved for the series (the folder of the PDF) and added to the next volume's export.

**Interrupted books.** Each finished page is kept. Translating the same book again with the same settings continues where it stopped; **Start Over** in the context menu discards the kept pages.

**Output.** CBZ, PDF or both (Settings › Output).

**Correcting a translation by hand.** When a book has finished, click a balloon in the translated page of the preview, type the correction and click **Save** (or **Keep Original**). The page is lettered again and the CBZ or PDF is rewritten. Corrections are kept per book and are used again whenever the same book is translated or a reply is applied.
- Finished books can be corrected until the app quits.
- To correct a book in a later session, click **Save for Later Corrections** in the preview. Saved books are listed in **Translate › Saved Books**, where they can be opened again or deleted. Saving keeps a copy of the translated pages, about as large as the CBZ.

**Words to keep** (Translate › Words to Keep). One list, used for every book, of sounds, names, honorifics and other words that must not be translated.
- A balloon made only of a listed word follows its switch: left as it is, or translated even if the app takes it for a sound.
- Kept names, honorifics and other words are also left unchanged inside sentences: the local model and the external LLM are told so.
- **Find in Selected Books** reads the books' balloons and suggests sounds, honorifics and recurring names. When Ollama is running, the local model makes the first selection; you check it and decide. Your own choices are never changed by a later search.

**Activity logs.** Each book run is logged to `~/Library/Logs/Mangatranslator/`. Open them with Translate › Show Logs.

**Compare Models** (Translate › Compare Models…). Choose a book, a page and two models. The page is read once and translated by each model in turn; the first model is unloaded before the second runs. The window shows both pages, a line-by-line table, the times, and a **Use as Default** button.

**Which model is best?** It depends on the books, the languages and the Mac, so finding the best model is up to you. The default is a reasonable start on a Mac with 16 GB; try others from Ollama with Compare Models on a few pages of your own books before translating a whole series.

In Settings (⌘,) you can change the Ollama address and auto-start, the model, the font, all caps, page size, JPEG quality, the samples folder and more.

## Troubleshooting

**The app shows an old Ollama version, or a model you have is missing.** Two Ollama servers may be running on the same port, for example Ollama.app and an old LaunchAgent. The app warns about this in the Ollama panel. To see them, run `sudo lsof -nP -iTCP:11434 -sTCP:LISTEN` in Terminal, and keep only one.

## Limitations

- It works best on balloons with a plain background (white or a flat colour). Text over artwork is covered line by line and lettered with an outline: it is readable, but not as clean as hand retouching.
- Hand-drawn sound effects are not recognised as text and stay in English.
- Vision reads the all-caps lettering of English manga well, but very stylised fonts can produce errors. The model is told to correct obvious OCR mistakes.
- A page usually takes a few seconds; translation is the slow part.

## Project layout

- `Sources/MangaCore`: portable code (CBZ writer, line grouping, prompt building and parsing, Ollama client). It builds and is tested on Linux too.
- `Sources/MangaCore` also holds the time estimates, page stages, log lines and page selection (all pages, range, sample).
- `Sources/Mangatranslator`: the app (PDFKit, Vision, CoreText, SwiftUI).
- `Tests/MangaCoreTests`: tests for the core.
