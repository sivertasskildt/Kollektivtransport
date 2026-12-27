import SwiftUI
import ActiveTransit

@main
struct KollektivApp: App {
    @StateObject private var locationManager = LocationManager()
    @StateObject private var userSettings = UserSettings()
    @StateObject private var favoritesManager = FavoritesManager()
    
    var body: some Scene {
        WindowGroup {
            Group {
                if userSettings.hasCompletedOnboarding {
                    TripPlannerView()
                        .environmentObject(locationManager)
                        .environmentObject(userSettings)
                        .environmentObject(favoritesManager)
                } else {
                    OnboardingView()
                        .environmentObject(userSettings)
                }
            }
            .environment(\.transitRouter, ActiveTransitRouter.shared)
            .environment(\.locale, .init(identifier: "nb_NO"))
        }
    }
}
