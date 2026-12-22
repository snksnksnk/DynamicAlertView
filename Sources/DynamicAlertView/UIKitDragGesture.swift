//
//  UIKitDragGesture.swift
//  DynamicAlertView
//
//  Created on 12/01/2026.
//

import SwiftUI

struct CustomDragValue {
    let translation: CGSize
    let location: CGPoint
    let startLocation: CGPoint
    let velocity: CGSize
}

/// Tracks drags over the area it covers without taking touches away from what is
/// underneath. A view that received the touches itself would swallow every tap meant
/// for the alert and its action button, so the recognizer sits on the window instead,
/// the way a scroll view's does above its buttons, and only accepts touches that start
/// inside this view.
struct UIKitDragGesture: UIViewRepresentable {
    var isEnabled = true
    var onChanged: ((CustomDragValue) -> Void)?
    var onEnded: ((CustomDragValue) -> Void)?
    
    func makeUIView(context: Context) -> DragTrackingView {
        let view = DragTrackingView()
        view.backgroundColor = .clear
        view.pan.addTarget(context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        view.pan.delegate = context.coordinator
        context.coordinator.view = view
        return view
    }
    
    static func dismantleUIView(_ uiView: DragTrackingView, coordinator: Coordinator) {
        uiView.pan.view?.removeGestureRecognizer(uiView.pan)
    }
    
    func updateUIView(_ uiView: DragTrackingView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(onChanged: onChanged, onEnded: onEnded)
    }
    
    final class DragTrackingView: UIView {
        let pan = UIPanGestureRecognizer()
        
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
        
        override func didMoveToWindow() {
            super.didMoveToWindow()
            pan.view?.removeGestureRecognizer(pan)
            window?.addGestureRecognizer(pan)
        }
    }
    
    class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var view: UIView?
        var isEnabled = true
        var onChanged: ((CustomDragValue) -> Void)?
        var onEnded: ((CustomDragValue) -> Void)?
        var startLocation: CGPoint = .zero
        
        init(onChanged: ((CustomDragValue) -> Void)?, onEnded: ((CustomDragValue) -> Void)?) {
            self.onChanged = onChanged
            self.onEnded = onEnded
        }
        
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard isEnabled, let view else { return false }
            return view.bounds.contains(touch.location(in: view))
        }
        
        @MainActor
        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view else { return }
            
            // Measured in window coordinates: the view itself moves while it is dragged,
            // and a translation relative to a moving view would fight the finger.
            let translation = gesture.translation(in: nil)
            let location = gesture.location(in: view)
            let velocity = gesture.velocity(in: nil)
            
            switch gesture.state {
            case .began:
                startLocation = location
                
            case .changed:
                let dragValue = CustomDragValue(
                    translation: CGSize(width: translation.x, height: translation.y),
                    location: location,
                    startLocation: startLocation,
                    velocity: CGSize(width: velocity.x, height: velocity.y)
                )
                onChanged?(dragValue)
                
            case .ended, .cancelled:
                let dragValue = CustomDragValue(
                    translation: CGSize(width: translation.x, height: translation.y),
                    location: location,
                    startLocation: startLocation,
                    velocity: CGSize(width: velocity.x, height: velocity.y)
                )
                onEnded?(dragValue)
                
            default:
                break
            }
        }
    }
}

extension View {
    func uikitDragGesture(
        isEnabled: Bool = true,
        onChanged: @escaping (CustomDragValue) -> Void = { _ in },
        onEnded: @escaping (CustomDragValue) -> Void = { _ in }
    ) -> some View {
        self.overlay(
            UIKitDragGesture(isEnabled: isEnabled, onChanged: onChanged, onEnded: onEnded)
        )
    }
}
