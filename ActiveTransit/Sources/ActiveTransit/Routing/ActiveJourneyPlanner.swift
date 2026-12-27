import Foundation
import CoreLocation

/// A Sendable, Hashable coordinate representation independent of MapKit.
public struct PlannedCoordinate: Equatable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double
    
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
    
    public init(_ coordinate: CLLocationCoordinate2D) {
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
    }
    
    public var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    
    public var clLocation: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }
}

/// Provides a precise walking distance in meters between two coordinates.
public typealias PreciseWalkDistanceProvider = @Sendable (CLLocationCoordinate2D, CLLocationCoordinate2D) async throws -> Double

/// Describes the role of a walking step inside a planned active journey.
public enum WalkKind: Equatable, Hashable, Sendable {
    case toFirstStop
    case transferWalk(transferStationName: String, totalTransferWindowMinutes: Int)
    case truncateToDestination
    case toDestination
    case walkEntireJourney
}

/// A planned walking segment within an active journey.
public struct PlannedWalkStep: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let fromName: String
    public let from: PlannedCoordinate
    public let toName: String
    public let to: PlannedCoordinate
    public let startTime: Date
    public let arrivalTime: Date
    public let distanceMeters: Double
    public let durationSeconds: TimeInterval
    public let isPrecise: Bool
    public let isActiveTransfer: Bool
    public let skippedStopsCount: Int
    public let savedWaitMinutes: Int?
    public let kind: WalkKind
    
    public init(
        id: String,
        fromName: String,
        from: PlannedCoordinate,
        toName: String,
        to: PlannedCoordinate,
        startTime: Date,
        arrivalTime: Date,
        distanceMeters: Double,
        durationSeconds: TimeInterval,
        isPrecise: Bool,
        isActiveTransfer: Bool,
        skippedStopsCount: Int,
        savedWaitMinutes: Int?,
        kind: WalkKind
    ) {
        self.id = id
        self.fromName = fromName
        self.from = from
        self.toName = toName
        self.to = to
        self.startTime = startTime
        self.arrivalTime = arrivalTime
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.isPrecise = isPrecise
        self.isActiveTransfer = isActiveTransfer
        self.skippedStopsCount = skippedStopsCount
        self.savedWaitMinutes = savedWaitMinutes
        self.kind = kind
    }
}

/// A planned transit leg within an active journey.
public struct PlannedTransitStep: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let legIndex: Int
    public let serviceJourneyId: String
    public let mode: TransitMode
    public let lineDescription: String
    public let originalBoardingStop: TransitStop
    public let boardingStop: TransitStop
    public let alightingStop: TransitStop
    public let stops: [TransitStop]
    public let skippedStopsCount: Int
    public let isActiveTransfer: Bool
    public let transferStationName: String?
    public let waitTimeMinutes: Int?
    public let missedSafetyMargin: Bool
    
    public init(
        id: String,
        legIndex: Int,
        serviceJourneyId: String,
        mode: TransitMode,
        lineDescription: String,
        originalBoardingStop: TransitStop,
        boardingStop: TransitStop,
        alightingStop: TransitStop,
        stops: [TransitStop],
        skippedStopsCount: Int,
        isActiveTransfer: Bool,
        transferStationName: String?,
        waitTimeMinutes: Int?,
        missedSafetyMargin: Bool
    ) {
        self.id = id
        self.legIndex = legIndex
        self.serviceJourneyId = serviceJourneyId
        self.mode = mode
        self.lineDescription = lineDescription
        self.originalBoardingStop = originalBoardingStop
        self.boardingStop = boardingStop
        self.alightingStop = alightingStop
        self.stops = stops
        self.skippedStopsCount = skippedStopsCount
        self.isActiveTransfer = isActiveTransfer
        self.transferStationName = transferStationName
        self.waitTimeMinutes = waitTimeMinutes
        self.missedSafetyMargin = missedSafetyMargin
    }
}

/// A single step (walk or transit) in a planned active journey.
public enum PlannedStep: Equatable, Hashable, Sendable, Identifiable {
    case walk(PlannedWalkStep)
    case transit(PlannedTransitStep)
    
    public var id: String {
        switch self {
        case .walk(let step):
            return step.id
        case .transit(let step):
            return step.id
        }
    }
    
