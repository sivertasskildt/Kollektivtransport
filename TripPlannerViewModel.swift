import Foundation
import SwiftUI
import MapKit
import CoreLocation
import ActiveTransit

enum SearchFocus: Hashable {
    case from
    case to
}

@MainActor
final class TripPlannerViewModel: ObservableObject {
    @Published var position: MapCameraPosition = .userLocation(fallback: .automatic)

    @Published var startCoordinate: CLLocationCoordinate2D?
    @Published var startName: String = L10n.TripPlanner.myLocation
    @Published var searchQueryFrom = ""

    @Published var destinationCoordinate: CLLocationCoordinate2D?
    @Published var destinationName: String = L10n.TripPlanner.selectedPlace
    @Published var searchQueryTo = ""

    @Published var trips: [TransitTrip] = []
    @Published var isLoadingTrips = false
    @Published var errorMessage: String?

    @Published var selectedTrip: TransitTrip?
    @Published var isEditingStartLocation = false
    @Published var showTripListSheet = false

    let searchService = PlaceSearchService()

    private var router: ActiveTransitRouter
    private var destinationIsUserLocation = false
    private var tripSearchTask: Task<Void, Never>?
    private var geocodeTask: Task<Void, Never>?
    private var searchResolveTask: Task<Void, Never>?

    init(router: ActiveTransitRouter = .shared) {
        self.router = router
    }

    func configureRouter(_ router: ActiveTransitRouter) {
        self.router = router
    }

    func effectiveStartCoordinate(userLocation: CLLocation?) -> CLLocationCoordinate2D? {
        startCoordinate ?? userLocation?.coordinate
    }

    func canSwapLocations(userLocation: CLLocation?) -> Bool {
        destinationCoordinate != nil && effectiveStartCoordinate(userLocation: userLocation) != nil
    }

    func updateSearchQuery(_ query: String, near location: CLLocation?) {
        searchService.updateQuery(query, near: location)
    }

    func selectCompletion(
        _ completion: MKLocalSearchCompletion,
        for focus: SearchFocus,
        userLocation: CLLocation?,
        walkingSpeed: Double
    ) {
        searchResolveTask?.cancel()
        searchResolveTask = Task { [weak self] in
            guard let self else { return }
            guard let item = await self.searchService.resolve(completion),
                  !Task.isCancelled else {
                return
            }

            let resolvedName = item.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (resolvedName?.isEmpty == false ? resolvedName : nil) ?? completion.title
            self.applySelection(
                coordinate: item.placemark.coordinate,
                name: name,
                for: focus,
                userLocation: userLocation,
                walkingSpeed: walkingSpeed
            )
        }
    }

    func submitQuery(
        _ query: String,
        for focus: SearchFocus,
        userLocation: CLLocation?,
        walkingSpeed: Double
    ) {
        searchResolveTask?.cancel()
        searchResolveTask = Task { [weak self] in
            guard let self else { return }
            guard let item = await self.searchService.searchImmediate(query: query, near: userLocation),
                  !Task.isCancelled else {
                return
            }

            let resolvedName = item.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (resolvedName?.isEmpty == false ? resolvedName : nil) ?? L10n.TripPlanner.selectedPlace
            self.applySelection(
                coordinate: item.placemark.coordinate,
                name: name,
                for: focus,
                userLocation: userLocation,
                walkingSpeed: walkingSpeed
            )
        }
    }

    func selectFavorite(
        _ favorite: FavoriteLocation,
        for focus: SearchFocus,
        userLocation: CLLocation?,
        walkingSpeed: Double
    ) {
        searchResolveTask?.cancel()
        applySelection(
            coordinate: favorite.coordinate,
            name: favorite.name,
            for: focus,
            userLocation: userLocation,
            walkingSpeed: walkingSpeed
        )
    }

    func handleMapTap(
        at coordinate: CLLocationCoordinate2D,
        userLocation: CLLocation?,
        walkingSpeed: Double
    ) {
        geocodeTask?.cancel()
        searchResolveTask?.cancel()
        searchService.clear()

        withAnimation {
            destinationCoordinate = coordinate
            destinationName = L10n.TripPlanner.fetchingAddress
            searchQueryTo = L10n.TripPlanner.fetchingAddress
            destinationIsUserLocation = false
            trips = []
            errorMessage = nil
            showTripListSheet = true
        }

        searchTrips(userLocation: userLocation, walkingSpeed: walkingSpeed)

        geocodeTask = Task { [weak self] in
            let clLocation = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let geocoder = CLGeocoder()
            let resolvedName: String

            do {
                let placemarks = try await geocoder.reverseGeocodeLocation(clLocation)
                guard !Task.isCancelled else { return }
                if let placemark = placemarks.first {
                    resolvedName = placemark.thoroughfare ?? placemark.name ?? L10n.TripPlanner.mapPosition
                } else {
                    resolvedName = L10n.TripPlanner.mapPosition
                }
            } catch {
                guard !Task.isCancelled else { return }
                resolvedName = L10n.TripPlanner.mapPosition
            }

            guard let self,
                  !Task.isCancelled,
                  self.destinationCoordinate?.latitude == coordinate.latitude,
                  self.destinationCoordinate?.longitude == coordinate.longitude else {
                return
            }

            self.destinationName = resolvedName
            self.searchQueryTo = resolvedName
        }
    }

