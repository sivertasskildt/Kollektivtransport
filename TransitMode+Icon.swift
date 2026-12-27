import SwiftUI
import ActiveTransit

extension TransitMode {
    /// Returns the SF Symbol name for this transit mode.
    var iconName: String {
        switch self {
        case .bus: return "bus.fill"
        case .tram: return "tram.fill"
        case .metro: return "t.circle.fill"
        case .rail: return "train.side.front.car"
        case .water: return "ferry.fill"
        case .foot: return "figure.walk"
        default: return "bus.fill"
        }
    }
    
    /// Returns the accent color for this transit mode.
    var accentColor: Color {
        switch self {
        case .bus: return Color(red: 0.90, green: 0.16, blue: 0.16)
        case .tram: return Color(red: 0.04, green: 0.56, blue: 0.85)
        case .metro: return Color(red: 0.93, green: 0.44, blue: 0.05)
        case .rail: return Color(red: 0.45, green: 0.24, blue: 0.72)
        case .water: return Color(red: 0.05, green: 0.28, blue: 0.55)
        case .foot: return .green
        default: return .blue
        }
    }

    /// Returns the Norwegian display name for this transit mode.
    var displayName: String {
        switch self {
        case .bus: return "Buss"
        case .tram: return "Trikk"
        case .metro: return "T-bane"
        case .rail: return "Tog"
        case .water: return "Ferge"
        case .foot: return "Gange"
        default: return "Transport"
        }
    }
}
