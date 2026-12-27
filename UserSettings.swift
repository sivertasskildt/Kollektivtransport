import SwiftUI
import ActiveTransit

enum AppConfig {
    static let enturClientName = "sivertasskildt-aktivovergang"
}

extension ActiveTransitRouter {
    static let shared = ActiveTransitRouter(enturClientName: AppConfig.enturClientName)
}

private struct TransitRouterKey: EnvironmentKey {
    static let defaultValue: ActiveTransitRouter = .shared
}

extension EnvironmentValues {
    var transitRouter: ActiveTransitRouter {
        get { self[TransitRouterKey.self] }
        set { self[TransitRouterKey.self] = newValue }
    }
}

final class UserSettings: ObservableObject {
    // 1.0 = Rolig, 1.4 = Normal, 1.8 = Rask
    @AppStorage("walkingSpeed") var walkingSpeed: Double = 1.4
    
    // Sikkerhetsmargin (sekunder) for å rekke bussen
    @AppStorage("safetyMargin") var safetyMargin: Double = 20
    
    // Viser Onboarding-skjerm på første oppstart
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding: Bool = false
}
