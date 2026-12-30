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

/// Comparison between Entur's baseline plan and the Active Transfer plan.
public struct JourneyComparison: Equatable, Hashable, Sendable {
    public let baselineWalkMinutes: Int
    public let baselineWaitMinutes: Int
    public let activeWalkMinutes: Int
    public let activeWaitMinutes: Int
    public let savedWaitMinutes: Int
    public let savedArrivalMinutes: Int
    public let skippedStopsCount: Int
    public let skippedLegDescriptions: [String]
    
    public var hasImprovement: Bool {
        savedWaitMinutes > 0 || savedArrivalMinutes > 0 || skippedStopsCount > 0 || !skippedLegDescriptions.isEmpty
    }
    
    public init(
        baselineWalkMinutes: Int,
        baselineWaitMinutes: Int,
        activeWalkMinutes: Int,
        activeWaitMinutes: Int,
        savedWaitMinutes: Int,
        savedArrivalMinutes: Int = 0,
        skippedStopsCount: Int,
        skippedLegDescriptions: [String]
    ) {
        self.baselineWalkMinutes = baselineWalkMinutes
        self.baselineWaitMinutes = baselineWaitMinutes
        self.activeWalkMinutes = activeWalkMinutes
        self.activeWaitMinutes = activeWaitMinutes
        self.savedWaitMinutes = savedWaitMinutes
        self.savedArrivalMinutes = savedArrivalMinutes
        self.skippedStopsCount = skippedStopsCount
        self.skippedLegDescriptions = skippedLegDescriptions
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
    /// Detailed road/rail coordinates decoded from Entur's `pointsOnLink` (sliced to actual boarding..alighting),
    /// falling back to stop coordinates when no encoded polyline is present.
    public let routeCoordinates: [PlannedCoordinate]
    public let skippedStopsCount: Int
    public let isActiveTransfer: Bool
    public let transferStationName: String?
    public let waitTimeMinutes: Int?
    public let missedSafetyMargin: Bool
    public let isAlreadyDeparted: Bool
    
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
        routeCoordinates: [PlannedCoordinate] = [],
        skippedStopsCount: Int,
        isActiveTransfer: Bool,
        transferStationName: String?,
        waitTimeMinutes: Int?,
        missedSafetyMargin: Bool,
        isAlreadyDeparted: Bool = false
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
        self.routeCoordinates = routeCoordinates.isEmpty ? stops.map { PlannedCoordinate($0.coordinate) } : routeCoordinates
        self.skippedStopsCount = skippedStopsCount
        self.isActiveTransfer = isActiveTransfer
        self.transferStationName = transferStationName
        self.waitTimeMinutes = waitTimeMinutes
        self.missedSafetyMargin = missedSafetyMargin
        self.isAlreadyDeparted = isAlreadyDeparted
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
    public let comparison: JourneyComparison?
    
    public init(
        steps: [PlannedStep],
        totalStartTime: Date,
        totalEndTime: Date,
        activeTransferStops: [TransitStop],
        regularBoardingStops: [TransitStop],
        transferStops: [TransitStop],
        allDisplayedStops: [TransitStop],
        transitPolylines: [[PlannedCoordinate]],
        finalAlightingStop: TransitStop?,
        comparison: JourneyComparison? = nil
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
        self.comparison = comparison
    }
}

/// Pure, deterministic multi-leg journey planner applying Active Transfer on every leg.
public struct ActiveJourneyPlanner: Sendable {
    /// If a trip's expected start time is further ahead than this window (e.g. a night-fallback
    /// morning departure), anchor walking calculations to `trip.expectedStartTime` instead of "now"
    /// so we don't suggest multi-hour overnight walks.
    public static let maxImminentWaitWindow: TimeInterval = 30 * 60
    /// Maximum walking duration allowed when skipping an intermediate transit leg to walk directly to the next leg.
    public static let maxLegSkipWalkDuration: TimeInterval = 25 * 60
    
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
        var skippedLegDescriptions: [String] = []
        var totalSkippedStopsCount = 0
        var hasSkippedLegForNextWalk = false
        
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
                let legEndDeadline = Self.boardingDeadline(for: legEndStop)
                let lowerBound = Self.straightLineDistance(from: currentPhysicalCoord, to: legEndStop.coordinate) / safeSpeed
                if currentPhysicalTime.addingTimeInterval(lowerBound + safetyMargin) <= legEndDeadline {
                    let walk = await measureWalk(
                        from: currentPhysicalCoord,
                        to: legEndStop.coordinate,
                        speed: safeSpeed,
                        provider: preciseWalkDistanceProvider
                    )
                    if walk.duration <= Self.maxLegSkipWalkDuration &&
                        currentPhysicalTime.addingTimeInterval(walk.duration + safetyMargin) <= legEndDeadline {
                        // Skip this entire leg; keep physical position and time unchanged
                        // so the next leg plans walking directly from here.
                        skippedLegDescriptions.append(leg.displayNameWithMode)
                        hasSkippedLegForNextWalk = true
                        continue
                    }
                }
                
