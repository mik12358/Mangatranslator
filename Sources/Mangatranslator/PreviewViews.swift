import SwiftUI

struct PreviewPane: View {
    @EnvironmentObject private var model: AppModel
    @State private var showBalloons = false

    var body: some View {
        Group {
            if let page = model.lastPage {
                VStack(spacing: 8) {
                    HStack {
                        Text("Page \(page.pageNumber) · \(page.balloons.count) balloons · "
                             + String(format: "%.1f s", page.seconds))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Toggle("Show balloons", isOn: $showBalloons)
                            .toggleStyle(.checkbox)
                    }
                    .font(.callout)
                    HStack(spacing: 12) {
                        InspectablePage(image: page.original, title: "Original",
                                        balloons: page.balloons, showAll: showBalloons)
                        InspectablePage(image: page.translated, title: "Translated",
                                        balloons: page.balloons, showAll: showBalloons)
                    }
                    Text("Point at a balloon to see the text that was read and its translation.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding()
            } else {
                Text("The last translated page appears here, next to the original.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

/// A page image with an invisible hot spot on each balloon: pointing at it
/// outlines the balloon and shows the English and Italian text.
struct InspectablePage: View {
    let image: CGImage
    let title: String
    let balloons: [BalloonInfo]
    var showAll = false
    @State private var hovered: BalloonInfo.ID?

    var body: some View {
        VStack {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .overlay {
                    GeometryReader { geometry in
                        let scaleX = geometry.size.width / CGFloat(max(1, image.width))
                        let scaleY = geometry.size.height / CGFloat(max(1, image.height))
                        ForEach(balloons) { balloon in
                            Rectangle()
                                .fill(Color.accentColor.opacity(hovered == balloon.id ? 0.12 : 0.001))
                                .overlay(
                                    Rectangle().stroke(
                                        balloon.keptInEnglish ? Color.orange : Color.accentColor,
                                        lineWidth: hovered == balloon.id || showAll ? 2 : 0)
                                )
                                .frame(width: balloon.rect.width * scaleX, height: balloon.rect.height * scaleY)
                                .position(x: balloon.rect.midX * scaleX, y: balloon.rect.midY * scaleY)
                                .onHover { inside in
                                    if inside { hovered = balloon.id } else if hovered == balloon.id { hovered = nil }
                                }
                                .help("EN: \(balloon.source)\nIT: \(balloon.translation)"
                                      + (balloon.keptInEnglish ? "\n(left in English)" : ""))
                        }
                    }
                }
                .shadow(radius: 2)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
