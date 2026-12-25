import AppKit
import MangaCore
import PDFKit
import SwiftUI

/// Spacing, sizes, colours and small building blocks shared by every window,
/// after those of SELPHY CP1500 Print, so that the app looks like one product.
enum Design {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24

    static let corner: CGFloat = 8
    static let largeCorner: CGFloat = 12
    static let inspectorWidth: CGFloat = 280

    /// The red of the app's icon: filled controls and progress, in both appearances.
    static let accent = Color(.sRGB, red: 0.82, green: 0.20, blue: 0.165)
    /// The same red for small text, lighter on dark windows to stay readable.
    static let link = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 1, green: 0.47, blue: 0.43, alpha: 1)
            : NSColor(srgbRed: 0.75, green: 0.17, blue: 0.14, alpha: 1)
    })
}

/// A rounded panel on the window background.
struct Card<Content: View>: View {
    var padding: CGFloat = Design.l
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: Design.largeCorner))
            .overlay(RoundedRectangle(cornerRadius: Design.largeCorner)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}

struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A small explanation under a control.
struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A text button in the accent colour.
struct LinkButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? AnyShapeStyle(Design.link) : AnyShapeStyle(.tertiary))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

/// Covers of the books, rendered once from the first page of each PDF.
@MainActor
final class Covers {
    static let shared = Covers()
    private var thumbnails: [URL: CGImage] = [:]

    func thumbnail(of url: URL) async -> CGImage? {
        if let image = thumbnails[url] { return image }
        guard let image = await Self.render(url, longSide: 144) else { return nil }
        thumbnails[url] = image
        return image
    }

    static func render(_ url: URL, longSide: CGFloat) async -> CGImage? {
        await Task.detached(priority: .utility) { () -> CGImage? in
            autoreleasepool {
                guard let document = PDFDocument(url: url), let page = document.page(at: 0) else { return nil }
                return PDFRasterizer.render(page, longSide: longSide)
            }
        }.value
    }
}

struct CoverThumbnail: View {
    let url: URL
    var width: CGFloat = 34
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3).fill(.quaternary)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "book.closed").foregroundStyle(.secondary)
            }
        }
        .frame(width: width, height: width * 1.42)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.15), lineWidth: 0.5))
        .task(id: url) { image = await Covers.shared.thumbnail(of: url) }
        .accessibilityHidden(true)
    }
}

extension LogEntry.Level {
    var symbol: String {
        switch self {
        case .info: return "info.circle"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .info: return .secondary
        case .warning: return .orange
        case .error: return .red
        }
    }
}

extension String {
    /// "pulling manifest" → "Pulling manifest"
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}

/// Asks for a folder; nil when cancelled.
@MainActor
func chooseFolder(_ message: String) -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.message = message
    return panel.runModal() == .OK ? panel.url : nil
}