                // KEY ACTIVE TRANSFER FIX (generalized):
                // Check whether the user can skip the entire current leg and walk directly to
                // ANY valid boarding stop on the next leg (not only its first stop!) within maxLegSkipWalkDuration.
                let nextCandidates = Self.resolveNextLegBoardingCandidates(legs: legs, stopsByLeg: stopsByLeg, after: index)
                if !nextCandidates.isEmpty {
                    let preciseTimeProviderForSkip: PreciseWalkTimeProvider? = preciseWalkDistanceProvider.map { provider in
                        let closure: PreciseWalkTimeProvider = { location, stop in
                            let distance = try await provider(location.coordinate, stop.coordinate)
                            return distance / safeSpeed
                        }
                        return closure
                    }
                    if let reachableNextStop = try? await router.calculateOptimalStop(
                        currentPosition: CLLocation(latitude: currentPhysicalCoord.latitude, longitude: currentPhysicalCoord.longitude),
                        startTime: currentPhysicalTime,
                        stops: nextCandidates,
                        walkingSpeed: safeSpeed,
                        safetyMargin: safetyMargin,
                        preciseWalkTimeProvider: preciseTimeProviderForSkip
                    ) {
                        let walkToNext = await measureWalk(
                            from: currentPhysicalCoord,
                            to: reachableNextStop.coordinate,
                            speed: safeSpeed,
                            provider: preciseWalkDistanceProvider
                        )
                        let nextDeadline = Self.boardingDeadline(for: reachableNextStop)
                        if walkToNext.duration <= Self.maxLegSkipWalkDuration &&
                            currentPhysicalTime.addingTimeInterval(walkToNext.duration + safetyMargin) <= nextDeadline {
                            skippedLegDescriptions.append(leg.displayNameWithMode)
                            hasSkippedLegForNextWalk = true
                            continue
                        }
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
            let skippedPreviousLeg = hasSkippedLegForNextWalk
            let isActiveTransfer = skippedStopsCount > 0 || skippedPreviousLeg
            hasSkippedLegForNextWalk = false
            totalSkippedStopsCount += skippedStopsCount
            
            let originalBoardingStop = fetchedStops[originalStartIndex]
            let boardingStop = fetchedStops[boardingIndex]
            let alightingStop = fetchedStops[endIndex]
            let boardingDeadline = Self.boardingDeadline(for: boardingStop)
            let isAlreadyDeparted = boardingDeadline < currentPhysicalTime
            
            let walk = await measureWalk(
                from: currentPhysicalCoord,
                to: boardingStop.coordinate,
                speed: safeSpeed,
                provider: preciseWalkDistanceProvider
            )
            let waitForThisLeg = max(0, boardingDeadline.timeIntervalSince(currentPhysicalTime) - walk.duration)
            
            let savedWaitMinutes: Int?
            if skippedPreviousLeg {
                let baselineWait = trip.totalBaselineWaitSeconds(from: effectiveStartTime)
                savedWaitMinutes = max(0, Int(round(max(0, baselineWait - waitForThisLeg) / 60)))
            } else if skippedStopsCount > 0 {
                let origDist = Self.straightLineDistance(from: currentPhysicalCoord, to: originalBoardingStop.coordinate)
                let origWalkEstimate = origDist < minimumTransferWalkMeters ? 0 : (origDist * conservativeDetourFactor) / safeSpeed
                let origDeadline = Self.boardingDeadline(for: originalBoardingStop)
                let waitAtOriginal = max(0, origDeadline.timeIntervalSince(currentPhysicalTime) - origWalkEstimate)
                savedWaitMinutes = max(0, Int(round((waitAtOriginal - waitForThisLeg) / 60)))
            } else {
                savedWaitMinutes = nil
            }
            
            let waitTimeMinutes: Int? = previousAlightingStop.map { _ in
                max(0, Int(round(boardingDeadline.timeIntervalSince(currentPhysicalTime) / 60)))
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
            let decodedLegPolyline: [PlannedCoordinate]
            if let encoded = leg.encodedPolyline,
               let sliced = PolylineDecoder.sliceFromBoarding(
                   PolylineDecoder.decode(encoded),
                   boarding: PlannedCoordinate(boardingStop.coordinate),
                   alighting: PlannedCoordinate(alightingStop.coordinate),
                   isOriginalBoarding: boardingIndex == originalStartIndex
               ) {
                decodedLegPolyline = sliced
            } else {
                decodedLegPolyline = legStops.map { PlannedCoordinate($0.coordinate) }
            }
            
            steps.append(.transit(PlannedTransitStep(
                id: "transit-\(index)-\(leg.serviceJourneyId)",
                legIndex: index,
                serviceJourneyId: leg.serviceJourneyId,
                mode: leg.mode,
                lineDescription: leg.displayNameWithMode,
                originalBoardingStop: originalBoardingStop,
                boardingStop: boardingStop,
                alightingStop: alightingStop,
                stops: legStops,
                routeCoordinates: decodedLegPolyline,
                skippedStopsCount: skippedStopsCount,
                isActiveTransfer: isActiveTransfer,
                transferStationName: previousAlightingStop?.name,
                waitTimeMinutes: waitTimeMinutes,
                missedSafetyMargin: missedSafetyMargin,
                isAlreadyDeparted: isAlreadyDeparted
            )))
            
            if isActiveTransfer {
                activeTransferStops.append(boardingStop)
            } else {
                regularBoardingStops.append(boardingStop)
            }
            
            allStopsForDisplay.append(contentsOf: legStops)
            transitPolylines.append(decodedLegPolyline)
            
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
        
        let totalStartTime = steps.first?.startTime ?? effectiveStartTime
        let totalEndTime = steps.last?.endTime ?? trip.expectedEndTime
        
        // Derive active walk & wait totals directly from the final steps list so truncation/skipping is always exact.
        var derivedActiveWalkSeconds: TimeInterval = 0
        var derivedActiveWaitSeconds: TimeInterval = 0
        var cursorTime = effectiveStartTime
        for step in steps {
            switch step {
            case .walk(let walk):
                derivedActiveWalkSeconds += walk.durationSeconds
                cursorTime = walk.arrivalTime
            case .transit(let transit):
                let deadline = Self.boardingDeadline(for: transit.boardingStop)
                derivedActiveWaitSeconds += max(0, deadline.timeIntervalSince(cursorTime))
                cursorTime = transit.alightingStop.expectedArrivalTime
            }
        }
        
        let baselineWalkSeconds = trip.walkDurationSeconds ?? derivedActiveWalkSeconds
        let baselineWaitSeconds = trip.totalBaselineWaitSeconds(from: effectiveStartTime)
        let savedWaitSeconds = max(0, baselineWaitSeconds - derivedActiveWaitSeconds)
        let savedArrivalSeconds = max(0, trip.expectedEndTime.timeIntervalSince(totalEndTime))
        let comparison = JourneyComparison(
            baselineWalkMinutes: max(0, Int(round(baselineWalkSeconds / 60))),
            baselineWaitMinutes: max(0, Int(round(baselineWaitSeconds / 60))),
            activeWalkMinutes: max(0, Int(round(derivedActiveWalkSeconds / 60))),
            activeWaitMinutes: max(0, Int(round(derivedActiveWaitSeconds / 60))),
            savedWaitMinutes: max(0, Int(round(savedWaitSeconds / 60))),
            savedArrivalMinutes: max(0, Int(round(savedArrivalSeconds / 60))),
            skippedStopsCount: totalSkippedStopsCount,
            skippedLegDescriptions: skippedLegDescriptions
        )
        
        return PlannedJourney(
            steps: steps,
            totalStartTime: totalStartTime,
            totalEndTime: totalEndTime,
            activeTransferStops: dedupedActive,
            regularBoardingStops: dedupedRegular,
            transferStops: dedupedTransfers,
            allDisplayedStops: dedupedDisplayed,
            transitPolylines: transitPolylines,
            finalAlightingStop: finalAlightingStop,
            comparison: comparison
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
    
    private static func boardingDeadline(for stop: TransitStop) -> Date {
        max(stop.expectedArrivalTime, stop.expectedDepartureTime ?? stop.expectedArrivalTime)
    }
    
    private static func resolveNextLegBoardingCandidates(
        legs: [TransitLeg],
        stopsByLeg: [[TransitStop]],
        after index: Int
    ) -> [TransitStop] {
        let nextIndex = index + 1
        guard nextIndex < legs.count, nextIndex < stopsByLeg.count else { return [] }
        let nextStops = stopsByLeg[nextIndex]
        guard !nextStops.isEmpty else { return [] }
        let nextLeg = legs[nextIndex]
        let startIdx = findStartIndex(in: nextStops, for: nextLeg)
        let endIdx = findEndIndex(in: nextStops, from: startIdx, for: nextLeg)
        guard startIdx < endIdx else { return [] }
        return Array(nextStops[startIdx..<endIdx])
    }
}
