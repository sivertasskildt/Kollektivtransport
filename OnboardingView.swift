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
            VStack(alignment: .leading, spacing: 14) {
                Text(L10n.Onboarding.walkingSpeedQuestion)
                    .font(.headline)

                VStack(spacing: 10) {
                    speedCard(
                        speed: 1.0,
                        icon: "tortoise.fill",
                        title: L10n.Onboarding.speedSlow,
                        detail: L10n.Onboarding.speedSlowDetail
                    )
                    speedCard(
                        speed: 1.4,
                        icon: "figure.walk",
                        title: L10n.Onboarding.speedNormal,
                        detail: L10n.Onboarding.speedNormalDetail
                    )
                    speedCard(
                        speed: 1.8,
                        icon: "figure.run",
                        title: L10n.Onboarding.speedFast,
                        detail: L10n.Onboarding.speedFastDetail
                    )
                }

                Text(L10n.Onboarding.walkingSpeedExplanation)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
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

    private func speedCard(speed: Double, icon: String, title: String, detail: String) -> some View {
        let isSelected = abs(userSettings.walkingSpeed - speed) < 0.05
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                userSettings.walkingSpeed = speed
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.white : Color.blue)
                    .frame(width: 40, height: 40)
                    .background(isSelected ? Color.blue : Color.blue.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.blue : Color.secondary.opacity(0.5))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.blue.opacity(0.12) : Color(.tertiarySystemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isSelected ? Color.blue : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    OnboardingView()
        .environmentObject(UserSettings())
}
