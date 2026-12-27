import SwiftUI
import MapKit
import ActiveTransit
import UIKit

struct TripPlannerView: View {
    @Namespace private var mapScope
    @StateObject private var viewModel = TripPlannerViewModel()
    @FocusState private var searchFocus: SearchFocus?

    @Environment(\.transitRouter) private var transitRouter
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var locationManager: LocationManager
    @EnvironmentObject private var userSettings: UserSettings
    @EnvironmentObject private var favoritesManager: FavoritesManager

    @State private var showSettings = false
    @State private var showSaveFavoriteSheet = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                mapLayer

                searchOverlay
                    .padding(.top, 16)
                    .zIndex(2)

                mapControls
                    .zIndex(3)
                    .padding(.bottom, viewModel.showTripListSheet ? 236 : (viewModel.destinationCoordinate != nil && searchFocus == nil ? 80 : 24))
                    .animation(.easeInOut(duration: 0.25), value: viewModel.showTripListSheet)

                if viewModel.destinationCoordinate != nil && !viewModel.showTripListSheet && searchFocus == nil {
                    VStack {
                        Spacer()
                        Button {
                            viewModel.showTripListSheet = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "tram.fill")
                                    .foregroundStyle(.tint)
                                Text(L10n.TripPlanner.showRoutes(to: viewModel.destinationName, count: viewModel.trips.count))
                                    .lineLimit(1)
                            }
                            .font(.subheadline.bold())
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(.regularMaterial, in: Capsule())
                            .shadow(color: Color.black.opacity(0.18), radius: 8, y: 4)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                    }
                    .zIndex(4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle(L10n.TripPlanner.appTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .foregroundColor(.primary)
                    }
                    .accessibilityLabel(L10n.A11y.settings)
                }
            }
            .sheet(isPresented: $viewModel.showTripListSheet) {
                tripListSheet
                    .presentationDetents(viewModel.trips.isEmpty ? [.height(220), .medium] : [.medium, .large])
                    .presentationBackground(.regularMaterial)
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                    .interactiveDismissDisabled(false)
                    .sheet(isPresented: $showSaveFavoriteSheet) {
                        if let dest = viewModel.destinationCoordinate {
                            SaveFavoriteView(coordinate: dest, defaultName: viewModel.destinationName)
                        }
                    }
            }
            .navigationDestination(item: $viewModel.selectedTrip) { trip in
                if let dest = viewModel.destinationCoordinate {
                    TransitMapView(
                        trip: trip,
                        destinationCoordinate: dest,
                        startCoordinate: viewModel.startCoordinate,
                        startName: viewModel.startName,
                        destinationName: viewModel.destinationName
                    )
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .onChange(of: viewModel.selectedTrip) { _, newValue in
                if newValue == nil && !viewModel.trips.isEmpty {
                    viewModel.showTripListSheet = true
                }
            }
            .onChange(of: locationManager.location) { _, newLocation in
                if newLocation != nil,
                   viewModel.destinationCoordinate != nil,
                   viewModel.startCoordinate == nil,
                   viewModel.trips.isEmpty,
                   !viewModel.isLoadingTrips,
                   viewModel.errorMessage == L10n.TripPlanner.missingStartLocation {
                    viewModel.searchTrips(
                        userLocation: newLocation,
                        walkingSpeed: userSettings.walkingSpeed
                    )
                }
            }
            .onChange(of: userSettings.walkingSpeed) { _, newSpeed in
                guard viewModel.destinationCoordinate != nil else { return }
                viewModel.searchTrips(
                    userLocation: locationManager.location,
                    walkingSpeed: newSpeed
                )
            }
            .onAppear {
                viewModel.configureRouter(transitRouter)
                locationManager.requestAuthorization()
            }
        }
        .mapScope(mapScope)
    }

    // MARK: - Map Layer

    private var mapPins: [MapMarkerPin] {
        var pins: [MapMarkerPin] = []
        if let start = viewModel.effectiveStartCoordinate(userLocation: locationManager.location) {
            pins.append(MapMarkerPin(
                id: "start|\(start.latitude),\(start.longitude)|\(viewModel.startName)",
                title: viewModel.startName,
                coordinate: start,
                tint: .green
            ))
        }
        if let dest = viewModel.destinationCoordinate {
            let markerTitle = viewModel.destinationName == L10n.TripPlanner.fetchingAddress
                ? L10n.TripPlanner.selectedPlace
                : viewModel.destinationName
            pins.append(MapMarkerPin(
                id: "dest|\(dest.latitude),\(dest.longitude)|\(markerTitle)",
                title: markerTitle,
                coordinate: dest,
                tint: .blue
            ))
        }
        return pins
    }

    private var mapLayer: some View {
        MapReader { reader in
            Map(position: $viewModel.position, scope: mapScope) {
                UserAnnotation()

                ForEach(mapPins) { pin in
                    Marker(pin.title, coordinate: pin.coordinate)
                        .tint(pin.tint)
                }
            }
            .onTapGesture { screenCoordinate in
                if searchFocus != nil || (viewModel.isEditingStartLocation && viewModel.startCoordinate == nil) {
                    withAnimation {
                        searchFocus = nil
                        if viewModel.startCoordinate == nil {
                            viewModel.isEditingStartLocation = false
                        }
                    }
                    return
                }

                if let coordinate = reader.convert(screenCoordinate, from: .local) {
                    searchFocus = nil
                    viewModel.handleMapTap(
                        at: coordinate,
                        userLocation: locationManager.location,
                        walkingSpeed: userSettings.walkingSpeed
                    )
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Floating Search Overlay

    private var searchOverlay: some View {
        VStack(spacing: 8) {
            if !viewModel.isEditingStartLocation && viewModel.startCoordinate == nil {
                HStack {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            viewModel.isEditingStartLocation = true
                            searchFocus = .from
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "location.fill")
                                .foregroundStyle(.tint)
                            Text(L10n.TripPlanner.fromMyLocation)
                                .foregroundStyle(.primary)
                        }
                        .font(.subheadline.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .shadow(color: Color.black.opacity(0.15), radius: 5)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
            }

            searchCard

            if locationManager.isAuthorizationDenied && viewModel.startCoordinate == nil {
                locationDeniedBanner
                    .padding(.horizontal)
            }

            if let focus = searchFocus, !favoritesManager.favorites.isEmpty {
                favoritesRow(for: focus)
            }

            if let focus = searchFocus {
                SearchSuggestionsView(
                    searchService: viewModel.searchService,
                    onSelect: { completion in
                        searchFocus = nil
                        viewModel.selectCompletion(
                            completion,
                            for: focus,
                            userLocation: locationManager.location,
                            walkingSpeed: userSettings.walkingSpeed
                        )
                    }
                )
                .padding(.horizontal)
            }
        }
    }

    private var searchCard: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if viewModel.isEditingStartLocation || viewModel.startCoordinate != nil {
                    HStack {
                        Text(L10n.TripPlanner.fromPrefix)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .frame(width: 35, alignment: .leading)

                        TextField(L10n.TripPlanner.myLocation, text: $viewModel.searchQueryFrom)
                            .focused($searchFocus, equals: .from)
                            .onChange(of: viewModel.searchQueryFrom) { _, newValue in
                                guard searchFocus == .from else { return }
                                viewModel.updateSearchQuery(newValue, near: locationManager.location)
                            }
                            .onSubmit {
                                searchFocus = nil
                                viewModel.submitQuery(
                                    viewModel.searchQueryFrom,
                                    for: .from,
                                    userLocation: locationManager.location,
                                    walkingSpeed: userSettings.walkingSpeed
                                )
                            }

                        if !viewModel.searchQueryFrom.isEmpty || viewModel.startCoordinate != nil {
                            Button {
                                searchFocus = nil
                                viewModel.clearFromLocation(
                                    userLocation: locationManager.location,
                                    walkingSpeed: userSettings.walkingSpeed
                                )
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, viewModel.canSwapLocations(userLocation: locationManager.location) ? 8 : 16)
                    .padding(.vertical, 14)

                    Divider()
                        .padding(.leading, 51)
                }

                HStack {
                    Image(systemName: searchFocus == .to ? "magnifyingglass.circle.fill" : "magnifyingglass")
                        .font(.title3)
                        .foregroundColor(searchFocus == .to ? .blue : .secondary)
                        .frame(width: 35, alignment: .leading)

                    TextField(L10n.TripPlanner.whereToPlaceholder, text: $viewModel.searchQueryTo)
                        .focused($searchFocus, equals: .to)
                        .font(.body)
                        .onChange(of: viewModel.searchQueryTo) { _, newValue in
                            guard searchFocus == .to else { return }
                            viewModel.updateSearchQuery(newValue, near: locationManager.location)
                        }
                        .onSubmit {
                            searchFocus = nil
                            viewModel.submitQuery(
                                viewModel.searchQueryTo,
                                for: .to,
                                userLocation: locationManager.location,
                                walkingSpeed: userSettings.walkingSpeed
                            )
                        }

                    if !viewModel.searchQueryTo.isEmpty || viewModel.destinationCoordinate != nil {
                        Button {
                            searchFocus = nil
                            viewModel.clearToLocation()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, viewModel.canSwapLocations(userLocation: locationManager.location) ? 8 : 16)
                .padding(.vertical, 14)
            }

            if viewModel.canSwapLocations(userLocation: locationManager.location) {
                Button {
                    searchFocus = nil
                    viewModel.swapLocations(
                        userLocation: locationManager.location,
                        walkingSpeed: userSettings.walkingSpeed
                    )
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .background(Color.primary.opacity(0.12))
                        .clipShape(Circle())
                }
                .accessibilityLabel(L10n.A11y.swapLocations)
                .padding(.trailing, 12)
            }
        }
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.1), radius: 10, x: 0, y: 5)
        .padding(.horizontal)
    }

    private var locationDeniedBanner: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "location.slash.fill")
                .font(.title3)
                .foregroundColor(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.TripPlanner.locationDeniedTitle)
                    .font(.subheadline.bold())
                Text(L10n.TripPlanner.locationDeniedMessage)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer(minLength: 4)

            Button(L10n.TripPlanner.openSettings) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .font(.caption.bold())
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.08), radius: 6, x: 0, y: 3)
    }

    private func favoritesRow(for focus: SearchFocus) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(favoritesManager.favorites) { favorite in
                    Button {
                        searchFocus = nil
                        viewModel.selectFavorite(
                            favorite,
                            for: focus,
                            userLocation: locationManager.location,
                            walkingSpeed: userSettings.walkingSpeed
                        )
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: favorite.type.iconName)
                            Text(favorite.name)
                                .font(.subheadline)
                                .bold()
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(Color.blue.opacity(0.15))
                        .foregroundColor(.blue)
                        .cornerRadius(16)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 4)
        }
    }

    // MARK: - Map Controls

    private var mapControls: some View {
        VStack(spacing: 16) {
            Spacer()

            HStack {
                Spacer()
                VStack(spacing: 10) {
                    MapCompass(scope: mapScope)
                    MapUserLocationButton(scope: mapScope)
                }
                .buttonBorderShape(.circle)
                .padding(.trailing, 16)
            }
        }
    }

    // MARK: - Trip List Sheet

    private var tripListSheet: some View {
        VStack(spacing: 0) {
            sheetHeader
                .padding(.horizontal)
                .padding(.top, 20)
                .padding(.bottom, 12)

            Divider()

            if viewModel.isLoadingTrips {
                Spacer()
                ProgressView(L10n.TripPlanner.searching)
                Spacer()
            } else if viewModel.trips.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .foregroundStyle(.primary)
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.center)
                    } else {
                        Text(L10n.TripPlanner.noRoutes)
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    }

                    Button {
                        viewModel.searchTrips(
                            userLocation: locationManager.location,
                            walkingSpeed: userSettings.walkingSpeed
                        )
                    } label: {
                        Label(L10n.Map.retry, systemImage: "arrow.clockwise")
                            .font(.subheadline.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel(L10n.A11y.retrySearch)
                }
                .padding(.horizontal)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        if let error = viewModel.errorMessage {
                            HStack(spacing: 8) {
                                Text(error)
                                    .foregroundColor(.red)
                                    .font(.caption)
                                Spacer()
                                Button {
                                    viewModel.searchTrips(
                                        userLocation: locationManager.location,
                                        walkingSpeed: userSettings.walkingSpeed
                                    )
                                } label: {
                                    Label(L10n.Map.retry, systemImage: "arrow.clockwise")
                                        .font(.caption.bold())
                                }
                            }
                            .padding(10)
                            .background(Color.red.opacity(0.08))
                            .cornerRadius(10)
                        }

                        ForEach(viewModel.trips) { trip in
                            Button {
                                let generator = UISelectionFeedbackGenerator()
                                generator.selectionChanged()
                                viewModel.showTripListSheet = false
                                viewModel.selectedTrip = trip
                            } label: {
                                TripRowView(trip: trip)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                }
            }
        }
    }

    private var sheetHeader: some View {
        HStack(spacing: 10) {
            Text(viewModel.destinationCoordinate != nil ? viewModel.destinationName : L10n.TripPlanner.selectDeparture)
                .font(.headline)
                .lineLimit(1)

            Spacer()

            if viewModel.destinationCoordinate != nil {
                Button {
                    showSaveFavoriteSheet = true
                } label: {
                    Image(systemName: "star.fill")
                        .font(.subheadline)
                        .foregroundColor(.yellow)
                        .frame(width: 34, height: 34)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(Circle())
                }
                .accessibilityLabel(L10n.A11y.saveFavorite)
            }

            Button {
                viewModel.searchTrips(
                    userLocation: locationManager.location,
                    walkingSpeed: userSettings.walkingSpeed
                )
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.blue)
                    .frame(width: 34, height: 34)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(Circle())
            }
            .disabled(viewModel.isLoadingTrips)
            .accessibilityLabel(L10n.TripPlanner.refresh)
        }
    }
}