    public var startTime: Date {
        switch self {
        case .walk(let step):
            return step.startTime
        case .transit(let step):
            return step.boardingStop.expectedArrivalTime
        }
    }
    
    public var endTime: Date {
        switch self {
        case .walk(let step):
            return step.arrivalTime
        case .transit(let step):
            return step.alightingStop.expectedArrivalTime
        }
    }
}

/// The complete output of planning a multi-leg active journey.
public struct PlannedJourney: Equatable, Hashable, Sendable {
    public let steps: [PlannedStep]
    public let totalStartTime: Date
    public let totalEndTime: Date
    public let activeTransferStops: [TransitStop]
    public let regularBoardingStops: [TransitStop]
    public let transferStops: [TransitStop]
    public let allDisplayedStops: [TransitStop]
    public let transitPolylines: [[PlannedCoordinate]]
    public let finalAlightingStop: TransitStop?
    
    public init(
        steps: [PlannedStep],
        totalStartTime: Date,
        totalEndTime: Date,
        activeTransferStops: [TransitStop],
        regularBoardingStops: [TransitStop],
        transferStops: [TransitStop],
        allDisplayedStops: [TransitStop],
        transitPolylines: [[PlannedCoordinate]],
        finalAlightingStop: TransitStop?
    ) {
        self.steps = steps
        self.totalStartTime = totalStartTime
        self.totalEndTime = totalEndTime
        self.activeTransferStops = activeTransferStops
        self.regularBoardingStops = regularBoardingStops
        self.transferStops = transferStops
        self.allDisplayedStops = allDisplayedStops
        self.transitPolylines = transitPolylines
        self.finalAlightingStop = finalAlightingStop
    }
}

/// Pure, deterministic multi-leg journey planner applying Active Transfer on every leg.
public struct ActiveJourneyPlanner: Sendable {
    /// If a trip's expected start time is further ahead than this window (e.g. a night-fallback
    /// morning departure), anchor walking calculations to `trip.expectedStartTime` instead of "now"
    /// so we don't suggest multi-hour overnight walks.
    public static let maxImminentWaitWindow: TimeInterval = 30 * 60
    
    private let router: ActiveRoutingProtocol
    private let conservativeDetourFactor: Double = 1.4
    private let minimumTransferWalkMeters: Double = 25
    
    public init(router: ActiveRoutingProtocol = ActiveRouter()) {
        self.router = router
    }
    
