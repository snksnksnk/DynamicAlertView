import XCTest

/// Drives the real alert with taps and drags. The same tests run on every device; on
/// iPhone Duo run them once closed and once open.
///
/// Set `TEST_RUNNER_DUO=1` to make another simulator report itself as an iPhone Duo. That
/// covers Duo's motion and touch handling, but not its real screen or camera.
class AlertTestCase: XCTestCase {
    fileprivate var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        if ProcessInfo.processInfo.environment["DUO"] == "1" {
            app.launchArguments.append("-as-duo")
        }
        app.launch()
    }

    // MARK: Helpers

    fileprivate struct Report {
        let values: [String: Double]
        subscript(_ key: String) -> Double { values[key] ?? .nan }
        var isOpen: Bool { self["open"] == 1 }
        var rect: CGRect { CGRect(x: self["x"], y: self["y"], width: self["w"], height: self["h"]) }
        var isDuo: Bool { ProcessInfo.processInfo.environment["DUO"] == "1" || [466, 951, 669].contains(self["screenW"].rounded()) }
        var isInnerDuo: Bool { isDuo && self["screenW"] > 550 }
        /// Neither a small panel at the top nor island geometry: the banner style.
        var isBanner: Bool { !isDuo && self["safeTop"] < 51 }
    }

    fileprivate func report() -> Report {
        let text = app.descendants(matching: .any)["probe"].firstMatch.value as? String ?? ""
        let pairs = text.split(separator: ";").compactMap { pair -> (String, Double)? in
            let parts = pair.split(separator: "=")
            guard parts.count == 2, let value = Double(parts[1]) else { return nil }
            return (String(parts[0]), value)
        }
        return Report(values: Dictionary(uniqueKeysWithValues: pairs))
    }

    @discardableResult
    fileprivate func wait(_ timeout: TimeInterval, _ what: String, file: StaticString = #filePath, line: UInt = #line,
                      until condition: (Report) -> Bool) -> Report {
        let end = Date().addingTimeInterval(timeout)
        var last = report()
        while !condition(last) {
            if Date() > end { XCTFail("Timed out: \(what). \(last.values)", file: file, line: line); return last }
            Thread.sleep(forTimeInterval: 0.05)
            last = report()
        }
        return last
    }

    /// Sends an alert and returns its settled geometry.
    fileprivate func show(_ button: String) -> Report {
        app.buttons[button].firstMatch.tap()
        wait(3, "\(button) opens") { $0.isOpen }
        Thread.sleep(forTimeInterval: 0.9)
        let settled = report()
        print("SCREEN \(settled["screenW"]) x \(settled["screenH"]), alert \(settled.rect)")
        XCTAssertTrue(settled.isOpen, "\(button) should still be up")
        return settled
    }

    fileprivate func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        // Measured from an element, not from the app: with Duo open the app reports a
        // portrait frame on a landscape screen, and its coordinates miss.
        let anchor = app.descendants(matching: .any)["probe"].firstMatch
        let r = report()
        return anchor.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: x - r["probeX"], dy: y - r["probeY"]))
    }

    /// VoiceOver sees the alert as one element, so the button is found by position: at the
    /// trailing end of the content, level with the text.
    fileprivate func actionButton(_ r: Report) -> XCUICoordinate {
        let inset: CGFloat = r.isDuo ? 52.5 + 8 + 30 : 20 + 30
        let y = r.isBanner ? r.rect.midY : r.isDuo ? r.rect.minY + 40 : r.rect.maxY - 70
        return point(r.rect.maxX - inset, y)
    }

    fileprivate func drag(from rect: CGRect, by dy: CGFloat, velocity: XCUIGestureVelocity = .default, hold: TimeInterval = 0) {
        let start = point(rect.midX, rect.midY)
        start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)),
                    withVelocity: velocity, thenHoldForDuration: hold)
    }
}

final class PositionAndLifetimeTests: AlertTestCase {

