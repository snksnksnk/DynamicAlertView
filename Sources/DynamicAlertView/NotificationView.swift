//
//  NotificationView.swift
//  DynamicAlertView
//
//  Created on 07/04/2025.
//

import SwiftUI

/// The alert for devices with a Dynamic Island. It is one black shape that starts
/// exactly on the hardware island and animates to the expanded panel.
struct NotificationView: View {
    var size: CGSize
    var layout: IslandLayout

    @State private var notification: NotificationModel?
    @State private var isVisible = false
    @State private var isExpanded = false
    @State private var showsFullText = false
    @State private var canExpandText = false
    @State private var contentHeight: CGFloat = 0
    @State private var dismissTask: Task<Void, Never>?
    /// 1 = full time left, 0 = about to dismiss. Drives the ring around the icon.
    @State private var countdown: Double = 1
    /// 0 = fully expanded, 1 = collapsed onto the island. Follows the finger while
    /// swiping up so the panel tucks back with the gesture.
    @State private var dragProgress: CGFloat = 0
    /// How far a downward pull stretches the panel's bottom edge, with resistance.
    @State private var pullOffset: CGFloat = 0
    @State private var isDragging = false

    private let autoDismissSeconds: Double = 4.5
    // Opening is bouncy and the shape stretches: width settles first, height
    // follows a beat later and overshoots a little more. Closing is quicker and
    // nearly critically damped so the island tucks back cleanly. State changes are
    // deliberately not wrapped in withAnimation: that would pick its spring from the
    // state *before* the change and override these implicit ones.
    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    //
    // Duo's island lives in a vertical column, so there the order flips: the camera
    // circle first stretches down into a capsule, the way Live Activities arrive on
    // Duo, and then opens toward the leading edge. Closing runs it backwards.
    private var widthMotion: Animation {
        if reduceMotion { return .easeInOut(duration: 0.2) }
        if layout.isDuo {
            return isExpanded ? .spring(duration: 0.55, bounce: 0.3).delay(0.12) : .spring(duration: 0.38, bounce: 0.08)
        }
        return isExpanded ? .spring(duration: 0.55, bounce: 0.34) : .spring(duration: 0.42, bounce: 0.1)
    }
    private var heightMotion: Animation {
        if reduceMotion { return .easeInOut(duration: 0.2) }
        if layout.isDuo {
            return isExpanded ? .spring(duration: 0.5, bounce: 0.3) : .spring(duration: 0.42, bounce: 0.1).delay(0.1)
        }
        return isExpanded ? .spring(duration: 0.68, bounce: 0.42) : .spring(duration: 0.45, bounce: 0.12)
    }

    init(size: CGSize, layout: IslandLayout) {
        self.size = size
        self.layout = layout
    }

    var body: some View {
        let compact = layout.compactRect
        let expanded = layout.expandedRect(contentHeight: contentHeight)
        let settled = isExpanded ? expanded.interpolated(to: compact, dragProgress) : compact
        // Pulling down stretches the panel from the bottom; its top stays pinned
        // to the island.
        let rect = CGRect(x: settled.minX, y: settled.minY, width: settled.width, height: settled.height + pullOffset)
        let compactRadius = min(compact.width, compact.height) / 2
        let radius = isExpanded
            ? layout.expandedCornerRadius + (compactRadius - layout.expandedCornerRadius) * dragProgress
            : compactRadius
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // While a finger is down the shape tracks it exactly; the springs only run
        // once it lets go.
        let widthAnimation: Animation? = isDragging ? nil : widthMotion
        let heightAnimation: Animation? = isDragging ? nil : heightMotion

        ZStack(alignment: .topLeading) {
            IslandSurface(cornerRadius: radius, isExpanded: isExpanded, collapse: dragProgress)
                .animation(heightMotion, value: isExpanded)

            content
                // On Duo the camera sits in the top-trailing corner: keep its column clear.
                .frame(width: layout.expandedWidth - layout.contentTrailingInset, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { proxy in
                    Color.clear
                        .onAppear { contentHeight = proxy.size.height }
                        .onChange(of: proxy.size.height) { _, height in contentHeight = height }
                })
                .padding(.top, layout.contentTopInset)
                // Content arrives a beat after the shape and settles into focus.
                .opacity(isExpanded ? max(0, 1 - dragProgress * 1.6) : 0)
                .blur(radius: isExpanded ? dragProgress * 8 : 8)
                .scaleEffect(isExpanded ? 1 - dragProgress * 0.06 : 0.94, anchor: .top)
                .animation(isExpanded ? .spring(duration: 0.5, bounce: 0.25).delay(layout.isDuo ? 0.24 : 0.1) : .easeOut(duration: 0.12), value: isExpanded)
        }
        .frame(width: rect.width, alignment: .topLeading)
        .animation(widthAnimation, value: rect.width)
        .frame(height: rect.height, alignment: .topLeading)
        .animation(heightAnimation, value: rect.height)
        .clipShape(shape)
        .animation(widthAnimation, value: radius)
        .contentShape(shape)
        // Not high priority: that would take the tap from the action button.
        .onTapGesture { handleTap() }
        .uikitDragGesture(
            isEnabled: isVisible && isExpanded,
            onChanged: { value in handleDrag(value) },
            onEnded: { value in endDrag(value) }
        )
        .allowsHitTesting(isVisible && isExpanded)
        .padding(.leading, rect.minX)
        .animation(widthAnimation, value: rect.minX)
        .padding(.top, rect.minY)
        .animation(heightAnimation, value: rect.minY)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(isVisible ? 1 : 0)
        .onReceive(NotificationCenter.default.publisher(for: .innerNotificationName)) { output in
            guard let model = output.object as? NotificationModel else { return }
            show(model)
        }
    }