    public func plan(
        trip: TransitTrip,
        stopsByLeg: [[TransitStop]],
        startCoordinate: CLLocationCoordinate2D,
        startName: String,
        destinationCoordinate: CLLocationCoordinate2D?,
        destinationName: String,
        startTime: Date,
        walkingSpeed: Double,
        safetyMargin: TimeInterval,
        preciseWalkDistanceProvider: PreciseWalkDistanceProvider? = nil
    ) async -> PlannedJourney {
        let safeSpeed = walkingSpeed > 0 ? walkingSpeed : 1.4
        let effectiveStartTime: Date = trip.expectedStartTime.timeIntervalSince(startTime) > Self.maxImminentWaitWindow
            ? trip.expectedStartTime
            : startTime
        
        // Case A: pure walking trip
        if trip.isWalkOnly {
            var steps: [PlannedStep] = []
            if let dest = destinationCoordinate {
                let walk = await measureWalk(
                    from: startCoordinate,
                    to: dest,
                    speed: safeSpeed,
                    provider: preciseWalkDistanceProvider
                )
                steps.append(.walk(PlannedWalkStep(
                    id: "walk-only",
                    fromName: startName,
                    from: PlannedCoordinate(startCoordinate),
                    toName: destinationName,
                    to: PlannedCoordinate(dest),
                    startTime: effectiveStartTime,
                    arrivalTime: effectiveStartTime.addingTimeInterval(walk.duration),
                    distanceMeters: walk.distance,
                    durationSeconds: walk.duration,
                    isPrecise: walk.isPrecise,
                    isActiveTransfer: false,
                    skippedStopsCount: 0,
                    savedWaitMinutes: nil,
                    kind: .walkEntireJourney
                )))
            }
            return PlannedJourney(
                steps: steps,
                totalStartTime: steps.first?.startTime ?? effectiveStartTime,
                totalEndTime: steps.last?.endTime ?? trip.expectedEndTime,
                activeTransferStops: [],
                regularBoardingStops: [],
                transferStops: [],
                allDisplayedStops: [],
                transitPolylines: [],
                finalAlightingStop: nil
            )
        }
        
        // Case B: one or more transit legs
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
        
        var currentPhysicalCoord = startCoordinate
        var currentPhysicalName = startName
        var currentPhysicalTime = effectiveStartTime
        var previousAlightingStop: TransitStop?
        var finalAlightingStop: TransitStop?
        var didReachDestination = false
        var skippedLastLeg = false
        var hasBoardedAnyTransit = false
        
        var steps: [PlannedStep] = []
        var activeTransferStops: [TransitStop] = []
        var regularBoardingStops: [TransitStop] = []
        var transferStops: [TransitStop] = []
        var allStopsForDisplay: [TransitStop] = []
        var transitPolylines: [[PlannedCoordinate]] = []
        
        for (index, leg) in legs.enumerated() {
            let isLastLeg = index == legs.count - 1
            let fetchedStops = index < stopsByLeg.count ? stopsByLeg[index] : []
            guard !fetchedStops.isEmpty else {
                if isLastLeg {
                    skippedLastLeg = true
                }
                continue
            }
            
            let originalStartIndex = Self.findStartIndex(in: fetchedStops, for: leg)
            let endIndex = Self.findEndIndex(in: fetchedStops, from: originalStartIndex, for: leg)
            guard originalStartIndex < endIndex else {
                if isLastLeg {
                    skippedLastLeg = true
                }
                continue
            }
            
            // Walk-past-entire-leg check BEFORE boarding
            if isLastLeg, let dest = destinationCoordinate {
                let lowerBound = Self.straightLineDistance(from: currentPhysicalCoord, to: dest) / safeSpeed
                if currentPhysicalTime.addingTimeInterval(lowerBound) <= trip.expectedEndTime {
                    let walk = await measureWalk(
                        from: currentPhysicalCoord,
                        to: dest,
                        speed: safeSpeed,
                        provider: preciseWalkDistanceProvider
                    )
                    if currentPhysicalTime.addingTimeInterval(walk.duration) <= trip.expectedEndTime {
                        steps.append(.walk(PlannedWalkStep(
                            id: "walk-skip-final-\(index)",
                            fromName: currentPhysicalName,
                            from: PlannedCoordinate(currentPhysicalCoord),
                            toName: destinationName,
                            to: PlannedCoordinate(dest),
                            startTime: currentPhysicalTime,
                            arrivalTime: currentPhysicalTime.addingTimeInterval(walk.duration),
                            distanceMeters: walk.distance,
                            durationSeconds: walk.duration,
                            isPrecise: walk.isPrecise,
                            isActiveTransfer: hasBoardedAnyTransit,
                            skippedStopsCount: endIndex - originalStartIndex,
                            savedWaitMinutes: nil,
                            kind: hasBoardedAnyTransit ? .truncateToDestination : .walkEntireJourney
                        )))
                        didReachDestination = true
                        skippedLastLeg = true
                        break
                    }
                }
            } else if !isLastLeg {
                let legEndStop = fetchedStops[endIndex]
                let lowerBound = Self.straightLineDistance(from: currentPhysicalCoord, to: legEndStop.coordinate) / safeSpeed
                if currentPhysicalTime.addingTimeInterval(lowerBound + safetyMargin) <= legEndStop.expectedArrivalTime {
                    let walk = await measureWalk(
                        from: currentPhysicalCoord,
                        to: legEndStop.coordinate,
                        speed: safeSpeed,
                        provider: preciseWalkDistanceProvider
                    )
                    if currentPhysicalTime.addingTimeInterval(walk.duration + safetyMargin) <= legEndStop.expectedArrivalTime {
                        // Skip this entire leg; keep physical position and time unchanged
                        // so the next leg plans walking directly from here.
                        continue
                    }
                }
            }
            
            // Active Transfer on strictly earlier stops (never board at the alighting stop)
            let boardingCandidates = Array(fetchedStops[originalStartIndex..<endIndex])
            let preciseTimeProvider: PreciseWalkTimeProvider? = preciseWalkDistanceProvider.map { provider in
                let closure: PreciseWalkTimeProvider = { location, stop in
                    let distance = try await provider(location.coordinate, stop.coordinate)
                    return distance / safeSpeed
                }
                return closure
            }
            
            let boardingIndex: Int
            let missedSafetyMargin: Bool
            
            do {
                let optimal = try await router.calculateOptimalStop(
                    currentPosition: CLLocation(latitude: currentPhysicalCoord.latitude, longitude: currentPhysicalCoord.longitude),
                    startTime: currentPhysicalTime,
                    stops: boardingCandidates,
                    walkingSpeed: safeSpeed,
                    safetyMargin: safetyMargin,
                    preciseWalkTimeProvider: preciseTimeProvider
                )
                
                if let matchedIndex = (originalStartIndex..<endIndex).first(where: { fetchedStops[$0].callKey == optimal.callKey }) {
                    boardingIndex = matchedIndex
                    missedSafetyMargin = false
                } else {
                    boardingIndex = originalStartIndex
                    missedSafetyMargin = true
                }
            } catch {
                boardingIndex = originalStartIndex
                missedSafetyMargin = true
            }
            
            let skippedStopsCount = max(0, boardingIndex - originalStartIndex)
            let isActiveTransfer = skippedStopsCount > 0
            
            let originalBoardingStop = fetchedStops[originalStartIndex]
            let boardingStop = fetchedStops[boardingIndex]
            let alightingStop = fetchedStops[endIndex]
            
            let walk = await measureWalk(
                from: currentPhysicalCoord,
                to: boardingStop.coordinate,
                speed: safeSpeed,
                provider: preciseWalkDistanceProvider
            )
            
            let savedWaitMinutes: Int?
            if isActiveTransfer {
                let origDist = Self.straightLineDistance(from: currentPhysicalCoord, to: originalBoardingStop.coordinate)
                let origWalkEstimate = origDist < minimumTransferWalkMeters ? 0 : (origDist * conservativeDetourFactor) / safeSpeed
                let waitAtOriginal = max(0, originalBoardingStop.expectedArrivalTime.timeIntervalSince(currentPhysicalTime) - origWalkEstimate)
                let waitAtOptimal = max(0, boardingStop.expectedArrivalTime.timeIntervalSince(currentPhysicalTime) - walk.duration)
                savedWaitMinutes = max(0, Int(round((waitAtOriginal - waitAtOptimal) / 60)))
            } else {
                savedWaitMinutes = nil
            }
            
            let waitTimeMinutes: Int? = previousAlightingStop.map { _ in
                max(0, Int(round(boardingStop.expectedArrivalTime.timeIntervalSince(currentPhysicalTime) / 60)))
            }
            
            if let prev = previousAlightingStop {
                if walk.distance >= minimumTransferWalkMeters || isActiveTransfer {
                    steps.append(.walk(PlannedWalkStep(
                        id: "walk-transfer-\(index)",
                        fromName: currentPhysicalName,
                        from: PlannedCoordinate(currentPhysicalCoord),
                        toName: boardingStop.name,
                        to: PlannedCoordinate(boardingStop.coordinate),
                        startTime: currentPhysicalTime,
                        arrivalTime: currentPhysicalTime.addingTimeInterval(walk.duration),
                        distanceMeters: walk.distance,
                        durationSeconds: walk.duration,
                        isPrecise: walk.isPrecise,
                        isActiveTransfer: isActiveTransfer,
                        skippedStopsCount: skippedStopsCount,
                        savedWaitMinutes: savedWaitMinutes,
                        kind: .transferWalk(
                            transferStationName: prev.name,
                            totalTransferWindowMinutes: waitTimeMinutes ?? 0
                        )
                    )))
                }
            } else {
                steps.append(.walk(PlannedWalkStep(
                    id: "walk-start-\(index)",
                    fromName: currentPhysicalName,
                    from: PlannedCoordinate(currentPhysicalCoord),
                    toName: boardingStop.name,
                    to: PlannedCoordinate(boardingStop.coordinate),
                    startTime: currentPhysicalTime,
                    arrivalTime: currentPhysicalTime.addingTimeInterval(walk.duration),
                    distanceMeters: walk.distance,
                    durationSeconds: walk.duration,
                    isPrecise: walk.isPrecise,
                    isActiveTransfer: isActiveTransfer,
                    skippedStopsCount: skippedStopsCount,
                    savedWaitMinutes: savedWaitMinutes,
                    kind: .toFirstStop
                )))
            }
            
            let legStops = Array(fetchedStops[boardingIndex...endIndex])
            steps.append(.transit(PlannedTransitStep(
                id: "transit-\(index)-\(leg.serviceJourneyId)",
                legIndex: index,
                serviceJourneyId: leg.serviceJourneyId,
                mode: leg.mode,
                lineDescription: leg.description,
                originalBoardingStop: originalBoardingStop,
                boardingStop: boardingStop,
                alightingStop: alightingStop,
                stops: legStops,
                skippedStopsCount: skippedStopsCount,
                isActiveTransfer: isActiveTransfer,
                transferStationName: previousAlightingStop?.name,
                waitTimeMinutes: waitTimeMinutes,
                missedSafetyMargin: missedSafetyMargin
            )))
            
            if isActiveTransfer {
                activeTransferStops.append(boardingStop)
            } else {
                regularBoardingStops.append(boardingStop)
            }
            
            allStopsForDisplay.append(contentsOf: legStops)
            transitPolylines.append(legStops.map { PlannedCoordinate($0.coordinate) })
            
            currentPhysicalCoord = alightingStop.coordinate
            currentPhysicalName = alightingStop.name
            currentPhysicalTime = alightingStop.expectedArrivalTime
            previousAlightingStop = alightingStop
            finalAlightingStop = alightingStop
            hasBoardedAnyTransit = true
            
            // Precise truncation after intermediate leg
            if !isLastLeg, let dest = destinationCoordinate {
                let lowerBound = Self.straightLineDistance(from: alightingStop.coordinate, to: dest) / safeSpeed
                if alightingStop.expectedArrivalTime.addingTimeInterval(lowerBound) <= trip.expectedEndTime {
                    let walkToDest = await measureWalk(
                        from: alightingStop.coordinate,
                        to: dest,
                        speed: safeSpeed,
                        provider: preciseWalkDistanceProvider
                    )
                    if alightingStop.expectedArrivalTime.addingTimeInterval(walkToDest.duration) <= trip.expectedEndTime {
                        steps.append(.walk(PlannedWalkStep(
                            id: "walk-truncate-\(index)",
                            fromName: alightingStop.name,
                            from: PlannedCoordinate(alightingStop.coordinate),
                            toName: destinationName,
                            to: PlannedCoordinate(dest),
                            startTime: alightingStop.expectedArrivalTime,
                            arrivalTime: alightingStop.expectedArrivalTime.addingTimeInterval(walkToDest.duration),
                            distanceMeters: walkToDest.distance,
                            durationSeconds: walkToDest.duration,
                            isPrecise: walkToDest.isPrecise,
                            isActiveTransfer: true,
                            skippedStopsCount: 0,
                            savedWaitMinutes: nil,
                            kind: .truncateToDestination
                        )))
                        didReachDestination = true
                        break
                    }
                }
            }
            
            if !isLastLeg {
                transferStops.append(alightingStop)
            }
        }
        
        // After loop: ensure user always has a walk to destination (prevents blank map)
        if !didReachDestination, let dest = destinationCoordinate {
            let walk = await measureWalk(
                from: currentPhysicalCoord,
                to: dest,
                speed: safeSpeed,
                provider: preciseWalkDistanceProvider
            )
            let kind: WalkKind = !hasBoardedAnyTransit
                ? .walkEntireJourney
                : (skippedLastLeg ? .truncateToDestination : .toDestination)
            steps.append(.walk(PlannedWalkStep(
                id: "walk-final",
                fromName: currentPhysicalName,
                from: PlannedCoordinate(currentPhysicalCoord),
                toName: destinationName,
                to: PlannedCoordinate(dest),
                startTime: currentPhysicalTime,
                arrivalTime: currentPhysicalTime.addingTimeInterval(walk.duration),
                distanceMeters: walk.distance,
                durationSeconds: walk.duration,
                isPrecise: walk.isPrecise,
                isActiveTransfer: false,
                skippedStopsCount: 0,
                savedWaitMinutes: nil,
                kind: kind
            )))
        }
        
        let dedupedActive = Self.dedupeByCallKey(activeTransferStops)
        let activeKeys = Set(dedupedActive.map(\.callKey))
        let dedupedRegular = Self.dedupeByCallKey(regularBoardingStops)
        let dedupedTransfers = Self.dedupeByCallKey(transferStops.filter { !activeKeys.contains($0.callKey) })
        let dedupedDisplayed = Self.dedupeByCallKey(allStopsForDisplay)
        
        return PlannedJourney(
            steps: steps,
            totalStartTime: steps.first?.startTime ?? effectiveStartTime,
            totalEndTime: steps.last?.endTime ?? trip.expectedEndTime,
            activeTransferStops: dedupedActive,
            regularBoardingStops: dedupedRegular,
            transferStops: dedupedTransfers,
            allDisplayedStops: dedupedDisplayed,
            transitPolylines: transitPolylines,
            finalAlightingStop: finalAlightingStop
        )
    }
    
