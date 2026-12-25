import MangaCore
import SwiftUI

/// Shown while the list is empty: where to drop the books, and the two things
/// to set before the first translation.
struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: Design.xl) {
                    VStack(spacing: Design.xs) {
                        Text("Translate manga on your Mac").font(.title2.weight(.semibold))
                        Text("Add a book, choose the languages and click Translate. The original PDF is never changed.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    Button { MainView.choose(into: model) } label: {
                        VStack(spacing: Design.m) {
                            Image(systemName: "books.vertical")
                                .font(.system(size: 40, weight: .light))
                                .foregroundStyle(Design.link)
                            Text("Drop manga PDFs here").font(.headline)
                            Text("or click to choose files or folders").font(.callout).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 190)
                        .background(Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: Design.largeCorner))
                        .overlay(RoundedRectangle(cornerRadius: Design.largeCorner)
                            .strokeBorder(Design.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])))
                        .contentShape(RoundedRectangle(cornerRadius: Design.largeCorner))
                    }
                    .buttonStyle(.plain)
                    HStack(alignment: .top, spacing: Design.l) {
                        card("Languages") { LanguageOptions() }
                        card("Save to") {
                            OutputFolderOptions()
                            Caption("For Komga, choose a folder of your library.")
                        }
                        card("Translator") { OllamaOptions() }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 860)
                .padding(Design.xl)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
    }

    private func card(_ title: String, @ViewBuilder content: @escaping () -> some View) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Design.m) {
                Text(title).font(.headline)
                content()
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}
