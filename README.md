# DynamicAlertView

In-app alerts for iOS 17+ that grow out of the Dynamic Island. They work on every Dynamic Island iPhone, on iPhone Duo both closed and open, and fall back to a banner on iPhones without an island.

| Dynamic Island | iPhone Duo, closed | iPhone without an island |
| --- | --- | --- |
| <img src="Screenshots/iphone-17.png" width="220"> | <img src="Screenshots/iphone-duo-closed.png" width="280"> | <img src="Screenshots/iphone-se.png" width="220"> |

iPhone Duo, open:

<img src="Screenshots/iphone-duo-open.png" width="560">

## Sample app

Open `Example/DynamicAlertExample.xcodeproj` in Xcode and run the `DynamicAlertExample` scheme on an iOS simulator or device. The project uses the package in this folder as a local dependency.

## Use in an app

In Xcode choose File ▸ Add Package Dependencies… and enter `https://github.com/snksnksnk/DynamicAlertView`, then import `DynamicAlertView`. Attach `.showAlert()` to a root view to install the overlay window and call `DynamicAlert.sendMessage(notification:)` to show an alert.

```swift
import DynamicAlertView

ContentView()
    .showAlert()

DynamicAlert.sendMessage(notification: .init(
    title: "Done",
    subtitle: "Your request was completed.",
    notificationType: .success
))
```

## Use in a UIKit app

1. In Xcode choose File ▸ Add Package Dependencies…, enter `https://github.com/snksnksnk/DynamicAlertView`, then add the `DynamicAlertView` library to your app target. The app needs an iOS 17+ deployment target, and the package needs Xcode 27.1 or later to build because it uses iOS 27.1 APIs.
2. Call `DynamicAlert.sendMessage` from anywhere on the main thread. It creates the overlay window the first time, so nothing else is required; `.showAlert()` is only a SwiftUI shortcut for the same install step.

```swift
import DynamicAlertView

final class PaymentViewController: UIViewController {
    func transferDidFinish() {
        DynamicAlert.sendMessage(notification: .init(
            title: "Payment complete",
            subtitle: "Your transfer was sent successfully.",
            notificationType: .success
        ))
    }

    func transferDidFail(_ message: String) {
        DynamicAlert.sendMessage(notification: .init(
            title: "Something went wrong",
            subtitle: "\(message)",          // a runtime string: interpolate it
            notificationType: .failure,
            action: .init(title: "Retry") { [weak self] in self?.retry() }
        ))
    }
}
```

Optionally create the window early, once a scene is active, so the first alert has no setup cost:

```swift
func sceneDidBecomeActive(_ scene: UIScene) {
    NotificationOverlayWindowManager.shared.installIfNeeded()
}
```

The overlay is its own `UIWindow` above the app's windows. It lets touches through except on the alert itself, and it follows the app between scenes and Duo displays. To use the layout check from UIKit, host the sheet:

```swift
let sheet = DynamicAlertPreviewSheet(
    notification: .init(title: "Done", notificationType: .success),
    onShow: { DynamicAlert.sendMessage(notification: .init(title: "Done", notificationType: .success)) },
    onDone: { [weak self] in self?.dismiss(animated: true) }
)
present(UIHostingController(rootView: sheet), animated: true)
```

## Check the layout before showing an alert

`.dynamicAlertPreview($pending)` presents a sheet before an alert is shown. It reports the detected device, whether the island was measured by iOS or taken from the device table, a to-scale diagram of the alert on the screen, and checks that the alert fits, that its content stays clear of the island, and on Duo that it grows from the camera. "Show alert" plays the alert above the sheet, as often as needed, so it can be judged over real content; "Done" closes the sheet.

```swift
@State private var pending: NotificationModel?

ContentView()
    .showAlert()
    .dynamicAlertPreview($pending)

Button("Show") { pending = .init(title: "Done", notificationType: .success) }
```

`DynamicAlertPreviewSheet` is also public for presenting it your own way. The example app has a "Check layout first" switch.

## Device behavior

The package recognizes iPhone 14 Pro through iPhone 18 Pro Max, iPhone Air, and iPhone Duo. Other iPhones get a banner that slides down from above the screen, rests under the status bar, and leaves by sliding back up out of the screen.

**Placement.** The alert is a single black shape that starts exactly on the hardware island and grows from there, so it lines up with the real cutout on each device. The island rectangle comes from the system's reserved regions on iOS 27.1 and later. Before that it comes from a per-device table in `DynamicIslandDevice.fallbackCutout`: 126 × 37 pt, 11 pt from the top on hardware, and the narrower island the Simulator draws (about 95 × 37 pt) in simulator builds. On Duo's outer display the island is a 37 pt circle, 29.33 pt in from the top and trailing edges.

**Size.** On standard iPhones the expanded panel spans the screen, 12 pt in from each edge, and its height follows its content.

**iPhone Duo.** The alert follows the native Duo island, which lives at the top of the vertical control column on the trailing side. Outside (closed), it starts on the camera circle, stretches down first the way Live Activities arrive on Duo, then opens toward the leading edge. The camera sits in the panel's top-trailing corner, concentric with it, and the panel is as far from the leading edge as from the trailing one. Inside (open), the camera is hidden behind the display, so the alert starts from the same spot at the top of the side column in the upper-right corner and opens to at most 420 pt. In landscape it stays on the right half, clear of the fold. Content keeps the camera column clear. Closing runs the same motion backwards. iOS draws the status column above every app window, so it stays visible on top of the alert; only the system island can draw over it.

**Surface.** The body is solid black, like the hardware. A Liquid Glass lip runs along the bottom edge: `Glass.clear` on iOS 27, regular glass on iOS 26, and a thin material before that. The black body fades into it over a short distance.

On either layout the alert follows a swipe up with your finger and dismisses when the swipe is far or fast enough; otherwise it springs back. A thin ring around the icon drains to show the time left before it dismisses itself.

The alert is app-owned; iOS continues to control the status bar and hardware island. Showing an activity outside the app requires an ActivityKit Live Activity and a WidgetKit extension.

## Design references

- [Apple's iPhone Duo design talk](https://developer.apple.com/videos/play/tech-talks/111466/?time=94) describes the side control area and the Dynamic Island's vertical expansion.
- [Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) distinguishes the inner under-display camera from the Dynamic Island.
- [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) documents the SwiftUI surface effect used for the rim.

## Regression tests

- **Layout:** the `DynamicAlertView` scheme's tests check the alert's geometry for every kind of screen. They need no particular simulator.
- **Behaviour:** in `Example/DynamicAlertExample.xcodeproj`, the `Regression` scheme drives a real alert with taps and drags: position, timer, replacement, tap to expand or dismiss, action button, swipe up, pinned pull down, and touches passing through. Run it on an iPhone with a Dynamic Island, one without, and an iPhone Duo both closed and open.

Setting `TEST_RUNNER_DUO=1` for `xcodebuild test` makes another simulator report itself as an iPhone Duo. That covers Duo's motion and touch handling, not its real screen or camera.

To check folding while an alert is showing, launch `RegressionHost` with `-send-after 1` and fold the Duo once the alert is up. It writes the alert's position on every frame to `Documents/trace.csv`.

## License

DynamicAlertView is available under the [MIT License](LICENSE).
