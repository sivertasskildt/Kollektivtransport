import SwiftUI
import CoreLocation

struct SaveFavoriteView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var favoritesManager: FavoritesManager
    
    let coordinate: CLLocationCoordinate2D
    let defaultName: String
    
    @State private var name: String
    @State private var selectedType: FavoriteType = .custom
    
    init(coordinate: CLLocationCoordinate2D, defaultName: String) {
        self.coordinate = coordinate
        self.defaultName = defaultName
        _name = State(initialValue: defaultName)
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text(L10n.Favorites.placeSection)) {
                    TextField(L10n.Favorites.namePlaceholder, text: $name)
                }
                
                Section(header: Text(L10n.Favorites.categorySection)) {
                    Picker(L10n.Favorites.categorySection, selection: $selectedType) {
                        ForEach(FavoriteType.allCases) { type in
                            HStack {
                                Image(systemName: type.iconName)
                                Text(type.displayName)
                            }
                            .tag(type)
                        }
                    }
                    .pickerStyle(.inline)
                }
            }
            .navigationTitle(L10n.Favorites.saveTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(L10n.Favorites.cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(L10n.Favorites.save) {
                        saveFavorite()
                    }
                    .bold()
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
    
    private func saveFavorite() {
        let favorite = FavoriteLocation(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            type: selectedType
        )
        favoritesManager.add(favorite)
        dismiss()
    }
}
