import Foundation
import MapKit
import CoreLocation
import ActiveTransit
import SwiftUI

private enum WalkingRouteCacheError: Error {
    case noRouteFound
}

private actor WalkingRouteCache {
    private var cache: [String: MKRoute] = [:]
    private var inFlight: [String: Task<MKRoute, Error>] = [:]
    
    private func cacheKey(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> String {
        String(format: "%.5f,%.5f-%.5f,%.5f", start.latitude, start.longitude, end.latitude, end.longitude)
    }
    
    func route(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) async throws -> MKRoute {
        let key = cacheKey(from: start, to: end)
        
        if let cached = cache[key] {
            return cached
        }
        
        if let existingTask = inFlight[key] {
            return try await existingTask.value
        }
        
        let startLat = start.latitude
        let startLon = start.longitude
        let endLat = end.latitude
        let endLon = end.longitude
        
        let task = Task<MKRoute, Error> {
            let startCoord = CLLocationCoordinate2D(latitude: startLat, longitude: startLon)
            let endCoord = CLLocationCoordinate2D(latitude: endLat, longitude: endLon)
            
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: startCoord))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: endCoord))
            request.transportType = .walking
            
            let response = try await MKDirections(request: request).calculate()
            guard let route = response.routes.first else {
                throw WalkingRouteCacheError.noRouteFound
            }
            return route
        }
        
        inFlight[key] = task
        
        do {
            let route = try await task.value
            cache[key] = route
            inFlight[key] = nil
            return route
        } catch {
            inFlight[key] = nil
            throw error
        }
    }
}

@MainActor
final class TransitMapViewModel: ObservableObject {
    @Published var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
    @Published var displayActiveTransferStops: [TransitStop] = []
    @Published var displayRegularBoardingStops: [TransitStop] = []
    @Published var displayTransferStops: [TransitStop] = []
    @Published var displayRegularStops: [TransitStop] = []
    @Published var finalDestinationStop: TransitStop?
    @Published var itinerary: [ItineraryLeg] = []
    @Published var walkingRoutes: [WalkingRoute] = []
    @Published var transitPolylines: [TransitPolylineSegment] = []
    @Published var showItinerarySheet = false
    @Published var errorMessage: String?
    @Published var isLoading = false
    @Published var totalDurationMinutes: Int?
    @Published var activeTransferCount: Int = 0
    @Published var comparison: JourneyComparison?
    @Published var firstDepartureTime: Date?
    @Published var primaryActionTitle: String?
    @Published var arrivalTime: Date?
    @Published var isShowingWholeJourney = false
    
    var hasFetchedRoute = false
    
    private var router: ActiveTransitRouter
    private let routeCache = WalkingRouteCache()
    private var activeWalkRegion: MKCoordinateRegion?
    private var wholeJourneyRegion: MKCoordinateRegion?
    
    init(router: ActiveTransitRouter = .shared) {
        self.router = router
    }
    
    func configureRouter(_ router: ActiveTransitRouter) {
        self.router = router
    }
    
    func reset() {
        hasFetchedRoute = false
        isLoading = false
        errorMessage = nil
        displayActiveTransferStops = []
        displayRegularBoardingStops = []
        displayTransferStops = []
        displayRegularStops = []
        finalDestinationStop = nil
        itinerary = []
        walkingRoutes = []
        transitPolylines = []
        totalDurationMinutes = nil
        activeTransferCount = 0
        comparison = nil
        firstDepartureTime = nil
        primaryActionTitle = nil
        arrivalTime = nil
        isShowingWholeJourney = false
        activeWalkRegion = nil
        wholeJourneyRegion = nil
    }
    
    /// Decodes `encodedPolyline` from each transit leg in a trip for instant map preview without extra API calls.
    static func previewSegments(for trip: TransitTrip) -> [TransitPolylineSegment] {
        trip.transitLegs.compactMap { leg in
            guard let encoded = leg.encodedPolyline else { return nil }
            let coords = PolylineDecoder.decode(encoded).map(\.clCoordinate)
            guard coords.count >= 2 else { return nil }
            return TransitPolylineSegment(coordinates: coords, mode: leg.mode)
        }
    }
    
