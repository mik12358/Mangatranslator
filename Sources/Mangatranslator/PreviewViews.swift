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
        VStack(spacing: 10) {
            HStack(alignment: .top) {
                if let book = model.reviewBook {
                    VStack(alignment: .leading, spacing: 4) {
                        bookMenu(book)
                        corrections(book)
                    }
                }
                Spacer()
                SystemGauges()
            }
            if let book = model.reviewBook, let page = model.reviewPage {
                navigation(book, page)
                HStack(spacing: 12) {
                    InspectablePage(image: original, imageSize: page.imageSize, title: "Original",
                                    balloons: page.balloons, showAll: showBalloons)
                    InspectablePage(image: translated, imageSize: page.imageSize, title: "Translated",
                                    balloons: page.balloons, showAll: showBalloons,
                                    onSelect: book.editableID == nil || model.isEditing ? nil : { index in
                                        editing = BalloonEdit(bookID: book.id, pageIndex: model.reviewPageIndex,
                                                              balloonIndex: index, balloon: page.balloons[index])
                                    })
                }
                .task(id: page.id) { await load(page, from: book.pdf) }
                PageStrip(book: book)
                Text("Point at a balloon to see the text that was read and its translation"
                     + (book.editableID == nil ? "" : "; click it in the translated page to correct it")
                     + ". Use ← and → to move between pages.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                Spacer()
                Text("Translated pages appear here, next to the original. You can browse them while "
                     + "the translation runs and afterwards.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
                Spacer()
            }
        }
        .padding()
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

    @ViewBuilder
    private func corrections(_ book: AppModel.ReviewBook) -> some View {
        HStack(spacing: 6) {
            if model.isEditing {
                ProgressView().controlSize(.small)
                Text("Lettering the correction…")
            } else if book.editableID == nil {
                Text("Corrections are possible once the book has finished.")
                    .foregroundStyle(.secondary)
            } else if book.saved {
                Label("Saved for corrections", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .help("This book can be opened again from Translate › Saved Books after quitting.")
            } else {
                Button("Save for Later Corrections") { model.saveForCorrections(book.id) }
                    .help("Keep this book's pages after quitting, to correct it in a later session "
                          + "(Translate › Saved Books). Otherwise corrections are possible until the app quits.")
            }
        }
        .font(.caption)
        .controlSize(.small)
    }

    private func bookMenu(_ book: AppModel.ReviewBook) -> some View {
        Menu {
            ForEach(model.reviewBooks.reversed()) { candidate in
                Button("\(candidate.title) · \(candidate.scopeLabel) · \(candidate.pages.count) pages") {
                    model.showReview(of: candidate.id)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(book.title).lineLimit(1)
                Text("\(book.scopeLabel) · \(book.model)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .menuStyle(.borderlessButton)
        .frame(maxWidth: 360, alignment: .leading)
        .help("Choose a translated book to review")
    }

    private func navigation(_ book: AppModel.ReviewBook, _ page: AppModel.ReviewPage) -> some View {
        HStack {
            Button { model.stepPage(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(model.reviewPageIndex <= 0)
                .help("Previous page")
            Text("Page \(page.pageNumber) (\(model.reviewPageIndex + 1) of \(book.pages.count))")
                .monospacedDigit()
            Button { model.stepPage(1) } label: { Image(systemName: "chevron.right") }
                .disabled(model.reviewPageIndex >= book.pages.count - 1)
                .help("Next page")
            Text("· \(page.balloons.count) balloons · " + String(format: "%.1f s", page.seconds))
                .foregroundStyle(.secondary)
            Spacer()
            if model.isRunning {
                Toggle("Follow progress", isOn: $model.followProgress)
                    .toggleStyle(.checkbox)
                    .onChange(of: model.followProgress) { _, follow in
                        if follow { model.showPage(Int.max) }
                    }
            }
            Toggle("Show balloons", isOn: $showBalloons)
                .toggleStyle(.checkbox)
        }
        .font(.callout)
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
                                Rectangle().stroke(index == model.reviewPageIndex ? Color.accentColor : .clear,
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
                            .fill(Color.accentColor.opacity(hovered == balloon.id ? 0.12 : 0.001))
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
        case .translated: return .accentColor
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
                .disabled(trimmed.isEmpty)
            }
        }
        .padding()
        .frame(width: 480)
        .onAppear { text = edit.balloon.translation }
    }
}

/// Speedometer-style gauges for memory, CPU and GPU.
struct SystemGauges: View {
    @StateObject private var monitor = SystemMonitor()

    var body: some View {
        HStack(spacing: 12) {
            gauge("RAM", value: monitor.memoryFraction,
                  detail: "Memory used: \(gb(monitor.memoryUsed)) of \(gb(monitor.memoryTotal)). "
                    + "Free: \(gb(monitor.memoryFree)).")
            VStack(alignment: .leading, spacing: 1) {
                Text("\(gb(monitor.memoryUsed)) used").monospacedDigit()
                Text("\(gb(monitor.memoryFree)) free").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption)
            gauge("CPU", value: monitor.cpu, detail: "Processor use, all cores together.")
            gauge("GPU", value: monitor.gpu, detail: "Graphics processor use (Ollama runs the model here).")
        }
        .task {
            while !Task.isCancelled {
                monitor.sample()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func gauge(_ title: String, value: Double?, detail: String) -> some View {
        VStack(spacing: 2) {
            Gauge(value: value ?? 0, in: 0...1) {
                Text(title)
            } currentValueLabel: {
                Text(value.map { "\(Int(($0 * 100).rounded()))" } ?? "–").monospacedDigit()
            }
            .gaugeStyle(.accessoryCircular)
            .tint(Gradient(colors: [.green, .yellow, .orange, .red]))
            .scaleEffect(0.85)
            .frame(width: 50, height: 50)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .help(detail)
    }

    private func gb(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
    }
}
