import SwiftUI

/// The open windows with their pictures; a letter switches to one.
struct WindowsPage: View {
    let model: NotchModel
    let controller: NotchController

    private let columns = Array(repeating: GridItem(.fixed(NotchLayout.cardWidth), spacing: NotchLayout.gap), count: NotchLayout.columns)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !Paster.isAllowed {
                NoticeRow(text: "Za prelazak na tačan prozor treba Accessibility.", button: "Dozvoli") { Paster.askForAccess() }
            } else if !ScreenAccess.isAllowed {
                NoticeRow(text: "Za sličice i naslove treba Screen Recording.", button: "Dozvoli") { ScreenAccess.ask() }
            }
            if model.windows.isEmpty {
                Text("Nema otvorenih prozora.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: columns, spacing: NotchLayout.gap) {
                            ForEach(Array(model.windows.enumerated()), id: \.element.id) { index, window in
                                WindowTile(window: window, image: model.windowImages[window.id], isHighlighted: model.highlight == index) {
                                    controller.show(window)
                                }
                                .id(index)
                            }
                        }
                    }
                    .frame(height: height)
                    .onChange(of: model.highlight) { _, index in
                        if let index { proxy.scrollTo(index) }
                    }
                }
                HStack(spacing: 8) {
                    ForEach(WindowPlace.allCases, id: \.self) { place in
                        Button { controller.moveHighlightedWindow(to: place) } label: { Label(place.title, systemImage: place.symbolName) }
                    }
                    if let partner = model.windows.partner(of: model.highlight ?? 0) {
                        Button { controller.pairHighlightedWindow() } label: {
                            Label("Uporedo: \(partner.appName)", systemImage: "rectangle.split.2x1").lineLimit(1)
                        }
                    }
                }
                .buttonStyle(NotchButtonStyle())
                Text("Slovo ili Enter otvara   Strelice biraju   ⌘ i strelica raspoređuje   Tab ide dalje")
                    .font(.system(size: 11))
                    .foregroundStyle(Winter.secondary)
            }
        }
    }

    private var height: CGFloat {
        let rows = min((model.windows.count + NotchLayout.columns - 1) / NotchLayout.columns, 2)
        return CGFloat(rows) * WindowTile.height + CGFloat(max(rows - 1, 0)) * NotchLayout.gap
    }
}

private struct WindowTile: View {
    static let height: CGFloat = 122
    let window: OpenWindow
    let image: CGImage?
    let isHighlighted: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                picture
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(window.title.isEmpty ? window.appName : window.title)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .foregroundStyle(isHighlighted ? Winter.navy : .white)
            .padding(7)
            .frame(height: Self.height)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Winter.fill(isHighlighted, isHovering))
            )
            .overlay(alignment: .topLeading) {
                if let letter = window.letter {
                    Text(String(letter).uppercased())
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 22, height: 22)
                        .foregroundStyle(Winter.navy)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Winter.ice))
                        .padding(4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(window.appName), \(window.title)")
    }

    @ViewBuilder private var picture: some View {
        if let image {
            Image(decorative: image, scale: 2).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 4))
        } else if let icon = NSRunningApplication(processIdentifier: window.pid)?.icon {
            Image(nsImage: icon).resizable().scaledToFit().frame(width: 44, height: 44)
        }
    }
}
