import SwiftUI

/// Lets the first click on a panel without the keyboard press a button.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The panel's look: black beside the camera housing it hangs from, then ice.
struct NotchView: View {
    @Bindable var model: NotchModel
    let controller: NotchController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: NotchModel, controller: NotchController) {
        self.model = model
        self.controller = controller
    }

    private static let shape = UnevenRoundedRectangle(bottomLeadingRadius: 24, bottomTrailingRadius: 24, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: model.topInset)
                TabBar(current: model.page.tab, choose: controller.choose)
                header
                page
                    .padding(.horizontal, NotchLayout.margin)
                    .padding(.bottom, NotchLayout.margin)
            }
            .frame(width: NotchLayout.size.width, alignment: .topLeading)
            .background(alignment: .top) {
                LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: model.topInset + 14)
                    .clipShape(Self.shape)
            }
            .background { WinterGlass(shape: Self.shape) }
            .onHover { controller.hoverResult($0) }
            Spacer(minLength: 0)
        }
        .frame(width: NotchLayout.size.width, height: NotchLayout.size.height, alignment: .top)
        .offset(y: model.isPresented || reduceMotion || model.opensInstantly ? 0 : -14)
        .opacity(model.isPresented ? 1 : 0)
        .animation(animation, value: model.isPresented)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .tint(Winter.ice)
    }

    private var animation: Animation? {
        guard model.isPresented else { return .easeOut(duration: 0.12) }
        return model.opensInstantly ? nil : Winter.easeOut(0.18)
    }

    @ViewBuilder private var header: some View {
        if let heading = model.heading {
            HStack(spacing: 8) {
                if [.papers, .qr, .snippetEditor].contains(model.page) {
                    Button { controller.goBack() } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Nazad")
                }
                Text(heading)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if model.isDropping {
                    Text("Pusti na karticu")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Winter.secondary)
            .padding(.horizontal, NotchLayout.margin)
            .frame(height: NotchLayout.headerHeight, alignment: .top)
        }
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .files: filesPage
        case .papers: sections
        case .capture: capturePage
        case .clipboard: ClipboardPage(model: model, controller: controller)
        case .qr: QRPage(model: model, controller: controller)
        case .result: ResultPage(model: model, controller: controller)
        case .windows: WindowsPage(model: model, controller: controller)
        case .monitor: MonitorPage(monitor: model.monitor, controller: controller)
        case .snippets: SnippetsPage(model: model, controller: controller)
        case .snippetEditor: SnippetEditorPage(model: model, controller: controller)
        }
    }

    private var sections: some View { CardSections(model: model, choose: controller.choose) }

    @ViewBuilder private var filesPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.urls.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.badge.arrow.up").font(.system(size: 24)).foregroundStyle(Winter.ice)
                    Text("Selektuj fajlove u Finderu pa otvori ponovo, ili ih prevuci do vrha ekrana.")
                        .font(.system(size: 12))
                        .foregroundStyle(Winter.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: NotchLayout.emptyHintHeight)
            }
            sections
        }
    }

    private var capturePage: some View {
        VStack(alignment: .leading, spacing: 0) {
            sections
            if !model.recentCaptures.isEmpty {
                HStack {
                    SectionTitle(text: "Poslednji snimci")
                    Spacer()
                    Button("Svi snimci") { controller.openCaptures() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Winter.ice)
                }
                .padding(.top, NotchLayout.gap)
                HStack(spacing: NotchLayout.gap) {
                    ForEach(model.recentCaptures, id: \.self) { file in
                        RecentCapture(file: file, image: model.captureImages[file]) { controller.openRecentCapture(file) }
                    }
                }
            }
        }
    }
}

private struct TabBar: View {
    let current: NotchTab?
    let choose: (NotchTab) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(NotchTab.allCases, id: \.self) { tab in
                TabButton(tab: tab, isCurrent: tab == current) { choose(tab) }
            }
        }
        .padding(.horizontal, NotchLayout.margin)
        .padding(.vertical, 8)
        .frame(height: NotchLayout.tabsHeight)
    }
}

