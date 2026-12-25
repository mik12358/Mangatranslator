# Mangatranslator: instructions for Claude

Read `docs/HANDOFF.md` too: it explains the state of the project, the decisions already made and what has not been verified yet. `docs/ROADMAP.md` lists the agreed milestones; update each milestone's status as work progresses.

## The project

A macOS app (SwiftUI) that translates manga PDFs, entirely on the Mac, and saves CBZ files for Michele's Komga library. Source and target languages are chosen in the app; the default is English → Italian.

Each page goes through these steps:

1. PDFKit renders it as an image.
2. Apple Vision reads the text.
3. The lines are grouped into balloons.
4. Ollama translates the page.
5. CoreText letters the Italian in place of the English.
6. The page is added to the CBZ, together with a `ComicInfo.xml`.

- `Sources/MangaCore`: portable core, Foundation only (plus CoreGraphics on Apple platforms for `CGRect`), which also builds on Linux. It contains:
  - `ZipWriter`: uncompressed CBZ;
  - `TextBlockGrouper`;
  - `TranslationPrompt`: prompt and JSON parsing;
  - `OllamaClient`: including `/api/ps` and unloading models;
  - `ComicInfo`: including the names of partial outputs;
  - `TranslationScope`: all pages, a range or a sample;
  - `Progress`: `PipelineStage` and `ProgressEstimator`;
  - `ActivityLog`: `LogEntry` and `LogFiles`;
  - `Interjection`: recognises balloons that are only a sound (English sources);
  - `PullProgress` and `SystemStats`: model download progress and the gauge arithmetic;
  - `Records`: `BalloonID`, `BalloonRecord`, `ExportManifest`, `PageRecord`, `ResumeState`, `StableHash`;
  - `ExternalTranslation`: the Markdown for an external LLM, the reply parser, the length hint, the glossary candidates and the splitting;
  - `SavedList`: the book list kept between launches, `Volumes` (is the disk of a path connected?), and `matchBook`, which finds the export a reply belongs to;
  - `KeepList`: the global words to keep, `KeepCandidates` (first selection by rules) and `KeepPrompt` (sorting by the local model);
  - `Editing`: `Corrections` (hand corrections by balloon ID) and `EditableBook` (a finished book kept for corrections);
  - `NextStep`: what the main button of the window does now;
  - `UpdateCheck`: `AppVersion` (parsing and order) and what to do with GitHub's latest release;
  - `Language`: the table of languages (codes, names, file codes, Vision codes, letter case, spaces, writing direction, experimental sources), used by the prompt, the output names and ComicInfo.
- `Sources/Mangatranslator`: the macOS-only app. `Package.swift` declares this target only under `#if os(macOS)`. It contains:
  - `Imaging`: PDF, OCR, JPEG;
  - `PageEditor`: erasing and lettering;
  - `Pipeline`: settings, `PageProcessor` and `TranslationPipeline`, which emits `PipelineEvent`s.
    - `TranslationPipeline.process` translates with the local model or applies an external reply (`TranslationSource`). It keeps each finished page in a `WorkFolder`, to resume an interrupted book, and writes CBZ and/or PDF.
    - `export` reads the text for an external LLM.
  - `Storage`:
    - `OutputFormat`;
    - `AppFolders`: Application Support, Exports, Work;
    - `BookIdentity`: path, size and date of the PDF;
    - `WorkFolder`; `PageFile`, which reads finished pages as mapped files: replace them, never rewrite them in place;
    - `ExportStore`: manifests of exported books, and `all()` / `remove`;
    - `ListStore`: the saved book list;
    - `KeepStore`, `CorrectionStore` and `EditableStore`: the words to keep, the corrections and the editable books;
    - `SeriesNotes`: notes from replies, kept per folder and added to the next export;
    - `OutputWriter`: CBZ and PDF, written to a temporary file and renamed;
  - `OllamaController`: start and stop Ollama, plus `ActivityLog`, the on-screen log and log files;
  - `AppModel`, with `AppModel+Keep` (finding words to keep) and `AppModel+Editing` (corrections and saved books);
  - `CompareModel`;
  - `UpdateChecker`: the daily and manual update check, and its notice in the main window;
  - `SystemMonitor`: RAM, CPU and GPU readings via Mach and IOKit, plus `ModelPuller` for streamed downloads and `KeepAwake`, which stops the Mac from sleeping during long work;
  - the views:
    - `Design`: spacing, colours, `Card`, `Caption`, covers. Reuse these in every window. Do not set `.tint` on a whole window: it colours the text of every button;
    - `MainView`: the window, the main button and the status line; `Sidebar`: books and Tools; `Inspector`: the options; `WelcomeView`: the first screen; `Sheets`: pages and export;
    - `App`, `PreviewViews`, `LogsView`, `CompareView`, `ExportsView` (the External LLM window), `KeepListView` (also `SavedBooksView`), `SettingsView`.
