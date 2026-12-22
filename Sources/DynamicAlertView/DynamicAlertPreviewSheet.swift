import SwiftUI

// MARK: - Public API

public extension View {
    /// Presents a pre-flight sheet for `notification`. The sheet reports the detected
    /// device, where the island is, and whether the alert fits and stays clear of it.
    /// "Show alert" plays the alert above the sheet, as often as needed, so it can be
    /// judged in place; "Done" closes the sheet.
    ///
    ///     .dynamicAlertPreview($pendingAlert)   // set pendingAlert to present
    func dynamicAlertPreview(_ notification: Binding<NotificationModel?>) -> some View {
        modifier(DynamicAlertPreviewModifier(notification: notification))
    }
}

/// The pre-flight sheet itself, for apps that want to present it their own way.
public struct DynamicAlertPreviewSheet: View {
    let notification: NotificationModel
    let onShow: () -> Void
    let onDone: () -> Void

    @ObservedObject private var geo = NotificationOverlayGeometry.shared

    /// `onShow` runs each time the person taps "Show alert"; the sheet stays up.
    public init(notification: NotificationModel, onShow: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.notification = notification
        self.onShow = onShow
        self.onDone = onDone
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let report = LayoutReport(notification: notification, geometry: geo) {
                    List {
                        Section {
                            LayoutDiagram(report: report)
                                .frame(maxWidth: .infinity)
                                .listRowBackground(Color.clear)
                        }
                        Section("Checks") {
                            ForEach(report.checks) { CheckRow(check: $0) }
                        }
                    }
                } else {
                    ProgressView("Measuring the screen…")
                }
            }
            .navigationTitle("Layout check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone).bold() }
            }
            // At the bottom so the alert, which plays at the top of the screen, never
            // covers it and it can be tapped again to replay.
            .safeAreaInset(edge: .bottom) {
                Button(action: onShow) {
                    Label("Show alert", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .onAppear {
            // The overlay window is what measures the screen and the island.
            NotificationOverlayWindowManager.shared.installIfNeeded()
        }
    }
}

private struct DynamicAlertPreviewModifier: ViewModifier {
    @Binding var notification: NotificationModel?

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(
            get: { notification != nil },
            set: { if !$0 { notification = nil } }
        )) {
            if let pending = notification {
                DynamicAlertPreviewSheet(
                    notification: pending,
                    // The alert has its own window above the sheet, so the sheet stays.
                    onShow: { DynamicAlert.sendMessage(notification: pending) },
                    onDone: { notification = nil }
                )
                .presentationDetents([.large])
            }
        }
    }
}

// MARK: - Report

private struct Check: Identifiable {
    enum Status { case ok, warning, info }
    let id = UUID()
    let status: Status
    let title: String
    let detail: String
}

/// What the layout code would do on this screen, summarised for display.
private struct LayoutReport {
    let screen: CGSize
    let deviceName: String
    let island: CGRect?
    let strip: CGRect?
    /// The alert as it will rest on screen.
    let alertRect: CGRect
    let isBanner: Bool
    let checks: [Check]

    /// Rough height of the content row, used only to draw the diagram.
    private static func estimatedContentHeight(for notification: NotificationModel) -> CGFloat {
        let characters = [notification.title, notification.subtitle]
            .compactMap { $0.map { String(localized: $0) }.map(\.count) }.reduce(0, +)
        return characters > 70 ? 58 : 40
    }

