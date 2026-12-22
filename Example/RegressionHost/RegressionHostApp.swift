import SwiftUI
import DynamicAlertView

/// Host for the UI regression tests. It sends alerts of each kind and measures the
/// panel on every frame, so the tests can check how it moves, not only where it ends.
@main
struct RegressionHostApp: App {
    init() {
        // `-as-duo` makes the package treat this simulator as an iPhone Duo.
        if ProcessInfo.processInfo.arguments.contains("-as-duo") {
            setenv("SIMULATOR_MODEL_IDENTIFIER", "iPhone19,4", 1)
        }
    }

    var body: some Scene {
        WindowGroup {
            // `-uikit-style` leaves the overlay to be created by the first sendMessage.
            if ProcessInfo.processInfo.arguments.contains("-uikit-style") {
                HostView()
            } else {
                HostView().showAlert()
            }
        }
    }
}

private struct HostView: View {
    @State private var sheet = false

    var body: some View {
        ZStack(alignment: .bottom) {
            // Everything behind the alert counts taps, to prove touches pass through.
            Color(white: 0.92)
                .onTapGesture { Probe.shared.backgroundTaps += 1 }
                .accessibilityHidden(true)
            controls
        }
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .bottomLeading) { ProbeView().frame(width: 20, height: 20) }
        .preferredColorScheme(.light)
        .onAppear { Probe.shared.start() }
        .task {
            // `-send-after 3` sends an alert 3 seconds after launch and writes a trace of
            // the panel to Documents/trace.csv: for folding a Duo while an alert is up.
            let seconds = UserDefaults.standard.double(forKey: "send-after")
            guard seconds > 0 else { return }
            Probe.shared.startTrace()
            try? await Task.sleep(for: .seconds(seconds))
            Sample.short.send()
        }
        .sheet(isPresented: $sheet) {
            VStack { Spacer(); button("Send in sheet") { Sample.short.send() }; Spacer() }
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack { button("Short") { Sample.short.send() }; button("Long") { Sample.long.send() } }
            HStack { button("Action") { Sample.action.send() }; button("Title only") { Sample.titleOnly.send() } }
            HStack {
                button("Burst") {
                    Sample.short.send(); Sample.long.send(); Sample.titleOnly.send()
                }
                button("Long then title") {
                    Sample.long.send()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Sample.titleOnly.send() }
                }
            }
            button("Sheet") { sheet = true }
        }
        .frame(maxWidth: 330)
        .padding(.bottom, 40)
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button { Probe.shared.reset(); action() } label: {
            Text(title).font(.footnote).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
    }
}

@MainActor private enum Sample {
    case short, long, action, titleOnly

    func send() {
        let model: NotificationModel
        switch self {
        case .short:
            model = .init(title: "Short alert", subtitle: "One line of text.", notificationType: .success)
        case .long:
            model = .init(subtitle: "Long alert. This text is deliberately long enough to need more than three lines on every phone this package supports, including both displays of iPhone Duo, so that the alert has something to reveal when it is tapped or pulled down, and the very last word is finished.",
                          notificationType: .plain)
        case .action:
            model = .init(title: "Action alert", subtitle: "Please try again.", notificationType: .failure,
                          action: .init(title: "Retry") { Probe.shared.actions += 1 })
        case .titleOnly:
            model = .init(title: "Title only", notificationType: .success)
        }
        DynamicAlert.sendMessage(notification: model)
    }
}

/// Follows the alert's panel through its drag view, which is exactly as large as the
/// panel, and records what it does.
@MainActor final class Probe: NSObject {
    static let shared = Probe()

    var backgroundTaps = 0
    var actions = 0

    /// Where the probe element sits in the window; the tests aim relative to it.
    var anchor = CGPoint.zero

    private var link: CADisplayLink?
    private weak var panel: UIView?
    private var rect = CGRect.zero
    private var firstOpen: CGRect?
    private var openedAt: CFTimeInterval?
    private var closedAt: CFTimeInterval?
    private var maxHeight: CGFloat = 0
    private var maxBottom: CGFloat = 0
    /// Top edge and height from the first drag movement until the panel starts to close.
    private var dragTops: [CGFloat] = []
    private var dragHeights: [CGFloat] = []
    private var dragged = false

    func start() {
        guard link == nil else { return }
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    func reset() {
        openedAt = nil; closedAt = nil; firstOpen = nil
        maxHeight = 0; maxBottom = 0; dragTops = []; dragHeights = []; dragged = false; longestStall = 0
    }

    private var trace: FileHandle?

    func startTrace() {
        let url = URL.documentsDirectory.appending(path: "trace.csv")
        FileManager.default.createFile(atPath: url.path, contents: Data("time,screenW,screenH,open,x,y,w,h\n".utf8))
        trace = try? FileHandle(forWritingTo: url)
        _ = try? trace?.seekToEnd()
    }

    private var overlay: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .first { String(describing: type(of: $0)) == "PassthroughWindow" && !$0.isHidden }
    }

