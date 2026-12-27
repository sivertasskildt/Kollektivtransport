import Foundation
import CoreLocation

/// Represents a public transit trip option from A to B.
public struct TransitTrip: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    /// The expected departure time for this trip.
    public let expectedStartTime: Date
    /// The expected arrival time for this trip.
    public let expectedEndTime: Date
    /// The main public transit service journey ID for this trip.
    public let mainServiceJourneyId: String
    /// Text description of the trip (e.g. "Trikk 11 til Kjelsås").
    public let description: String
    /// Mode of transportation (e.g. .bus, .tram, .metro)
    public let mode: TransitMode
    /// The name of the final destination stop for this transit trip.
    public let destinationName: String?
    /// The legs that make up this transit trip.
    public let transitLegs: [TransitLeg]
    /// Total walking distance in meters reported by Entur, if available.
    public let walkDistanceMeters: Double?
    
    /// Whether this trip consists solely of walking with no transit legs.
    public var isWalkOnly: Bool {
        mode == .foot && transitLegs.isEmpty
    }
    
    /// Total trip duration rounded to the nearest minute (at least 1 minute).
    public var durationMinutes: Int {
        max(1, Int(round(expectedEndTime.timeIntervalSince(expectedStartTime) / 60)))
    }
    
    public init(
        id: String = UUID().uuidString,
        expectedStartTime: Date,
        expectedEndTime: Date,
        mainServiceJourneyId: String,
        description: String,
        mode: TransitMode,
        destinationName: String?,
        transitLegs: [TransitLeg] = [],
        walkDistanceMeters: Double? = nil
    ) {
        self.id = id
        self.expectedStartTime = expectedStartTime
        self.expectedEndTime = expectedEndTime
        self.mainServiceJourneyId = mainServiceJourneyId
        self.description = description
        self.mode = mode
        self.destinationName = destinationName
        self.transitLegs = transitLegs
        self.walkDistanceMeters = walkDistanceMeters
    }
}
