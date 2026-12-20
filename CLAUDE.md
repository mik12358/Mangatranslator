# MangaTraduci: istruzioni per Claude

Leggi anche `docs/HANDOFF.md`: spiega lo stato del progetto, le decisioni già prese e cosa non è ancora stato verificato.

## Il progetto

App macOS (SwiftUI) che traduce manga in PDF dall'inglese all'italiano, tutto in locale, e salva CBZ per la libreria Komga di Michele.

Ogni pagina passa per questi passi:

1. PDFKit la disegna come immagine.
2. Apple Vision legge il testo.
3. Le righe vengono raggruppate in balloon.
4. Ollama traduce la pagina.
5. CoreText scrive l'italiano al posto dell'inglese.
6. La pagina viene aggiunta al CBZ, insieme a un `ComicInfo.xml`.

- `Sources/MangaCore`: nucleo portabile, solo Foundation, che compila anche su Linux. Contiene `ZipWriter` (CBZ senza compressione), `TextBlockGrouper`, `TranslationPrompt` (prompt e lettura del JSON), `OllamaClient` e `ComicInfo`.
- `Sources/MangaTraduci`: app solo macOS. Il target compare in `Package.swift` solo con `#if os(macOS)`. Contiene `Imaging` (PDF, OCR, JPEG), `PageEditor` (cancellazione e lettering), `Pipeline` (impostazioni, pipeline, avvio di Ollama), `AppModel` e `Views`.
- `Tests/MangaCoreTests`: test XCTest del nucleo.

## Comandi

```bash
swift build                 # tutto (su macOS)
swift test                  # test del nucleo
swift run MangaTraduci      # avvia l'app senza bundle
./scripts/build-app.sh      # build/MangaTraduci.app + zip, firmata ad hoc
```

La CI (`.github/workflows/ci.yml`) compila e testa il nucleo su Linux con il container `swift:6.0`, e su `macos-15` compila tutto, esegue i test e crea la `.app`.

## Ambiente di Michele

- Mac mini M4 con 16 GB di RAM e macOS 27. Ollama gira lì, su `localhost:11434`, ed è usato anche da PhotoPrism con `qwen2.5vl:7b`.
- Komga gira su un server Proxmox: i7-8700T, senza GPU. Il lavoro pesante si fa sul Mac e i CBZ vanno in una cartella della libreria di Komga, condivisa e montata sul Mac.
- I manga sono PDF in inglese.

## Regole di lavoro

- Scrivi a Michele in italiano. Il codice e i commenti nel codice sono in inglese, i testi dell'interfaccia in italiano.
- Prima di ogni tappa importante proponi il piano e aspetta l'approvazione di Michele.
- Il nucleo deve restare portabile: niente AppKit, CoreGraphics o Vision in `MangaCore`, perché i test girano anche su Linux.
- Ogni modifica al nucleo va accompagnata da test. Non dichiarare finita una modifica finché la CI non è verde.
- Non introdurre dipendenze esterne senza chiederlo.
- Nessun Developer ID e nessuna notarizzazione: la firma è ad hoc. Questa regola viene dal progetto selphyC1500print; chiedi a Michele se vale anche qui.
