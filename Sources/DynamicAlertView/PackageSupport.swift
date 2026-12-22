import SwiftUI
import UIKit

extension Notification.Name {
    static let innerNotificationName = Notification.Name("DynamicAlertView.notification")
}

extension UIDevice {
    var deviceIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { bytes in
            String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8) ?? ""
        }
    }

    var dynamicIslandPaddingDevices: Bool {
        DynamicIslandDevice(hardwareIdentifier: deviceIdentifier) != nil
    }
}