    // MARK: - Helpers
    
    private struct WalkMeasurement {
        let distance: Double
        let duration: TimeInterval
        let isPrecise: Bool
    }
    
    private func measureWalk(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D,
        speed: Double,
        provider: PreciseWalkDistanceProvider?
    ) async -> WalkMeasurement {
        if let provider {
            do {
                let distance = try await provider(from, to)
                if distance.isFinite && distance >= 0 {
                    return WalkMeasurement(distance: distance, duration: distance / speed, isPrecise: true)
                }
            } catch {
                // Fall back to conservative straight-line estimate below.
            }
        }
        let distance = Self.straightLineDistance(from: from, to: to) * conservativeDetourFactor
        return WalkMeasurement(distance: distance, duration: distance / speed, isPrecise: false)
    }
    
    private static func straightLineDistance(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D) -> Double {
        let start = CLLocation(latitude: from.latitude, longitude: from.longitude)
        let end = CLLocation(latitude: to.latitude, longitude: to.longitude)
        return start.distance(from: end)
    }
    
    private static func findStartIndex(in stops: [TransitStop], for leg: TransitLeg) -> Int {
        if let startQuayId = leg.startQuayId {
            let idMatches = stops.indices.filter { stops[$0].id == startQuayId }
            if !idMatches.isEmpty {
                return pickBestIndex(from: idMatches, in: stops, targetTime: leg.expectedStartTime, preferLast: false)
            }
        }
        guard let startName = leg.startName else { return 0 }
        let nameMatches = stops.indices.filter { stops[$0].name == startName }
        guard !nameMatches.isEmpty else { return 0 }
        return pickBestIndex(from: nameMatches, in: stops, targetTime: leg.expectedStartTime, preferLast: false)
    }
    
