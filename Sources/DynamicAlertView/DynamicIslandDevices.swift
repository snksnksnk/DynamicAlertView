//
//  DynamicIslandDevices.swift
//  DynamicAlertView
//
//  Created on 19/11/2025.
//

import UIKit
import CoreGraphics

enum DynamicIslandDevice {
    // 14 Pro series
    case iPhone14Pro
    case iPhone14ProMax

    // 15 series
    case iPhone15
    case iPhone15Plus
    case iPhone15Pro
    case iPhone15ProMax

    // 16 series
    case iPhone16
    case iPhone16Plus
    case iPhone16Pro
    case iPhone16ProMax
    
    // 17 series
    case iPhone17
    case iPhone17Pro
    case iPhone17ProMax
    case iPhoneAir

    // 18 series and Duo
    case iPhone18
    case iPhone18Pro
    case iPhone18ProMax
    case iPhoneDuo
}

extension DynamicIslandDevice {

    init?(hardwareIdentifier: String) {
        var id = ""
        if let simId = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            id = simId
        } else {
            id = hardwareIdentifier
        }

        switch id {
        case "iPhone15,2": self = .iPhone14Pro
        case "iPhone15,3": self = .iPhone14ProMax
        case "iPhone15,4": self = .iPhone15
        case "iPhone15,5": self = .iPhone15Plus
        case "iPhone16,1": self = .iPhone15Pro
        case "iPhone16,2": self = .iPhone15ProMax
        case "iPhone17,3": self = .iPhone16
        case "iPhone17,4": self = .iPhone16Plus
        case "iPhone17,1": self = .iPhone16Pro
        case "iPhone17,2": self = .iPhone16ProMax
        case "iPhone18,1": self = .iPhone17Pro
        case "iPhone18,2": self = .iPhone17ProMax
        case "iPhone18,3": self = .iPhone17
        case "iPhone18,4": self = .iPhoneAir
        case "iPhone19,1": self = .iPhone18
        case "iPhone19,2": self = .iPhone18Pro
        case "iPhone19,3": self = .iPhone18ProMax
        case "iPhone19,4": self = .iPhoneDuo

        default: return nil
        }
    }
    
    var displayName: String {
        switch self {
        case .iPhone14Pro: return "iPhone 14 Pro"
        case .iPhone14ProMax: return "iPhone 14 Pro Max"
        case .iPhone15: return "iPhone 15"
        case .iPhone15Plus: return "iPhone 15 Plus"
        case .iPhone15Pro: return "iPhone 15 Pro"
        case .iPhone15ProMax: return "iPhone 15 Pro Max"
        case .iPhone16: return "iPhone 16"
        case .iPhone16Plus: return "iPhone 16 Plus"
        case .iPhone16Pro: return "iPhone 16 Pro"
        case .iPhone16ProMax: return "iPhone 16 Pro Max"
        case .iPhone17: return "iPhone 17"
        case .iPhone17Pro: return "iPhone 17 Pro"
        case .iPhone17ProMax: return "iPhone 17 Pro Max"
        case .iPhoneAir: return "iPhone Air"
        case .iPhone18: return "iPhone 18"
        case .iPhone18Pro: return "iPhone 18 Pro"
        case .iPhone18ProMax: return "iPhone 18 Pro Max"
        case .iPhoneDuo: return "iPhone Duo"
        }
    }

    enum Profile {
        case smallIsland   // 6.1"
        case duoIsland
        case largeIsland   // 6.7"
    }

    var profile: Profile {
        switch self {
        case .iPhone14Pro,
             .iPhone15, .iPhone15Pro,
             .iPhone16, .iPhone16Pro,
             .iPhone17, .iPhone17Pro, .iPhoneAir,
             .iPhone18, .iPhone18Pro:
            return .smallIsland

        case .iPhone14ProMax,
             .iPhone15Plus, .iPhone15ProMax,
             .iPhone16Plus, .iPhone16ProMax,
             .iPhone17ProMax, .iPhone18ProMax:
            return .largeIsland
        case .iPhoneDuo:
            return .duoIsland
        }
    }

    /// Fallback cutout metrics, in points, for when the system does not report the
    /// camera region (before iOS 27.1). `top` is the distance from the top edge of
    /// the screen to the top of the cutout. `trailing` is only used by Duo's outer
    /// display, where the island is a circle inset from the top-right corner.
    var fallbackCutout: (size: CGSize, top: CGFloat, trailing: CGFloat?) {
        switch profile {
        case .smallIsland, .largeIsland:
#if targetEnvironment(simulator)
            // Simulator draws a narrower island than the hardware, measured at
            // about 95 x 38 pt, 12 pt below the top edge.
            return (CGSize(width: 95, height: 38), 12, nil)
#else
            return (CGSize(width: 126, height: 37), 11, nil)
#endif
        case .duoIsland:
            // Reported by iOS 27.1 on the outer display: a 37 pt circle, 29.33 pt
            // from both the top and the trailing edge.
            return (CGSize(width: 37, height: 37), 29.33, 29.33)
        }
    }
}
