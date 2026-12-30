import SwiftUI
import MapKit
import ActiveTransit

// MARK: - Itinerary UI Model

/// Represents a single leg in the user-facing journey itinerary.
struct ItineraryLeg: Identifiable {
    let id = UUID()
    let legIndex: Int
    let mode: TransitMode
    let lineDescription: String
    
    // Venting før denne etappen (nil for aller første etappe)
    let waitTimeMinutes: Int?
    let transferStationName: String?
    
    // Gå-informasjon (Aktiv Overgang)
    let optimalBoardingStop: TransitStop?
    let skippedStopsCount: Int
    
    // Påstigning
    let boardingStopName: String
    let boardingTime: Date?
    
    // Avstigning
    let alightingStopName: String
    let alightingTime: Date?
    
    // Utvidet gå- og margin-info
    let walkDistanceMeters: Double?
    let walkDurationMinutes: Int?
    let savedWaitMinutes: Int?
    let isActiveTransfer: Bool
    let missedSafetyMargin: Bool
    let isAlreadyDeparted: Bool
    
    init(
        legIndex: Int,
        mode: TransitMode,
        lineDescription: String,
        waitTimeMinutes: Int? = nil,
        transferStationName: String? = nil,
        optimalBoardingStop: TransitStop? = nil,
        skippedStopsCount: Int = 0,
        boardingStopName: String,
        boardingTime: Date? = nil,
        alightingStopName: String,
        alightingTime: Date? = nil,
        walkDistanceMeters: Double? = nil,
        walkDurationMinutes: Int? = nil,
        savedWaitMinutes: Int? = nil,
        isActiveTransfer: Bool = false,
        missedSafetyMargin: Bool = false,
        isAlreadyDeparted: Bool = false
    ) {
        self.legIndex = legIndex
        self.mode = mode
        self.lineDescription = lineDescription
        self.waitTimeMinutes = waitTimeMinutes
        self.transferStationName = transferStationName
        self.optimalBoardingStop = optimalBoardingStop
        self.skippedStopsCount = skippedStopsCount
        self.boardingStopName = boardingStopName
        self.boardingTime = boardingTime
        self.alightingStopName = alightingStopName
        self.alightingTime = alightingTime
        self.walkDistanceMeters = walkDistanceMeters
        self.walkDurationMinutes = walkDurationMinutes
        self.savedWaitMinutes = savedWaitMinutes
        self.isActiveTransfer = isActiveTransfer
        self.missedSafetyMargin = missedSafetyMargin
        self.isAlreadyDeparted = isAlreadyDeparted
    }
}

// MARK: - Walking Route UI Model

/// Wraps an MKPolyline with an Identifiable ID for use in SwiftUI collections.
struct WalkingRoute: Identifiable {
    let id = UUID()
    let polyline: MKPolyline
    let isActiveTransfer: Bool
    
    init(polyline: MKPolyline, isActiveTransfer: Bool = false) {
        self.polyline = polyline
        self.isActiveTransfer = isActiveTransfer
    }
}

// MARK: - Transit Polyline UI Model

/// Represents a transit polyline segment colored by its transit mode.
struct TransitPolylineSegment: Identifiable {
    let id = UUID()
    let coordinates: [CLLocationCoordinate2D]
    let mode: TransitMode
}
