//
//  NotificationOverlayWindowManager.swift
//  DynamicAlertView
//
//  Created on 08/01/2026.
//

import SwiftUI

public final class NotificationOverlayWindowManager {
    @MainActor public static let shared = NotificationOverlayWindowManager()

    private var window: UIWindow?
    private var hostingController: UIHostingController<NotificationOverlayRootView>?

    private init() {}

    @MainActor public func installIfNeeded() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }

        guard let fallbackScene = scenes.first(where: {
            $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive
        }) else {
            return
        }

        let preferredScene = scenes.first(where: { scene in
            scene.windows.contains(where: { $0.isKeyWindow })
        })

        let windowScene = preferredScene ?? fallbackScene

        // A Duo app can move from the outer display to the inner display while
        // the process stays alive. Reattach the overlay to its current scene.
        if let window, window.windowScene === windowScene { return }
        window?.isHidden = true
        window = nil
        hostingController = nil

        let highestRaw = windowScene.windows
            .map { $0.windowLevel.rawValue }
            .max() ?? UIWindow.Level.normal.rawValue

        let root = NotificationOverlayRootView()
        let hosting = UIHostingController(rootView: root)
        hosting.view.backgroundColor = .clear
        // The overlay positions everything in raw window coordinates. Duo reserves
        // an 84 pt trailing safe area for its control column, and SwiftUI otherwise
        // lays the alert out inside it, shifting every rectangle off the camera.
        hosting.safeAreaRegions = []

        let overlayWindow = PassthroughWindow(windowScene: windowScene)
        overlayWindow.geometry = NotificationOverlayGeometry.shared
        overlayWindow.rootViewController = hosting
        overlayWindow.backgroundColor = .clear

        overlayWindow.windowLevel = UIWindow.Level(rawValue: highestRaw + 1)
        overlayWindow.frame = windowScene.coordinateSpace.bounds
        overlayWindow.isHidden = false
        overlayWindow.setNeedsLayout()
        overlayWindow.layoutIfNeeded()

        self.window = overlayWindow
        bringToFront()

        self.hostingController = hosting
        
    }

    @MainActor func bringToFront() {
        guard let window else { return }
        guard let windowScene = window.windowScene else { return }

        let highestRaw = windowScene.windows
            .map { $0.windowLevel.rawValue }
            .max() ?? UIWindow.Level.normal.rawValue

        window.windowLevel = UIWindow.Level(rawValue: highestRaw + 10)

        let previousKey = windowScene.windows.first(where: { $0.isKeyWindow && $0 !== window })
        window.isHidden = false
        window.makeKeyAndVisible()
        previousKey?.makeKey()

        window.setNeedsLayout()
        window.layoutIfNeeded()
    }
}

final class PassthroughWindow: UIWindow {
    @MainActor var geometry: NotificationOverlayGeometry?
    
    static var debugHitTesting = true

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        
        guard let hit else {
            return nil
        }
        
        if hit === rootViewController?.view {
            // Inside the alert the hosting view itself has to get the touch: SwiftUI
            // finds the tapped element from there. Handing it one of its internal
            // subviews leaves taps and the action button dead.
            return findInteractiveSubview(in: hit, at: point) == nil ? nil : hit
        }
        return hit
    }
    
    private func checkForInteractiveSubviews(in view: UIView, at point: CGPoint) -> Bool {
        for subview in view.subviews {
            let convertedPoint = view.convert(point, to: subview)
            if subview.point(inside: convertedPoint, with: nil) && subview.isUserInteractionEnabled {
                return true
            }
        }
        return false
    }
    
    private func findInteractiveSubview(in view: UIView, at point: CGPoint) -> UIView? {
        // Search through subviews in reverse order (top to bottom)
        for subview in view.subviews.reversed() {
            guard subview.isUserInteractionEnabled && !subview.isHidden && subview.alpha > 0.01 else {
                continue
            }
            
            let convertedPoint = view.convert(point, to: subview)
            
            // Check if this subview contains the point
            if subview.point(inside: convertedPoint, with: nil) {
                // Recursively check if a deeper subview should handle it
                if let deeperView = findInteractiveSubview(in: subview, at: convertedPoint) {
                    return deeperView
                }
                // This subview should handle it
                return subview
            }
        }
        return nil
    }
    
    override var canBecomeKey: Bool {
        return false
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let screenBounds = windowScene?.coordinateSpace.bounds ?? bounds
        if frame != screenBounds {
            frame = screenBounds
        }

        rootViewController?.view.frame = bounds

        geometry?.bounds = bounds
        geometry?.safeAreaInsets = safeAreaInsets
        if let nativeBounds = windowScene?.screen.nativeBounds {
            // Only Duo's inner display is this large *and* this wide in points.
            // Tall single-display phones (2622 px) must not match.
            let isInner = max(nativeBounds.width, nativeBounds.height) > 2500 && bounds.width > 550
            if geometry?.isInnerDisplay != isInner { geometry?.isInnerDisplay = isInner }
        }
        if #available(iOS 27.1, *) {
            let regions = reservedRegions(kind: .occlusion).filter(\.isActive).map {
                ReservedRegionInfo(frame: $0.frame, margins: $0.margins)
            }
            if geometry?.reservedRegions != regions { geometry?.reservedRegions = regions }
        }
    }
}

@MainActor
final class NotificationOverlayGeometry: ObservableObject {
    static let shared = NotificationOverlayGeometry()

    @Published var bounds: CGRect = .zero
    @Published var safeAreaInsets: UIEdgeInsets = .zero
    @Published var isInnerDisplay = false
    /// Active occlusion regions in window coordinates (iOS 27.1+). Empty before that.
    @Published var reservedRegions: [ReservedRegionInfo] = []

    private init() {}
}

struct NotificationOverlayRootView: View {
    @ObservedObject private var geo = NotificationOverlayGeometry.shared

    var body: some View {
        let size = geo.bounds.size

        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)

            if size != .zero {
                if let device = DynamicIslandDevice(hardwareIdentifier: UIDevice.current.deviceIdentifier) {
                    // Window coordinates: the layout positions the alert against the
                    // island, so nothing here may shift for safe areas.
                    NotificationView(
                        size: size,
                        layout: IslandLayout(size: size, device: device, innerDisplay: geo.isInnerDisplay, regions: geo.reservedRegions)
                    )
                    // Pin to the whole window. Duo reserves a trailing safe area for
                    // its control column; laid out inside it, the view was centred
                    // and every rectangle landed about 27 pt left of the camera.
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                    .ignoresSafeArea()
                } else {
                    NotificationViewCompact(size: size, topInset: geo.safeAreaInsets.top)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
    }
}
