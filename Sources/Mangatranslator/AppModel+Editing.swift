import AppKit
import Foundation
import MangaCore
import PDFKit

/// Hand corrections of translated books, and books saved for later sessions.
extension AppModel {
    func attachEditable(_ editableID: String?, toReview id: Job.ID) {
        guard let editableID, let index = reviewBooks.firstIndex(where: { $0.id == id }) else { return }
        reviewBooks[index].editableID = editableID
        reviewBooks[index].saved = EditableStore.load(editableID)?.saved ?? false
    }

    func refreshSavedBooks() {
        savedBooks = EditableStore.all().filter(\.saved)
    }

    /// Keeps the book's pages after quitting, to correct it in later sessions.
    func saveForCorrections(_ reviewID: Job.ID) {
        guard let index = reviewBooks.firstIndex(where: { $0.id == reviewID }),
              let editableID = reviewBooks[index].editableID,
              var book = EditableStore.load(editableID) else { return }
        book.saved = true
        do {
            try EditableStore.save(book)
            for other in reviewBooks.indices where reviewBooks[other].editableID == editableID {
                reviewBooks[other].saved = true
            }
            refreshSavedBooks()
            log.add(.info, "Saved “\(book.title)” for corrections: open it again later from Tools › Saved Books.")
        } catch {
            log.add(.error, "“\(book.title)” could not be saved: \(error.localizedDescription)")
        }
    }

    /// Deletes the kept pages of saved books. Translated files and the
    /// corrections already made stay.
    func deleteSaved(_ ids: Set<String>) {
        for id in ids {
            let title = EditableStore.load(id)?.title ?? id
            EditableStore.remove(id)
            for index in reviewBooks.indices where reviewBooks[index].editableID == id {
                reviewBooks[index].editableID = nil
                reviewBooks[index].saved = false
            }
            log.add(.info, "Deleted the kept pages of “\(title)”. Its translated files and corrections stay.")
        }
        refreshSavedBooks()
    }

    /// Opens a saved book in the preview, to browse and correct it.
    func openSaved(_ editableID: String) {
        if let open = reviewBooks.first(where: { $0.editableID == editableID }) {
            showReview(of: open.id)
            return
        }
        guard let book = EditableStore.load(editableID) else {
            log.add(.error, "This saved book is no longer on disk.")
            refreshSavedBooks()
            return
        }
        guard FileManager.default.fileExists(atPath: book.pdfPath) else {
            log.add(.error, "The PDF of “\(book.title)” is no longer at \(book.pdfPath). Put it back there to correct the book.")
            return
        }
        let folder = EditableStore.folder(editableID)
        Task {
            let pages = await Task.detached { () -> [ReviewPage] in
                book.pages.enumerated().compactMap { offset, record in
                    guard let jpeg = PageFile.read(folder.appendingPathComponent(record.file)) else { return nil }
                    return ReviewPage(ordinal: offset + 1, pageNumber: record.pageNumber, jpeg: jpeg,
                                      thumbnail: ImageEncoding.decode(jpeg).flatMap { ImageEncoding.thumbnail($0, maxSide: 240) },
                                      imageSize: CGSize(width: record.width, height: record.height),
                                      balloons: record.balloons.map(BalloonInfo.init(record:)), seconds: record.seconds)
                }
            }.value
            // Opened twice in a row: one copy is enough.
            if let open = reviewBooks.first(where: { $0.editableID == editableID }) {
                showReview(of: open.id)
                return
            }
            var review = ReviewBook(id: UUID(), title: book.title, pdf: URL(fileURLWithPath: book.pdfPath),
                                    scopeLabel: book.scopeLabel, model: book.label, pages: pages)
            review.editableID = editableID
            review.saved = true
            reviewBooks.append(review)
            trimReviews()
            showReview(of: review.id)
            log.add(.info, "Opened “\(book.title)” (\(pages.count) pages): click a balloon in the translated page to correct it.")
        }
    }

