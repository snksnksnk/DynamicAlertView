import SwiftUI

/// Solid black like the hardware island, so the alert reads as the island growing.
/// When expanded, the bottom edge turns into a Liquid Glass lip: the black body
/// fades out over a short distance and the glass shows through beneath it.
struct IslandSurface: View {
    let cornerRadius: CGFloat
    let isExpanded: Bool
    /// 0 = fully expanded, 1 = collapsed onto the island. Shrinks the glass lip as a
    /// swipe tucks the panel back, so it stays in proportion.
    var collapse: CGFloat = 0

    /// Height of the visible glass lip and of the fade that leads into it.
    static let glassLip: CGFloat = 22
    static let glassFade: CGFloat = 18
    static var glassBandHeight: CGFloat { glassLip + glassFade }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            glass(in: shape)
                .opacity(isExpanded ? 1 : 0)

            // Black body. Its mask hands the bottom band over to the glass; the band
            // collapses to zero while compact, so the pill stays solid black.
            shape.fill(Color.black)
                .mask(
                    VStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: isExpanded ? Self.glassFade * (1 - collapse) : 0)
                        Color.clear.frame(height: isExpanded ? Self.glassLip * (1 - collapse) : 0)
                    }
                )

            shape.strokeBorder(Color.white.opacity(isExpanded ? 0.12 : 0), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(isExpanded ? 0.20 : 0), radius: 14, y: 6)
    }

    @ViewBuilder
    private func glass(in shape: RoundedRectangle) -> some View {
        if #available(iOS 27.0, *) {
            shape.fill(.black.opacity(0.06)).glassEffect(.clear, in: shape)
        } else if #available(iOS 26.0, *) {
            shape.fill(.clear).glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
        }
    }
}
