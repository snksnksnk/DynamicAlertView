import SwiftUI

/// A system-reserved region. `frame` includes the margins the system keeps clear
/// around the element, so the physical cutout is the frame inset by `margins`.
struct ReservedRegionInfo: Equatable {
    var frame: CGRect
    var margins: UIEdgeInsets

    var inner: CGRect {
        CGRect(x: frame.minX + margins.left, y: frame.minY + margins.top,
               width: max(0, frame.width - margins.left - margins.right),
               height: max(0, frame.height - margins.top - margins.bottom))
    }
}

/// Places the alert against the real island of the current display.
///
/// All rectangles are in window coordinates. The island rectangle comes from the
/// system's reserved regions when iOS reports them (27.1+) and otherwise from the
/// per-device table in `DynamicIslandDevice.fallbackCutout`.
struct IslandLayout {
    let size: CGSize
    let device: DynamicIslandDevice
    let innerDisplay: Bool
    /// The hardware island. `nil` on Duo's inner display, which has no island cutout.
    let island: CGRect?
    /// The island plus the clearance the system reserves around it. Content must
    /// stay out of this, not just out of the cutout.
    let islandClearance: CGRect?
    /// True when iOS reported the island, false when it came from the device table.
    let islandIsReported: Bool
    /// Duo's outer display reserves a vertical strip for the status bar and controls.
    let controlStrip: CGRect?

    init(size: CGSize, device: DynamicIslandDevice, innerDisplay: Bool? = nil, regions: [ReservedRegionInfo] = []) {
        self.size = size
        self.device = device
        let inner = device == .iPhoneDuo && (innerDisplay ?? (size.width > 550))
        self.innerDisplay = inner

        if inner {
            island = nil
            islandClearance = nil
            islandIsReported = false
            controlStrip = nil
            return
        }

        let isDuo = device == .iPhoneDuo
        let fallback = device.fallbackCutout

        // A region is the island when it is small and sits near the top edge. On
        // Duo it is the circle on the trailing side; elsewhere it is centred.
        let reportedIsland = regions
            .filter { $0.frame.minY < 80 && $0.frame.height < 70 && $0.frame.width < size.width * 0.5 }
            .filter { isDuo ? $0.frame.midX > size.width / 2 && $0.frame.width < 70 : abs($0.frame.midX - size.width / 2) < 60 }
            .min { $0.frame.minY < $1.frame.minY }

        if let reportedIsland {
            island = reportedIsland.inner
            islandClearance = reportedIsland.frame
            islandIsReported = true
        } else {
            islandIsReported = false
            let rect: CGRect
            if let trailing = fallback.trailing {
                rect = CGRect(x: size.width - trailing - fallback.size.width, y: fallback.top,
                              width: fallback.size.width, height: fallback.size.height)
            } else {
                rect = CGRect(x: (size.width - fallback.size.width) / 2, y: fallback.top,
                              width: fallback.size.width, height: fallback.size.height)
            }
            island = rect
            islandClearance = rect
        }

        if isDuo {
            // The tall region beside the island is the strip that must stay clear.
            controlStrip = regions.map(\.frame).first { $0.width < 120 && $0.height > 120 && $0.maxX >= size.width - 1 }
        } else {
            controlStrip = nil
        }
    }

    var isDuo: Bool { device == .iPhoneDuo }
    var isInnerDuo: Bool { isDuo && innerDisplay }
    var isOuterDuo: Bool { isDuo && !innerDisplay }

    /// Where the alert grows from on Duo. Outside it is the camera circle. Inside
    /// the camera is hidden behind the display, and the system island appears at
    /// the top of the side column in the upper-right corner instead, so the alert
    /// starts from a camera-sized circle in the same spot as the outer camera.
    private var duoOrigin: CGRect {
        if let island { return island }
        let cutout = DynamicIslandDevice.iPhoneDuo.fallbackCutout
        let inset = cutout.trailing ?? cutout.top
        return CGRect(x: size.width - inset - cutout.size.width, y: cutout.top,
                      width: cutout.size.width, height: cutout.size.height)
    }

    /// What the alert looks like before it grows: exactly the hardware island.
    var compactRect: CGRect {
        if isDuo { return duoOrigin }
        return island ?? CGRect(x: (size.width - 95) / 2, y: 12, width: 95, height: 38)
    }

    /// On Duo the expanded panel wraps the camera the way the native island does:
    /// the camera sits in its top-trailing corner, concentric with that corner.
    private var duoCameraPadding: CGFloat { expandedCornerRadius - duoOrigin.width / 2 }
    private var duoTrailingEdge: CGFloat { duoOrigin.maxX + duoCameraPadding }
    private var duoTopEdge: CGFloat { duoOrigin.minY - duoCameraPadding }

    var expandedWidth: CGFloat {
        if isDuo {
            // Same distance from the leading edge as from the trailing one, like the
            // full-width island on other iPhones.
            let margin = size.width - duoTrailingEdge
            var width = size.width - 2 * margin
            if isInnerDuo {
                width = min(width, 420)
                // In landscape the fold runs down the middle: stay on the right half.
                if size.width > size.height { width = min(width, size.width / 2 - margin - 12) }
            }
            return width
        }
        // The native expanded island spans the screen, about 12 pt in from each edge.
        return size.width - 24
    }

    /// Room kept free on the trailing side of the content for the camera column on
    /// Duo, on top of the content's own 20 pt padding.
    var contentTrailingInset: CGFloat {
        guard isDuo else { return 0 }
        return max(0, duoTrailingEdge - duoOrigin.minX + 8 - 20)
    }

    /// Content has to start below the island on standard iPhones, where the alert
    /// grows underneath it: below the cutout and its reserved clearance, plus a gap.
    /// On Duo the content sits beside the camera, level with it.
    var contentTopInset: CGFloat {
        if isDuo { return duoCameraPadding + 6 }
        guard let island else { return 47 }
        let bottom = max(island.maxY, islandClearance?.maxY ?? 0)
        return bottom - island.minY + 12
    }

    /// Content stops above the glass lip at the bottom of the panel.
    var contentBottomInset: CGFloat { 10 + IslandSurface.glassBandHeight }

    func expandedRect(contentHeight: CGFloat) -> CGRect {
        let width = expandedWidth
        let height = max(contentTopInset + contentHeight + contentBottomInset, compactRect.height)

        if isDuo {
            // Grows out of the camera: its top and trailing edges sit just outside
            // the camera circle, and it opens down and toward the leading edge.
            let minHeight = compactRect.height + 2 * duoCameraPadding
            return CGRect(x: duoTrailingEdge - width, y: duoTopEdge,
                          width: width, height: min(max(height, minHeight), isInnerDuo ? 355 : 325))
        }
        let top = compactRect.minY
        return CGRect(x: compactRect.midX - width / 2, y: top, width: width, height: height)
    }

    var expandedCornerRadius: CGFloat { isDuo ? 34 : 44 }
}

extension GeometryProxy {
    /// Occlusion regions reported by the system (iOS 27.1+), in this proxy's space.
    func occlusionRegions() -> [ReservedRegionInfo] {
        if #available(iOS 27.1, *) {
            return reservedRegions(kind: .occlusion).filter(\.isActive).map {
                ReservedRegionInfo(frame: $0.frame,
                                   margins: UIEdgeInsets(top: $0.margins.top, left: $0.margins.leading,
                                                         bottom: $0.margins.bottom, right: $0.margins.trailing))
            }
        }
        return []
    }
}
