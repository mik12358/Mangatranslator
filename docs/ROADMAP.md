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

## M7 — External LLM, resuming, PDF output ✅

Agreed with Michele on 21 December 2026; he accepted all the proposals below. Implemented the same day and published in release 0.0.2 (not yet tried on a real Mac). The goal is to use a large model such as Claude, which sees the whole book at once (consistent names and voices), for the translation, while the app does the local work (rendering, OCR, balloons, lettering, CBZ).

1. **Export.** From a book's row (also for several selected books), the app runs only the local part (render, OCR, grouping) and writes one Markdown file per book.
   - **Translation instructions:** source and target languages, a colloquial tone, honorifics, sounds left as they are, and the exact reply format.
   - **Glossary (optional, on by default):** the proper names found in the book, which Michele can fill in before sending the file (keep, or translate as…). Useful for long series.
   - **Balloons:** every balloon with a stable ID, grouped by page, for example `[p012-b03] I CAN'T BELIEVE YOU DID THAT!`.
   - **Length hint:** an approximate maximum length per balloon ("max ~45 characters"), worked out from the space available for lettering.
   - **Sounds:** balloons that are only a sound are marked "keep as is".
   - **Identifier:** a header with the book's ID, to match the reply to the stored data.
   - **Scope:** the book's scope (all, range, sample) applies.
2. **Splitting (optional):** "split every N pages" (50 by default when enabled) writes several files, for replies too long for one answer. Default: one file per book.
3. **Stored data:** the balloon geometry and page data are kept in the app's own folder (`~/Library/Application Support/Mangatranslator/Exports/<book ID>/`), not next to the Markdown, so that Michele only handles the `.md`.
4. **Import.** "Import Translation…" on the book's row accepts one or more reply files.
   - **Reading the reply:** the app keeps only the lines with a valid ID and ignores everything else (extra text, code fences, headings).
   - **Duplicates:** a duplicate ID takes the last one.
   - **Summary:** it reports how many balloons were found ("1,482 of 1,500 balloons").
   - **Output:** it letters the pages and writes the CBZ as usual. Preview, Review, the log and samples work as for local translation; a sample is named after the external source, for example `[ITA sample 10% external]`.
   - **Importing again:** a corrected file can be imported again at any time.
5. **Missing balloons recovered with the local model (option, on by default).** Balloons the external LLM skipped can be translated with the local Ollama model during the import, page by page, with the external translations of the same page as context, so the style stays close. Each one is listed in the log as "translated locally". When the option is off, missing balloons keep their original lettering, are outlined in orange and are listed in the log.
6. **Privacy:** only the balloon text leaves the Mac, never the images. External translation is an explicit choice, never the default, and the export window says so.
7. **Core:** the Markdown writer, the reply parser (including imperfect replies: missing lines, extra text, code fences, duplicate or unknown IDs), the length hint and the splitting go in `MangaCore`, with tests.
8. **Resuming an interrupted book** (added by Michele on 21 December 2026). Each translated page is saved in a work folder (`~/Library/Application Support/Mangatranslator/Work/`) together with what is needed to rebuild it.
   - Translating the book again with the same settings reuses the pages already done and continues from there.
   - The book's row shows how many pages are done; **Start Over** discards them.
   - The work folder is removed when the book is finished.
   - Resuming applies only with the same settings: model or external reply, languages, page size, JPEG quality, font, all caps, sounds, context and scope. With other settings the book starts over, and the log says so.
9. **Pages without text skip the model** (added by Michele). This already happened: a page with no balloons, or with only sounds, is never sent to the model. The log now counts these pages in the book summary.
10. **PDF output** (added by Michele). In Settings, choose CBZ, PDF, or both. The PDF keeps the original page size and embeds the translated JPEG pages; it is named like the CBZ, for example `Vol 01 [ITA].pdf`.

## M8 — Reply files and translation consistency ✅

Asked by Michele on 21 December 2026, after reading a real export (Vagabond volume 20, 805 balloons), and published in release 0.0.3.