    /// The display link can pause while the app keeps running, for example on a display
    /// that is not refreshing. Animations are not rendered then either, so the reading
    /// falls back to the layout the panel is heading for.
    private var stalled: Bool { lastTick.map { CACurrentMediaTime() - $0 > 0.5 } ?? false }
    private var lastTick: CFTimeInterval?
    private var longestStall: CFTimeInterval = 0

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if let lastTick { longestStall = max(longestStall, now - lastTick) }
        lastTick = now
        sample()
        if let trace, let size = overlay?.bounds.size {
            let row = [now, size.width, size.height, isOpen ? 1 : 0, rect.minX, rect.minY, rect.width, rect.height]
            try? trace.write(contentsOf: Data((row.map { String(format: "%.2f", $0) }.joined(separator: ",") + "\n").utf8))
        }
    }

    private func sample() {
        guard let overlay else { return }
        if panel?.window !== overlay { panel = findPanel(in: overlay) }
        guard let panel else { rect = .zero; return }
        let live = !stalled
        let layer = (live ? panel.layer.presentation() : nil) ?? panel.layer
        rect = layer.convert(layer.bounds, to: (live ? overlay.layer.presentation() : nil) ?? overlay.layer)

        if isOpen {
            if openedAt == nil { openedAt = CACurrentMediaTime(); firstOpen = rect }
            closedAt = nil
            maxHeight = max(maxHeight, rect.height)
            maxBottom = max(maxBottom, rect.maxY)
        } else if openedAt != nil, closedAt == nil {
            closedAt = CACurrentMediaTime()
        }

        let pan = overlay.gestureRecognizers?.first { type(of: $0) == UIPanGestureRecognizer.self } as? UIPanGestureRecognizer
        if let pan, !observed.contains(pan) { observed.add(pan); pan.addTarget(self, action: #selector(panned(_:))) }
        let state = pan?.state
        if state == .changed { dragged = true }
        if dragged, isOpen { dragTops.append(rect.minY); dragHeights.append(rect.height) }
    }

    private let observed = NSHashTable<UIPanGestureRecognizer>.weakObjects()
    /// Distance and speed at the moment the finger lifted: what the alert decides on.
    private var release = (dy: CGFloat.zero, velocity: CGFloat.zero)

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        if pan.state == .ended { release = (pan.translation(in: nil).y, pan.velocity(in: nil).y) }
    }

    /// Compact, the panel is the island (at most 126 pt wide) or waits above the screen.
    private var isOpen: Bool { rect.width > 200 && rect.maxY > 1 }

    private func findPanel(in view: UIView) -> UIView? {
        if String(describing: type(of: view)) == "DragTrackingView" { return view }
        for subview in view.subviews { if let found = findPanel(in: subview) { return found } }
        return nil
    }

    var report: String {
        if stalled { sample() }
        let stall = max(longestStall, lastTick.map { CACurrentMediaTime() - $0 } ?? 0)
        let window = overlay?.bounds.size ?? .zero
        let insets = overlay?.safeAreaInsets ?? .zero
        var values: [String: Double] = [
            "open": isOpen ? 1 : 0,
            "x": rect.minX, "y": rect.minY, "w": rect.width, "h": rect.height,
            "screenW": window.width, "screenH": window.height, "safeTop": insets.top,
            "maxH": maxHeight, "maxBottom": maxBottom,
            "probeX": anchor.x, "probeY": anchor.y,
            "taps": Double(backgroundTaps), "actions": Double(actions),
            "dragSamples": Double(dragTops.count),
            "dragTopMin": dragTops.min() ?? 0, "dragTopMax": dragTops.max() ?? 0,
            "dragHMin": dragHeights.min() ?? 0, "dragHMax": dragHeights.max() ?? 0,
            "stall": stall, "releaseDy": release.dy, "releaseV": release.velocity,
            "openedOnce": openedAt == nil ? 0 : 1
        ]
        if let openedAt { values["openFor"] = (closedAt ?? CACurrentMediaTime()) - openedAt }
        return values.map { "\($0.key)=\(String(format: "%.2f", $0.value))" }.sorted().joined(separator: ";")
    }
}

/// Publishes the measurements as an accessibility value. It is computed only when a test
/// asks, so measuring never triggers a view update that could disturb the alert.
private struct ProbeView: UIViewRepresentable {
    final class Value: UIView {
        override var accessibilityValue: String? {
            get {
                Probe.shared.anchor = convert(CGPoint.zero, to: nil)
                return Probe.shared.report
            }
            set {}
        }
    }

    func makeUIView(context: Context) -> Value {
        let view = Value()
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "probe"
        view.accessibilityLabel = "probe"
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: Value, context: Context) {}
}
