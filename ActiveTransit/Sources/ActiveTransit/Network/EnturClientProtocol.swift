import Foundation
import CoreLocation

/// Protocol defining the interface for the Entur network client.
public protocol EnturClientProtocol: Sendable {
    /// Fetches the subsequent transit stops and their expected arrival times for a given service journey.
    /// - Parameter serviceJourneyId: The ID of the service journey (e.g. from Entur).
    /// - Returns: An array of `TransitStop` representing the upcoming stops.
    func fetchSubsequentStops(for serviceJourneyId: String) async throws -> [TransitStop]
    
    /// Fetches the subsequent transit stops for a given service journey relative to a reference date.
    /// Used to correctly resolve night journeys that span across midnight.
    /// - Parameters:
    ///   - serviceJourneyId: The ID of the service journey (e.g. from Entur).
    ///   - referenceDate: The date/time around which the journey should be resolved.
    /// - Returns: An array of `TransitStop` representing the stops of the matching operating day.
    func fetchSubsequentStops(for serviceJourneyId: String, referenceDate: Date) async throws -> [TransitStop]
    
    /// Finds the nearest transit stop to a location and returns the ID of the next departing service journey.
    /// - Parameter currentLocation: The user's current location.
    /// - Returns: A service journey ID if found, otherwise nil.
    func fetchNearestActiveServiceJourney(currentLocation: CLLocation) async throws -> String?
    
    /// Fetches transit trips between two coordinates, optimized for earliest arrival.
    /// - Parameters:
    ///   - from: Starting coordinate.
    ///   - to: Destination coordinate.
    ///   - walkingSpeed: The user's walking speed in meters per second.
    /// - Returns: An array of `TransitTrip` representing the available trips.
    func fetchTrips(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walkingSpeed: Double) async throws -> [TransitTrip]
}

public extension EnturClientProtocol {
    func fetchSubsequentStops(for serviceJourneyId: String, referenceDate: Date) async throws -> [TransitStop] {
        try await fetchSubsequentStops(for: serviceJourneyId)
    }
}
