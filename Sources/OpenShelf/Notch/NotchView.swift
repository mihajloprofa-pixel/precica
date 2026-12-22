import SwiftUI

/// Lets the first click on a panel without the keyboard press a button.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The panel's look: black like the camera housing it hangs from.
struct NotchView: View {
    @Bindable var model: NotchModel
    let controller: NotchController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: NotchModel, controller: NotchController) {
        self.model = model
        self.controller = controller
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: model.topInset)
                header
                page
                    .padding(.horizontal, NotchLayout.margin)
                    .padding(.bottom, NotchLayout.margin)
            }
            .frame(width: NotchLayout.size.width, alignment: .topLeading)
            .background(
                UnevenRoundedRectangle(bottomLeadingRadius: 24, bottomTrailingRadius: 24, style: .continuous)
                    .fill(Color.black)
            )
            .onHover { controller.hoverResult($0) }
            Spacer(minLength: 0)
        }
        .frame(width: NotchLayout.size.width, height: NotchLayout.size.height, alignment: .top)
        .offset(y: model.isPresented || reduceMotion ? 0 : -NotchLayout.size.height)
        .opacity(model.isPresented ? 1 : 0)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.3, dampingFraction: 0.86), value: model.isPresented)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if [.formats, .papers, .snippetEditor].contains(model.page) {
                Button { controller.goBack() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Nazad")
            }
            Text(model.heading)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if model.isDropping {
                Text("Pusti na karticu")
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(0.7))
        .padding(.horizontal, NotchLayout.margin)
        .frame(height: NotchLayout.headerHeight)
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .cards: cardsPage
        case .formats, .papers: CardGrid(cards: model.pageCards, offset: 0, highlight: model.highlight, choose: controller.choose)
        case .clipboard: ClipboardPage(model: model, controller: controller)
        case .qr: QRPage(model: model, controller: controller)
        case .result: ResultPage(model: model, controller: controller)
        case .windows: WindowsPage(model: model, controller: controller)
        case .monitor: MonitorPage(monitor: model.monitor, controller: controller)
        case .snippets: SnippetsPage(model: model, controller: controller)
        case .snippetEditor: SnippetEditorPage(model: model, controller: controller)
        }
    }

    private var cardsPage: some View {
        VStack(alignment: .leading, spacing: NotchLayout.gap) {
            HStack(spacing: NotchLayout.gap) {
                ForEach(Array(model.topCards.enumerated()), id: \.element.id) { index, card in
                    CardButton(card: card, number: index + 1, isHighlighted: model.highlight == index) { controller.choose(card) }
                        .frame(width: NotchLayout.cardWidth, height: NotchLayout.cardHeight)
                }
            }
            if model.showsMore {
                CardGrid(cards: model.cards.more, offset: model.topCards.count, highlight: model.highlight, choose: controller.choose)
            }
        }
    }
}

private struct CardButton: View {
    let card: NotchCard
    let number: Int
    let isHighlighted: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: card.symbolName)
                    .font(.system(size: 19))
                    .frame(height: 24)
                Text(card.title)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isHighlighted ? Color.accentColor : Color.white.opacity(isHovering ? 0.2 : 0.11))
            )
            .overlay(alignment: .topLeading) {
                if number <= 9 {
                    Text("\(number)")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(6)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(card.title)
    }
}

private struct CardGrid: View {
    let cards: [NotchCard]
    /// How many numbered cards come before these.
    let offset: Int
    let highlight: Int?
    let choose: (NotchCard) -> Void

    private let columns = Array(repeating: GridItem(.fixed(NotchLayout.cardWidth), spacing: NotchLayout.gap), count: NotchLayout.columns)

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: NotchLayout.gap) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                        CardButton(card: card, number: offset + index + 1, isHighlighted: highlight == offset + index) { choose(card) }
                            .frame(height: 62)
                            .id(offset + index)
                    }
                }
            }
            .frame(height: height)
            .onChange(of: highlight) { _, index in
                if let index { proxy.scrollTo(index) }
            }
        }
    }

    /// Up to three rows; the rest scrolls.
    private var height: CGFloat {
        let rows = min((cards.count + NotchLayout.columns - 1) / NotchLayout.columns, 3)
        return CGFloat(rows) * 62 + CGFloat(max(rows - 1, 0)) * NotchLayout.gap
    }
}

private struct ClipboardPage: View {
    @Bindable var model: NotchModel
    let controller: NotchController
    @FocusState private var isSearching: Bool
    private let history = ClipboardHistory.shared
    private let preferences = Preferences.shared

    var body: some View {
        let clips = model.clips
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.6))
                TextField("Pretraži kopirano", text: $model.query)
                    .textFieldStyle(.plain)
                    .focused($isSearching)
                Button(preferences.keepsClipboard ? "Pauziraj" : "Nastavi") { preferences.keepsClipboard.toggle() }
                    .buttonStyle(NotchButtonStyle())
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.11)))

            if let notice { notice }

            if clips.isEmpty {
                Text(model.query.isEmpty ? "Još ništa nije kopirano." : "Nema rezultata.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(clips.enumerated()), id: \.element.id) { index, clip in
                                ClipRow(clip: clip, number: index + 1, isSelected: index == model.clipIndex, controller: controller)
                                    .id(clip.id)
                            }
                        }
                    }
                    .frame(height: min(CGFloat(clips.count) * 46, 260))
                    .onChange(of: model.clipIndex) { _, index in
                        if clips.indices.contains(index) { proxy.scrollTo(clips[index].id) }
                    }
                }
                Text("Enter lepi   ⌥Enter samo kopira   ⌘P zakači   ⌘⌫ briše")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .onAppear { isSearching = true }
    }

    private var notice: AnyView? {
        if !preferences.keepsClipboard {
            return AnyView(NoticeRow(text: "Pamćenje je pauzirano."))
        }
        if history.needsAccess {
            return AnyView(NoticeRow(text: "Kopiranje iz pregledača se ne pamti dok ne dozvoliš Accessibility.", button: "Dozvoli") { Paster.askForAccess() })
        }
        if history.isMemoryOnly {
            return AnyView(NoticeRow(text: "Keychain nije dostupan, pa se istorija briše kad zatvoriš aplikaciju."))
        }
        return nil
    }
}