- `Tests/MangaCoreTests`: XCTest tests for the core.
- `docs/index.html`: the website (GitHub Pages from `main` › `/docs`, https://mik12358.github.io/Mangatranslator/), in the style of the selphyC1500print site. Its pictures in `docs/images` are drawn by `scripts/make-site-images.py` (cairocffi, fonts Comic Relief, Anton and Inter): an original strip in English and Italian, and the social card. No third-party manga artwork on the site or in the README.
- `scripts/screenshots/`: the website's screenshots, also used as a smoke test of the real app. `.github/workflows/screenshots.yml` (started by hand) builds the app on a macOS runner, translates the demo volumes drawn by `make-demo.py` with `demo-ollama.py` standing in for Ollama, photographs the windows and tries a correction, a relaunch, rotated pages, the import of a sample's reply, stop and resume, a saved book, the export and, in `checks.sh`, the cases of the December 2026 review (same names, a missing disk, Ollama going away, two replies together). The clicks use fixed positions in a 1500 × 940 window: update them when the layout changes. Vision's accurate recognition does not run on the virtual Mac, so that build reads text with the fast one: it says nothing about OCR or translation quality.
- `docs/USER_GUIDE.md`: the step-by-step guide; the README is the short, promotional overview, with the Buy Me a Coffee links (https://buymeacoffee.com/mich12358).
- `assets/`: the app icon. `scripts/make-icon.py` draws `AppIcon.svg` and the PNGs of `AppIcon.iconset`; it needs cairosvg or rsvg-convert. The PNGs are committed, and `build-app.sh` turns them into `.icns` with `iconutil`. After changing the icon, run the script and commit the PNGs.

## Commands

```bash
swift build                 # everything (on macOS)
swift test                  # core tests
swift run Mangatranslator   # run the app without a bundle
./scripts/build-app.sh      # build/Mangatranslator.app + zip, signed ad hoc
```

The minimum system is **macOS 27.0**, set in `Package.swift` (`.macOS("27.0")`) and in `LSMinimumSystemVersion` in `scripts/build-app.sh`. Keep the two in sync.

CI (`.github/workflows/ci.yml`):

- **Linux:** builds and tests the core in the `swift:6.0-noble` container.
- **macOS:** runs on the `xcode-27` runner (macOS 27.0.1 in December 2026) with the newest released Xcode it has (Xcode 27.3, SDK 27.3), not the image default. It builds everything, runs the tests and caches `.build`. The deployment target stays at 27.0 so that the tests can run on that runner.
- **App:** CI builds the `.app` and uploads it as the `Mangatranslator` artifact (kept for 30 days) only on a manual run, or when a push changes the icon or `scripts/build-app.sh`. Otherwise only the release workflow builds it.
- CI starts only when a push changes `Sources/`, `Tests/`, `Package.swift`, the icon, `scripts/build-app.sh`, `scripts/ci-run.sh` or `ci.yml`. Documentation, the website, `LICENSE` and `RELEASE` do not start it; add new build inputs to both `paths` lists in `ci.yml`. A newer push to the same branch cancels the running workflow.

## Releases

To publish a release:

1. Write `docs/release-notes/<tag>.md`.
2. Put the tag (`vX.Y.Z`, or `vX.Y.Z-beta.N` for a pre-release) in the `RELEASE` file.
3. Push to `main`.

`.github/workflows/release.yml` then runs:

- it builds and tests on macOS, starting from a cached build (the Linux tests run only in CI);
- it builds the app with that version;
- it creates the tag on that commit and publishes the GitHub release with `Mangatranslator-X.Y.Z.zip`.

If a release for the tag already exists, it does nothing. The workflow creates the tag itself because Claude's sessions cannot push tags (the git proxy answers 403). Change `RELEASE` only on a commit whose CI is green.

## Things to know

- **The repository uses SHA-256 object IDs.** `actions/checkout` cannot fetch it, so the workflow clones with `git clone`. Do not switch back to `actions/checkout`.
- **The GitHub token in Claude's sessions may not work, so full CI logs may be unreadable.** `scripts/ci-run.sh` turns compiler errors into annotations, which can be read through the public API (`/repos/mik12358/Mangatranslator/check-runs/<job id>/annotations`).

## Michele's setup

- **Mac mini M4**, 16 GB of memory, macOS 27.
- **Ollama** runs there as Ollama.app (0.40.25 in December 2026), exposed to the network on port 11434, because PhotoPrism also uses it (`qwen3-vl:8b-instruct`).
- **Old LaunchAgent:** until 20 December 2026 the LaunchAgent `com.ollama.server` also ran a second server. Michele disabled it; its plist is kept as `~/ollama-server.plist.backup`. If two servers come back, the app warns about it.
- **Models installed:** `gemma4:e4b` and `qwen3-vl:8b-instruct`. `gemma4:12b-it-qat` is downloaded from the app.
- Komga runs on a Proxmox server (i7-8700T, no GPU). The heavy work happens on the Mac, and the CBZ files go into a Komga library folder that is shared and mounted on the Mac.
- The manga are English PDFs.

## Working rules

- Talk to Michele in Italian. Code, comments, the user interface, documentation and commit messages are in English.
- Before each significant step, propose the plan and wait for Michele's approval.
- Keep the core portable: no AppKit, Vision or CoreText in `MangaCore`, because its tests also run on Linux.
- Every change to the core comes with tests. Do not call a change finished until CI is green.
- Do not add external dependencies without asking.
- No Developer ID and no notarization: ad hoc signing.
- The code is under the MIT License (`LICENSE`, © 2026 Michele Spinolo), as for selphyC1500print.
