# Roadmap

Agreed with Michele on 20 December 2026. On the same day Michele asked to implement M1–M4 together and publish a pre-release once all tests pass: M1–M4 were implemented in one commit, and pre-release `v0.0.1-beta.1` was published. M5 followed as pre-release `v0.0.1-beta.2`. Michele's real test is M6. Work proceeds one milestone at a time. At the end of each milestone, CI must be green and Michele reviews the result before the next one starts. Each milestone is one or more commits on `main`.

Status legend: ⬜ to do · 🔄 in progress · ✅ done

## M1 — Models and Ollama control ✅

1. **Default model:** `gemma4:12b-it-qat` (7.15 GB) instead of `qwen3:8b`. Gemma models are strong on European languages, and the QAT build leaves more headroom on a 16 GB Mac. Michele chose QAT.
2. **Start Ollama** button, shown when Ollama does not answer. It assumes Ollama is already installed (`/Applications/Ollama.app` or Homebrew `ollama serve`). The app shows what is happening: "Starting Ollama…", "Ollama is not installed", "Ollama did not start within 15 seconds".
3. **Stop Ollama** button, with a confirmation that warns that other apps (PhotoPrism) use it too. It quits Ollama.app, or ends the `ollama serve` process. Before quitting it unloads the models.
4. **Setting:** start Ollama automatically when the app opens (on by default).
5. **Loaded models:** the app shows the models currently in memory (`/api/ps`), with their size, and an **Unload** button for each (`keep_alive: 0`) to free memory.
6. **Core:** `OllamaClient` gains `runningModels()` and `unload(model:)`, with tests.

## M2 — Progress and activity log ✅

1. **Queue level:** "Book 2 of 5", an overall progress bar and the estimated time to finish, based on the average seconds per page.
2. **Book level:** page *x* of *y*, the current stage shown clearly, seconds per page and time left for the book. The stages are:
   - rendering the page;
   - reading the text ("12 balloons found");
   - translating ("Translating with gemma4:12b-it-qat…");
   - lettering;
   - saving.
3. **Activity log on screen:** a collapsible panel with recent events, for example:
   - book started or finished;
   - a page with no text, skipped;
   - an incomplete model reply, retried;
   - balloons left in English;
   - errors with their cause.
4. **Activity log on file:** one log per book run in `~/Library/Logs/Mangatranslator/`, named `<book title> <date time>.log`. It goes there and not next to the CBZ, to keep the Komga library clean.
5. **Logs window:** lists the saved logs (newest first) and shows the selected one, with **Copy**, **Show in Finder** and **Delete**.
6. **Balloon inspector:** in the preview, hovering over a balloon shows the English text read by OCR and its translation.
7. **Core:** the stage list, the time estimate (`ProgressEstimator`) and the log line format live in `MangaCore`, with tests.

## M3 — Choosing what to translate ✅

1. **Load without starting:** dropping or adding PDFs only adds them to the list. Nothing starts until Michele chooses.
2. **Translate selected / Translate all:** translate one book, several selected books, or the whole list in a batch.
3. **Per-book scope**, set from the book's row:
   - all pages (default);
   - a page range (for example 10–25);
   - a percentage, as a sample to judge a model. It offers 5%, 10%, 25% or a custom value, taken as the middle page of equal slices of the book, so the pages are spread evenly and the cover is usually skipped. A sample run has no effect on the full translation.
4. **Where samples go:** a sample produces `Title [ITA sample <model>].cbz` in a separate evaluation folder (default `~/Documents/Mangatranslator Samples`, changeable in Settings). It never goes into the Komga library, and it is not counted as "already translated".
5. **Core:** page selection (all, range, percentage sample) and output naming in `MangaCore`, with tests.

## M4 — Model comparison ✅

1. **Compare models** window: choose a PDF (also from the list) and a page, with a preview, then choose two installed models.
2. **Order of work:** the page is read once (OCR). It is translated with model A; model A is unloaded; then it is translated with model B. Two 7–8 GB models do not fit in memory together on 16 GB.
3. **Result:** the two translated pages side by side, the time each model took, and a table line by line: English, model A, model B.
4. **Use as default:** sets the preferred model as the default.
5. **Possible extension, to discuss after the first use:** compare on a percentage sample (M3) rather than on a single page.

## M5 — Source and target languages, app icon ✅

Agreed on 20 December 2026 and implemented the same evening, in pre-release 0.0.1-beta.2, together with the Ollama fixes below.

1. **Language choice:** "From" and "To" menus in the main window, above the book list. They apply to every book; the default is English → Italian. Choosing the languages per book can come later.
2. **Source languages:** the languages Apple Vision can read, asked from the system at run time (`supportedRecognitionLanguages`), not a fixed list.
   - **Latin-script languages** (English, French, Spanish, German, Italian…) should work as English does now.
   - **Japanese, Chinese and Korean are experimental.** Original manga are usually lettered vertically. It is not known how well Vision reads vertical text, and `TextBlockGrouper` assumes horizontal lines. They need testing on real pages, and probably grouping by columns.