    private static func findEndIndex(in stops: [TransitStop], from startIndex: Int, for leg: TransitLeg) -> Int {
        let fallback = stops.count - 1
        let range = startIndex..<stops.count
        if let destQuayId = leg.destinationQuayId {
            let idMatches = range.filter { stops[$0].id == destQuayId }
            if !idMatches.isEmpty {
                return pickBestIndex(from: idMatches, in: stops, targetTime: leg.expectedEndTime, preferLast: true)
            }
        }
        guard let destName = leg.destinationName else { return fallback }
        let nameMatches = range.filter { stops[$0].name == destName }
        guard !nameMatches.isEmpty else { return fallback }
        return pickBestIndex(from: nameMatches, in: stops, targetTime: leg.expectedEndTime, preferLast: true)
    }
    
    private static func pickBestIndex(
        from candidates: [Int],
        in stops: [TransitStop],
        targetTime: Date?,
        preferLast: Bool
    ) -> Int {
        if let targetTime {
            return candidates.min {
                abs(stops[$0].expectedArrivalTime.timeIntervalSince(targetTime)) <
                abs(stops[$1].expectedArrivalTime.timeIntervalSince(targetTime))
            } ?? (preferLast ? candidates[candidates.count - 1] : candidates[0])
        }
        return preferLast ? candidates[candidates.count - 1] : candidates[0]
    }
    
    private static func dedupeByCallKey(_ stops: [TransitStop]) -> [TransitStop] {
        var seen = Set<String>()
        var result: [TransitStop] = []
        result.reserveCapacity(stops.count)
        for stop in stops where seen.insert(stop.callKey).inserted {
            result.append(stop)
        }
        return result
    }
}
