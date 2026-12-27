import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var userSettings: UserSettings
    
    var body: some View {
        VStack(spacing: 32) {
            Spacer()
            
            // Tittel og Ikon
            VStack(spacing: 16) {
                Image(systemName: "figure.walk.motion")
                    .font(.system(size: 60))
                    .foregroundColor(.blue)
                    .padding(.bottom, 8)
                
                Text(L10n.Onboarding.welcomeTitle)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)
                
                Text(L10n.Onboarding.welcomeSubtitle)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 32)
            }
            
            // Innstillinger-kort
            VStack(alignment: .leading, spacing: 16) {
                Text(L10n.Onboarding.walkingSpeedQuestion)
                    .font(.headline)
                    .padding(.bottom, 4)
                
                Picker(L10n.Onboarding.walkingSpeedQuestion, selection: $userSettings.walkingSpeed) {
                    Text(L10n.Onboarding.speedSlow).tag(1.0)
                    Text(L10n.Onboarding.speedNormal).tag(1.4)
                    Text(L10n.Onboarding.speedFast).tag(1.8)
                }
                .pickerStyle(.wheel)
                .frame(height: 120)
                
                Text(L10n.Onboarding.walkingSpeedExplanation)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .cornerRadius(16)
            .padding(.horizontal, 24)
            
            Spacer()
            
            // Kom i gang-knapp
            Button(action: {
                withAnimation {
                    userSettings.hasCompletedOnboarding = true
                }
            }) {
                Text(L10n.Onboarding.getStarted)
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .cornerRadius(12)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
    }
}

#Preview {
    OnboardingView()
        .environmentObject(UserSettings())
}