3. **Target languages:** any language the model can write.
   - The all-caps option applies only to scripts with letter case.
   - Right-to-left targets (Arabic, Hebrew) are left out at first, because the lettering would need rethinking.
4. **Prompt and files:**
   - the prompt names the chosen languages;
   - output names use the target's code, for example `Vol 01 [ITA].cbz` or `Vol 01 [FRA].cbz`;
   - `ComicInfo.xml` gets the target language;
   - samples and the model comparison follow the same choice.
5. **Core:** a language table in `MangaCore` (codes, names, letter case, writing direction), with the prompt and file names built from it, all with tests.
6. **App icon:** concept **D**, chosen by Michele. It shows two overlapping speech balloons, one white and one red, with stylised lines instead of text, so it is not tied to any language. They sit over black manga speed lines, on a white rounded square.
   - `scripts/make-icon.py` draws `assets/AppIcon.svg` and the PNGs of `assets/AppIcon.iconset`.
   - `build-app.sh` turns the PNGs into `AppIcon.icns` with `iconutil` and adds the icon to the bundle.
7. **Ollama fixes**, found while Michele was trying 0.0.1-beta.1:
   - **The problem:** two Ollama servers were running on the same port.
     - An old one was started by a LaunchAgent and listened on `*:11434`.
     - Ollama.app's listened on `127.0.0.1:11434`.
     - The app asked for `localhost`, which macOS resolved to `::1`, so it reached the old server.
   - **The fixes:**
     - the default address is now `127.0.0.1`;
     - the app warns when IPv4 and IPv6 answer with different versions;
     - the panel shows the address in use;
     - **Stop Ollama** no longer runs `pkill`. A server run by a launchd service is reported, with the `launchctl bootout` command to stop it.

## M6 — First real test and release 0.0.1 ✅

1. ✅ **First test.** Michele tried 0.0.1-beta.2 on a real book on 20 December 2026: "everything seems to work well".
2. ✅ **Two findings from the test**, fixed in 0.0.1:
   - **Sounds were "translated" into nonsense,** for example "AUHH…" became "ACNN…". The OCR had read the balloon correctly; the model was at fault.
   - **The pages of a sample could not be browsed** in the preview.
3. ✅ **Release 0.0.1** published by the release workflow.
4. Still to check on rotated pages and with drag and drop from the Finder (see "Still to verify" in `HANDOFF.md`).

## Stint after the first test ✅

Requested by Michele on 20 December 2026 and done the same evening, in release 0.0.1.

1. **Model download progress.** When a model is downloaded from the app (the **Download** button), show how far it has got, instead of the current spinner:
   - a progress bar with the percentage;
   - downloaded and total size (for example "3.1 of 7.2 GB");
   - the current step reported by Ollama ("pulling manifest", "downloading", "verifying sha256 digest"…);
   - a **Cancel** button.

   **Done:** `/api/pull` with `"stream": true`, which sends one JSON line per update with `status`, `total` and `completed`. Large models are downloaded in several layers, so the bar should add up all layers. The stream parsing goes in `MangaCore` (`OllamaClient`), with tests; the app shows the progress in the Ollama panel and logs start, end and errors.

2. **Sounds left as they are.** Balloons that hold only a sound (grunts, sighs, laughs, such as "AUHH…", "HMM", "HA HA") are no longer sent to the model, and keep their original lettering.
   - `Interjection` in `MangaCore` recognises them, for English sources only, with tests.
   - The prompt also tells the model, in every language, not to invent words for sounds.
   - A setting turns it off.
   - The log lists the sounds left as they are, and the preview outlines them in purple.
3. **Browsing the translated pages.** The preview keeps the translated pages of each book: the JPEG saved in the CBZ and a thumbnail. The original is rendered again from the PDF when shown.
   - Browse with ◀ ▶, the arrow keys or the page strip.
   - **Follow progress** jumps to each new page while translating.
   - **Review** on a book's row opens its pages.
   - At most 400 pages are kept; older books are dropped first.
4. **RAM, CPU and GPU gauges** in the preview, like speedometers, with used and free memory.
   - The arithmetic is in `SystemStats` (`MangaCore`), with tests.
   - The readings come from Mach (`host_statistics64`, `host_processor_info`) and from IOKit (`IOAccelerator` "Device Utilization %").

## Later ideas (not scheduled; each needs Michele's approval)

- A **TranslateGemma** engine that translates one balloon at a time with its fixed prompt. It is worth doing only if the M4 comparison shows a clear gain.
- A glossary of names and terms per series.
- Resuming an interrupted book without starting over.
- Skipping pages with no text without calling the model (partly covered in M2 by logging them).
- **Retranslate page**: redo one page from the preview with another model or after a prompt change.
- PDF output as well as CBZ.
