//
//  DynamicAlertModel.swift
//  DynamicAlertView
//
//  Created on 07/04/2025.
//

import SwiftUI

public struct NotificationModel {
    
    @MainActor public static let dummy: NotificationModel = .init(
        title: "Dynamic Alert",
        subtitle: "The system is temporarily unavailable. Please try again in a few minutes.",
        notificationType: .success,
        action: .init(title: "Dismiss", action: { })
    )
   
    public enum NotificationType {
        case success
        case failure
        case plain
        
        var image: some View {
            switch self {
            case .success, .plain:
                return Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(imageColor)
            case .failure:
                return Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(imageColor)
            }
        }
        
        var imageColor: Color {
            switch self {
            case .success:
                return Color.green
            case .failure:
                return Color.red
            case .plain:
                return Color.yellow
            }
        }
    }
    
    var title: LocalizedStringResource?
    var subtitle: LocalizedStringResource?
    var notificationType: NotificationType
    var action: NotificationAction?
    
    public init(title: LocalizedStringResource? = nil, subtitle: LocalizedStringResource? = nil, notificationType: NotificationType, action: NotificationAction? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.notificationType = notificationType
        self.action = action
    }
    
    public struct NotificationAction {
        public init(title: LocalizedStringResource, action: @escaping () -> Void) {
            self.title = title
            self.action = action
        }
        var title: LocalizedStringResource
        var action: () -> Void
    }
}
