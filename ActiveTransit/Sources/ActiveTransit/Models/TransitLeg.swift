import Foundation

/// Represents a single transit leg in a multi-leg journey.
public struct TransitLeg: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { serviceJourneyId }
    
    /// The service journey ID for this specific leg.
    public let serviceJourneyId: String
    /// The start quay ID (e.g. "NSR:Quay:7184") for exact matching.
    public let startQuayId: String?
    /// The start name for this specific leg.
    public let startName: String?
    /// The destination quay ID (e.g. "NSR:Quay:8028") for exact matching.
    public let destinationQuayId: String?
    /// The destination name for this specific leg.
    public let destinationName: String?
    /// Mode of transportation (e.g. .bus, .tram, .metro)
    public let mode: TransitMode
    /// Text description of the leg (e.g. "Trikk 11")
    public let description: String
    
    /// Expected start time of the leg (used for disambiguating loop routes)
    public let expectedStartTime: Date?
    /// Expected end time of the leg
    public let expectedEndTime: Date?
    
    public init(
        serviceJourneyId: String,
        startName: String?,
        destinationName: String?,
        mode: TransitMode,
        description: String,
        expectedStartTime: Date? = nil,
        expectedEndTime: Date? = nil,
        startQuayId: String? = nil,
        destinationQuayId: String? = nil
    ) {
        self.serviceJourneyId = serviceJourneyId
        self.startName = startName
        self.destinationName = destinationName
        self.mode = mode
        self.description = description
        self.expectedStartTime = expectedStartTime
        self.expectedEndTime = expectedEndTime
        self.startQuayId = startQuayId
        self.destinationQuayId = destinationQuayId
    }
}
