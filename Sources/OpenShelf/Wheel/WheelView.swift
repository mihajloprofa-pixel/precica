import AppKit
import SwiftUI

struct WheelView: View {
    let model: WheelModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Width of the glass rim visible around the petals.
    private let rimWidth: CGFloat = 9

    var body: some View {
        let slots: [WheelSlot] = model.slots
        let geometry = WheelGeometry(wedgeCount: slots.count)
        let badges: [Int: String] = model.showsBadges ? WheelBadges.keys(for: slots) : [:]
        let discDiameter: CGFloat = (geometry.outerRadius + rimWidth) * 2
        let hubDiameter: CGFloat = (geometry.innerRadius - 6) * 2
        let pageAnimation: Animation = reduceMotion ? .easeOut(duration: 0.15) : Winter.easeOut(0.18)

        ZStack {
            WinterGlass(shape: Circle())
                .shadow(color: .black.opacity(0.22), radius: 20, y: 8)
                .frame(width: discDiameter, height: discDiameter)

            ZStack {
                ForEach(Array(slots.enumerated()), id: \.offset) { index, slot in
                    PetalView(
                        slot: slot,
                        geometry: geometry,
                        index: index,
                        page: model.page,
                        pageCount: model.pageCount,
                        isHighlighted: model.highlightedSlot == index,
                        isDwelling: model.dwellingSlot == index,
                        badge: badges[index]
                    )
                }
            }
            // A different wheel gets fresh petals rather than morphing the old ones.
            .id(model.itemsID)

            HubView(systemImage: model.highlighted?.systemImage, summary: model.dragSummary)
                .frame(width: hubDiameter, height: hubDiameter)

            // The dragged file's thumbnail sits over the hub, so the label
            // floats above the rim where nothing covers it.
            Group {
                if let search = model.search {
                    SearchPill(query: search, result: model.searchResultLabel)
                } else {
                    LabelPill(text: pillText, isActive: model.highlighted != nil && model.hint == nil)
                }
            }
            .offset(y: -(geometry.outerRadius + rimWidth + 20))
        }
        .frame(width: WheelGeometry.panelSide, height: WheelGeometry.panelSide)
        .scaleEffect(model.isPresented || reduceMotion || model.isInstant ? 1 : 0.96)
        .opacity(model.isPresented ? 1 : 0)
        .animation(openAnimation, value: model.isPresented)
        // A key's highlight is there at once; the pointer's fades over.
        .animation(model.isInstant ? nil : .easeOut(duration: 0.1), value: model.highlightedSlot)
        // Turning the page swaps the petals' contents in place; the wheel stays put.
        .animation(pageAnimation, value: model.page)
        .environment(\.colorScheme, .dark)
        .tint(Winter.ice)
    }

    /// None for a wheel opened with a key, which is used all day.
    private var openAnimation: Animation? {
        guard model.isPresented else { return .easeOut(duration: 0.12) }
        return model.isInstant ? nil : Winter.easeOut(0.15)
    }

    /// A hint, or the wedge with the wheel's name when it was opened from
    /// the keyboard, cut to fit above the wheel.
    private var pillText: String {
        if let hint = model.hint { return PillText.shorten(hint, toFit: PillText.room, at: .tail) }
        return PillText.label(name: model.wheelName, currentLabel)
    }

    /// The hovered wedge, or the files' size and, on a paged wheel, the page.
    private var currentLabel: String {
        if let label = model.highlighted?.label { return label }
        let summary: String = model.dragSummary.isEmpty ? "Pusti" : model.dragSummary
        guard model.pageCount > 1 else { return summary }
        return "\(summary) · \(model.page + 1) od \(model.pageCount)"
    }
}

/// The current label above the wheel: file size, the hovered action, or a hint.
private struct LabelPill: View {
    let text: String
    let isActive: Bool

