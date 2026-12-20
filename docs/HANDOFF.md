# Passaggio a Claude Code (20 dicembre 2026)

Il progetto è stato scritto in una chat di Claude senza compilatore Swift e senza accesso a GitHub. **Il codice non è mai stato compilato né eseguito.** Il primo obiettivo è quindi portare la CI al verde e provare l'app su un volume vero.

## Decisioni già prese da Michele

- **Traduzione gratuita e in locale**, con Ollama sul Mac mini M4. Il modello non è incorporato nell'app: Ollama c'è già e gestisce i modelli, e incorporarlo avrebbe significato un'app da diversi GB e due copie del modello in memoria.
- **Motore tutto nativo Swift**: Apple Vision per l'OCR, cancellazione e lettering fatti a mano. Michele ha scartato manga-image-translator (Python), che dà una qualità migliore ma richiede un ambiente Python di diversi GB. Si può riconsiderare come motore opzionale in futuro, ma solo se Michele lo chiede.
- **Repository GitHub** `mik12358/Mangatranslator`, creato con identificativi **SHA-256**: `actions/checkout` non lo sa scaricare, quindi la CI clona con `git clone` a mano. Serve un git recente (Ubuntu 24.04 o macOS).
- **Modello predefinito `qwen3:8b`**, scelto per i 16 GB di RAM.

## Scelte di progetto (proposte da Claude, non discusse in dettaglio)

- Uscita in CBZ con le pagine in JPEG (qualità 0,9, lato lungo 2400 px), file `Titolo [ITA].cbz`.
- `ComicInfo.xml` con `LanguageISO=it` e, se attivo, `Manga=YesAndRightToLeft`.
- Il CBZ viene scritto in `.nome.part` e rinominato alla fine. I volumi già tradotti vengono saltati, a meno che non sia attiva l'opzione per sovrascriverli.
- La traduzione si fa una pagina alla volta, con una risposta JSON `{"1": "..."}`. Al modello vengono passate anche le ultime 10 battute come contesto. Se mancano righe la richiesta viene ripetuta una volta; quello che manca ancora resta in inglese.
- Per i modelli con capacità `thinking` (letta da `/api/show`) viene inviato `think: false`.
- Lettering in maiuscolo con il carattere `AvenirNextCondensed-DemiBold`, entrambi modificabili nelle Impostazioni.
- L'interfaccia è solo in italiano. Per selphyC1500print Michele aveva scelto l'inglese di default con l'opzione dell'italiano: chiedergli se vuole lo stesso qui.

## Come funziona la parte di immagine

- `TextBlockGrouper`: unisce due righe quando hanno altezza simile, lo spazio verticale tra loro è inferiore a 0,9 volte l'altezza della riga, e si sovrappongono in orizzontale oppure hanno il centro allineato. Ricompone le parole spezzate con il trattino a fine riga. I blocchi sono ordinati dall'alto in basso e, sulla stessa fascia, da destra a sinistra.
- `PageEditor`:
  1. Prende il colore di fondo come mediana dei pixel sul bordo del riquadro del testo. Il fondo è considerato "uniforme" se almeno l'80% di quei pixel è entro ±48 da quel colore.
  2. Se il fondo è uniforme, cancella con un rettangolo arrotondato su tutto il blocco; altrimenti solo riga per riga, e poi scrive il testo con un contorno.
  3. Allarga lo spazio disponibile cercando righe e colonne libere attorno al testo, e ne usa metà.
  4. Sceglie la dimensione del carattere con una ricerca binaria tra 0,45 e 1,25 volte l'altezza della riga originale.

## Punti da verificare per primi

1. **Compilazione.** Errori probabili nelle API SwiftUI e CoreText, e avvisi di concorrenza Swift 6. Il pacchetto usa `swift-tools-version:5.9`, quindi linguaggio Swift 5.
2. **`@main` in `Views.swift`.** Il target eseguibile non ha un `main.swift`: verificare che SwiftPM lo accetti.
3. **CI Linux.** Verificare che `URLSession.data(for:)` async e `CGRect.union` esistano in swift-corelibs-foundation 6.0. Se non ci sono, isolare il client o adattare il codice.
4. **`PDFRasterizer`.** Si suppone che `PDFPage.draw(with:to:)` applichi da solo la rotazione e l'origine del box. Va provato con un PDF che ha pagine ruotate.
5. **`PageEditor`.** Si suppone che la riga 0 della memoria del bitmap sia la riga in alto dell'immagine. Se le cancellazioni finiscono nel posto sbagliato, ribaltato in verticale, il problema è qui.
6. **Trascinamento.** Verificare che `dropDestination(for: URL.self)` funzioni dal Finder con file e cartelle.
7. **Qualità su un volume vero.** Le soglie di raggruppamento e di cancellazione, la dimensione del testo e la qualità della traduzione di `qwen3:8b` vanno tarate sui PDF di Michele.
8. **Tempi.** Misurare quanto ci vuole a pagina sul Mac mini M4.

## Prossimi passi proposti

1. Creare il repo, fare il push e portare la CI al verde.
2. Provare su un volume e correggere i problemi visibili.
3. Pubblicare la release 0.0.1 su GitHub, con lo zip della `.app` dalla CI.
4. Idee da discutere con Michele, senza farle prima che le approvi:
   - un glossario di nomi e termini per serie;
   - ripresa di un volume interrotto senza ricominciare da capo;
   - saltare le pagine senza testo senza chiamare il modello;
   - icona dell'app;
   - interfaccia in inglese con l'opzione dell'italiano;
   - uscita anche in PDF.
