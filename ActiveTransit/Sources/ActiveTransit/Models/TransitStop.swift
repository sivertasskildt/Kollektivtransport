import Foundation
import CoreLocation

/// Represents a transit stop on a service journey.
public struct TransitStop: Codable, Equatable, Hashable, Identifiable, Sendable {
    /// The unique identifier of the stop place (e.g., NSR:StopPlace:1234).
    public let id: String
    
    /// The human-readable name of the stop.
    public let name: String
    
    /// The latitude of the stop.
    public let latitude: Double
    
    /// The longitude of the stop.
    public let longitude: Double
    
    /// The expected arrival time at this stop.
    public let expectedArrivalTime: Date
    
    /// The expected departure time at this stop, if provided by the backend.
    public let expectedDepartureTime: Date?
    
    /// Whether passengers are allowed to board at this call.
    public let forBoarding: Bool
    
    /// Whether this call has been cancelled.
    public let isCancelled: Bool
    
    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case latitude
        case longitude
        case expectedArrivalTime
        case expectedDepartureTime
        case forBoarding
        case isCancelled
    }
    
    /// Initializes a new TransitStop.
    public init(
        id: String,
        name: String,
        latitude: Double,
        longitude: Double,
        expectedArrivalTime: Date,
        expectedDepartureTime: Date? = nil,
        forBoarding: Bool = true,
        isCancelled: Bool = false
    ) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.expectedArrivalTime = expectedArrivalTime
        self.expectedDepartureTime = expectedDepartureTime
        self.forBoarding = forBoarding
        self.isCancelled = isCancelled
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        latitude = try container.decode(Double.self, forKey: .latitude)
        longitude = try container.decode(Double.self, forKey: .longitude)
        expectedArrivalTime = try container.decode(Date.self, forKey: .expectedArrivalTime)
        expectedDepartureTime = try container.decodeIfPresent(Date.self, forKey: .expectedDepartureTime)
        forBoarding = try container.decodeIfPresent(Bool.self, forKey: .forBoarding) ?? true
        isCancelled = try container.decodeIfPresent(Bool.self, forKey: .isCancelled) ?? false
    }
    
    /// The location of the stop as a `CLLocation` object.
    public var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }
    
    /// The coordinate of the stop as a `CLLocationCoordinate2D`.
    public var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    
    /// Unique key for this specific stop visit (disambiguates loop routes revisiting the same quay).
    public var callKey: String {
        "\(id)@\(Int(expectedArrivalTime.timeIntervalSince1970))"
    }
}