    func testAppearsInTheRightPlace() {
        let r = show("Short")
        let rect = r.rect
        XCTAssertGreaterThanOrEqual(rect.minX, 0)
        XCTAssertLessThanOrEqual(rect.maxX, r["screenW"])
        if r.isInnerDuo {
            XCTAssertLessThan(r["screenW"] - rect.maxX, 20)
            XCTAssertEqual(rect.minY, 13.83, accuracy: 1)
            if r["screenW"] > r["screenH"] { XCTAssertGreaterThan(rect.minX, r["screenW"] / 2, "off the fold") }
        } else if r.isDuo {
            XCTAssertEqual(rect.minX, 13.83, accuracy: 1)
            XCTAssertEqual(rect.minY, 13.83, accuracy: 1)
            XCTAssertEqual(r["screenW"] - rect.maxX, 13.83, accuracy: 1)
        } else if r.isBanner {
            XCTAssertEqual(rect.minY, r["safeTop"] + 6, accuracy: 1)
            XCTAssertEqual(rect.midX, r["screenW"] / 2, accuracy: 1)
        } else {
            XCTAssertLessThan(rect.minY, 25, "grows from the island")
            XCTAssertEqual(rect.midX, r["screenW"] / 2, accuracy: 1)
            XCTAssertEqual(rect.minX, 12, accuracy: 1)
        }
    }

    func testFirstCallWithoutShowAlertModifier() {
        app.terminate()
        app.launchArguments.append("-uikit-style")
        app.launch()
        _ = show("Short")
        XCTAssertTrue(app.staticTexts["Short alert"].exists || app.otherElements.containing(NSPredicate(format: "label CONTAINS 'Short alert'")).count > 0
                      || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Short alert'")).count > 0)
    }

    // MARK: Lifetime

    func testDismissesItselfAfterAboutFourAndAHalfSeconds() {
        app.buttons["Short"].tap()
        wait(3, "opens") { $0.isOpen }
        let r = wait(8, "closes by itself") { !$0.isOpen }
        XCTAssertEqual(r["openFor"], 4.7, accuracy: 0.6)
    }

    func testCanBeShownAgainAfterClosing() {
        for _ in 0..<2 {
            let r = show("Short")
            point(r.rect.midX, r.rect.midY).tap()
            wait(2, "closes") { !$0.isOpen }
        }
    }

    func testNewAlertReplacesTheOneOnScreenAndRestartsTheTimer() {
        app.buttons["Long then title"].tap()
        wait(3, "opens") { $0.isOpen }
        let r = wait(9, "closes by itself") { !$0.isOpen }
        XCTAssertEqual(r["openFor"], 5.7, accuracy: 0.7, "the second alert gets its own full time")
    }

    func testBurstOfAlertsEndsOnTheLastOne() {
        _ = show("Burst")
        XCTAssertGreaterThan(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Title only'"))
            .allElementsBoundByIndex.count, 1, "alert and button")
        wait(6, "closes by itself") { !$0.isOpen }
    }
}

final class TouchTests: AlertTestCase {

    func testTapDismissesAShortAlert() {
        let r = show("Short")
        point(r.rect.midX, r.rect.midY).tap()
        wait(1.5, "tap closes") { !$0.isOpen }
    }

    func testTapExpandsALongAlertThenDismissesIt() {
        let before = show("Long")
        point(before.rect.midX, before.rect.midY).tap()
        let after = wait(1.5, "tap expands") { $0["h"] > before["h"] + 10 }
        XCTAssertEqual(after["y"], before["y"], accuracy: 1)
        Thread.sleep(forTimeInterval: 0.6)
        point(before.rect.midX, before.rect.midY).tap()
        wait(1.5, "second tap closes") { !$0.isOpen }
    }

    func testTapDismissesATitleOnlyAlertThatFollowedALongOne() {
        app.buttons["Long then title"].tap()
        wait(3, "opens") { $0.isOpen }
        Thread.sleep(forTimeInterval: 1.9)
        let r = report()
        XCTAssertTrue(r.isOpen)
        point(r.rect.midX, r.rect.midY).tap()
        wait(1.5, "one tap closes") { !$0.isOpen }
    }

    func testActionButtonRunsItsAction() {
        let r = show("Action")
        actionButton(r).tap()
        wait(1.5, "action runs") { $0["actions"] == 1 }
    }

    // MARK: Touches outside

