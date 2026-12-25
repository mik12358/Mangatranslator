# Project state (25 December 2026)

The project was written in a Claude chat that had no Swift compiler. CI is green: the app builds, and the core tests pass on Linux and on macOS. Milestones M1–M4 of `docs/ROADMAP.md` are implemented. Pre-release `v0.0.1-beta.1` was published. Michele's first try found two Ollama servers on his Mac, which was fixed on his Mac and made visible in the app. M5 (languages, app icon) followed in `v0.0.1-beta.2`. Michele translated a real book with beta.2 and found it working. Release **0.0.1** then added three things: sounds left as they are, browsing the translated pages, and download progress and system gauges. See `docs/ROADMAP.md`. Release **0.0.2** then added M7:
- translation with an external LLM: Markdown export, reply import, missing balloons recovered with the local model;
- resuming an interrupted book;
- pages without text never sent to the model;
- PDF output.

Release **0.0.3** followed, after Michele read a real export:
- the reply comes back as a Markdown file with a header and notes;
- reply files can be dropped on the window;
- the request has consistency rules (forms of address, gender, number, tenses);
- series notes carry over to the next volume;
- HUF is a sound.

Release **0.0.4** handles replies split into several files: lines are collected per book, the app asks whether to wait for the rest or apply, and files without a header are matched by name or by balloon IDs.

Release **0.0.5**: Ollama starts only when Michele clicks Start Ollama. Automatic start is an option, off by default.

Release **0.0.6**: the book list is saved in `Application Support/Mangatranslator/list.json` and restored at launch. Replies are matched against every export on the Mac (`ExportStore.all()` + `ExternalTranslation.matchBook`), from File › Import Translation…, a drop, or the Exports window. Manifests now record the Markdown files written (`exportFiles`); older manifests decode without them. `scripts/ci-run.sh` also turns XCTest failures into annotations.

Release **0.0.7**: a global list of words to keep (`keep.json`, `KeepList` in the core) used by the sound decision (`PipelineSettings.keepsBalloon`), the local prompt and the export; hand corrections from the preview. A finished book's work folder is no longer deleted: it is moved to `Editable/<id>/` with `book.json` (`EditableBook`) and deleted at quit unless saved. Corrections are stored in `Corrections/<bookKey>-<target>.json` and applied by `TranslationPipeline.process` after translating each page; they and the keep list are part of the resume fingerprint. Not verified on a real Mac yet: lettering a corrected page matches the original page size because it renders the PDF at the same `longSide`.

Release **1.0.0** (23 December 2026) is the first official release. Its app code is the same as 0.0.7. It is also the first release made with the shorter release workflow (macOS only, with a build cache).

Release **1.1.0** adds the **update check**. `UpdateCheck` and `AppVersion` in the core compare the running version (`MangatranslatorVersion` in Info.plist) with GitHub's latest final release. `UpdateChecker` in the app runs it at most once a day (setting `checkForUpdates`, on by default) or from the menu, and only opens the release page. Development builds (`swift run`, or version 0.0.0) skip the daily check.

Release **1.1.1** is **hardening**, without new features. Replies are applied with the languages and page scope of their export; balloon IDs do not depend on the order of Vision's lines; books are replaced with `rename()` and PDFs checked first; damaged JSON files are set aside ("… (damaged).json"); one retry for temporary Ollama errors; addresses without `http://`; clear message for locked PDFs; a slow page in the preview no longer replaces the current one.

Release **1.2.0** is the **new interface** (M15), without changes to the translation. `MainView` holds the window, the main button and the status line; `Sidebar` the books and the Tools; `Inspector` the options; `WelcomeView` the first screen; `Design` the shared spacing, colours, covers and small views; `Sheets` the page and export sheets. `AppModel.coverJob` decides between a book's cover and its translated pages. The app now also checks every ten seconds whether Ollama was started elsewhere. SwiftUI's `.tint` is set only on filled buttons and progress bars: on macOS 27, setting it on a window turns every button's text red.

**Review of 25 December 2026** (on `main`, not released yet; notes ready in `docs/release-notes/v1.2.1.md`): a full reading of the code. What to remember:

- `AppModel.refreshStatus` runs in its own task: called from cancelled work, its requests would fail at once and Ollama would look off.
- `AppModel.problem(with:for:)` refuses an output that belongs to another book of the same name, or on a disk that is not connected.
- A stopped or failed book keeps its `.apply` task, so translating it again continues the external translation. Start Over and Clear Imported Lines drop it.
- Replies are first received for every book (`receive`), then applied in one run.
- `Corrections.sources` keeps the text of each corrected balloon: balloon IDs depend on the order in which balloons are found, which can change.
- Books on a disk that is not connected stay in `list.json` and come back when it is mounted.

