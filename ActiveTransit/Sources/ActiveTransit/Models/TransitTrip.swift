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
    /// Total walking duration in seconds across all foot legs reported by Entur, if available.
    public let walkDurationSeconds: TimeInterval?
    /// Total idle waiting time in seconds between consecutive legs reported by Entur, if available.
    public let waitingSeconds: TimeInterval?
    
    /// Whether this trip consists solely of walking with no transit legs.
    public var isWalkOnly: Bool {
        mode == .foot && transitLegs.isEmpty
    }
    
    /// Total trip duration rounded to the nearest minute (at least 1 minute).
    public var durationMinutes: Int {
        max(1, Int(round(expectedEndTime.timeIntervalSince(expectedStartTime) / 60)))
    }
    
    public var walkMinutes: Int? {
        guard let walkDurationSeconds, walkDurationSeconds > 0 else { return nil }
        return max(1, Int(round(walkDurationSeconds / 60)))
    }
    
    public var waitMinutes: Int? {
        guard let waitingSeconds else { return nil }
        let rounded = Int(round(waitingSeconds / 60))
        return rounded > 0 ? rounded : nil
    }
    
    /// Total baseline wait time including waiting BEFORE `expectedStartTime` (for direct or transfer trips)
    /// plus any idle transfer wait between consecutive legs.
    public func totalBaselineWaitSeconds(from referenceTime: Date) -> TimeInterval {
        let initialWait = max(0, expectedStartTime.timeIntervalSince(referenceTime))
        return initialWait + max(0, waitingSeconds ?? 0)
    }
    
    public func totalBaselineWaitMinutes(from referenceTime: Date = Date()) -> Int {
        max(0, Int(round(totalBaselineWaitSeconds(from: referenceTime) / 60)))
    }
    
    public func minutesUntilDeparture(from referenceTime: Date = Date()) -> Int {
        Int(ceil(expectedStartTime.timeIntervalSince(referenceTime) / 60))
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
        walkDistanceMeters: Double? = nil,
        walkDurationSeconds: TimeInterval? = nil,
        waitingSeconds: TimeInterval? = nil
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
        self.walkDurationSeconds = walkDurationSeconds
        self.waitingSeconds = waitingSeconds
    }
}