struct NoticeRow: View {
    let text: String
    var button: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
            Text(text)
            Spacer(minLength: 0)
            if let button {
                Button(button, action: action).buttonStyle(NotchButtonStyle())
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.yellow)
    }
}

private struct ClipRow: View {
    let clip: ClipItem
    let number: Int
    let isSelected: Bool
    let controller: NotchController
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(clip.title)
                    .font(.system(size: 13))
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
            }
            Spacer(minLength: 0)
            if isHovering || clip.isPinned {
                Button { ClipboardHistory.shared.togglePin(clip) } label: {
                    Image(systemName: clip.isPinned ? "pin.fill" : "pin")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(clip.isPinned ? "Otkači" : "Zakači")
            }
            if isHovering {
                Button { ClipboardHistory.shared.remove(clip) } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Obriši")
            } else if number <= 9 {
                Text("⌘\(number)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.75) : Color.white.opacity(isHovering ? 0.12 : 0))
        )
        .contentShape(Rectangle())
        .onTapGesture { controller.use(clip) }
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var icon: some View {
        if let image = ClipboardHistory.shared.thumbnail(for: clip) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            Image(systemName: clip.symbolName).font(.system(size: 15))
        }
    }

    private var detail: String {
        let time = clip.date.formatted(date: .omitted, time: .shortened)
        return clip.appName.map { "\($0), \(time)" } ?? time
    }
}

private struct QRPage: View {
    @Bindable var model: NotchModel
    let controller: NotchController
    @FocusState private var isTyping: Bool

    var body: some View {
        let image = QRMaker.image(for: model.qrText, side: 480)
        HStack(alignment: .top, spacing: 16) {
            Group {
                if let image {
                    Image(decorative: image, scale: 2).resizable().interpolation(.none).scaledToFit()
                } else {
                    Image(systemName: "qrcode").font(.system(size: 60)).foregroundStyle(.white.opacity(0.3))
                }
            }
            .frame(width: 170, height: 170)
            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(image == nil ? 0.08 : 0)))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 10) {
                TextField("Tekst ili link", text: $model.qrText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .lineLimit(2...5)
                    .focused($isTyping)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.11)))
                if image == nil, !model.qrText.isEmpty {
                    Text("Tekst je predugačak za QR kod.").font(.system(size: 12)).foregroundStyle(.yellow)
                }
                HStack(spacing: 8) {
                    Button("Kopiraj") { controller.copyQR() }
                    Button("Sačuvaj") { controller.saveQR() }
                    Button("AirDrop") { controller.airDropQR() }
                }
                .buttonStyle(NotchButtonStyle())
                .disabled(image == nil)
                Spacer(minLength: 0)
            }
        }
        .frame(height: 170)
        .onAppear { isTyping = true }
    }
}

private struct ResultPage: View {
    let model: NotchModel
    let controller: NotchController

    var body: some View {
        if let result = model.result {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(NotchModel.name(of: result.saved))
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if !result.trashed.isEmpty {
                            Text(result.trashed.count == 1 ? "Original je u Trash-u" : "Originali su u Trash-u")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
                if result.isCapture {
                    captureButtons(result)
                } else {
                    HStack(spacing: 8) {
                        Button("AirDrop") { controller.airDropResult() }
                        Button("Kopiraj") { controller.copyResult() }
                        Button("Prikaži") { controller.revealResult() }
                        Spacer(minLength: 0)
                        if !result.trashed.isEmpty {
                            Button("Vrati original") { controller.restoreOriginals() }
                        }
                        if !result.originals.isEmpty {
                            Button(result.originals.count == 1 ? "Obriši original" : "Obriši originale") { controller.trashOriginals() }
                        }
                    }
                    .buttonStyle(NotchButtonStyle())
                }
            }
        }
    }

    private func captureButtons(_ result: NotchResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button("AirDrop") { controller.airDropResult() }
                Button("Kopiraj") { controller.copyResult() }
                Button("Označi") { controller.openCapture(in: .annotate) }
                Button("Zamuti") { controller.openCapture(in: .redact) }
                Button("Prikaži") { controller.revealResult() }
                Spacer(minLength: 0)
                Button("Obriši") { controller.trashCapture() }
            }
            if let file = result.saved.first, ScreenCapturer.shared.isTemporary(file) {
                HStack(spacing: 8) {
                    Text("Ide u Trash za \(ScreenCapturer.keptHours) sata.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.7))
                    Button("Zadrži") { controller.keepCapture() }
                }
            }
        }
        .buttonStyle(NotchButtonStyle())
    }
}

struct NotchButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.3 : 0.17)))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}
