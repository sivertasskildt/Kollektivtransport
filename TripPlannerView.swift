import SwiftUI
import MapKit
import ActiveTransit
import UIKit

struct TripPlannerView: View {
    @Namespace private var mapScope
    @StateObject private var viewModel = TripPlannerViewModel()
    @StateObject private var journeyViewModel = TransitMapViewModel()
    @State private var mapCameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var previewSegments: [TransitPolylineSegment] = []
    @FocusState private var searchFocus: SearchFocus?

    @Environment(\.transitRouter) private var transitRouter
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var locationManager: LocationManager
    @EnvironmentObject private var userSettings: UserSettings
    @EnvironmentObject private var favoritesManager: FavoritesManager

    @State private var showSettings = false
    @State private var showSaveFavoriteSheet = false

    private var isActiveJourney: Bool {
        viewModel.selectedTrip != nil
    }

    private var effectiveActiveLocation: CLLocation? {
        viewModel.startCoordinate.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) } ?? locationManager.location
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                mapLayer

                if isActiveJourney {
                    activeJourneyTopBar
                        .padding(.top, 8)
                        .zIndex(2)
                        .transition(.move(edge: .top).combined(with: .opacity))
                } else {
                    searchOverlay
                        .padding(.top, 8)
                        .zIndex(2)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                mapControls
                    .zIndex(3)
                    .padding(.bottom, mapControlsBottomPadding)
                    .animation(.easeInOut(duration: 0.25), value: viewModel.showTripListSheet)
                    .animation(.easeInOut(duration: 0.25), value: isActiveJourney)

                if shouldShowReopenPill {
                    reopenSheetPill
                        .zIndex(4)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $viewModel.showTripListSheet) {
                sheetContent
                    .presentationDetents(sheetDetents)
                    .presentationBackground(.regularMaterial)
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                    .interactiveDismissDisabled(isActiveJourney)
                    .sheet(isPresented: $showSaveFavoriteSheet) {
                        if let dest = viewModel.destinationCoordinate {
                            SaveFavoriteView(coordinate: dest, defaultName: viewModel.destinationName)
                        }
                    }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .onChange(of: viewModel.position) { _, newPosition in
                guard !isActiveJourney else { return }
                mapCameraPosition = newPosition
            }
            .onChange(of: journeyViewModel.cameraPosition) { _, newPosition in
                guard isActiveJourney else { return }
                mapCameraPosition = newPosition
            }
            .onChange(of: viewModel.trips) { _, newTrips in
                updatePreviewSegments(for: newTrips)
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
                if isActiveJourney {
                    Task {
                        await refreshActiveJourney()
                    }
                }
            }
            .onChange(of: userSettings.safetyMargin) { _, _ in
                if isActiveJourney {
                    Task {
                        await refreshActiveJourney()
                    }
                }
            }
            .onChange(of: journeyViewModel.activeTransferCount) { _, newCount in
                if isActiveJourney && newCount > 0 {
                    let generator = UINotificationFeedbackGenerator()
                    generator.notificationOccurred(.success)
                }
            }
            .onAppear {
                viewModel.configureRouter(transitRouter)
                journeyViewModel.configureRouter(transitRouter)
                locationManager.requestAuthorization()
            }
        }
        .mapScope(mapScope)
    }

    private var shouldShowReopenPill: Bool {
        if isActiveJourney {
            return !viewModel.showTripListSheet
        }
        return viewModel.destinationCoordinate != nil && !viewModel.showTripListSheet && searchFocus == nil
    }

    private var sheetDetents: Set<PresentationDetent> {
        if isActiveJourney {
            return [.height(165), .medium, .large]
        }
        return viewModel.trips.isEmpty ? [.height(220), .medium] : [.medium, .large]
    }

    private var mapControlsBottomPadding: CGFloat {
        if isActiveJourney {
            return viewModel.showTripListSheet ? 185 : 80
        }
        if viewModel.showTripListSheet {
            return 236
        }
        return (viewModel.destinationCoordinate != nil && searchFocus == nil) ? 80 : 24
    }

    // MARK: - Map Layer (single persistent Map instance)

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
            Map(position: $mapCameraPosition, scope: mapScope) {
                UserAnnotation()

                if isActiveJourney {
                    activeJourneyMapContent
                } else {
                    browsingMapContent
                }
            }
            .mapControls { }
            .onTapGesture { screenCoordinate in
                guard !isActiveJourney else { return }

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

    @MapContentBuilder
    private var browsingMapContent: some MapContent {
        ForEach(previewSegments) { segment in
            if segment.coordinates.count >= 2 {
                MapPolyline(coordinates: segment.coordinates)
                    .stroke(segment.mode.accentColor.opacity(0.75), lineWidth: 5)
            }
        }

        ForEach(mapPins) { pin in
            Marker(pin.title, coordinate: pin.coordinate)
                .tint(pin.tint)
        }
    }

    @MapContentBuilder
    private var activeJourneyMapContent: some MapContent {
        ForEach(journeyViewModel.transitPolylines) { segment in
            if segment.coordinates.count >= 2 {
                MapPolyline(coordinates: segment.coordinates)
                    .stroke(segment.mode.accentColor, lineWidth: 5)
            }
        }

        ForEach(journeyViewModel.walkingRoutes) { walkingRoute in
            MapPolyline(walkingRoute.polyline)
                .stroke(
                    walkingRoute.isActiveTransfer ? Color.green : Color.green.opacity(0.85),
                    style: StrokeStyle(
                        lineWidth: walkingRoute.isActiveTransfer ? 5 : 4,
                        dash: [6, 6]
                    )
                )
        }

        ForEach(journeyViewModel.displayRegularStops, id: \.callKey) { stop in
            Annotation(stop.name, coordinate: stop.coordinate) {
                Circle()
                    .fill(Color.blue)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Color.white, lineWidth: 2))
                    .shadow(radius: 2)
                    .accessibilityLabel(L10n.A11y.stopLabel(stop.name))
            }
        }

        ForEach(journeyViewModel.displayTransferStops, id: \.callKey) { stop in
            Annotation(stop.name, coordinate: stop.coordinate) {
                VStack(spacing: 2) {
                    ZStack {
                        Circle()
                            .fill(Color.purple)
                            .frame(width: 32, height: 32)
                            .shadow(radius: 4)
                        Image(systemName: "arrow.triangle.swap")
                            .font(.caption)
                            .foregroundColor(.white)
                    }
                    Text(L10n.Map.transferHere)
                        .font(.caption2.bold())
                        .foregroundColor(.primary)
                        .padding(2)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.A11y.transferAt(stop.name))
            }
        }

        ForEach(journeyViewModel.displayRegularBoardingStops, id: \.callKey) { stop in
            Annotation(stop.name, coordinate: stop.coordinate) {
                VStack(spacing: 2) {
                    ZStack {
                        Circle()
                            .fill(Color.blue)
                            .frame(width: 36, height: 36)
                            .shadow(radius: 4)
                        Image(systemName: "figure.walk")
                            .font(.callout)
                            .foregroundColor(.white)
                    }
                    Text(L10n.Map.walkHere)
                        .font(.caption2.bold())
                        .foregroundColor(.primary)
                        .padding(3)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.A11y.walkTo(stop.name))
            }
        }

        ForEach(journeyViewModel.displayActiveTransferStops, id: \.callKey) { optimal in
            Annotation(optimal.name, coordinate: optimal.coordinate) {
                VStack(spacing: 2) {
                    ZStack {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 44, height: 44)
                            .shadow(radius: 4)
                        Image(systemName: "figure.walk")
                            .font(.title2)
                            .foregroundColor(.white)
                    }
                    Text(L10n.Map.walkHereActiveTransfer)
                        .font(.caption.bold())
                        .foregroundColor(.primary)
                        .padding(4)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.A11y.walkToActive(optimal.name))
            }
        }

        if let dest = viewModel.destinationCoordinate {
            Annotation(viewModel.destinationName, coordinate: dest) {
                VStack(spacing: 2) {
                    ZStack {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 32, height: 32)
                            .shadow(radius: 4)
                        Image(systemName: "flag.checkered")
                            .font(.caption)
                            .foregroundColor(.white)
                    }
                    Text(viewModel.destinationName)
                        .font(.caption2.bold())
                        .foregroundColor(.primary)
                        .padding(2)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(viewModel.destinationName)
            }
        }
    }

    // MARK: - Active Journey Top Bar

    private var activeJourneyTopBar: some View {
        HStack(spacing: 10) {
            Button {
                exitActiveJourney()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.bold())
                    Text(L10n.TripPlanner.backToRoutes)
                        .font(.subheadline.bold())
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: Color.black.opacity(0.14), radius: 5, y: 2)
            }

            Text(viewModel.destinationName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: Color.black.opacity(0.12), radius: 5, y: 2)

            Button {
                Task {
                    await refreshActiveJourney()
                }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 38, height: 38)
                    .background(.regularMaterial, in: Circle())
                    .shadow(color: Color.black.opacity(0.14), radius: 5, y: 2)
            }
            .disabled(journeyViewModel.isLoading)
            .accessibilityLabel(L10n.A11y.refreshRoute)
        }
        .padding(.horizontal, 16)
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

            HStack(spacing: 10) {
                searchCard

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 48, height: 48)
                        .background(.regularMaterial, in: Circle())
                        .shadow(color: Color.black.opacity(0.14), radius: 8, y: 3)
                }
                .accessibilityLabel(L10n.A11y.settings)
            }
            .padding(.horizontal, 16)

            if locationManager.isAuthorizationDenied && viewModel.startCoordinate == nil {
                locationDeniedBanner
                    .padding(.horizontal, 16)
            }

            // 1-tap favorite chips visible immediately on home map AND while searching
            if !favoritesManager.favorites.isEmpty && (searchFocus != nil || viewModel.destinationCoordinate == nil) {
                favoritesRow(for: searchFocus ?? .to)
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
                .padding(.horizontal, 16)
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
                            .frame(width: 34, alignment: .leading)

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
                    .padding(.leading, 14)
                    .padding(.trailing, viewModel.canSwapLocations(userLocation: locationManager.location) ? 6 : 14)
                    .padding(.vertical, 12)

                    Divider()
                        .padding(.leading, 48)
                }

                HStack {
                    Image(systemName: searchFocus == .to ? "magnifyingglass.circle.fill" : "magnifyingglass")
                        .font(.title3)
                        .foregroundColor(searchFocus == .to ? .blue : .secondary)
                        .frame(width: 34, alignment: .leading)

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
                            previewSegments = []
                            viewModel.clearToLocation()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, viewModel.canSwapLocations(userLocation: locationManager.location) ? 6 : 14)
                .padding(.vertical, 12)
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
                        .frame(width: 32, height: 32)
                        .background(Color.primary.opacity(0.12))
                        .clipShape(Circle())
                }
                .accessibilityLabel(L10n.A11y.swapLocations)
                .padding(.trailing, 10)
            }
        }
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 4)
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
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.1), radius: 6, x: 0, y: 3)
    }

    private func favoritesRow(for focus: SearchFocus) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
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
                                .foregroundStyle(.tint)
                            Text(favorite.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(.regularMaterial, in: Capsule())
                        .shadow(color: Color.black.opacity(0.1), radius: 4, y: 2)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
        }
    }

    // MARK: - Map Controls & Reopen Pill

    private var mapControls: some View {
        VStack(spacing: 16) {
            Spacer()

            HStack {
                Spacer()
                VStack(spacing: 10) {
                    MapCompass(scope: mapScope)
                    MapUserLocationButton(scope: mapScope)
                        .buttonBorderShape(.circle)
                        .background(.regularMaterial, in: Circle())
                        .shadow(radius: 3)

                    if isActiveJourney {
                        Button {
                            journeyViewModel.toggleCameraFit()
                        } label: {
                            Image(systemName: journeyViewModel.isShowingWholeJourney ? "figure.walk" : "map")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 44, height: 44)
                                .background(.regularMaterial, in: Circle())
                                .shadow(radius: 3)
                        }
                        .accessibilityLabel(L10n.A11y.toggleCameraFit)
                        .accessibilityValue(journeyViewModel.isShowingWholeJourney ? L10n.Map.fitWalk : L10n.Map.fitRoute)
                    }
                }
                .padding(.trailing, 16)
            }
        }
    }

    private var reopenSheetPill: some View {
        VStack {
            Spacer()
            Button {
                viewModel.showTripListSheet = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isActiveJourney ? "list.bullet" : "tram.fill")
                        .foregroundStyle(.tint)
                    Text(
                        isActiveJourney
                        ? L10n.Map.showItinerary
                        : L10n.TripPlanner.showRoutes(to: viewModel.destinationName, count: viewModel.trips.count)
                    )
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
    }

    // MARK: - Unified Sheet Content

    @ViewBuilder
    private var sheetContent: some View {
        if isActiveJourney {
            ActiveJourneySheetContent(
                viewModel: journeyViewModel,
                onRetry: {
                    Task {
                        await refreshActiveJourney()
                    }
                }
            )
        } else {
            tripListSheet
        }
    }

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
                                enterActiveJourney(trip: trip)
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

    // MARK: - Actions

    private func enterActiveJourney(trip: TransitTrip) {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()

        journeyViewModel.reset()
        journeyViewModel.configureRouter(transitRouter)
        withAnimation(.easeInOut(duration: 0.25)) {
            searchFocus = nil
            viewModel.selectedTrip = trip
            viewModel.showTripListSheet = true
        }

        Task {
            await refreshActiveJourney()
        }
    }

    private func exitActiveJourney() {
        withAnimation(.easeInOut(duration: 0.25)) {
            journeyViewModel.reset()
            viewModel.selectedTrip = nil
            viewModel.showTripListSheet = !viewModel.trips.isEmpty
        }
        if let region = TransitMapViewModel.regionFittingPreview(
            start: viewModel.effectiveStartCoordinate(userLocation: locationManager.location),
            destination: viewModel.destinationCoordinate,
            segments: previewSegments
        ) {
            withAnimation(.easeInOut(duration: 0.35)) {
                mapCameraPosition = .region(region)
            }
        }
    }

    private func refreshActiveJourney() async {
        guard let trip = viewModel.selectedTrip,
              let loc = effectiveActiveLocation else {
            return
        }
        journeyViewModel.configureRouter(transitRouter)
        await journeyViewModel.refreshRoute(
            currentLocation: loc,
            trip: trip,
            destinationCoordinate: viewModel.destinationCoordinate,
            destinationName: viewModel.destinationName,
            startName: viewModel.startName,
            userSettings: userSettings
        )
    }

    private func updatePreviewSegments(for trips: [TransitTrip]) {
        guard let bestTransit = trips.first(where: { !$0.isWalkOnly }) ?? trips.first else {
            previewSegments = []
            return
        }
        let segments = TransitMapViewModel.previewSegments(for: bestTransit)
        previewSegments = segments
        if !isActiveJourney,
           let region = TransitMapViewModel.regionFittingPreview(
               start: viewModel.effectiveStartCoordinate(userLocation: locationManager.location),
               destination: viewModel.destinationCoordinate,
               segments: segments
           ) {
            withAnimation(.easeInOut(duration: 0.35)) {
                mapCameraPosition = .region(region)
            }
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
            .background(.regularMaterial)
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
                    let baselineWait = trip.totalBaselineWaitMinutes()
                    HStack(spacing: 6) {
                        Text(transfers == 0 ? L10n.TripPlanner.direct : L10n.TripPlanner.transfers(transfers))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.15))
                            .cornerRadius(4)

                        if let meta = L10n.TripPlanner.walkAndWaitMeta(
                            walkMinutes: trip.walkMinutes,
                            waitMinutes: baselineWait > 0 ? baselineWait : trip.waitMinutes
                        ) {
                            Text(meta)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                if !trip.isWalkOnly && Calendar.current.isDateInToday(trip.expectedStartTime) {
                    Text(L10n.TripPlanner.departsIn(trip.minutesUntilDeparture()))
                        .font(.subheadline.bold())
                        .foregroundStyle(trip.minutesUntilDeparture() <= 3 ? Color.orange : Color.primary)
                } else {
                    Text(L10n.TripPlanner.durationMinutes(trip.durationMinutes))
                        .font(.subheadline.bold())
                        .foregroundColor(.primary)
                }

                Text(formatTripWindow(start: trip.expectedStartTime, end: trip.expectedEndTime))
                    .font(.caption)
                    .foregroundColor(.secondary)

                Text(L10n.TripPlanner.arrivesAt(formatTime(trip.expectedEndTime)))
                    .font(.caption2)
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