    var body: some View {
        Text(text)
            .font(.system(size: PillText.fontSize, weight: .semibold))
            .lineLimit(1)
            .contentTransition(.interpolate)
            .foregroundStyle(isActive ? Winter.navy : .white)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background {
                Capsule()
                    .fill(isActive ? Winter.ice : Winter.navy.opacity(0.88))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.4), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// The search bar that takes the label's place while typing: the query
/// with a caret (or selected, after ⌘F), then the highlighted match.
private struct SearchPill: View {
    let query: WheelSearchQuery
    let result: String?

    var body: some View {
        let fitted = PillText.search(query: query.text, result: result)
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            if query.isEmpty {
                caret
                Text("Pretraži").foregroundStyle(.tertiary)
            } else {
                // The end of a long query is what was just typed.
                Text(fitted.query)
                    .padding(.horizontal, query.isAllSelected ? 2 : 0)
                    .background(query.isAllSelected ? Winter.ice.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 3))
                if !query.isAllSelected { caret }
            }
            if let result = fitted.result {
                Text("· \(result)")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: PillText.fontSize, weight: .semibold))
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .frame(maxWidth: WheelGeometry.panelSide - 16)
        .background {
            Capsule()
                .fill(Winter.navy.opacity(0.92))
                .overlay(Capsule().strokeBorder(Winter.ice.opacity(0.7), lineWidth: 1.2))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Search \(query.text)")
    }

    private var caret: some View {
        Rectangle()
            .fill(Winter.ice)
            .frame(width: 1.5, height: 14)
    }
}

private struct PetalView: View {
    let slot: WheelSlot
    let geometry: WheelGeometry
    let index: Int
    let page: Int
    let pageCount: Int
    let isHighlighted: Bool
    let isDwelling: Bool
    /// The number key shown while ⌘ is held on a keyboard wheel.
    var badge: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let center: CGFloat = geometry.centerAngle(ofWedge: index)
        let shape = RoundedAnnularSector(
            startAngle: center - geometry.sweep / 2,
            endAngle: center + geometry.sweep / 2,
            innerRadius: geometry.innerRadius,
            outerRadius: geometry.outerRadius,
            gap: 7,
            cornerRadius: 16
        )
        let isCrowded: Bool = geometry.wedgeCount > 8
        let labelRadius: CGFloat = geometry.labelRadius
        let labelX: CGFloat = sin(center) * labelRadius
        let labelY: CGFloat = -cos(center) * labelRadius

        ZStack {
            ZStack {
                shape.fill(Winter.fill(isHighlighted, rest: 0.13))
                shape.stroke(Winter.ice.opacity(isHighlighted ? 0.9 : 0.35), lineWidth: 0.8)
            }
            // A placeholder on a paged wheel's last page: there, but faint.
            .opacity(slot.isEmpty ? 0.3 : 1)

            PetalLabel(slot: slot, isCrowded: isCrowded, width: geometry.labelWidth, page: page, pageCount: pageCount, isDwelling: isDwelling)
                .frame(width: geometry.labelWidth)
                .foregroundStyle(isHighlighted ? Winter.navy : .white)
                .offset(x: labelX, y: labelY)
                // Fill the wheel so a turn swings the label around its centre.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(slot)
                .transition(pageTurnTransition)

            if let badge {
                // Near the wedge's outer, clockwise corner.
                let angle: CGFloat = center + geometry.sweep * 0.3
                let radius: CGFloat = geometry.outerRadius - 13
                Text(badge)
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color.black.opacity(0.62)))
                    .offset(x: sin(angle) * radius, y: -cos(angle) * radius)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(badge.map { "\(slot.accessibilityLabel), Command \($0)" } ?? slot.accessibilityLabel)
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
        .accessibilityHidden(slot.isEmpty)
    }

    /// The outgoing contents fade out turning a little clockwise as the new
    /// ones fade in after them; just a fade with Reduce Motion.
    private var pageTurnTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .modifier(active: Turned(degrees: -10), identity: Turned(degrees: 0))),
            removal: .opacity.combined(with: .modifier(active: Turned(degrees: 10), identity: Turned(degrees: 0)))
        )
    }
}

private struct Turned: ViewModifier {
    let degrees: Double

    func body(content: Content) -> some View {
        content.rotationEffect(.degrees(degrees))
    }
}

/// What a petal shows: an action's symbol and name, a format's name, or for
/// More and Back a symbol in a ring that fills while the pointer rests there,
/// over dots for the pages.
private struct PetalLabel: View {
    let slot: WheelSlot
    let isCrowded: Bool
    let width: CGFloat
    let page: Int
    let pageCount: Int
    let isDwelling: Bool

    var body: some View {
        switch slot {
        case .item(let item):
            VStack(spacing: 4) {
                if let systemImage = item.systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: isCrowded ? 15 : 17, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                } else if let appIconPath = item.appIconPath {
                    Image(nsImage: AppIcons.icon(forFile: appIconPath))
                        .resizable()
                        .frame(width: isCrowded ? 18 : 22, height: isCrowded ? 18 : 22)
                }
                let base = WedgeLabel.baseSize(for: item)
                Text(WedgeLabel.text(item.title))
                    .font(.system(size: WedgeLabel.fontSize(for: item.title, base: base, width: width) ?? base * WedgeLabel.minimumScale, weight: .bold))
                    .tracking(WedgeLabel.tracking)
                    .multilineTextAlignment(.center)
                    .lineLimit(WedgeLabel.lineLimit)
                    // Only for a name WedgeLabelTests already flags.
                    .minimumScaleFactor(0.65)
            }
        case .more, .back:
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(lineWidth: 2)
                        .opacity(0.25)
                    Circle()
                        .trim(from: 0, to: isDwelling ? 1 : 0)
                        .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(isDwelling ? .linear(duration: PageTurnDwell.delaySeconds) : .easeOut(duration: 0.12), value: isDwelling)
                    if let systemImage = slot.systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 13, weight: .bold))
                    }
                }
                .frame(width: 30, height: 30)
                PageDots(page: page, count: pageCount)
            }
        case .empty:
            EmptyView()
        }
    }
}

