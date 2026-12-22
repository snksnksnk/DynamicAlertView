import XCTest
@testable import DynamicAlertView

/// Geometry of the alert on every island device, without needing a screen.
final class IslandLayoutTests: XCTestCase {
    private let outer = CGSize(width: 466, height: 678)
    private let innerLandscape = CGSize(width: 951, height: 669)
    private let innerPortrait = CGSize(width: 669, height: 951)

    /// What iOS 27.1 reports for the camera on Duo's outer display.
    private let duoCamera = ReservedRegionInfo(
        frame: CGRect(x: 399.67, y: 29.33, width: 37, height: 37), margins: .zero)

    private func duo(_ size: CGSize, inner: Bool, regions: [ReservedRegionInfo] = []) -> IslandLayout {
        IslandLayout(size: size, device: .iPhoneDuo, innerDisplay: inner, regions: regions)
    }

    // MARK: Duo, closed

    func testOuterDuoStartsExactlyOnTheCamera() {
        let layout = duo(outer, inner: false, regions: [duoCamera])
        XCTAssertTrue(layout.isOuterDuo)
        XCTAssertTrue(layout.islandIsReported)
        XCTAssertEqual(layout.compactRect, duoCamera.frame)
    }

    func testOuterDuoFallbackMatchesTheReportedCamera() {
        let rect = duo(outer, inner: false).compactRect
        XCTAssertEqual(rect.minX, duoCamera.frame.minX, accuracy: 0.5)
        XCTAssertEqual(rect.minY, duoCamera.frame.minY, accuracy: 0.5)
    }

    func testOuterDuoWrapsTheCameraConcentrically() {
        let layout = duo(outer, inner: false, regions: [duoCamera])
        let rect = layout.expandedRect(contentHeight: 40)
        let camera = layout.compactRect
        XCTAssertTrue(rect.contains(camera))
        XCTAssertEqual(rect.maxX - camera.midX, layout.expandedCornerRadius, accuracy: 0.01)
        XCTAssertEqual(camera.midY - rect.minY, layout.expandedCornerRadius, accuracy: 0.01)
        XCTAssertEqual(rect.minX, outer.width - rect.maxX, accuracy: 0.01, "same margin on both sides")
    }

    // MARK: Duo, open

    func testInnerDuoIgnoresIslandAndStaysInTheUpperRight() {
        for size in [innerLandscape, innerPortrait] {
            let layout = duo(size, inner: true, regions: [duoCamera])
            XCTAssertNil(layout.island)
            let rect = layout.expandedRect(contentHeight: 40)
            XCTAssertGreaterThan(layout.compactRect.midX, size.width / 2)
            XCTAssertLessThan(size.width - rect.maxX, 20)
            XCTAssertLessThan(rect.minY, 20)
        }
    }

    func testInnerDuoLandscapeStaysOffTheFold() {
        let rect = duo(innerLandscape, inner: true).expandedRect(contentHeight: 40)
        XCTAssertGreaterThan(rect.minX, innerLandscape.width / 2)
    }

    func testDuoContentNeverReachesTheCameraColumn() {
        for (size, inner) in [(outer, false), (innerLandscape, true), (innerPortrait, true)] {
            let layout = duo(size, inner: inner)
            let rect = layout.expandedRect(contentHeight: 40)
            let contentEnd = rect.minX + layout.expandedWidth - layout.contentTrailingInset - 20
            XCTAssertLessThanOrEqual(contentEnd, layout.compactRect.minX - 6)
        }
    }

    // MARK: Standard iPhones

    func testStandardIslandGrowsDownFromTheIslandAndIsCentred() {
        for (device, size) in [(DynamicIslandDevice.iPhone17, CGSize(width: 402, height: 874)),
                               (.iPhone17ProMax, CGSize(width: 440, height: 956)),
                               (.iPhone14Pro, CGSize(width: 393, height: 852)),
                               (.iPhoneAir, CGSize(width: 420, height: 912))] {
            let layout = IslandLayout(size: size, device: device)
            let rect = layout.expandedRect(contentHeight: 40)
            XCTAssertFalse(layout.isDuo)
            XCTAssertEqual(rect.minY, layout.compactRect.minY)
            XCTAssertEqual(rect.midX, size.width / 2, accuracy: 0.01)
            XCTAssertEqual(rect.minX, 12, accuracy: 0.01)
            XCTAssertEqual(layout.contentTrailingInset, 0)
            XCTAssertGreaterThanOrEqual(rect.minY + layout.contentTopInset, layout.compactRect.maxY + 6)
        }
    }

    // MARK: Everything

    func testAlertGrowsWithContentAndStaysOnScreen() {
        let cases: [(CGSize, DynamicIslandDevice, Bool)] = [
            (outer, .iPhoneDuo, false), (innerLandscape, .iPhoneDuo, true), (innerPortrait, .iPhoneDuo, true),
            (CGSize(width: 402, height: 874), .iPhone17, false)
        ]
        let screenBounds = cases.map { CGRect(origin: .zero, size: $0.0) }
        for (index, (size, device, inner)) in cases.enumerated() {
            let layout = IslandLayout(size: size, device: device, innerDisplay: inner)
            let short = layout.expandedRect(contentHeight: 40)
            let long = layout.expandedRect(contentHeight: 140)
            XCTAssertGreaterThan(long.height, short.height)
            XCTAssertEqual(long.minY, short.minY)
            XCTAssertTrue(screenBounds[index].contains(long))
            XCTAssertGreaterThanOrEqual(layout.expandedRect(contentHeight: 0).height, layout.compactRect.height)
        }
    }

    /// Text taller than the panel would be cut off, with nothing to scroll it.
    func testCapNeverCutsContentThatFitsTheScreen() {
        for (size, inner) in [(outer, false), (innerLandscape, true), (innerPortrait, true)] {
            let layout = duo(size, inner: inner)
            let content: CGFloat = 200
            XCTAssertGreaterThanOrEqual(layout.expandedRect(contentHeight: content).height,
                                        layout.contentTopInset + content)
        }
    }

    func testIslandIsNotConfusedWithOtherRegions() {
        let strip = ReservedRegionInfo(frame: CGRect(x: 382, y: 0, width: 84, height: 678), margins: .zero)
        let layout = duo(outer, inner: false, regions: [strip, duoCamera])
        XCTAssertEqual(layout.compactRect, duoCamera.frame)
        XCTAssertEqual(layout.controlStrip, strip.frame)
    }
}