// MARK: - Map Marker Model

private struct MapMarkerPin: Identifiable {
    let id: String
    let title: String
    let coordinate: CLLocationCoordinate2D
    let tint: Color
}

// MARK: - Search Suggestions Subview

private struct SearchSuggestionsView: View {
    @ObservedObject var searchService: PlaceSearchService
    let onSelect: (MKLocalSearchCompletion) -> Void

    var body: some View {
        let items = Array(searchService.suggestions.prefix(5))

        if !items.isEmpty || searchService.errorMessage != nil {
            VStack(alignment: .leading, spacing: 0) {
                if let error = searchService.errorMessage, items.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        Text(error)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                ForEach(items.indices, id: \.self) { index in
                    let completion = items[index]
                    Button {
                        onSelect(completion)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(completion.title)
                                .font(.body)
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            if !completion.subtitle.isEmpty {
                                Text(completion.subtitle)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    if index < items.count - 1 {
                        Divider().padding(.horizontal, 16)
                    }
                }
            }
            .background(.ultraThinMaterial)
            .cornerRadius(12)
            .shadow(radius: 10)
        }
    }
}

// MARK: - Trip Row

private struct TripRowView: View {
    let trip: TransitTrip

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                if trip.isWalkOnly {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "figure.walk")
                            Text(L10n.TripPlanner.walkEntireWay)
                        }
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(TransitMode.foot.accentColor)
                        .clipShape(Capsule())

                        if let distance = trip.walkDistanceMeters {
                            Text(L10n.formatDistance(meters: distance))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if trip.transitLegs.isEmpty {
                                legBadge(mode: trip.mode, label: trip.description)
                            } else {
                                ForEach(Array(trip.transitLegs.enumerated()), id: \.offset) { index, leg in
                                    if index > 0 {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.bold())
                                            .foregroundColor(.secondary)
                                    }
                                    legBadge(mode: leg.mode, label: leg.description)
                                }
                            }
                        }
                    }

                    let transfers = max(0, trip.transitLegs.count - 1)
                    Text(transfers == 0 ? L10n.TripPlanner.direct : L10n.TripPlanner.transfers(transfers))
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15))
                        .cornerRadius(4)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                Text(L10n.TripPlanner.durationMinutes(trip.durationMinutes))
                    .font(.subheadline.bold())
                    .foregroundColor(.primary)

                Text(formatTripWindow(start: trip.expectedStartTime, end: trip.expectedEndTime))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundColor(.gray)
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }

    private func legBadge(mode: TransitMode, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: mode.iconName)
                .font(.caption.bold())
            Text(label)
                .font(.caption.bold())
                .lineLimit(1)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(mode.accentColor)
        .clipShape(Capsule())
    }

    private func formatTime(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private func formatTripWindow(start: Date, end: Date) -> String {
        let range = "\(formatTime(start)) → \(formatTime(end))"
        let calendar = Calendar.current
        if calendar.isDateInToday(start) {
            return range
        } else if calendar.isDateInTomorrow(start) {
            return "\(L10n.TripPlanner.tomorrowPrefix) \(range)"
        } else {
            let day = start.formatted(.dateTime.weekday(.abbreviated))
            return "\(day) \(range)"
        }
    }
}
