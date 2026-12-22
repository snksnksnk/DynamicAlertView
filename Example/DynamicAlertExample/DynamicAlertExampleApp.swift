import SwiftUI
import DynamicAlertView

@main
struct DynamicAlertExampleApp: App {
    var body: some Scene {
        WindowGroup {
            // `-uikit-style` skips .showAlert(), the way a UIKit app would: the overlay
            // window is then created by the first DynamicAlert.sendMessage call.
            if ProcessInfo.processInfo.arguments.contains("-uikit-style") {
                ContentView()
            } else {
                ContentView()
                    .showAlert()
            }
        }
    }
}

private struct ContentView: View {
    /// When on, each button first presents a sheet that checks the layout.
    @State private var checkFirst = true
    @State private var pending: NotificationModel?

    private func present(_ notification: NotificationModel) {
        if checkFirst {
            pending = notification
        } else {
            DynamicAlert.sendMessage(notification: notification)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.white
            HStack(spacing: 16) {
                previewIcon("calendar", color: .red)
                previewIcon("map.fill", color: .blue)
                previewIcon("message.fill", color: .green)
                previewIcon("music.note", color: .pink)
            }
            .padding(.top, 238)
            .padding(.trailing, 72)

        VStack(spacing: 20) {
            Text("Dynamic Alert View")
                .font(.largeTitle.bold())
            Button("Show success") {
                present(.init(
                    title: "Payment complete",
                    subtitle: "Your transfer was sent successfully.",
                    notificationType: .success
                ))
            }
            Button("Show failure") {
                present(.init(
                    title: "Something went wrong",
                    subtitle: "Please try again in a few minutes.",
                    notificationType: .failure,
                    action: .init(title: "Retry", action: { print("Retry tapped") })
                ))
            }
            Button("Show plain") {
                present(.init(
                    subtitle: "This is a longer sample notification that demonstrates how the alert handles text and expands when tapped.",
                    notificationType: .plain
                ))
            }
        }
        .buttonStyle(.borderedProminent)
        .overlay(alignment: .bottom) {
            Toggle("Check layout first", isOn: $checkFirst)
                .font(.footnote)
                .frame(width: 210)
                .offset(y: 56)
        }
        .padding()
        .padding(.top, 320)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(.light)
        .dynamicAlertPreview($pending)
        .task {
            if ProcessInfo.processInfo.arguments.contains("-first-call-demo") {
                try? await Task.sleep(for: .seconds(2))
                DynamicAlert.sendMessage(notification: .init(
                    title: "First call",
                    subtitle: "Sent before any overlay window existed.",
                    notificationType: .success
                ))
                return
            }
            guard ProcessInfo.processInfo.arguments.contains("-screenshot-demo") else { return }
            for _ in 0..<5 {
                try? await Task.sleep(for: .seconds(2))
                DynamicAlert.sendMessage(notification: .init(
                    title: "Payment complete",
                    subtitle: "Your transfer was sent successfully.",
                    notificationType: .success
                ))
            }
        }
    }

    private func previewIcon(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 23, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 56, height: 56)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 14))
    }
}