    /// Replaces a balloon's translation (nil keeps the original), letters the
    /// page again and rewrites the CBZ and/or PDF. The correction is kept
    /// for later translations of the same book.
    func correct(reviewID: Job.ID, pageIndex: Int, balloonIndex: Int, text: String?) {
        guard !isEditing, let bookIndex = reviewBooks.firstIndex(where: { $0.id == reviewID }),
              pageIndex < reviewBooks[bookIndex].pages.count,
              let editableID = reviewBooks[bookIndex].editableID else { return }
        guard var book = EditableStore.load(editableID) else {
            log.add(.error, "The kept pages of “\(reviewBooks[bookIndex].title)” are no longer there, so it cannot be corrected.")
            return
        }
        let pageNumber = reviewBooks[bookIndex].pages[pageIndex].pageNumber
        guard let recordIndex = book.pages.firstIndex(where: { $0.pageNumber == pageNumber }),
              balloonIndex < book.pages[recordIndex].balloons.count else { return }
        let pdf = URL(fileURLWithPath: book.pdfPath)
        guard FileManager.default.fileExists(atPath: pdf.path), BookIdentity.key(for: pdf) == book.bookKey else {
            log.add(.error, "The PDF of “\(book.title)” has moved or changed since it was translated; "
                    + "corrections need the same PDF.")
            return
        }
        let balloonID = book.pages[recordIndex].balloons[balloonIndex].id
        let source = book.pages[recordIndex].balloons[balloonIndex].source
        book.setTranslation(text, balloon: balloonID)
        let page = book.pages[recordIndex]
        let snapshot = book
        isEditing = true
        Task {
            defer { isEditing = false }
            do {
                let lettered = try await Task.detached { try Self.reletter(page, of: snapshot) }.value
                try EditableStore.save(snapshot)

                var corrections = CorrectionStore.load(bookKey: snapshot.bookKey, target: snapshot.targetCode)
                corrections.set(text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", for: balloonID, source: source)
                do {
                    try CorrectionStore.save(corrections, bookKey: snapshot.bookKey, target: snapshot.targetCode)
                } catch {
                    log.add(.warning, "The correction of \(balloonID) could not be kept for later translations: "
                            + error.localizedDescription)
                }

                // The correction is saved by now: show it even if the
                // files cannot be written.
                var written: [URL] = []
                var writeError: Error?
                do {
                    written = try await Task.detached { try Self.writeOutputs(of: snapshot) }.value
                } catch {
                    writeError = error
                }

                for index in reviewBooks.indices where reviewBooks[index].editableID == editableID {
                    guard let position = reviewBooks[index].pages.firstIndex(where: { $0.pageNumber == pageNumber }) else { continue }
                    let old = reviewBooks[index].pages[position]
                    reviewBooks[index].pages[position] = ReviewPage(
                        ordinal: old.ordinal, pageNumber: old.pageNumber, jpeg: lettered.jpeg,
                        thumbnail: lettered.thumbnail, imageSize: old.imageSize,
                        balloons: page.balloons.map(BalloonInfo.init(record:)), seconds: old.seconds)
                }

                let what = text.map { "“\($0)”" } ?? "the original text"
                log.add(.info, "Corrected \(balloonID) of “\(snapshot.title)” to \(what)"
                        + (written.isEmpty ? "." : "; rewrote " + written.map(\.lastPathComponent).joined(separator: ", ") + "."))
                let missing = snapshot.outputs.count - written.count
                if let writeError {
                    log.add(.error, "The files of “\(snapshot.title)” could not be rewritten: "
                            + "\(writeError.localizedDescription) Correct any balloon again to retry.")
                } else if missing > 0 {
                    log.add(.warning, "\(missing) output file\(missing == 1 ? "" : "s") of “\(snapshot.title)” could not be "
                            + "rewritten because the folder is not reachable (is the library share mounted?). "
                            + "Correct any balloon again once it is, to rewrite them.")
                }
                if !lettered.overflowing.isEmpty {
                    log.add(.warning, "\(balloonID): the text does not fit even at the smallest size; shorten it.")
                }
            } catch {
                log.add(.error, "The correction of \(balloonID) could not be applied: \(error.localizedDescription)")
            }
        }
    }

    /// Letters one page of an editable book again and saves its JPEG.
    nonisolated static func reletter(_ page: PageRecord, of book: EditableBook) throws
        -> (jpeg: Data, thumbnail: CGImage?, overflowing: [String]) {
        guard let document = PDFDocument(url: URL(fileURLWithPath: book.pdfPath)),
              let pdfPage = document.page(at: page.pageNumber - 1),
              let original = PDFRasterizer.render(pdfPage, longSide: CGFloat(book.longSide)) else {
            throw ImagingError.cannotOpenPDF
        }
        let target = Language.with(code: book.targetCode) ?? .italian
        let style = LetteringStyle(fontName: book.fontName, uppercase: book.uppercase, localeCode: target.code,
                                   wordsUseSpaces: target.usesSpaces)
        let chosen = page.balloons.filter { $0.kind == .translated }
        var image = original
        var overflowing: [String] = []
        if !chosen.isEmpty, let editor = PageEditor(image: original, style: style) {
            if let edited = editor.apply(blocks: chosen.map(\.block),
                                         translations: chosen.map { $0.translation ?? $0.source }) {
                image = edited
            }
            overflowing = editor.overflowing
        }
        let jpeg = try ImageEncoding.jpeg(image, quality: book.jpegQuality)
        try jpeg.write(to: EditableStore.folder(book.id).appendingPathComponent(page.file), options: .atomic)
        return (jpeg, ImageEncoding.thumbnail(image, maxSide: 240), overflowing)
    }

    /// Writes the book's CBZ and/or PDF again from its kept pages. Outputs
    /// whose folder is not reachable are skipped.
    nonisolated static func writeOutputs(of book: EditableBook) throws -> [URL] {
        let folder = EditableStore.folder(book.id)
        let target = Language.with(code: book.targetCode) ?? .italian
        var written: [URL] = []
        for path in book.outputs {
            let output = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: output.deletingLastPathComponent().path) else { continue }
            if output.pathExtension.lowercased() == "pdf" {
                try OutputWriter.writePDF(pages: book.pages.map {
                    (jpeg: folder.appendingPathComponent($0.file), size: CGSize(width: $0.pointWidth, height: $0.pointHeight))
                }, to: output, title: book.title)
            } else {
                let info = ComicInfo.xml(title: book.title, pageCount: book.pages.count, rightToLeft: book.rightToLeft,
                                         language: target)
                try OutputWriter.writeCBZ(pages: book.pages.map { folder.appendingPathComponent($0.file) },
                                          to: output, comicInfo: info)
            }
            written.append(output)
        }
        return written
    }
}
