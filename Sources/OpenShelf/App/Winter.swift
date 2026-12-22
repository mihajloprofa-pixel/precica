import SwiftUI

/// The look the wheel and the notch panel share: ice over dark blue.
enum Winter {
    static let ice = Color(red: 0.77, green: 0.90, blue: 0.985)
    static let navy = Color(red: 0.045, green: 0.125, blue: 0.2)
    static let secondary = ice.opacity(0.85)
    /// The glass's blue: over Apple's glass, which darkens what's behind it
    /// by itself, and over the plain material, which doesn't.
    static let frost = Color(red: 0.0, green: 0.2, blue: 0.42)

    static func fill(_ isChosen: Bool, _ isHovering: Bool = false, rest: Double = 0.1) -> Color {
        isChosen ? ice : ice.opacity(isHovering ? 0.24 : rest)
    }

    static func easeOut(_ duration: Double) -> Animation {
        .timingCurve(0.23, 1, 0.32, 1, duration: duration)
    }
}

/// Frosted glass: Apple's own from macOS 26, a blurred material before it,
/// and a plain colour with Reduce Transparency.
struct WinterGlass<S: InsettableShape>: View {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        base
            .overlay {
                shape.fill(LinearGradient(colors: [Winter.ice.opacity(0.14), Winter.ice.opacity(0.02)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [Winter.ice.opacity(0.75), Winter.ice.opacity(0.2), Winter.ice.opacity(0.5)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            }
    }

    @ViewBuilder private var base: some View {
        if reduceTransparency {
            shape.fill(Winter.navy)
        } else if #available(macOS 26, *) {
            Color.clear
                .glassEffect(.regular, in: shape)
                .overlay { shape.fill(Winter.frost.opacity(0.42)) }
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay { shape.fill(Winter.navy.opacity(0.7)) }
        }
    }
}