    // MARK: - Content

    private var content: some View {
        AlertContentView(notification: notification, showsFullText: showsFullText,
                         countdown: countdown, canExpandText: $canExpandText)
    }

    // MARK: - State

    private func show(_ model: NotificationModel) {
        pauseDismiss()
        let wasVisible = isVisible
        notification = model
        showsFullText = false
        isVisible = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        announce(model)

        dismissTask = Task { @MainActor in
            if !wasVisible {
                // Let the shape draw on the hardware island, and the content be
                // measured, before it grows.
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
            }
            isExpanded = true
            await autoDismiss()
        }
    }

    // MARK: - Interactive swipe

    /// How far up a swipe has to travel to collapse the panel completely.
    private let swipeDistance: CGFloat = 90

    private func handleDrag(_ value: CustomDragValue) {
        guard isExpanded else { return }
        if !isDragging {
            isDragging = true
            pauseDismiss()
        }
        let dy = value.translation.height
        if dy <= 0 {
            // Up: the panel shrinks back toward the island under the finger.
            dragProgress = min(1, -dy / swipeDistance)
            pullOffset = 0
        } else {
            // Down: a short, resisted pull that also reveals the full text.
            dragProgress = 0
            pullOffset = 14 * tanh(dy / 60)
            if dy > 8, hidesText { showsFullText = true }
        }
    }

    private func endDrag(_ value: CustomDragValue) {
        guard isDragging else { return }
        // Let go: the shape springs from wherever it is, so these changes animate.
        isDragging = false
        pullOffset = 0
        // Decide on where the swipe was heading, not only where it is: a short, fast
        // flick counts, and a slow drag has to go far enough.
        let projected = -(value.translation.height + value.velocity.height * 0.2)
        let shouldDismiss = projected / swipeDistance > 0.4
        dragProgress = 0
        if shouldDismiss {
            dismiss()
        } else {
            scheduleDismiss()
        }
    }

    /// `canExpandText` keeps its last value when an alert without a subtitle replaces a
    /// long one, so it only counts while there is a subtitle.
    private var hidesText: Bool {
        notification?.subtitle != nil && canExpandText && !showsFullText
    }

    private func handleTap() {
        guard isExpanded else { return }
        if hidesText {
            pauseDismiss()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showsFullText = true
            scheduleDismiss()
        } else {
            dismiss()
        }
    }

    private func scheduleDismiss() {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in await autoDismiss() }
    }

    /// Stops the timer and puts the ring back to full, so it never shows time that
    /// is no longer running.
    private func pauseDismiss() {
        dismissTask?.cancel()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { countdown = 1 }
    }

    @MainActor private func autoDismiss() async {
        // VoiceOver users decide for themselves when they are done.
        guard !UIAccessibility.isVoiceOverRunning else { return }

        // Make sure the ring is full and drawn before it starts to drain, otherwise
        // setting 1 and 0 in one pass collapses into no change and nothing animates.
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { countdown = 1 }
        try? await Task.sleep(for: .milliseconds(40))
        guard !Task.isCancelled else { return }

        withAnimation(.linear(duration: autoDismissSeconds)) { countdown = 0 }
        try? await Task.sleep(for: .seconds(autoDismissSeconds))
        guard !Task.isCancelled else { return }
        dismiss()
    }

    private func dismiss() {
        dismissTask?.cancel()
        isExpanded = false
        showsFullText = false
        // Remove the shape once it has shrunk back onto the hardware island.
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(layout.isDuo ? 580 : 520))
            guard !Task.isCancelled else { return }
            isVisible = false
            notification = nil
        }
    }

    private func announce(_ model: NotificationModel) {
        let text = [model.title, model.subtitle]
            .compactMap { $0.map { String(localized: $0) } }
            .joined(separator: ". ")
        UIAccessibility.post(notification: .announcement, argument: text)
    }
}

#Preview {
    ZStack {
        Color.white
        Button("Send Notification") {
            DynamicAlert.sendMessage(notification: .init(subtitle: "There is an issue with the security certificate", notificationType: .success))
        }
    }
    .ignoresSafeArea()
    .onAppear {
        NotificationOverlayWindowManager.shared.installIfNeeded()
    }
}

private extension CGRect {
    func interpolated(to other: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(x: minX + (other.minX - minX) * t,
               y: minY + (other.minY - minY) * t,
               width: width + (other.width - width) * t,
               height: height + (other.height - height) * t)
    }
}
