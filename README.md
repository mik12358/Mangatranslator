# Mangatranslator: your manga, in your language, on your Mac

**Turn English manga PDFs into Italian comics for your Komga library: read, translated and lettered right on your Mac, for free.**

Mangatranslator reads every speech balloon, translates it with an AI model that runs on your own Mac, erases the original text and letters the translation in its place. Then it saves a CBZ that Komga recognises at once, in the right language and reading direction. Without a subscription or a cloud service, and your books never leave your computer.

[**Download the latest version**](https://github.com/mik12358/Mangatranslator/releases/latest) ·
[Website](https://mik12358.github.io/Mangatranslator/) ·
[User guide](docs/USER_GUIDE.md)

<a href="https://buymeacoffee.com/mich12358"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy me a coffee" height="50"></a>

The app is free. If it lets you read a series that was never translated, a coffee helps keep it going. ☕

| The page as it arrives | The page Mangatranslator gives back |
|---|---|
| ![An original manga strip lettered in English](docs/images/strip-en.png) | ![The same strip lettered in Italian by the app](docs/images/strip-it.png) |

*Strip drawn for this page. The name "Kenji", the honorific "-san" and the sigh "HUF…" stay as they are, as they would in a published translation.*

![The app translating a book: the books and the tools on the left, the original and the translated page side by side, the options on the right](docs/images/app-translating.webp)

*The app at work on a demo volume drawn for this project, with its prepared translation.*

## What you get

- **One window, one button.** Drop your books, and the main button always shows the next step: start Ollama, download the model, translate, stop. Everything else is in plain sight, never in the way.
- **The whole page, not just the text.** Apple Vision reads each line, the lines are grouped into balloons, the original lettering is covered with the balloon's own colour and the translation is lettered in its place, at the largest size that fits.
- **A real translator, on your Mac.** The translation comes from an AI model running in [Ollama](https://ollama.com) on your Mac, one page at a time, with the previous page as context. It is told to keep names, honorifics and forms of address consistent, and to leave grunts and sighs alone.
- **Ready for Komga.** Each book becomes `Title [ITA].cbz` with a `ComicInfo.xml` that tells Komga the language and the reading direction. Write it straight into your library folder, even a network share. PDF output is there too.
- **Or bring a big model.** For a series you care about, export the book's text as a Markdown file for the external LLM of your choice, and import its reply. Only the text leaves the Mac, never the pages. The app letters the pages and fills in, with the local model, any balloon the big model skipped.
- **Fix any balloon by hand.** Click a balloon in the preview, type a better line, and the page and the CBZ are redone in seconds. Your corrections are remembered for the next time.
- **Words to keep.** One list of names, honorifics and sounds that must not be translated, suggested by the local model from your own books and checked by you.
- **Try before you commit.** Translate a page range or a sample of 5%, 10% or 25% of a book, compare two models side by side on the same page, and watch the translated pages appear next to the originals while it works.
- **Never start over.** An interrupted book continues from the last finished page; the book list and the exports are still there when you reopen the app.
- **Many languages.** English into Italian by default; source and target languages can be changed, with Japanese, Chinese and Korean sources as an experiment.

## Get started

1. **Install [Ollama](https://ollama.com)** and open it. The app downloads its default model (`gemma4:12b-it-qat`, about 7 GB) with a progress bar when you click **Download Model**.
2. **Download** `Mangatranslator-<version>.zip` from [Releases](https://github.com/mik12358/Mangatranslator/releases/latest), unzip it and move the app to Applications. It needs **macOS 27** or later on Apple silicon. It is free, signed ad hoc and not notarised: open it once, then click **Open Anyway** in System Settings › Privacy & Security.
3. **Drop your PDFs** on the window, choose your Komga folder, click **Start Ollama** and then **Translate**. Scan the library in Komga and start reading.

Everything is explained step by step in the [user guide](docs/USER_GUIDE.md).

## Good to know

- **Which model is best?** It depends on your books, your languages and your Mac, so finding the best model is up to you. The default suits a Mac with 16 GB of memory; try others from Ollama with **Compare Models** on a few pages before translating a whole series.
- **Private by default.** Pages, text and translations stay on your Mac. Text leaves it only when you choose to export a book for an external LLM, and the export window says so. From version 1.1.0 the app also asks GitHub once a day whether a new version exists; it sends nothing about your books, and you can turn it off.
- **Your files are safe.** The PDFs are only read. Each CBZ is written to a temporary file and renamed when complete, so an interrupted run never leaves a broken file in your library.
- **Limits.** Balloons with a plain background give the cleanest result; text over artwork is lettered with an outline. Hand-drawn sound effects are not read and stay as drawn. A page takes a few seconds; the translation is the slow part.

## ☕ Support the project

Mangatranslator is free, with no ads and no subscriptions. If it brings a series you love into your language and you would like to support its development, **[buy me a coffee](https://buymeacoffee.com/mich12358)**. Thank you!

<a href="https://buymeacoffee.com/mich12358"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy me a coffee" height="50"></a>

## Credits

- Translation: models run by [Ollama](https://ollama.com); the default is Google's Gemma.
- Text recognition, rendering and lettering: Apple Vision, PDFKit and CoreText.
- The strip on this page and on the website is drawn by `scripts/make-site-images.py`, with the fonts Comic Relief, Anton and Inter (SIL Open Font License).

## License

Mangatranslator is open source under the [MIT License](LICENSE), © 2026 Michele Spinolo.

The fonts used for the site pictures keep their own licence (SIL Open Font License), and the AI models you run in Ollama keep the terms of their makers. Komga is an independent project; this app is not made or endorsed by Komga, Ollama or Google.

## For developers

A native SwiftUI app with a portable core (`Sources/MangaCore`: CBZ writer, balloon grouping, prompts and parsing, Ollama client, exports, keep list) that also builds and is tested on Linux.

```sh
swift build && swift run Mangatranslator
swift test
./scripts/build-app.sh      # build/Mangatranslator.app, signed ad hoc
```

Building needs Xcode 27 (CI uses Xcode 27.3). Every push that changes the code is built and tested on GitHub, on Linux and macOS. The plan is in the [roadmap](docs/ROADMAP.md), and each release has its notes in [docs/release-notes](docs/release-notes).