1. **The reply is a Markdown file**, not a chat message. A long reply in chat would be split over several messages and copied by hand. The request now asks the LLM to create a downloadable file (`<title> [ITA reply].md`, or `… part N of M.md`) containing:
   - a header line with the book ID and part, `<!-- mangatranslator reply book=… part=1/1 -->`;
   - a `## Notes` section;
   - the translation lines.

   If the LLM cannot create files, it replies in one code block and continues from the first missing ID.
2. **Import:**
   - The header is checked: a reply for another exported book is refused, and the log names that book.
   - Reply files (`.md`, `.markdown`, `.txt`) dropped on the window go to the book named in their header; the book is added to the list if needed.
   - The **Import…** button still works for replies without a header.
3. **Consistency rules** in the request. English leaves out what Italian must state, so the model decides once and keeps:
   - sentences split over several balloons;
   - forms of address between each pair of characters;
   - singular or plural "you";
   - gender agreement;
   - tenses: dialogue against narration;
   - each character's register.

   The request also asks for a final re-read for agreement, tenses and forms of address. The simplest of these rules are also in the local model's prompt.
4. **Notes section.** The LLM writes the characters, their gender, the forms of address and the chosen terms before translating, and follows them.
5. **Series notes** (Michele's "idea for later", done now). The notes of an imported reply are saved for the series, which is the folder that holds the PDFs (`~/Library/Application Support/Mangatranslator/Series/`). They are added to the next export of a volume in the same folder, so that volume 21 starts with the choices of volume 20. The export window has a switch for this.
6. **Parts:** from part 2 on, the request tells the LLM to keep the choices of the earlier parts. The export window advises giving all the parts in the same conversation.
7. **HUF** (and PUF) are sounds, left as they are; "HUFF" and longer forms are recognised too.

## M9 — Replies split into several files ✅

Asked by Michele on 21 December 2026: Claude tends to split the reply for one book into two or more files. Published in release 0.0.4.

1. **Lines are collected per book.** The lines of every imported reply file are kept with the export (`Exports/<book>/replies.json`). Each new file adds to them; a later line for the same balloon wins. The log says how many lines were new or replaced and how many balloons are now translated.
2. **Wait or apply.** When balloons are still missing after an import, the app asks:
   - **Wait for the Rest:** the book's row shows "N of M received", with an **Apply** button;
   - **Apply Now:** missing balloons are translated locally, or keep their text.

   A reply that is nearly complete is applied without asking: at most 5% of the balloons, or 3, missing. **Clear Imported Lines** forgets the received lines, and a new export also starts a new reply.
3. **Files without the header line**, dropped on the window, are matched in this order:
   - another file of the same drop that has the header;
   - a file name like the expected reply name (spaces and punctuation ignored);
   - an exported book in the list whose balloon IDs cover at least 90% of the file's IDs.

   Otherwise the log asks to use **Import…** on the book's row.
4. **Instructions:** the request tells the LLM how to split a reply:
   - files named `… [ITA reply] - continued 2.md` and so on;
   - the same first line in every file;
   - each file continues from the first ID not yet delivered;
   - the Notes go in the first file only.
5. **Core:** `ExternalTranslation.merge`, `coverage`, `fileNameMatches` and `overlap`, with tests.

## M10 — Ollama started by the user ✅

Asked by Michele on 21 December 2026, released in 0.0.5.

1. **At launch** the app only checks whether Ollama is running. It no longer starts it.
2. **Ollama starts only from Start Ollama.**
   - Translating, applying an external reply and comparing models do not start it.
   - When it is not running, they say "click Start Ollama, then try again".
   - Exporting for an external LLM does not need Ollama.
3. **Automatic start** is still available: in Settings, "Start Ollama automatically", off by default.

## M11 — Replies after quitting ✅

Asked by Michele on 21 December 2026, released in 0.0.6: after exporting and quitting, a reply could not be imported, because the list started empty.

1. **The book list is kept** between launches: books, pages, state. PDFs no longer found are removed and reported; a book being translated comes back as stopped and resumes from its kept pages.
2. **File › Import Translation…** imports replies without the book in the list. Each file is matched among all the exports on this Mac (first line, file name, balloon IDs), and the book is added back if needed. Dropped replies use the same matching.
3. **Exports window** (Translate › Exports): exported books, date, balloons, lines received, Show Files, Import…, Add to List, Delete.
4. **Core:** `SavedList`, `ExternalTranslation.matchBook`, the export's Markdown files in `ExportManifest`, with tests.

## M12 — Words to keep and hand corrections ✅

Agreed with Michele on 22 December 2026, released in 0.0.7. TranslateGemma was dropped from the plans to keep the app simple; the README says that finding the best model is up to the user.

1. **Global list of words to keep** (Translate › Words to Keep): sounds, names, honorifics and other words, each with a switch (keep or translate), a kind, how often it was found, an example and who chose it (you, the model or the rules).
   - A balloon made only of a listed word follows the switch, before the built-in sound rule.
   - Kept words that are not sounds are given to the local model ("leave these words exactly as they are") and written in the export for the external LLM; they are left out of the export glossary.
   - **Find in Selected Books / All Books:** reads the balloons (or reuses an export), collects candidates by rules, and has the local model sort them when Ollama is running. A later search never changes the user's choices.
2. **Hand corrections from the preview.** Clicking a balloon of the translated page opens an editor (Save, Keep Original). The page is lettered again from the PDF, and the CBZ and/or PDF rewritten. The log warns when the text does not fit even at the smallest size, or when the output folder is not reachable.
   - **Corrections are kept per book** and target language (`Corrections/`), and replace the translation of those balloons whenever the book is translated again or a reply is applied.
3. **Editable books.** A finished book's pages are moved from the work folder to `Editable/` and can be corrected until the app quits. **Save for Later Corrections** keeps them across sessions; **Translate › Saved Books** opens or deletes saved books. Unsaved copies are deleted at quit and at the next launch.
4. **Core:** `KeepList`, `KeepCandidates`, `KeepPrompt`, `Corrections`, `EditableBook`, the keep words in the prompt and the export, with tests.

## 1.0.0 — First official release ✅

Asked by Michele on 23 December 2026. The app is the same as 0.0.7; since then the project gained a website, a user guide, a new README and the MIT License.

## M13 — Update check ✅

Asked by Michele on 23 December 2026. Released in 1.1.0.

1. **Once a day**, the app reads the latest version number from GitHub. Setting "Check for new versions once a day", on by default.
2. **Notice in the main window** with Download… (opens the release page), Skip (this version) and hide.
3. **Mangatranslator › Check for Updates…** checks at any time and always reports the result.
4. **Nothing is installed by itself:** the app is signed ad hoc, so the user replaces it as before.
5. **Core:** `AppVersion` and `UpdateCheck`, with tests.

## M14 — Hardening and screenshots ✅

Asked by Michele on 23 December 2026. Released in 1.1.1. A review of the whole code without changing what the app does (see `HANDOFF.md` for the list), and real screenshots for the website, taken on a GitHub runner.

## M15 — New interface ✅

Asked by Michele on 25 December 2026, in the style of SELPHY CP1500 Print and as simple as possible. Released in 1.2.0. Nothing was removed.

1. **Main window:** books with covers on the left, pages in the middle, options in a column that can be hidden, one status line at the bottom.
2. **One main button** with the next step (`NextStep` in the core, with tests): add books, start Ollama, download the model, translate, stop.
3. **Tools always in sight** below the books, with their full names, as Michele asked instead of a "⋯" menu: External LLM, Words to Keep, Saved Books, Compare Models.
4. **First screen** while the list is empty: where to drop the books, languages, folder, Ollama.
5. **External LLM window** in three steps: export, translate elsewhere, import the reply.
6. **Style:** the spacing, cards and status line of the Selphy app, the red of the icon only for the main action and the progress, light and dark appearance.

## M16 — Review and hardening ✅

Asked by Michele on 25 December 2026: a full reading of the code for bugs and weak points, without changing what the app does. On `main`, to be released as 1.2.1 when Michele asks. See `docs/release-notes/v1.2.1.md`.

## Later ideas (not scheduled; each needs Michele's approval)

- **Retranslate page**: redo one page from the preview with another model or after a prompt change.

Done or dropped: resuming, skipping pages without text and PDF output (M7); a glossary per series (series notes in M8 and the words to keep in M12); a TranslateGemma engine (dropped on 22 December 2026).