    static func regionFittingPreview(
        start: CLLocationCoordinate2D?,
        destination: CLLocationCoordinate2D?,
        segments: [TransitPolylineSegment]
    ) -> MKCoordinateRegion? {
        var coords: [CLLocationCoordinate2D] = []
        if let start { coords.append(start) }
        if let destination { coords.append(destination) }
        for seg in segments {
            coords.append(contentsOf: seg.coordinates)
        }
        return regionFitting(coordinates: coords, bottomOffsetFraction: 0.16)
    }
    
    /// Resets the fetch state so the route can be re-fetched.
    func retry() {
        hasFetchedRoute = false
        errorMessage = nil
    }
    
    func refreshRoute(
        currentLocation: CLLocation,
        trip: TransitTrip,
        destinationCoordinate: CLLocationCoordinate2D?,
        destinationName: String = L10n.Map.destination,
        startName: String = L10n.TripPlanner.myLocation,
        userSettings: UserSettings
    ) async {
        retry()
        await fetchActiveTransitRoute(
            currentLocation: currentLocation,
            trip: trip,
            destinationCoordinate: destinationCoordinate,
            destinationName: destinationName,
            startName: startName,
            userSettings: userSettings
        )
    }
    
    func fitActiveWalk() {
        guard let region = activeWalkRegion else {
            fitWholeJourney()
            return
        }
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(region)
            isShowingWholeJourney = false
        }
    }
    
    func fitWholeJourney() {
        guard let region = wholeJourneyRegion else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(region)
            isShowingWholeJourney = true
        }
    }
    
    func toggleCameraFit() {
        if isShowingWholeJourney {
            fitActiveWalk()
        } else {
            fitWholeJourney()
        }
    }
    
    func fetchActiveTransitRoute(
        currentLocation: CLLocation,
        trip: TransitTrip,
        destinationCoordinate: CLLocationCoordinate2D?,
        destinationName: String = L10n.Map.destination,
        startName: String = L10n.TripPlanner.myLocation,
        userSettings: UserSettings
    ) async {
        guard !hasFetchedRoute else { return }
        hasFetchedRoute = true
        
        isLoading = true
        errorMessage = nil
        
        defer { isLoading = false }
        
        do {
            let cache = self.routeCache
            let preciseProvider: PreciseWalkDistanceProvider = { start, end in
                try await cache.route(from: start, to: end).distance
            }
            
            let journey = try await router.planActiveJourney(
                trip: trip,
                startCoordinate: currentLocation.coordinate,
                startName: startName,
                destinationCoordinate: destinationCoordinate,
                destinationName: destinationName,
                startTime: Date(),
                walkingSpeed: userSettings.walkingSpeed,
                safetyMargin: userSettings.safetyMargin,
                preciseWalkDistanceProvider: preciseProvider
            )
            
            try Task.checkCancellation()
            
            var newItinerary: [ItineraryLeg] = []
            var newWalkingRoutes: [WalkingRoute] = []
            var newTransitPolylines: [TransitPolylineSegment] = []
            var firstWalkCoordinates: [CLLocationCoordinate2D]?
            var allJourneyCoordinates: [CLLocationCoordinate2D] = [currentLocation.coordinate]
            var transferHeaderShownForNextTransit = false
            
            if let destinationCoordinate {
                allJourneyCoordinates.append(destinationCoordinate)
            }
            
            for (index, step) in journey.steps.enumerated() {
                try Task.checkCancellation()
                
                switch step {
                case .walk(let walk):
                    let lineDescription: String
                    switch walk.kind {
                    case .walkEntireJourney:
                        lineDescription = L10n.Map.walkEntireJourney
                    case .toFirstStop, .transferWalk:
                        lineDescription = walk.isActiveTransfer ? L10n.Map.activeTransfer : L10n.A11y.walkTo(walk.toName)
                    case .truncateToDestination, .toDestination:
                        lineDescription = walk.isActiveTransfer ? L10n.Map.activeTransfer : L10n.Map.walkToDestination
                    }
                    
                    let durationMinutes = max(1, Int(round(walk.durationSeconds / 60)))
                    let walkTransferStationName: String?
                    let walkWaitMinutes: Int?
                    if case .transferWalk(let stationName, let waitMinutes) = walk.kind {
                        walkTransferStationName = stationName
                        walkWaitMinutes = waitMinutes
                        transferHeaderShownForNextTransit = true
                    } else {
                        walkTransferStationName = nil
                        walkWaitMinutes = nil
                        transferHeaderShownForNextTransit = false
                    }
                    
                    newItinerary.append(ItineraryLeg(
                        legIndex: index,
                        mode: .foot,
                        lineDescription: lineDescription,
                        waitTimeMinutes: walkWaitMinutes,
                        transferStationName: walkTransferStationName,
                        optimalBoardingStop: nil,
                        skippedStopsCount: walk.skippedStopsCount,
                        boardingStopName: walk.fromName,
                        boardingTime: walk.startTime,
                        alightingStopName: walk.toName,
                        alightingTime: walk.arrivalTime,
                        walkDistanceMeters: walk.distanceMeters,
                        walkDurationMinutes: durationMinutes,
                        savedWaitMinutes: walk.savedWaitMinutes,
                        isActiveTransfer: walk.isActiveTransfer,
                        missedSafetyMargin: false
                    ))
                    
                    let fromCoord = walk.from.clCoordinate
                    let toCoord = walk.to.clCoordinate
                    allJourneyCoordinates.append(fromCoord)
                    allJourneyCoordinates.append(toCoord)
                    
                    let polyline: MKPolyline
                    do {
                        let route = try await routeCache.route(from: fromCoord, to: toCoord)
                        polyline = route.polyline
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        if let urlError = error as? URLError, urlError.code == .cancelled {
                            throw CancellationError()
                        }
                        var fallbackCoords = [fromCoord, toCoord]
                        polyline = MKPolyline(coordinates: &fallbackCoords, count: 2)
                    }
                    
                    newWalkingRoutes.append(WalkingRoute(
                        polyline: polyline,
                        isActiveTransfer: walk.isActiveTransfer
                    ))
                    
                    if firstWalkCoordinates == nil {
                        firstWalkCoordinates = Self.extractCoordinates(from: polyline)
                    }
                    
                case .transit(let transit):
                    let transitTransferStationName = transferHeaderShownForNextTransit ? nil : transit.transferStationName
                    let transitWaitMinutes = transferHeaderShownForNextTransit ? nil : transit.waitTimeMinutes
                    transferHeaderShownForNextTransit = false
                    
                    newItinerary.append(ItineraryLeg(
                        legIndex: index,
                        mode: transit.mode,
                        lineDescription: transit.lineDescription,
                        waitTimeMinutes: transitWaitMinutes,
                        transferStationName: transitTransferStationName,
                        optimalBoardingStop: transit.boardingStop,
                        skippedStopsCount: transit.skippedStopsCount,
                        boardingStopName: transit.boardingStop.name,
                        boardingTime: transit.boardingStop.expectedArrivalTime,
                        alightingStopName: transit.alightingStop.name,
                        alightingTime: transit.alightingStop.expectedArrivalTime,
                        walkDistanceMeters: nil,
                        walkDurationMinutes: nil,
                        savedWaitMinutes: nil,
                        isActiveTransfer: transit.isActiveTransfer,
                        missedSafetyMargin: transit.missedSafetyMargin,
                        isAlreadyDeparted: transit.isAlreadyDeparted
                    ))
                    
                    let coords = transit.routeCoordinates.map(\.clCoordinate)
                    allJourneyCoordinates.append(contentsOf: coords)
                    if coords.count >= 2 {
                        newTransitPolylines.append(TransitPolylineSegment(
                            coordinates: coords,
                            mode: transit.mode
                        ))
                    }
                }
            }
            
            let specialKeys = Set(
                (journey.activeTransferStops + journey.regularBoardingStops + journey.transferStops)
                    .map(\.callKey)
            )
            
            self.itinerary = newItinerary
            self.walkingRoutes = newWalkingRoutes
            self.transitPolylines = newTransitPolylines
            self.displayActiveTransferStops = journey.activeTransferStops
            self.displayRegularBoardingStops = journey.regularBoardingStops
            self.displayTransferStops = journey.transferStops
            self.displayRegularStops = journey.allDisplayedStops.filter { !specialKeys.contains($0.callKey) }
            self.finalDestinationStop = journey.finalAlightingStop
            self.totalDurationMinutes = max(1, Int(round(journey.totalEndTime.timeIntervalSince(journey.totalStartTime) / 60)))
            self.activeTransferCount = journey.activeTransferStops.count
            self.comparison = journey.comparison
            self.arrivalTime = journey.totalEndTime
            self.firstDepartureTime = journey.steps.compactMap { step -> Date? in
                if case .transit(let t) = step {
                    return max(t.boardingStop.expectedArrivalTime, t.boardingStop.expectedDepartureTime ?? t.boardingStop.expectedArrivalTime)
                }
                return nil
            }.first
            
            // Compute crisp one-line headline for the compact bottom sheet detent.
            let firstWalkStep = journey.steps.compactMap { step -> PlannedWalkStep? in
                if case .walk(let w) = step { return w }
                return nil
            }.first
            if let firstWalkStep {
                let walkMinutes = max(1, Int(round(firstWalkStep.durationSeconds / 60)))
                if let skippedLegs = journey.comparison?.skippedLegDescriptions, !skippedLegs.isEmpty {
                    self.primaryActionTitle = L10n.Map.actionSkipAndWalk(legs: skippedLegs, stopName: firstWalkStep.toName)
                } else if firstWalkStep.kind == .walkEntireJourney {
                    self.primaryActionTitle = L10n.Map.actionWalkEntire(minutes: walkMinutes)
                } else {
                    self.primaryActionTitle = L10n.Map.actionWalkTo(minutes: walkMinutes, stopName: firstWalkStep.toName)
                }
            } else {
                self.primaryActionTitle = nil
            }
            
            self.activeWalkRegion = firstWalkCoordinates.flatMap { Self.regionFitting(coordinates: $0, bottomOffsetFraction: 0.16) }
            self.wholeJourneyRegion = Self.regionFitting(coordinates: allJourneyCoordinates, bottomOffsetFraction: 0.16)
            
            if self.activeWalkRegion != nil {
                fitActiveWalk()
            } else {
                fitWholeJourney()
            }
            
        } catch is CancellationError {
            hasFetchedRoute = false
        } catch let error as URLError where error.code == .cancelled {
            hasFetchedRoute = false
        } catch let error as ActiveTransitError {
            self.errorMessage = L10n.Errors.activeTransitError(error.localizedDescription)
        } catch {
            self.errorMessage = L10n.Errors.unexpectedError(error.localizedDescription)
        }
    }
    
    // MARK: - Map Geometry Helpers
    
    private static func extractCoordinates(from polyline: MKPolyline) -> [CLLocationCoordinate2D] {
        guard polyline.pointCount > 0 else { return [] }
        var coords = Array(repeating: CLLocationCoordinate2D(), count: polyline.pointCount)
        polyline.getCoordinates(&coords, range: NSRange(location: 0, length: polyline.pointCount))
        return coords
    }
    
    private static func regionFitting(
        coordinates: [CLLocationCoordinate2D],
        bottomOffsetFraction: Double = 0.0
    ) -> MKCoordinateRegion? {
        let valid = coordinates.filter(CLLocationCoordinate2DIsValid)
        guard !valid.isEmpty else { return nil }
        
        var minLat = valid[0].latitude
        var maxLat = valid[0].latitude
        var minLon = valid[0].longitude
        var maxLon = valid[0].longitude
        
        for coord in valid.dropFirst() {
            minLat = min(minLat, coord.latitude)
            maxLat = max(maxLat, coord.latitude)
            minLon = min(minLon, coord.longitude)
            maxLon = max(maxLon, coord.longitude)
        }
        
        let paddingFactor = 1.4
        let minSpanMeters = 600.0
        let rawCenterLat = (minLat + maxLat) / 2
        let centerLon = (minLon + maxLon) / 2
        let minLatDelta = minSpanMeters / 111_000.0
        let cosLat = max(0.01, cos(rawCenterLat * .pi / 180.0))
        let minLonDelta = minSpanMeters / (111_000.0 * cosLat)
        
        let latDelta = max((maxLat - minLat) * paddingFactor, minLatDelta)
        let lonDelta = max((maxLon - minLon) * paddingFactor, minLonDelta)
        // Shift camera center slightly south so the route sits nicely above the bottom sheet.
        let centerLat = rawCenterLat - latDelta * bottomOffsetFraction
        let center = CLLocationCoordinate2D(latitude: centerLat, longitude: centerLon)
        
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }
}
