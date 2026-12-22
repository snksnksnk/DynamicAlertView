//
//  DynamicAlertView+Extension.swift
//  DynamicAlertView
//
//  Created on 07/04/2025.
//

import SwiftUI

public extension View {
    func showAlert() -> some View {
        modifier(DynamicAlertOverlayModifier())
    }
}

private struct DynamicAlertOverlayModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.onAppear {
            NotificationOverlayWindowManager.shared.installIfNeeded()
        }
    }
}
