# MangaTraduci

App per macOS che traduce manga in PDF dall'inglese all'italiano, tutto in locale e gratis, e salva il risultato come CBZ pronto per Komga.

Per ogni pagina:

1. **PDFKit** disegna la pagina come immagine (2400 px sul lato lungo, regolabile).
2. **Apple Vision** legge il testo inglese, riga per riga.
3. Le righe vicine vengono raggruppate in balloon e mandate a **Ollama**, una pagina alla volta, insieme alle battute della pagina precedente per tenere il filo del discorso.
4. Il testo inglese viene coperto con il colore del fondo del balloon e la traduzione viene scritta al suo posto con CoreText, alla dimensione più grande che ci sta.
5. Le pagine finiscono in `Titolo [ITA].cbz`, con un `ComicInfo.xml` che dice a Komga che il volume è in italiano e (se vuoi) che si legge da destra a sinistra.

Nessun dato esce dal Mac.

## Requisiti

- macOS 14 o successivo su Apple Silicon.
- [Ollama](https://ollama.com) installato (l'app lo avvia da sola se è spento).
- Un modello di Ollama. Con 16 GB di RAM il predefinito è `qwen3:8b` (circa 5 GB). Se usi Ollama anche per altro (per esempio la visione per PhotoPrism), evita di tenere caricati due modelli grandi nello stesso momento. L'app può scaricare il modello dal pulsante **Scarica**.

## Compilare

```bash
git clone https://github.com/mik12358/Mangatranslator.git
cd MangaTraduci
./scripts/build-app.sh
open build
```

Lo script crea `build/MangaTraduci.app` firmata ad hoc (senza Developer ID): la prima volta aprila con clic destro → **Apri**.

Per provarla senza creare il bundle: `swift run MangaTraduci`.

Ogni push su GitHub compila l'app su macOS, esegue i test e allega lo zip dell'app ai risultati della CI.

## Uso

1. Trascina nella finestra i PDF o le cartelle che li contengono.
2. Scegli la cartella di destinazione: di solito una cartella della libreria di Komga (anche una condivisione SMB o NFS montata sul Mac). Se non scegli nulla, il CBZ va accanto al PDF.
3. Premi **Traduci**. A destra vedi l'ultima pagina, originale e tradotta.
4. In Komga lancia la scansione della libreria.

I volumi già tradotti vengono saltati (puoi cambiare questo comportamento nelle Impostazioni). Il CBZ viene scritto in un file temporaneo e rinominato solo alla fine, quindi un'interruzione non lascia file a metà nella libreria.

Nelle Impostazioni (⌘,) puoi cambiare carattere, maiuscolo, risoluzione, qualità JPEG, indirizzo di Ollama e modello.

## Limiti

- Funziona meglio con balloon dal fondo uniforme (bianco o colore pieno). Il testo sopra il disegno viene coperto solo riga per riga e scritto con un contorno: è leggibile, ma non pulito come un ritocco a mano.
- Le onomatopee disegnate non vengono riconosciute come testo e restano in inglese.
- L'OCR di Vision legge bene il lettering maiuscolo dei manga, ma con caratteri molto stilizzati può sbagliare. Il modello è istruito a correggere gli errori evidenti.
- Una pagina richiede in genere qualche secondo; la parte lenta è la traduzione.

## Struttura

- `Sources/MangaCore`: parti portabili (scrittura dei CBZ, raggruppamento delle righe, prompt e lettura della risposta, client di Ollama). Compilano e sono testate anche su Linux.
- `Sources/MangaTraduci`: l'app (PDFKit, Vision, CoreText, SwiftUI).
- `Tests/MangaCoreTests`: test del nucleo.
