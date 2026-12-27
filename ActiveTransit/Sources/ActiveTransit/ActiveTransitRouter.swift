import Foundation
import CoreLocation

/// The main entry point for the ActiveTransit framework.
/// Provides a high-level API for finding the optimal boarding stop.
public final class ActiveTransitRouter: Sendable {
    private let networkClient: EnturClientProtocol
    private let router: ActiveRoutingProtocol
    
    /// Initializes a new `ActiveTransitRouter` with the provided Entur client name.
    /// - Parameter enturClientName: The `ET-Client-Name` header required by Entur (e.g. "mycompany-myapp").
    public convenience init(enturClientName: String) {
        self.init(
            networkClient: EnturNetworkClient(clientName: enturClientName),
            router: ActiveRouter()
        )
    }
    
    /// Internal initializer for dependency injection (useful for testing).
    init(networkClient: EnturClientProtocol, router: ActiveRoutingProtocol) {
        self.networkClient = networkClient
        self.router = router
    }
    
    /// Finds the nearest transit stop to the provided location and returns the ID of its next departing service journey.
    /// This is useful to dynamically discover a valid `serviceJourneyId`.
    /// - Parameter currentLocation: The user's current location.
    /// - Returns: A service journey ID if found, otherwise nil.
    public func findNearestActiveServiceJourney(near currentLocation: CLLocation) async throws -> String? {
        return try await networkClient.fetchNearestActiveServiceJourney(currentLocation: currentLocation)
    }
    
    /// Fetches transit trips between two coordinates.
    ///
    /// The search is optimized for earliest arrival: walking is weighted the same as riding,
    /// so trips that require walking further to a more distant stop are included when they arrive sooner.
    /// - Parameters:
    ///   - from: Starting coordinate.
    ///   - to: Destination coordinate.
    ///   - walkingSpeed: The user's walking speed in meters per second. Default is 1.4 m/s.
    public func fetchTrips(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walkingSpeed: Double = 1.4) async throws -> [TransitTrip] {
        return try await networkClient.fetchTrips(from: from, to: to, walkingSpeed: walkingSpeed)
    }
    
    /// Fetches the subsequent stops for a given service journey.
    /// - Parameters:
    ///   - serviceJourneyId: The ID of the service journey (from Entur).
    ///   - referenceDate: The date/time around which the journey should be resolved (handles night routes).
    /// - Returns: An array of `TransitStop` representing the upcoming stops.
    public func fetchSubsequentStops(for serviceJourneyId: String, referenceDate: Date = Date()) async throws -> [TransitStop] {
        return try await networkClient.fetchSubsequentStops(for: serviceJourneyId, referenceDate: referenceDate)
    }
    
    /// Plans a complete multi-leg active journey by fetching stops for all legs in parallel
    /// and running `ActiveJourneyPlanner`.
    public func planActiveJourney(
        trip: TransitTrip,
        startCoordinate: CLLocationCoordinate2D,
        startName: String = "Min posisjon",
        destinationCoordinate: CLLocationCoordinate2D?,
        destinationName: String = "Destinasjon",
        startTime: Date = Date(),
        walkingSpeed: Double = 1.4,
        safetyMargin: TimeInterval = 20,
        preciseWalkDistanceProvider: PreciseWalkDistanceProvider? = nil
    ) async throws -> PlannedJourney {
        let planner = ActiveJourneyPlanner(router: router)
        
        if trip.isWalkOnly {
            return await planner.plan(
                trip: trip,
                stopsByLeg: [],
                startCoordinate: startCoordinate,
                startName: startName,
                destinationCoordinate: destinationCoordinate,
                destinationName: destinationName,
                startTime: startTime,
                walkingSpeed: walkingSpeed,
                safetyMargin: safetyMargin,
                preciseWalkDistanceProvider: preciseWalkDistanceProvider
            )
        }
        
        let legs: [TransitLeg] = trip.transitLegs.isEmpty
            ? [TransitLeg(
                serviceJourneyId: trip.mainServiceJourneyId,
                startName: nil,
                destinationName: trip.destinationName,
                mode: trip.mode,
                description: trip.description,
                expectedStartTime: trip.expectedStartTime,
                expectedEndTime: trip.expectedEndTime
            )]
            : trip.transitLegs
        
        let client = networkClient
        let stopsByLeg = try await withThrowingTaskGroup(of: (Int, [TransitStop]).self) { group in
            for (index, leg) in legs.enumerated() {
                let referenceDate = leg.expectedStartTime ?? startTime
                group.addTask {
                    let stops = try await client.fetchSubsequentStops(for: leg.serviceJourneyId, referenceDate: referenceDate)
                    return (index, stops)
                }
            }
            
            var results = Array(repeating: [TransitStop](), count: legs.count)
            for try await (index, stops) in group {
                results[index] = stops
            }
            return results
        }
        
        return await planner.plan(
            trip: trip,
            stopsByLeg: stopsByLeg,
            startCoordinate: startCoordinate,
            startName: startName,
            destinationCoordinate: destinationCoordinate,
            destinationName: destinationName,
            startTime: startTime,
            walkingSpeed: walkingSpeed,
            safetyMargin: safetyMargin,
            preciseWalkDistanceProvider: preciseWalkDistanceProvider
        )
    }
    
    /// Finds the optimal transit stop to walk to based on the current position.
    ///
    /// - Parameters:
    ///   - serviceJourneyId: The ID of the service journey (from Entur).
    ///   - currentPosition: The user's current location.
    ///   - walkingSpeed: The user's walking speed in meters per second. Default is 1.4 m/s.
    ///   - safetyMargin: The safety margin in seconds to ensure the user arrives before the bus. Default is 20 seconds.
    ///   - preciseWalkTimeProvider: An optional closure to calculate a more precise walking time.
    /// - Returns: The optimal `TransitStop` to walk to.
    /// - Throws: `ActiveTransitError` if the network request fails, or no better stop could be found.
    public func findOptimalBoardingStop(
        for serviceJourneyId: String,
        currentPosition: CLLocation,
        startTime: Date = Date(),
        walkingSpeed: Double = 1.4,
        safetyMargin: TimeInterval = 20,
        preciseWalkTimeProvider: PreciseWalkTimeProvider? = nil
    ) async throws -> TransitStop {
        // 1. Fetch subsequent stops for the service journey
        let stops = try await networkClient.fetchSubsequentStops(for: serviceJourneyId)
        
        return try await findOptimalBoardingStop(
            stops: stops,
            currentPosition: currentPosition,
            startTime: startTime,
            walkingSpeed: walkingSpeed,
            safetyMargin: safetyMargin,
            preciseWalkTimeProvider: preciseWalkTimeProvider
        )
    }
    
    public func findOptimalBoardingStop(
        stops: [TransitStop],
        currentPosition: CLLocation,
        startTime: Date = Date(),
        walkingSpeed: Double = 1.4,
        safetyMargin: TimeInterval = 20,
        preciseWalkTimeProvider: PreciseWalkTimeProvider? = nil
    ) async throws -> TransitStop {
        guard !stops.isEmpty else {
            throw ActiveTransitError.invalidServiceJourney
        }
        
        // 3. Calculate and return the optimal stop
        return try await router.calculateOptimalStop(
            currentPosition: currentPosition,
            startTime: startTime,
            stops: stops,
            walkingSpeed: walkingSpeed,
            safetyMargin: safetyMargin,
            preciseWalkTimeProvider: preciseWalkTimeProvider
        )
    }
}