    @MainActor
    init?(notification: NotificationModel, geometry geo: NotificationOverlayGeometry) {
        let size = geo.bounds.size
        guard size != .zero else { return nil }
        screen = size

        let identifier = UIDevice.current.deviceIdentifier
        let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? identifier
        var checks: [Check] = []

        if let device = DynamicIslandDevice(hardwareIdentifier: identifier) {
            let layout = IslandLayout(size: size, device: device, innerDisplay: geo.isInnerDisplay,
                                      regions: geo.reservedRegions)
            let expanded = layout.expandedRect(contentHeight: Self.estimatedContentHeight(for: notification))
            deviceName = device.displayName + (layout.isInnerDuo ? " (inner display)" : layout.isOuterDuo ? " (outer display)" : "")
            island = layout.island
            strip = layout.controlStrip
            alertRect = expanded
            isBanner = false

            checks.append(Check(status: .ok, title: "Device recognised",
                                detail: "\(device.displayName) (\(simulated)) — Dynamic Island layout."))

            if let island = layout.island {
                checks.append(Check(
                    status: layout.islandIsReported ? .ok : .info,
                    title: layout.islandIsReported ? "Island measured by iOS" : "Island from the device table",
                    detail: String(format: "%.0f × %.0f pt at x %.1f, y %.1f%@", island.width, island.height, island.minX, island.minY,
                                   layout.islandIsReported ? "." : ". iOS 27.1 reports the exact cutout; this build is using the stored size.")))

                let contentTop = expanded.minY + layout.contentTopInset
                let clearanceBottom = max(island.maxY, layout.islandClearance?.maxY ?? 0)
                if layout.isDuo {
                    let contentEnd = expanded.minX + layout.expandedWidth - layout.contentTrailingInset - 20
                    let clear = contentEnd <= island.minX - 6
                    checks.append(Check(status: clear ? .ok : .warning, title: "Alert grows from the camera",
                                        detail: clear ? String(format: "The camera sits in the alert's top corner; content stops %.0f pt before it.", island.minX - contentEnd)
                                                      : "The content reaches the camera."))
                } else {
                    let gap = contentTop - clearanceBottom
                    checks.append(Check(status: gap >= 6 ? .ok : .warning, title: "Content clear of the island",
                                        detail: String(format: "Content starts %.0f pt below the island.", gap)))
                }
            } else {
                checks.append(Check(status: .info, title: "No island on this display",
                                    detail: "The camera is hidden inside; the alert grows from the top of the side column, at the upper right, like the system island."))
            }

            let fits = expanded.minX >= 0 && expanded.maxX <= size.width && expanded.maxY <= size.height
            checks.append(Check(status: fits ? .ok : .warning, title: "Alert fits the screen",
                                detail: String(format: "%.0f × %.0f pt, %.0f pt from the left edge.", expanded.width, expanded.height, expanded.minX)))
        } else {
            let top = geo.safeAreaInsets.top + 6
            let width = min(size.width - 24, 420)
            deviceName = simulated
            island = nil
            strip = nil
            isBanner = true
            alertRect = CGRect(x: (size.width - width) / 2, y: top, width: width, height: Self.estimatedContentHeight(for: notification) + 32)

            checks.append(Check(status: .ok, title: "Device recognised",
                                detail: "\(simulated) has no Dynamic Island — banner layout."))
            checks.append(Check(status: .ok, title: "Banner clears the status bar",
                                detail: String(format: "It rests %.0f pt from the top, %.0f pt below the status bar area.", top, 6.0)))
            checks.append(Check(status: .info, title: "Entry and exit",
                                detail: "Slides down from above the screen and leaves by sliding back up."))
        }

        // Message and accessibility
        let characters = [notification.title, notification.subtitle]
            .compactMap { $0.map { String(localized: $0) }.map(\.count) }.reduce(0, +)
        if characters > 110 {
            checks.append(Check(status: .info, title: "Long message",
                                detail: "\(characters) characters — shows three lines, tap to read the rest."))
        }
        if UIAccessibility.isVoiceOverRunning {
            checks.append(Check(status: .info, title: "VoiceOver is on",
                                detail: "The alert is announced and does not dismiss itself."))
        }
        if UIAccessibility.isReduceMotionEnabled {
            checks.append(Check(status: .info, title: "Reduce Motion is on",
                                detail: "The alert uses a short fade instead of springs."))
        }
        self.checks = checks
    }
}

// MARK: - Views

private struct CheckRow: View {
    let check: Check

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .font(.title3)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(check.title).font(.body.weight(.medium))
                Text(check.detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch check.status {
        case .ok: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private var color: Color {
        switch check.status {
        case .ok: return .green
        case .warning: return .orange
        case .info: return .blue
        }
    }
}

/// A to-scale drawing of the screen with the island and the alert on it.
private struct LayoutDiagram: View {
    let report: LayoutReport

    var body: some View {
        let width: CGFloat = 170
        let scale = width / report.screen.width
        let height = report.screen.height * scale
        // Show the top of the screen only: that is where everything happens.
        let visibleHeight = min(height, max(report.alertRect.maxY * scale + 40, 150))

        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(.systemBackground))
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.3), lineWidth: 1.5)
                if let strip = report.strip {
                    rect(strip, scale).fill(Color.gray.opacity(0.25))
                }

                // The alert as it will rest on screen.
                RoundedRectangle(cornerRadius: report.isBanner ? 10 : 16, style: .continuous)
                    .fill(Color.black)
                    .overlay(alignment: .leading) {
                        HStack(spacing: 5) {
                            Circle().fill(Color.green).frame(width: 12 * scale * 2.6, height: 12 * scale * 2.6)
                            VStack(alignment: .leading, spacing: 3) {
                                Capsule().fill(.white.opacity(0.9)).frame(width: 60 * scale * 2, height: 3)
                                Capsule().fill(.white.opacity(0.5)).frame(width: 90 * scale * 2, height: 3)
                            }
                        }
                        .padding(.leading, 10)
                        .padding(.top, report.isBanner ? 0 : report.alertRect.height * scale * 0.25)
                    }
                    .frame(width: report.alertRect.width * scale, height: report.alertRect.height * scale)
                    .offset(x: report.alertRect.minX * scale, y: report.alertRect.minY * scale)

                // The hardware island, drawn above so overlap is obvious.
                if let island = report.island {
                    RoundedRectangle(cornerRadius: min(island.width, island.height) / 2 * scale, style: .continuous)
                        .fill(Color.red.opacity(0.9))
                        .frame(width: island.width * scale, height: island.height * scale)
                        .offset(x: island.minX * scale, y: island.minY * scale)
                }
            }
            .frame(width: width, height: visibleHeight)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            // Only the top of the screen is drawn, so let it fade rather than end.
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))

            Text(report.deviceName).font(.subheadline.weight(.semibold))
            Text(String(format: "%.0f × %.0f pt", report.screen.width, report.screen.height))
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 14) {
                legend(.black, "Alert")
                if report.island != nil { legend(.red, "Island") }
                if report.strip != nil { legend(.gray, "Controls") }
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Diagram of the alert on \(report.deviceName)")
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color.opacity(0.9)).frame(width: 8, height: 8)
            Text(text).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func rect(_ r: CGRect, _ scale: CGFloat) -> some Shape {
        Rectangle().path(in: CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale))
    }
}