    func testTouchesOutsideTheAlertReachTheApp() {
        let r = show("Short")
        point(r["screenW"] * 0.25, r.rect.maxY + 60).tap()
        XCTAssertEqual(report()["taps"], 1)
        XCTAssertTrue(report().isOpen, "tapping elsewhere leaves the alert up")
        wait(7, "closes by itself") { !$0.isOpen }
        // Once it is gone nothing invisible may keep swallowing touches.
        point(r.rect.minX + 60, r.rect.minY + r.rect.height * 0.8).tap()
        XCTAssertEqual(report()["taps"], 2)
    }

    func testShowsAboveASheet() {
        app.buttons["Sheet"].tap()
        let send = app.buttons["Send in sheet"]
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        send.tap()
        Thread.sleep(forTimeInterval: 1.2)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "above-sheet"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertGreaterThan(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Short alert'")).count, 0)
    }
}

final class DragTests: AlertTestCase {
    func testPullingDownKeepsTheTopPinnedAndSpringsBack() {
        let before = show("Short")
        drag(from: before.rect, by: 150, hold: 0.3)
        Thread.sleep(forTimeInterval: 0.8)
        let r = report()
        XCTAssertGreaterThan(r["dragSamples"], 5, "the drag reached the alert")
        XCTAssertEqual(r["dragTopMin"], before["y"], accuracy: 0.6)
        XCTAssertEqual(r["dragTopMax"], before["y"], accuracy: 0.6)
        XCTAssertGreaterThan(r["dragHMax"], before["h"] + 8, "it stretches")
        XCTAssertTrue(r.isOpen, "a pull down does not dismiss")
        XCTAssertEqual(r["h"], before["h"], accuracy: 1.5, "and springs back")
        wait(7, "timer restarts") { !$0.isOpen }
    }

    func testPullingDownRevealsLongText() {
        let before = show("Long")
        drag(from: before.rect, by: 80)
        Thread.sleep(forTimeInterval: 0.8)
        let r = report()
        XCTAssertGreaterThan(r["h"], before["h"] + 10)
        XCTAssertEqual(r["dragTopMin"], before["y"], accuracy: 0.6)
        XCTAssertEqual(r["dragTopMax"], before["y"], accuracy: 0.6)
    }

    func testSwipeUpDismisses() {
        let r = show("Short")
        drag(from: r.rect, by: -80, velocity: .fast)
        wait(1.5, "swipe closes") { !$0.isOpen }
    }

    func testSmallUpwardDragSpringsBack() {
        var before = show("Short")
        var r = before
        // On a busy Mac the drag can start after the alert has already timed out and never
        // reach it. That says nothing about the alert, so send it again.
        for attempt in 1...3 {
            drag(from: before.rect, by: -18, velocity: XCUIGestureVelocity(40), hold: 0.3)
            Thread.sleep(forTimeInterval: 0.8)
            r = report()
            if r["releaseDy"] != 0 || attempt == 3 { break }
            wait(7, "closes by itself") { !$0.isOpen }
            before = show("Short")
        }
        XCTAssertNotEqual(r["releaseDy"], 0, "the drag reached the alert")
        print("RELEASE dy \(r["releaseDy"]) velocity \(r["releaseV"]) open \(r.isOpen)")
        XCTAssertTrue(r.isOpen, "released at \(r["releaseDy"]) pt, \(r["releaseV"]) pt/s")
        XCTAssertEqual(r["h"], before["h"], accuracy: 1.5)
        XCTAssertEqual(r["y"], before["y"], accuracy: 1)
    }

    /// A swipe that starts on the action button is still a swipe, not a press.
    func testSwipeFromTheActionButtonDismissesWithoutRunningIt() {
        let r = show("Action")
        let start = actionButton(r)
        start.press(forDuration: 0.01, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -60)),
                    withVelocity: .fast, thenHoldForDuration: 0)
        wait(1.5, "swipe closes") { !$0.isOpen }
        XCTAssertEqual(report()["actions"], 0)
    }

    func testAlertStillWorksAfterADrag() {
        let before = show("Short")
        drag(from: before.rect, by: 60)
        Thread.sleep(forTimeInterval: 0.6)
        point(before.rect.midX, before.rect.midY).tap()
        wait(1.5, "tap closes after a drag") { !$0.isOpen }
    }
}
