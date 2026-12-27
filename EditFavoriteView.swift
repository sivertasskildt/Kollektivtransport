import SwiftUI
import MapKit

struct EditFavoriteView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var favoritesManager: FavoritesManager

    let originalFavorite: FavoriteLocation

    @State private var name: String
    @State private var selectedType: FavoriteType
    @State private var coordinate: CLLocationCoordinate2D

    @State private var searchQuery = ""
    @StateObject private var searchService = PlaceSearchService()

    init(favorite: FavoriteLocation) {
        self.originalFavorite = favorite
        _name = State(initialValue: favorite.name)
        _selectedType = State(initialValue: favorite.type)
        _coordinate = State(initialValue: favorite.coordinate)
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

                Section(
                    header: Text(L10n.Favorites.changeLocationSection),
                    footer: Text(L10n.Favorites.changeLocationFooter)
                ) {
                    HStack {
                        TextField(L10n.Favorites.searchAddressPlaceholder, text: $searchQuery)
                            .onChange(of: searchQuery) { _, newValue in
                                let near = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                                searchService.updateQuery(newValue, near: near)
                            }
                        if searchService.isSearching {
                            ProgressView()
                        }
                    }

                    if let errorMessage = searchService.errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                    }

                    if !searchService.suggestions.isEmpty {
                        ForEach(searchService.suggestions, id: \.self) { completion in
                            Button {
                                selectCompletion(completion)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(completion.title)
                                        .foregroundColor(.primary)
                                    if !completion.subtitle.isEmpty {
                                        Text(completion.subtitle)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }

                if coordinate.latitude != originalFavorite.latitude || coordinate.longitude != originalFavorite.longitude {
                    Section {
                        Text(L10n.Favorites.locationUpdatedHint)
                            .foregroundColor(.green)
                    }
                }
            }
            .navigationTitle(L10n.Favorites.editTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(L10n.Favorites.cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(L10n.Favorites.save) {
                        saveChanges()
                    }
                    .bold()
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func selectCompletion(_ completion: MKLocalSearchCompletion) {
        Task {
            guard let item = await searchService.resolve(completion) else {
                return
            }
            let newCoord = item.placemark.coordinate
            guard CLLocationCoordinate2DIsValid(newCoord) else {
                return
            }
            coordinate = newCoord
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name == originalFavorite.name || trimmedName.isEmpty {
                name = item.name ?? completion.title
            }
            searchQuery = ""
            searchService.clear()
        }
    }

    private func saveChanges() {
        var updated = originalFavorite
        updated.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.type = selectedType
        updated.latitude = coordinate.latitude
        updated.longitude = coordinate.longitude

        favoritesManager.update(updated)
        dismiss()
    }
}
