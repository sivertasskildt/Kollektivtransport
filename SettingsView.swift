import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var userSettings: UserSettings
    @EnvironmentObject var favoritesManager: FavoritesManager
    @State private var editingFavorite: FavoriteLocation?
    @State private var showPrivacySheet = false

    private var appVersionText: String {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(shortVersion) (\(buildNumber))"
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text(L10n.Settings.walkingSpeed)) {
                    Picker(L10n.Settings.walkingSpeedQuestion, selection: $userSettings.walkingSpeed) {
                        Text(L10n.Settings.speedSlowOption).tag(1.0)
                        Text(L10n.Settings.speedNormalOption).tag(1.4)
                        Text(L10n.Settings.speedFastOption).tag(1.8)
                    }
                    .pickerStyle(.inline)
                }
                
                Section(
                    header: Text(L10n.Settings.safetyMargin),
                    footer: Text(L10n.Settings.safetyMarginFooter)
                ) {
                    Picker(L10n.Settings.timeBeforeDeparture, selection: $userSettings.safetyMargin) {
                        Text(L10n.Settings.margin0).tag(0.0)
                        Text(L10n.Settings.margin20).tag(20.0)
                        Text(L10n.Settings.margin45).tag(45.0)
                        Text(L10n.Settings.margin60).tag(60.0)
                        Text(L10n.Settings.margin120).tag(120.0)
                    }
                }
                
                Section(header: Text(L10n.Settings.favorites)) {
                    if favoritesManager.favorites.isEmpty {
                        Text(L10n.Settings.noSavedFavorites)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(favoritesManager.favorites) { favorite in
                            Button {
                                editingFavorite = favorite
                            } label: {
                                HStack {
                                    Image(systemName: favorite.type.iconName)
                                        .foregroundColor(.blue)
                                    Text(favorite.name)
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Image(systemName: "pencil")
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                favoritesManager.remove(favoritesManager.favorites[index])
                            }
                        }
                    }
                }

                Section(header: Text(L10n.Settings.about)) {
                    Link(destination: URL(string: "https://developer.entur.org/")!) {
                        HStack {
                            Text(L10n.Settings.enturAttribution)
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .foregroundColor(.secondary)
                        }
                    }

                    Button {
                        showPrivacySheet = true
                    } label: {
                        HStack {
                            Text(L10n.Settings.privacyTitle)
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    HStack {
                        Text(L10n.Settings.version)
                        Spacer()
                        Text(appVersionText)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle(L10n.Settings.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(L10n.Settings.done) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    if !favoritesManager.favorites.isEmpty {
                        EditButton()
                    }
                }
            }
            .sheet(item: $editingFavorite) { favorite in
                EditFavoriteView(favorite: favorite)
            }
            .sheet(isPresented: $showPrivacySheet) {
                NavigationStack {
                    ScrollView {
                        Text(L10n.Settings.privacyBody)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .navigationTitle(L10n.Settings.privacyTitle)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button(L10n.Settings.privacyClose) {
                                showPrivacySheet = false
                            }
                        }
                    }
                }
            }
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(UserSettings())
        .environmentObject(FavoritesManager())
}
