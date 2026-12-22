import SwiftUI

/// The inside of an alert: status icon with its countdown ring, text and optional
/// action. Shared by the Dynamic Island alert and the banner for other iPhones.
struct AlertContentView: View {
    let notification: NotificationModel?
    let showsFullText: Bool
    /// 1 = full time left, 0 = about to dismiss.
    let countdown: Double
    /// Reports whether the collapsed subtitle hides text, so a tap only expands
    /// when there is something more to show.
    @Binding var canExpandText: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            countdownIcon

            VStack(alignment: .leading, spacing: 3) {
                if let title = notification?.title {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                if let subtitle = notification?.subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(showsFullText ? nil : 3)
                        .background(textTruncationProbe(subtitle))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let action = notification?.action {
                Button {
                    action.action()
                } label: {
                    Text(action.title)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(Color(red: 44 / 255, green: 44 / 255, blue: 45 / 255), in: Capsule())
                }
            }
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
    }

    /// The status icon with a thin ring that drains as the alert's dismiss timer
    /// runs. The ring sits outside the icon's layout so spacing stays as it was.
    @ViewBuilder
    private var countdownIcon: some View {
        if let type = notification?.notificationType {
            type.image
                .overlay {
                    let ring = type.imageColor
                    ZStack {
                        Circle().stroke(ring.opacity(0.18), lineWidth: 1.5)
                        Circle()
                            .trim(from: 0, to: countdown)
                            .stroke(ring.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 42, height: 42)
                    // No timer runs while VoiceOver is on, so don't suggest one.
                    .opacity(UIAccessibility.isVoiceOverRunning ? 0 : 1)
                    .allowsHitTesting(false)
                }
        }
    }

    private func textTruncationProbe(_ subtitle: LocalizedStringResource) -> some View {
        Text(subtitle)
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .background(GeometryReader { full in
                Text(subtitle)
                    .font(.footnote)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .hidden()
                    .background(GeometryReader { limited in
                        Color.clear
                            .onAppear { canExpandText = full.size.height > limited.size.height + 1 }
                            .onChange(of: full.size.height) { _, height in canExpandText = height > limited.size.height + 1 }
                    })
            })
    }
}
