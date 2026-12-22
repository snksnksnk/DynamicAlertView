//
//  DynamicAlertView.swift
//  DynamicAlertView
//
//  Created on 31/03/2025.
//

import SwiftUI

public enum DynamicAlert {
    @MainActor public static func sendMessage(notification: NotificationModel) {
        NotificationOverlayWindowManager.shared.installIfNeeded()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .innerNotificationName, object: notification)
        }
    }
}

// MARK: - Parent View

public struct DynamicAlertView: View {
    var alert: NotificationModel
    
    public init(alert: NotificationModel? = nil) {
        self.alert = alert ?? .dummy
    }
    
    public var body: some View {
        VStack {
            Button("Show Notification") {
                DynamicAlert.sendMessage(notification: alert)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            GeometryReader { proxy in
                let size = proxy.size
                if let device = DynamicIslandDevice(hardwareIdentifier: UIDevice.current.deviceIdentifier) {
                    NotificationView(size: size, layout: IslandLayout(size: size, device: device, regions: proxy.occlusionRegions()))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    NotificationViewCompact(size: size, topInset: proxy.safeAreaInsets.top)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
    }
}

#Preview {
    DynamicAlertView(alert: .init(subtitle: "PIN setup successfully", notificationType: .success))
}