private struct TabButton: View {
    let tab: NotchTab
    let isCurrent: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: tab.symbolName).font(.system(size: 12))
                Text(tab.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(isCurrent ? Winter.navy : .white)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Winter.fill(isCurrent, isHovering, rest: 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Winter.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The page's titled cards, laid out as `NotchLayout.frames` says.
private struct CardSections: View {
    @Bindable var model: NotchModel
    let choose: (NotchCard) -> Void

    var body: some View {
        let sections = model.sections
        VStack(alignment: .leading, spacing: NotchLayout.gap) {
            ForEach(Array(sections.enumerated()), id: \.offset) { position, section in
                let offset = sections.prefix(position).map(\.cards.count).reduce(0, +)
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        SectionTitle(text: section.title)
                        Spacer()
                        if section.title == NotchCatalog.convertTitle {
                            Toggle("Podesi kvalitet pre izvoza", isOn: $model.asksForOptions)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                                .foregroundStyle(Winter.secondary)
                        }
                    }
                    .frame(height: NotchLayout.sectionTitleHeight, alignment: .center)
                    grid(section, offset: offset)
                }
            }
        }
    }

    private func grid(_ section: NotchSection, offset: Int) -> some View {
        let columns = NotchLayout.columns(section.style), width = NotchLayout.width(columns: columns)
        return VStack(alignment: .leading, spacing: NotchLayout.gap) {
            ForEach(Array(stride(from: 0, to: section.cards.count, by: columns)), id: \.self) { start in
                HStack(spacing: NotchLayout.gap) {
                    ForEach(start..<min(start + columns, section.cards.count), id: \.self) { index in
                        let card = section.cards[index], number = offset + index
                        CardButton(card: card, number: number + 1, style: section.style, isHighlighted: model.highlight == number) { choose(card) }
                            .frame(width: width, height: NotchLayout.cardHeight(section.style))
                    }
                }
            }
        }
    }
}

private struct CardButton: View {
    let card: NotchCard
    let number: Int
    let style: NotchSection.Style
    let isHighlighted: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        let isLarge = style == .large
        Button(action: action) {
            VStack(spacing: isLarge ? 7 : 3) {
                Image(systemName: card.symbolName)
                    .font(.system(size: isLarge ? 20 : 14))
                    .frame(height: isLarge ? 26 : 17)
                Text(card.title)
                    .font(.system(size: isLarge ? 13 : 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(isHighlighted ? Winter.navy : .white)
            .background(
                RoundedRectangle(cornerRadius: isLarge ? 14 : 10, style: .continuous)
                    .fill(Winter.fill(isHighlighted, isHovering))
                    .strokeBorder(Winter.ice.opacity(0.18), lineWidth: 0.8)
            )
            .overlay(alignment: .topLeading) {
                if number <= 9 {
                    Text("\(number)")
                        .font(.system(size: isLarge ? 11 : 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(isHighlighted ? Winter.navy : Winter.secondary)
                        .padding(isLarge ? 7 : 4)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(card.title)
        .accessibilityLabel(card.title)
    }
}

private struct RecentCapture: View {
    let file: URL
    let image: CGImage?
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if let image {
                    Image(decorative: image, scale: 2).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 5))
                } else {
                    Image(systemName: "photo").font(.system(size: 18)).foregroundStyle(Winter.secondary)
                }
            }
            .padding(6)
            .frame(width: NotchLayout.cardWidth, height: 80)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Winter.fill(false, isHovering)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .onDrag { NSItemProvider(contentsOf: file) ?? NSItemProvider() }
        .help(file.lastPathComponent)
        .accessibilityLabel(file.lastPathComponent)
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

            HStack(spacing: 8) {
                ForEach(NotchCatalog.textCards) { card in
                    Button { controller.choose(card) } label: { Label(card.title, systemImage: card.symbolName) }
                }
            }
            .buttonStyle(NotchButtonStyle())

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
                .fill(isSelected ? Winter.ice.opacity(0.3) : Winter.ice.opacity(isHovering ? 0.12 : 0))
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
