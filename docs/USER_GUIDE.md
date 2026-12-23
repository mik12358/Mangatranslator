# Mangatranslator user guide

Everything the app does, step by step. For an overview, see the [README](../README.md) or the [website](https://mik12358.github.io/Mangatranslator/).

## Requirements

- macOS 27 or later on Apple silicon.
- [Ollama](https://ollama.com). Start it with **Start Ollama** in the app, or open Ollama.app.
- An Ollama model. The default is `gemma4:12b-it-qat` (about 7 GB), which suits a Mac with 16 GB of memory. If you also use Ollama for something else, avoid having two large models loaded at the same time: the app shows the models in memory and can unload them. It can also download the model with its **Download** button, which shows a progress bar and can be cancelled.

## Installing a release

Download the zip from [Releases](https://github.com/mik12358/Mangatranslator/releases), unzip it and move `Mangatranslator.app` to Applications. The app is not notarized, so macOS blocks it the first time. Open it once, then go to System Settings › Privacy & Security and click **Open Anyway**. Alternatively, run `xattr -dr com.apple.quarantine /Applications/Mangatranslator.app`.

## Translating a book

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

## Translating with an external LLM

Any large AI model that accepts and writes text files will do. A model that sees the whole book keeps names and voices consistent.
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

## Interrupted books

Each finished page is kept. Translating the same book again with the same settings continues where it stopped; **Start Over** in the context menu discards the kept pages.

## Output

CBZ, PDF or both (Settings › Output).

## Correcting a translation by hand

When a book has finished, click a balloon in the translated page of the preview, type the correction and click **Save** (or **Keep Original**). The page is lettered again and the CBZ or PDF is rewritten. Corrections are kept per book and are used again whenever the same book is translated or a reply is applied.
- Finished books can be corrected until the app quits.
- To correct a book in a later session, click **Save for Later Corrections** in the preview. Saved books are listed in **Translate › Saved Books** (⌥⌘O), where they can be opened again or deleted. Saving keeps a copy of the translated pages, about as large as the CBZ.

## Words to keep

Translate › Words to Keep (⌥⌘K). One list, used for every book, of sounds, names, honorifics and other words that must not be translated.
- A balloon made only of a listed word follows its switch: left as it is, or translated even if the app takes it for a sound.
- Kept names, honorifics and other words are also left unchanged inside sentences: the local model and the external LLM are told so.
- **Find in Selected Books** reads the books' balloons and suggests sounds, honorifics and recurring names. When Ollama is running, the local model makes the first selection; you check it and decide. Your own choices are never changed by a later search.

## Activity logs

Each book run is logged to `~/Library/Logs/Mangatranslator/`. Open them with Translate › Show Logs.

## Comparing models

Translate › Compare Models… Choose a book, a page and two models. The page is read once and translated by each model in turn; the first model is unloaded before the second runs. The window shows both pages, a line-by-line table, the times, and a **Use as Default** button.

## Which model is best?

It depends on the books, the languages and the Mac, so finding the best model is up to you. The default is a reasonable start on a Mac with 16 GB; try others from Ollama with Compare Models on a few pages of your own books before translating a whole series.

## Settings

In Settings (⌘,) you can change the Ollama address and auto-start, the model, the font, all caps, page size, JPEG quality, the samples folder and more.

## Updates

From version 1.1.0, the app asks GitHub once a day whether a new version has been released. If there is one, a notice appears at the top of the window:
- **Download…** opens the release page in the browser. Nothing is downloaded or installed by itself: quit the app, then replace it as described in [Installing a release](#installing-a-release).
- **Skip** hides that version until a newer one comes out; **✕** hides the notice for now.

Use **Mangatranslator › Check for Updates…** to check at any time. To stop the daily check, turn off "Check for new versions once a day" in Settings. The check only reads the latest version number: nothing about your books is sent.

## Troubleshooting

**The app does not open, with error -47.** An earlier copy is still running or being replaced. Run `killall Mangatranslator` in Terminal, move the app to the Trash, unzip it again and retry.

**The app shows an old Ollama version, or a model you have is missing.** Two Ollama servers may be running on the same port, for example Ollama.app and an old LaunchAgent. The app warns about this in the Ollama panel. To see them, run `sudo lsof -nP -iTCP:11434 -sTCP:LISTEN` in Terminal, and keep only one.

## Limitations

- It works best on balloons with a plain background (white or a flat colour). Text over artwork is covered line by line and lettered with an outline: it is readable, but not as clean as hand retouching.
- Hand-drawn sound effects are not recognised as text and stay in English.
- Vision reads the all-caps lettering of English manga well, but very stylised fonts can produce errors. The model is told to correct obvious OCR mistakes.
- A page usually takes a few seconds; translation is the slow part.