**Tried on a GitHub macOS runner** (25 December 2026, `scripts/screenshots`): translation, stop and resume, hand correction and rewritten CBZ, a book saved and opened again after quitting, list restored after quitting, rotated pages, export, import of a sample's reply, every window in dark or light appearance.

**Tried on a real Mac by Michele:** everything up to 0.0.6 works (22 December 2026). What came later is checked only by CI.

## Decisions made by Michele

- **Free, local translation** with Ollama on the Mac mini M4. The model is not bundled into the app: Ollama is already installed and manages the models, and bundling one would mean an app of several GB and two copies of the model in memory.
- **All-native Swift engine:** Apple Vision for OCR, with hand-written erasing and lettering. Michele turned down manga-image-translator (Python), which gives better quality but needs a Python environment of several GB. It could come back later as an optional engine, but only if Michele asks for it.
- **GitHub repository** `mik12358/Mangatranslator`, created with **SHA-256** object IDs. `actions/checkout` cannot fetch it, so CI clones with `git clone` (this needs a recent git: Ubuntu 24.04 or macOS).
- **Default model `gemma4:12b-it-qat`**, chosen after research on local models for European languages and on the 16 GB memory budget. It was previously `qwen3:8b`.
- **Minimum system macOS 27.0, built with Xcode 27.3.** Michele first asked for 27.3. He moved it to 27.0 so that the tests can run on the GitHub `xcode-27` runner, which has macOS 27.0.1.
- **User interface and documentation in English.**
- **Source and target languages are selectable**, English → Italian by default. Japanese, Chinese and Korean sources are marked experimental, because of vertical lettering. Right-to-left targets are left out.
- **Finding the best model is up to the user**, with Compare Models. A TranslateGemma engine was dropped to keep the app simple.
- **One global list of words to keep**, not one per series.
- **Corrections across sessions only for books the user saves.**
- **The website, README and guide speak of a generic external AI or LLM**, without naming one.
- **App icon:** concept D, two speech balloons over manga speed lines.
- **The app is called Mangatranslator**, like the repository (it was MangaTraduci).

## Design choices (proposed by Claude, not discussed in detail)

- Output is CBZ with JPEG pages (quality 0.9, long side 2400 px), named `Title [ITA].cbz`.
- `ComicInfo.xml` with `LanguageISO=it` and, when enabled, `Manga=YesAndRightToLeft`.
- The CBZ is written to `.name.part` and renamed at the end. Books that are already translated are skipped unless overwriting is turned on.
- Logs go to `~/Library/Logs/Mangatranslator/`, not next to the CBZ, to keep the Komga library clean.
- Partial translations (ranges and samples) go to the samples folder and are named after the scope and the model.
- **Stop Ollama** first unloads the models, then quits Ollama.app or ends `ollama serve`. As a last resort it runs `pkill -x ollama`. If Ollama is managed elsewhere (for example by Homebrew services), the app says so.
- Translation runs one page at a time, with a JSON reply `{"1": "..."}`. The last 10 lines are passed to the model as context. If lines are missing, the request is repeated once; anything still missing stays in English.
- Models with the `thinking` capability (read from `/api/show`) are sent `think: false`.
- The model prompt is in English and asks for Italian output.
- Lettering is all caps in `AvenirNextCondensed-DemiBold`; both can be changed in Settings.

## How the image side works

- `TextBlockGrouper` joins two lines when:
  - their heights are similar;
  - the vertical gap between them is less than 0.9 times the line height;
  - they overlap horizontally or share the same centre.

  It mends words hyphenated at the end of a line. Blocks are sorted from top to bottom and, within the same band, from right to left.
- `PageEditor`:
  1. Takes the background colour as the median of the pixels on the border of the text box. The background counts as "plain" if at least 80% of those pixels are within ±48 of that colour.
  2. On a plain background it erases the whole block with a rounded rectangle; otherwise it erases line by line and letters the text with an outline.
  3. Widens the available space by looking for free rows and columns around the text, and uses half of the space it finds.
  4. Chooses the font size with a binary search between 0.45 and 1.25 times the original line height.

## Still to verify

On Michele's Mac:

1. **Komga** must open a CBZ rewritten after a hand correction.
2. **Words to Keep** (0.0.7): Find in Selected Books with a real model.
3. **Update check** (1.1.0): with an older version installed, the notice must appear and open the right page.

## Next steps

See `docs/ROADMAP.md`. The only idea left is **Retranslate page**; it needs Michele's approval.
