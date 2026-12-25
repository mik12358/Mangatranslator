import MangaCore
import PDFKit
import SwiftUI

struct PreviewPane: View {
    @EnvironmentObject private var model: AppModel
    @State private var showBalloons = false
    @State private var original: CGImage?
    @State private var translated: CGImage?
    @State private var editing: BalloonEdit?
    @FocusState private var focused: Bool

    /// A balloon being corrected.
    struct BalloonEdit: Identifiable {
        let id = UUID()
        let bookID: AppModel.Job.ID
        let pageIndex: Int
        let balloonIndex: Int
        let balloon: BalloonInfo
    }

    var body: some View {
        Group {
            if let job = model.coverJob {
                BookCover(job: job)
            } else if let book = model.reviewBook, let page = model.reviewPage {
                VStack(spacing: Design.m) {
                    header(book, page)
                    HStack(spacing: Design.l) {
                        InspectablePage(image: original, imageSize: page.imageSize, title: "Original",
                                        balloons: page.balloons, showAll: showBalloons)
                        InspectablePage(image: translated, imageSize: page.imageSize, title: "Translated",
                                        balloons: page.balloons, showAll: showBalloons,
                                        onSelect: book.editableID == nil || model.isEditing ? nil : { index in
                                            editing = BalloonEdit(bookID: book.id, pageIndex: model.reviewPageIndex,
                                                                  balloonIndex: index, balloon: page.balloons[index])
                                        })
                    }
                    .frame(maxHeight: .infinity)
                    .task(id: page.id) { await load(page, from: book.pdf) }
                    PageStrip(book: book)
                }
                .padding(Design.l)
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) {
            model.stepPage(-1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            model.stepPage(1)
            return .handled
        }
        .onTapGesture { focused = true }
        .sheet(item: $editing) { edit in
            BalloonEditor(edit: edit) { text in
                model.correct(reviewID: edit.bookID, pageIndex: edit.pageIndex, balloonIndex: edit.balloonIndex,
                              text: text)
            }
        }
    }

    // MARK: - Header

    private func header(_ book: AppModel.ReviewBook, _ page: AppModel.ReviewPage) -> some View {
        HStack(spacing: Design.m) {
            VStack(alignment: .leading, spacing: Design.xxs) {
                if model.reviewBooks.count > 1 {
                    bookMenu(book)
                } else {
                    Text(book.title).font(.headline).lineLimit(1).truncationMode(.middle)
                }
                corrections(book)
            }
            Spacer(minLength: Design.s)
            if model.isRunning && !model.followProgress {
                Button("Go to Current Page") { model.followRun() }
                    .help("Follow the translation page by page again")
            }
            HStack(spacing: Design.s) {
                Button { model.stepPage(-1) } label: { Image(systemName: "chevron.left") }
                    .disabled(model.reviewPageIndex <= 0)
                    .help("Previous page (←)")
                    .accessibilityLabel("Previous page")
                Text("Page \(page.pageNumber)  (\(model.reviewPageIndex + 1) of \(book.pages.count))")
                    .monospacedDigit()
                    .fixedSize()
                    .help("\(page.balloons.count) balloons, " + String(format: "%.1f s", page.seconds)
                          + ". \(book.scopeLabel), \(book.model)")
                Button { model.stepPage(1) } label: { Image(systemName: "chevron.right") }
                    .disabled(model.reviewPageIndex >= book.pages.count - 1)
                    .help("Next page (→)")
                    .accessibilityLabel("Next page")
            }
            Toggle(isOn: $showBalloons) { Label("Balloons", systemImage: "bubble.left.and.text.bubble.right") }
                .toggleStyle(.button)
                .help("Outline every balloon. Blue: translated. Purple: sounds left as they are. "
                      + "Orange: not translated.")
        }
    }

    private func corrections(_ book: AppModel.ReviewBook) -> some View {
        // In a narrow window the hint gives way to the button.
        ViewThatFits(in: .horizontal) {
            corrections(book, hint: true)
            corrections(book, hint: false)
        }
    }

    private func corrections(_ book: AppModel.ReviewBook, hint: Bool) -> some View {
        HStack(spacing: Design.xs) {
            if model.isEditing {
                ProgressView().controlSize(.mini)
                Text("Lettering the correction…")
            } else if book.editableID == nil {
                if hint { Text("Point at a balloon to read both texts") }
            } else {
                if hint { Text("Click a translated balloon to correct it") }
                if book.saved {
                    Label("Saved", systemImage: "bookmark.fill")
                        .help("This book can be opened again after quitting, from Saved Books.")
                } else {
                    Button("Save for Later") { model.saveForCorrections(book.id) }
                        .buttonStyle(LinkButtonStyle())
                        .help("Keep this book's pages after quitting, to correct it in a later session "
                              + "(Saved Books). Otherwise corrections are possible until the app quits.")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func bookMenu(_ book: AppModel.ReviewBook) -> some View {
        Menu {
            ForEach(model.reviewBooks.reversed()) { candidate in
                Button("\(candidate.title) · \(candidate.scopeLabel) · \(candidate.pages.count) pages") {
                    model.showReview(of: candidate.id)
                }
            }
        } label: {
            Text(book.title).font(.headline)
        }
        .menuStyle(.borderlessButton)
        .frame(maxWidth: 320, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .help("Choose a translated book to review")
    }

    /// The translated page from its JPEG; the original rendered again from
    /// the PDF, smaller, so that no full-size images are kept in memory.
    private func load(_ page: AppModel.ReviewPage, from pdf: URL) async {
        let jpeg = page.jpeg
        let number = page.pageNumber
        let lettered = await Task.detached { ImageEncoding.decode(jpeg) }.value
        // Browsing fast: a page left behind must not replace the current one.
        guard !Task.isCancelled else { return }
        translated = lettered
        let rendered = await Task.detached { () -> CGImage? in
            guard let document = PDFDocument(url: pdf), let pdfPage = document.page(at: number - 1) else { return nil }
            return PDFRasterizer.render(pdfPage, longSide: 1600)
        }.value
        guard !Task.isCancelled else { return }
        original = rendered
    }
}

/// Thumbnails of the translated pages of a book.
struct PageStrip: View {
    @EnvironmentObject private var model: AppModel
    let book: AppModel.ReviewBook

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: true) {
                LazyHStack(spacing: 6) {
                    ForEach(Array(book.pages.enumerated()), id: \.element.id) { index, page in
                        VStack(spacing: 2) {
                            Group {
                                if let thumbnail = page.thumbnail {
                                    Image(decorative: thumbnail, scale: 1)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                } else {
                                    Rectangle().fill(.quaternary)
                                }
                            }
                            .frame(height: 70)
                            .overlay(
                                Rectangle().stroke(index == model.reviewPageIndex ? Design.accent : .clear,
                                                   lineWidth: 2)
                            )
                            Text("\(page.pageNumber)").font(.caption2).foregroundStyle(.secondary)
                        }
                        .id(page.id)
                        .onTapGesture {
                            model.followProgress = false
                            model.showPage(index)
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: 92)
            .onChange(of: model.reviewPageIndex) { _, index in
                if index < book.pages.count {
                    withAnimation { proxy.scrollTo(book.pages[index].id, anchor: .center) }
                }
            }
        }
    }
}

/// A page image with an invisible hot spot on each balloon: pointing at it
/// outlines the balloon and shows the source and translated text.
struct InspectablePage: View {
    let image: CGImage?
    let imageSize: CGSize
    let title: String
    let balloons: [BalloonInfo]
    var showAll = false
    /// Called with the balloon's index when it is clicked; nil when clicks do nothing.
    var onSelect: ((Int) -> Void)?
    @State private var hovered: BalloonInfo.ID?

    var body: some View {
        VStack {
            Group {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                } else {
                    Rectangle().fill(.quaternary).overlay(ProgressView())
                }
            }
            .aspectRatio(imageSize.width / max(1, imageSize.height), contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    let scaleX = geometry.size.width / max(1, imageSize.width)
                    let scaleY = geometry.size.height / max(1, imageSize.height)
                    ForEach(Array(balloons.enumerated()), id: \.element.id) { index, balloon in
                        Rectangle()
                            .fill(Color.blue.opacity(hovered == balloon.id ? 0.12 : 0.001))
                            .overlay(
                                Rectangle().stroke(color(balloon.kind),
                                                   lineWidth: hovered == balloon.id || showAll ? 2 : 0)
                            )
                            .frame(width: balloon.rect.width * scaleX, height: balloon.rect.height * scaleY)
                            .position(x: balloon.rect.midX * scaleX, y: balloon.rect.midY * scaleY)
                            .onHover { inside in
                                if inside { hovered = balloon.id } else if hovered == balloon.id { hovered = nil }
                            }
                            .help(help(balloon) + (onSelect == nil ? "" : "\nClick to correct it."))
                            .onTapGesture { onSelect?(index) }
                    }
                }
            }
            .shadow(radius: 2)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func color(_ kind: BalloonInfo.Kind) -> Color {
        switch kind {
        case .translated: return .blue
        case .sound: return .purple
        case .untranslated: return .orange
        }
    }

    private func help(_ balloon: BalloonInfo) -> String {
        switch balloon.kind {
        case .translated: return "Read: \(balloon.source)\nTranslation: \(balloon.translation)"
        case .sound: return "Read: \(balloon.source)\n(a sound: left as it is)"
        case .untranslated: return "Read: \(balloon.source)\n(the model gave no translation: left as it is)"
        }
    }
}

/// Corrects the translation of one balloon.
struct BalloonEditor: View {
    let edit: PreviewPane.BalloonEdit
    let onSave: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Correct the Translation").font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                Text("Read in the original").font(.caption).foregroundStyle(.secondary)
                Text(edit.balloon.source).textSelection(.enabled)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Translation").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.body)
                    .frame(minHeight: 90)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.quaternary))
            }
            Text("The page is lettered again and the CBZ or PDF is rewritten. The correction is also used "
                 + "when this book is translated again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Keep Original") {
                    onSave(nil)
                    dismiss()
                }
                .help("Leave the original lettering in this balloon")
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(trimmed)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(Design.accent)
                .disabled(trimmed.isEmpty)
            }
        }
        .padding(Design.xl)
        .frame(width: 480)
        .onAppear { text = edit.balloon.translation }
    }
}

/// The cover of a book that has no translated pages to show.
struct BookCover: View {
    @EnvironmentObject private var model: AppModel
    let job: AppModel.Job
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: Design.m) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Design.xs))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                    .layoutPriority(-1)
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }
            Text(job.title).font(.headline).lineLimit(1).truncationMode(.middle)
            Text(note).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if model.isRunning && !model.followProgress {
                Button("Go to Current Page") { model.followRun() }
            }
        }
        .padding(Design.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: job.url) {
            image = nil
            let cover = await Covers.render(job.url, longSide: 1400)
            if !Task.isCancelled { image = cover }
        }
    }

    private var note: String {
        switch job.status {
        case .running where job.isExporting: return "Reading the text for the external LLM."
        case .running: return "The first translated page will appear here in a moment."
        case .done, .skipped: return "Translated earlier. Only books translated in this session, or kept in "
            + "Saved Books, can be reviewed here."
        case .exported: return "Exported. When the external LLM has replied, drop its file here."
        case .failed, .cancelled, .idle, .queued:
            return "\(job.pageCount) pages. The translated pages will appear here, next to the originals."
        }
    }
}