/// One dot per page, the current one solid.
private struct PageDots: View {
    let page: Int
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { index in
                Circle()
                    .frame(width: 5, height: 5)
                    .opacity(index == page ? 1 : 0.35)
            }
        }
    }
}

/// The centre of the wheel: the chosen wedge's symbol, or how big the files
/// are when it has none. The label above the rim says the rest, where the
/// dragged file's thumbnail can't cover it.
private struct HubView: View {
    let systemImage: String?
    let summary: String

    var body: some View {
        ZStack {
            Circle()
                .fill(Winter.ice.opacity(0.08))
                .overlay(Circle().strokeBorder(Winter.ice.opacity(0.5), lineWidth: 0.8))
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Winter.ice)
                    .transition(.opacity)
                    .id(systemImage)
            } else {
                Text(summary)
                    .font(.system(size: 13, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.white)
                    .padding(8)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A ring segment with rounded corners and straight sides that leave a gap of
/// constant width to its neighbours. Angles are in radians, clockwise from 12 o'clock.
struct RoundedAnnularSector: Shape {
    var startAngle: CGFloat
    var endAngle: CGFloat
    var innerRadius: CGFloat
    var outerRadius: CGFloat
    var gap: CGFloat
    var cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let halfGap = gap / 2
        let radius = min(cornerRadius, (outerRadius - innerRadius) / 2)

        func point(_ distance: CGFloat, _ angle: CGFloat) -> CGPoint {
            CGPoint(x: center.x + distance * sin(angle), y: center.y - distance * cos(angle))
        }
        // Angle of each straight side at a given distance, offset so the gap stays parallel.
        func startSide(_ distance: CGFloat) -> CGFloat { startAngle + asin(min(halfGap / distance, 1)) }
        func endSide(_ distance: CGFloat) -> CGFloat { endAngle - asin(min(halfGap / distance, 1)) }
        // SwiftUI arc angles start at 3 o'clock and grow clockwise on screen.
        func arcAngle(_ angle: CGFloat) -> Angle { .radians(Double(angle) - .pi / 2) }

        let outerSpan = endSide(outerRadius) - startSide(outerRadius)
        let innerSpan = endSide(innerRadius) - startSide(innerRadius)
        let outerInset = min(radius / outerRadius, outerSpan / 2)
        let innerInset = min(radius / innerRadius, innerSpan / 2)

        var path = Path()
        path.move(to: point(outerRadius - radius, startSide(outerRadius - radius)))
        path.addQuadCurve(
            to: point(outerRadius, startSide(outerRadius) + outerInset),
            control: point(outerRadius, startSide(outerRadius))
        )
        path.addArc(
            center: center, radius: outerRadius,
            startAngle: arcAngle(startSide(outerRadius) + outerInset),
            endAngle: arcAngle(endSide(outerRadius) - outerInset),
            clockwise: false
        )
        path.addQuadCurve(
            to: point(outerRadius - radius, endSide(outerRadius - radius)),
            control: point(outerRadius, endSide(outerRadius))
        )
        path.addLine(to: point(innerRadius + radius, endSide(innerRadius + radius)))
        path.addQuadCurve(
            to: point(innerRadius, endSide(innerRadius) - innerInset),
            control: point(innerRadius, endSide(innerRadius))
        )
        path.addArc(
            center: center, radius: innerRadius,
            startAngle: arcAngle(endSide(innerRadius) - innerInset),
            endAngle: arcAngle(startSide(innerRadius) + innerInset),
            clockwise: true
        )
        path.addQuadCurve(
            to: point(innerRadius + radius, startSide(innerRadius + radius)),
            control: point(innerRadius, startSide(innerRadius))
        )
        path.closeSubpath()
        return path
    }
}

/// App icons for wedges, read once per app.
@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(forFile path: String) -> NSImage {
        if let icon = cache[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        cache[path] = icon
        return icon
    }
}