    func applySelection(
        coordinate: CLLocationCoordinate2D,
        name: String,
        for focus: SearchFocus,
        userLocation: CLLocation?,
        walkingSpeed: Double
    ) {
        if focus == .to {
            geocodeTask?.cancel()
        }

        withAnimation {
            if focus == .from {
                startCoordinate = coordinate
                startName = name
                searchQueryFrom = name
                isEditingStartLocation = true
                errorMessage = nil
            } else {
                destinationCoordinate = coordinate
                destinationName = name
                searchQueryTo = name
                destinationIsUserLocation = false
                trips = []
                errorMessage = nil
                showTripListSheet = true
            }

            position = .region(
                MKCoordinateRegion(
                    center: coordinate,
                    latitudinalMeters: 1000,
                    longitudinalMeters: 1000
                )
            )
            searchService.clear()
        }

        if destinationCoordinate != nil {
            searchTrips(userLocation: userLocation, walkingSpeed: walkingSpeed)
        }
    }

    func clearFromLocation(userLocation: CLLocation?, walkingSpeed: Double) {
        searchResolveTask?.cancel()
        searchService.clear()

        withAnimation {
            searchQueryFrom = ""
            startCoordinate = nil
            startName = L10n.TripPlanner.myLocation
            isEditingStartLocation = false
            errorMessage = nil
        }

        if destinationCoordinate != nil {
            searchTrips(userLocation: userLocation, walkingSpeed: walkingSpeed)
        }
    }

    func clearToLocation() {
        geocodeTask?.cancel()
        tripSearchTask?.cancel()
        searchResolveTask?.cancel()
        searchService.clear()

        withAnimation {
            isLoadingTrips = false
            searchQueryTo = ""
            destinationCoordinate = nil
            destinationName = L10n.TripPlanner.selectedPlace
            destinationIsUserLocation = false
            trips = []
            errorMessage = nil
            showTripListSheet = false
        }
    }

    func swapLocations(userLocation: CLLocation?, walkingSpeed: Double) {
        guard let currentDest = destinationCoordinate,
              let currentStart = effectiveStartCoordinate(userLocation: userLocation) else {
            return
        }

        geocodeTask?.cancel()
        searchResolveTask?.cancel()
        searchService.clear()

        let oldStartWasUserLocation = (startCoordinate == nil)
        let oldStartName = oldStartWasUserLocation ? L10n.TripPlanner.myLocation : startName
        let oldDestName = destinationName
        let restoreUserLocationAsStart = destinationIsUserLocation

        withAnimation {
            if restoreUserLocationAsStart {
                startCoordinate = nil
                startName = L10n.TripPlanner.myLocation
                searchQueryFrom = ""
                isEditingStartLocation = false
                destinationIsUserLocation = false
            } else {
                startCoordinate = currentDest
                startName = oldDestName
                searchQueryFrom = oldDestName
                isEditingStartLocation = true
                destinationIsUserLocation = oldStartWasUserLocation
            }

            destinationCoordinate = currentStart
            destinationName = oldStartName
            searchQueryTo = oldStartName

            trips = []
            errorMessage = nil
            showTripListSheet = true
        }

        searchTrips(userLocation: userLocation, walkingSpeed: walkingSpeed)
    }

    func searchTrips(userLocation: CLLocation?, walkingSpeed: Double) {
        tripSearchTask?.cancel()

        guard let dest = destinationCoordinate else {
            isLoadingTrips = false
            errorMessage = L10n.TripPlanner.missingDestination
            return
        }

        guard let start = effectiveStartCoordinate(userLocation: userLocation) else {
            isLoadingTrips = false
            errorMessage = L10n.TripPlanner.missingStartLocation
            return
        }

        isLoadingTrips = true
        errorMessage = nil

        let activeRouter = router
        tripSearchTask = Task { [weak self] in
            do {
                let fetchedTrips = try await activeRouter.fetchTrips(
                    from: start,
                    to: dest,
                    walkingSpeed: walkingSpeed
                )

                guard let self, !Task.isCancelled else { return }
                self.trips = fetchedTrips
                self.isLoadingTrips = false
                if fetchedTrips.isEmpty {
                    let distanceMeters = CLLocation(latitude: start.latitude, longitude: start.longitude)
                        .distance(from: CLLocation(latitude: dest.latitude, longitude: dest.longitude))
                    if !self.isInNorway(start) {
                        self.errorMessage = L10n.TripPlanner.outsideNorway
                    } else if distanceMeters < 30 {
                        self.errorMessage = L10n.TripPlanner.alreadyAtDestination
                    } else {
                        self.errorMessage = L10n.TripPlanner.noRoutes
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.isLoadingTrips = false
                self.errorMessage = L10n.Errors.fetchError(error.localizedDescription)
            }
        }
    }

    private func isInNorway(_ coordinate: CLLocationCoordinate2D) -> Bool {
        (57.5...71.5).contains(coordinate.latitude) && (4.0...31.5).contains(coordinate.longitude)
    }
}
