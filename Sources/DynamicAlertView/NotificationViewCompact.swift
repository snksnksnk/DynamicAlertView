//
//  NotificationViewCompact.swift
//  DynamicAlertView
//
//  Created on 19/11/2025.
//

import SwiftUI

/// The alert for iPhones without a Dynamic Island. It slides down from above the
/// screen, rests just under the status bar, and leaves by sliding back up out of
/// the screen. A swipe up follows the finger and carries on off the top.
struct NotificationViewCompact: View {
    var size: CGSize
    /// Height of the status bar / notch area the banner rests below.
    var topInset: CGFloat

    @State private var notification: NotificationModel?
    @State private var isVisible = false
    @State private var isPresented = false
    @State private var showsFullText = false
    @State private var canExpandText = false
    @State private var panelHeight: CGFloat = 0
    @State private var countdown: Double = 1
    @State private var dismissTask: Task<Void, Never>?
    /// Follows the finger while swiping up, off the top of the screen.
    @State private var dragOffset: CGFloat = 0
    /// How far a downward pull stretches the bottom edge. The top stays put.
    @State private var pullOffset: CGFloat = 0
    @State private var isDragging = false

    private let autoDismissSeconds: Double = 4.5
    private let cornerRadius: CGFloat = 28

    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    /// Arriving springs in with a little overshoot; leaving accelerates upward.
    private var motion: Animation {
        if reduceMotion { return .easeInOut(duration: 0.2) }
        return isPresented ? .spring(duration: 0.6, bounce: 0.32) : .easeIn(duration: 0.3)
    }

    init(size: CGSize, topInset: CGFloat = 0) {
        self.size = size
        self.topInset = topInset
    }

    var body: some View {
        let restingY = topInset + 6
        // Far enough up that the whole banner, shadow included, is off the screen.
        let hiddenY = -(max(panelHeight, 140) + topInset + 40)
        let y = (isPresented ? restingY : hiddenY) + dragOffset
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        AlertContentView(notification: notification, showsFullText: showsFullText,
                         countdown: countdown, canExpandText: $canExpandText)
            .padding(.vertical, 16)
            .frame(width: min(size.width - 24, 420))
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { panelHeight = proxy.size.height }
                    .onChange(of: proxy.size.height) { _, height in panelHeight = height }
            })
            .padding(.bottom, pullOffset)
            .background {
                shape.fill(Color.black)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
            }
            .contentShape(shape)
            // Not high priority: that would take the tap from the action button.
            .onTapGesture { handleTap() }
            .uikitDragGesture(
                isEnabled: isVisible && isPresented,
                onChanged: { value in handleDrag(value) },
                onEnded: { value in endDrag(value) }
            )
            .allowsHitTesting(isVisible && isPresented)
            .offset(y: y)
            // While a finger is down the banner tracks it exactly; the animation only
            // runs once it lets go.
            .animation(isDragging ? nil : motion, value: y)
            .animation(isDragging ? nil : motion, value: pullOffset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .opacity(isVisible ? 1 : 0)
            .onReceive(NotificationCenter.default.publisher(for: .innerNotificationName)) { output in
                guard let model = output.object as? NotificationModel else { return }
                show(model)
            }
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
                // Let the banner be measured above the screen before it slides in.
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
            }
            isPresented = true
            await autoDismiss()
        }
    }

    /// `canExpandText` keeps its last value when an alert without a subtitle replaces a
    /// long one, so it only counts while there is a subtitle.
    private var hidesText: Bool {
        notification?.subtitle != nil && canExpandText && !showsFullText
    }

    private func handleTap() {
        guard isPresented else { return }
        if hidesText {
            pauseDismiss()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showsFullText = true
            scheduleDismiss()
        } else {
            dismiss()
        }
    }

    // MARK: - Swipe

    private func handleDrag(_ value: CustomDragValue) {
        guard isPresented else { return }
        if !isDragging {
            isDragging = true
            pauseDismiss()
        }
        let dy = value.translation.height
        // Up follows the finger one to one; down is a resisted stretch from the
        // bottom edge that reveals the text.
        dragOffset = min(dy, 0)
        pullOffset = dy > 0 ? 14 * tanh(dy / 60) : 0
        if dy > 8, hidesText { showsFullText = true }
    }

    private func endDrag(_ value: CustomDragValue) {
        guard isDragging else { return }
        // Let go: from here the banner animates from wherever it is.
        isDragging = false
        // Judge by where the swipe was heading, so a short, fast flick counts.
        let projected = -(value.translation.height + value.velocity.height * 0.2)
        dragOffset = 0
        pullOffset = 0
        if projected > 48 {
            dismiss()
        } else {
            scheduleDismiss()
        }
    }

    // MARK: - Timer

    /// Stops the timer and puts the ring back to full, so it never shows time that
    /// is no longer running.
    private func pauseDismiss() {
        dismissTask?.cancel()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { countdown = 1 }
    }

    private func scheduleDismiss() {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in await autoDismiss() }
    }

    @MainActor private func autoDismiss() async {
        // VoiceOver users decide for themselves when they are done.
        guard !UIAccessibility.isVoiceOverRunning else { return }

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
        isPresented = false
        showsFullText = false
        // Remove the banner once it has left the screen.
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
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
