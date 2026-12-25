# Mangatranslator user guide

Everything the app does, step by step. For an overview, see the [README](../README.md) or the [website](https://mik12358.github.io/Mangatranslator/).

## Requirements

- macOS 27 or later on Apple silicon.
- [Ollama](https://ollama.com). Start it with **Start Ollama** in the app, or open Ollama.app.
- An Ollama model. The default is `gemma4:12b-it-qat` (about 7 GB), which suits a Mac with 16 GB of memory. If you also use Ollama for something else, avoid having two large models loaded at the same time: the app shows the models in memory and can unload them. It can also download the model with **Download Model**, which shows a progress bar and can be cancelled.

## Installing a release

Download the zip from [Releases](https://github.com/mik12358/Mangatranslator/releases), unzip it and move `Mangatranslator.app` to Applications. The app is not notarized, so macOS blocks it the first time. Open it once, then go to System Settings › Privacy & Security and click **Open Anyway**. Alternatively, run `xattr -dr com.apple.quarantine /Applications/Mangatranslator.app`.

## The window

- **Left:** your books, with their cover and state, and below them the **Tools**: External LLM, Words to Keep, Saved Books and Compare Models.
- **Middle:** the pages, original and translated side by side, with thumbnails below. Before the first page is ready, the cover of the selected book.
- **Right:** the options: pages, languages, folder, Ollama and model, and how hard the Mac is working. The button at the top right (⌥⌘I) hides them.
- **Top right:** the main button. It always shows the next useful step: **Add Books**, **Start Ollama**, **Download Model**, **Translate … Books**, or **Stop** during a run.
- **Bottom:** one line that says what is going on, the progress and the time left. **Activity** opens the list of everything that happened, with the warnings.

## Translating a book

1. **Add books.** Drop PDFs, or folders that contain them, onto the window, or click **+**. Adding starts nothing. The list, with each book's pages and state, is kept when you quit and comes back the next time.
2. **Choose the languages**, From and To, in the options. The source languages are those that Apple Vision can read on your Mac. Japanese, Chinese and Korean are experimental, because original manga are often lettered vertically: try a sample first.
3. **Choose where to save.** Usually this is a folder of your Komga library, which can be an SMB or NFS share mounted on the Mac. If you choose nothing, each CBZ is saved next to its PDF.
4. **Choose the pages.** A book can be set to all pages, a page range, or a sample (5%, 10%, 25% or a custom percentage of pages spread through the book). **Pages** in the options applies to the selected books, or to all of them when none is selected.
5. **Click the main button.** If Ollama is off, it says **Start Ollama**: the app does not start it by itself, unless you turn on automatic start in Settings. If the model is missing, it says **Download Model**. Then it translates every book not translated yet, or the selected ones when you select two or more.
   - **One book only:** select it and click **Translate Only This Book** in the options, or double-click it.
   - **Pages:** the preview follows the translation. Browse with ◀ ▶, the arrow keys or the thumbnails, during the translation and afterwards; **Go to Current Page** follows it again. Select a book to see its pages.
   - **Balloons:** point at a balloon to see the text that was read and its translation. The **Balloons** button outlines them all: blue for translated, purple for sounds left as they are (grunts, sighs, laughs such as "AUHH…"; this can be turned off in Settings), orange for balloons left untranslated.
   - **Memory:** the options show the models Ollama has in memory, each with an **Unload** button, and the use of RAM, CPU and GPU.
6. **Komga.** Scan the library.

While it translates or downloads a model, the app keeps the Mac awake; the display can still turn off. Two books with the same file name cannot be saved in the same folder: the app tells you, and you rename one of the PDFs or choose another folder. Books on an external disk or a network share that is not connected leave the list and come back when it is.

Partial translations (page ranges and samples) go to the samples folder (default `~/Documents/Mangatranslator Samples`) and are named after the model, for example `Vol 01 [ITA sample 10% gemma4-12b-it-qat].cbz`. They never go to the library.

Books that are already translated are skipped. To redo one, select it and click **Translate Again** in the options: its file is replaced when the new one is complete. A setting does the same for every book. Each CBZ is written to a temporary file and renamed only when it is complete, so an interrupted run never leaves a half-written file in the library.

## Translating with an external LLM

Any large AI model that accepts and writes text files will do. A model that sees the whole book keeps names and voices consistent.

Everything is in **Tools › External LLM** (⇧⌘E), in three steps.

1. **Export.** Click **Export … Books**: it exports the books selected in the main window, or all of them. **Export for External LLM…** in a book's context menu does the same. The app reads the text and writes a Markdown file with instructions, an optional glossary, and every balloon with an ID such as `[p012-b03]` and a length hint. Only the text leaves the Mac, never the images.
2. **Translate elsewhere.** Give the file to the LLM. The request asks it for a downloadable Markdown reply with:
   - a header line naming the book;
   - a Notes section (characters, forms of address, chosen terms);
   - the translation.

   The request also gives rules for consistent agreement, tenses and forms of address. Long books can be split into parts; give all the parts in the same conversation.
3. **Import the reply.** Drop the reply file on the main window, or click **Import Reply…** (⌘I).
   - This works days later too, after quitting the app: the app recognises the book among all those exported on this Mac (from the reply's first line, its file name or its balloon IDs) and adds it back to the list if needed.
   - The window lists the exported books and the lines received so far, and has **Show Files**, **Import…**, **Add to Book List** and **Delete**.
   - Lines without a valid ID are ignored, and the app reports how many balloons it found.
   - If the LLM splits its reply into several files, import or drop them all, together or one at a time: they are added up. While balloons are missing, the app asks whether to wait for the rest or apply now, and the options of the book show how many were received.
   - Missing balloons are translated with the local model; this can be turned off in Settings.
   - The reply's notes are saved for the series (the folder of the PDF) and added to the next volume's export.

## Interrupted books

Each finished page is kept. Translating the same book again with the same settings continues where it stopped; **Start Over** in the context menu discards the kept pages.

## Output

CBZ, PDF or both (Settings › Output).

## Correcting a translation by hand

When a book has finished, click a balloon in the translated page of the preview, type the correction and click **Save** (or **Keep Original**). The page is lettered again and the CBZ or PDF is rewritten. Corrections are kept per book and are used again whenever the same book is translated or a reply is applied.
- Finished books can be corrected until the app quits.
- To correct a book in a later session, click **Save for Later** above its pages. Saved books are listed in **Tools › Saved Books** (⌥⌘O), where they can be opened again or deleted. Saving keeps a copy of the translated pages, about as large as the CBZ.

## Words to keep

**Tools › Words to Keep** (⌥⌘K). One list, used for every book, of sounds, names, honorifics and other words that must not be translated.
- A balloon made only of a listed word follows its switch: left as it is, or translated even if the app takes it for a sound.
- Kept names, honorifics and other words are also left unchanged inside sentences: the local model and the external LLM are told so.
- **Find in Selected Books** reads the books' balloons and suggests sounds, honorifics and recurring names. When Ollama is running, the local model makes the first selection; you check it and decide. Your own choices are never changed by a later search.

## Activity logs

Each book run is logged to `~/Library/Logs/Mangatranslator/`. Open them with **Activity › Open Logs**, or Translate › Show Logs (⇧⌘L).

## Comparing models

**Tools › Compare Models** (⇧⌘K). Choose a book, a page and two models. The page is read once and translated by each model in turn; the first model is unloaded before the second runs. The window shows both pages, a line-by-line table, the times, and a **Use as Default** button.

## Which model is best?

It depends on the books, the languages and the Mac, so finding the best model is up to you. The default is a reasonable start on a Mac with 16 GB; try others from Ollama with Compare Models on a few pages of your own books before translating a whole series.

## Settings

In Settings (⌘,), or **Lettering, Format and More…** in the options, you can change the Ollama address and auto-start, the model, the font, all caps, page size, JPEG quality, the samples folder and more.

## Updates

From version 1.1.0, the app asks GitHub once a day whether a new version has been released. If there is one, a notice appears at the top of the window:
- **Download…** opens the release page in the browser. Nothing is downloaded or installed by itself: quit the app, then replace it as described in [Installing a release](#installing-a-release).
- **Skip** hides that version until a newer one comes out; **✕** hides the notice for now.

Use **Mangatranslator › Check for Updates…** to check at any time. To stop the daily check, turn off "Check for new versions once a day" in Settings. The check only reads the latest version number: nothing about your books is sent.

## Troubleshooting

**The app does not open, with error -47.** An earlier copy is still running or being replaced. Run `killall Mangatranslator` in Terminal, move the app to the Trash, unzip it again and retry.

**The app shows an old Ollama version, or a model you have is missing.** Two Ollama servers may be running on the same port, for example Ollama.app and an old LaunchAgent. The app warns about this in the options, under Translator. To see them, run `sudo lsof -nP -iTCP:11434 -sTCP:LISTEN` in Terminal, and keep only one.

## Limitations

- It works best on balloons with a plain background (white or a flat colour). Text over artwork is covered line by line and lettered with an outline: it is readable, but not as clean as hand retouching.
- Hand-drawn sound effects are not recognised as text and stay in English.
- Vision reads the all-caps lettering of English manga well, but very stylised fonts can produce errors. The model is told to correct obvious OCR mistakes.
- A page usually takes a few seconds; translation is the slow part.
