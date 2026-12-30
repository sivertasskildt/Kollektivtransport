import Foundation
import CoreLocation

/// A network client that communicates with the Entur Journey Planner GraphQL API.
public final class EnturNetworkClient: EnturClientProtocol, Sendable {
    private let clientName: String
    private let urlSession: URLSession
    private let endpointURL = URL(string: "https://api.entur.io/journey-planner/v3/graphql")!
    
    /// Hvor mye Entur skal "straffe" gange sammenlignet med å sitte på (Entur-standard: 2.0).
    /// Kjernen i appen er at brukeren gjerne går lenger for å komme tidligere frem, så gange
    /// vektes likt med kjøring. Da optimaliserer Entur for ankomsttid, ikke minst mulig gange.
    static let walkReluctance: Double = 1.0
    
    /// Antall reisealternativer som hentes. Flere alternativer øker sjansen for at ruter med
    /// lengre gange til et fjernere stopp (men tidligere ankomst) kommer med i svaret.
    static let numTripPatterns = 8
    
    /// Fallback-søkevindu (i minutter) hvis Enturs korte standardvindu ikke gir noen ruter
    /// (for eksempel sent på natten når neste avgang går først tidlig neste morgen).
    static let fallbackSearchWindowMinutes = 720
    
    /// Maks tid (i sekunder) en ren gåtur kan være tregere enn raskeste kollektivreise
    /// for å fortsatt bli inkludert i resultatlisten.
    static let maxWalkOnlyOverheadSeconds: TimeInterval = 300
    
    /// Timeout per GraphQL-forespørsel.
    static let requestTimeoutSeconds: TimeInterval = 15
    
    /// Initializes a new `EnturNetworkClient`.
    /// - Parameters:
    ///   - clientName: The `ET-Client-Name` header required by Entur (format: "company-application").
    ///   - urlSession: The `URLSession` to use for network requests. Defaults to `.shared`.
    public init(clientName: String, urlSession: URLSession = .shared) {
        self.clientName = clientName
        self.urlSession = urlSession
    }
    
    public func fetchSubsequentStops(for serviceJourneyId: String) async throws -> [TransitStop] {
        try await fetchSubsequentStops(for: serviceJourneyId, referenceDate: Date())
    }
    
    public func fetchSubsequentStops(for serviceJourneyId: String, referenceDate: Date) async throws -> [TransitStop] {
        let query = """
        query getServiceJourney($id: String!, $yesterday: Date, $today: Date, $tomorrow: Date) {
          serviceJourney(id: $id) {
            id
            callsYesterday: estimatedCalls(date: $yesterday) {
              expectedArrivalTime
              expectedDepartureTime
              forBoarding
              cancellation
              quay { id name latitude longitude }
            }
            callsToday: estimatedCalls(date: $today) {
              expectedArrivalTime
              expectedDepartureTime
              forBoarding
              cancellation
              quay { id name latitude longitude }
            }
            callsTomorrow: estimatedCalls(date: $tomorrow) {
              expectedArrivalTime
              expectedDepartureTime
              forBoarding
              cancellation
              quay { id name latitude longitude }
            }
          }
        }
        """
        
        var osloCalendar = Calendar(identifier: .gregorian)
        let osloTimeZone = TimeZone(identifier: "Europe/Oslo")!
        osloCalendar.timeZone = osloTimeZone
        
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = osloTimeZone
        formatter.calendar = osloCalendar
        formatter.dateFormat = "yyyy-MM-dd"
        
        let yesterdayDate = osloCalendar.date(byAdding: .day, value: -1, to: referenceDate)!
        let tomorrowDate = osloCalendar.date(byAdding: .day, value: 1, to: referenceDate)!
        
        let variables: [String: Any] = [
            "id": serviceJourneyId,
            "yesterday": formatter.string(from: yesterdayDate),
            "today": formatter.string(from: referenceDate),
            "tomorrow": formatter.string(from: tomorrowDate)
        ]
        
        let payload: GraphQLData = try await executeGraphQL(query: query, variables: variables)
        
        guard let serviceJourney = payload.serviceJourney else {
            throw ActiveTransitError.invalidServiceJourney
        }
        
        let candidateLists: [[TransitStop]] = [
            serviceJourney.callsYesterday,
            serviceJourney.callsToday,
            serviceJourney.callsTomorrow
        ].compactMap { calls in
            guard let calls, !calls.isEmpty else { return nil }
            let mapped = calls.compactMap { call -> TransitStop? in
                guard let arrival = call.expectedArrivalTime ?? call.expectedDepartureTime else { return nil }
                return TransitStop(
                    id: call.quay.id,
                    name: call.quay.name,
                    latitude: call.quay.latitude,
                    longitude: call.quay.longitude,
                    expectedArrivalTime: arrival,
                    expectedDepartureTime: call.expectedDepartureTime,
                    forBoarding: call.forBoarding ?? true,
                    isCancelled: call.cancellation ?? false
                )
            }
            return mapped.isEmpty ? nil : mapped
        }
        
        guard let bestStops = Self.selectBestStopsList(from: candidateLists, referenceDate: referenceDate) else {
            throw ActiveTransitError.invalidServiceJourney
        }
        
        return bestStops
    }
    
    public func fetchNearestActiveServiceJourney(currentLocation: CLLocation) async throws -> String? {
        let query = """
        query nearestDeparture($lat: Float!, $lon: Float!) {
          nearest(latitude: $lat, longitude: $lon, maximumDistance: 500, filterByInUse: true, first: 1) {
            edges {
              node {
                place {
                  ... on StopPlace {
                    estimatedCalls(numberOfDepartures: 1) {
                      serviceJourney {
                        id
                      }
                    }
                  }
                }
              }
            }
          }
        }
        """
        
        let variables: [String: Any] = [
            "lat": currentLocation.coordinate.latitude,
            "lon": currentLocation.coordinate.longitude
        ]
        
        let payload: NearestData = try await executeGraphQL(query: query, variables: variables)
        
        let edges = payload.nearest?.edges ?? []
        for edge in edges {
            if let calls = edge.node.place.estimatedCalls, let firstCall = calls.first {
                return firstCall.serviceJourney.id
            }
        }
        
        return nil
    }
    
    public func fetchTrips(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walkingSpeed: Double) async throws -> [TransitTrip] {
        let initialTrips = try await performTripQuery(
            from: from,
            to: to,
            walkingSpeed: walkingSpeed,
            searchWindow: nil
        )
        
        if !initialTrips.isEmpty {
            return initialTrips
        }
        
        return try await performTripQuery(
            from: from,
            to: to,
            walkingSpeed: walkingSpeed,
            searchWindow: Self.fallbackSearchWindowMinutes
        )
    }
    
    private func performTripQuery(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D,
        walkingSpeed: Double,
        searchWindow: Int?
    ) async throws -> [TransitTrip] {
        let query = """
        query getTrip($fromLat: Float!, $fromLon: Float!, $toLat: Float!, $toLon: Float!, $walkSpeed: Float!, $walkReluctance: Float!, $numTripPatterns: Int!, $searchWindow: Int) {
          trip(
            from: {coordinates: {latitude: $fromLat, longitude: $fromLon}}
            to: {coordinates: {latitude: $toLat, longitude: $toLon}}
            numTripPatterns: $numTripPatterns
            walkSpeed: $walkSpeed
            walkReluctance: $walkReluctance
            searchWindow: $searchWindow
          ) {
            tripPatterns {
              expectedStartTime
              expectedEndTime
              walkDistance
              legs {
                mode
                distance
                expectedStartTime
                expectedEndTime
                pointsOnLink {
                  points
                }
                fromPlace {
                  name
                  quay { id }
                }
                toPlace {
                  name
                  quay { id }
                }
                line {
                  publicCode
                  name
                }
                serviceJourney {
                  id
                }
              }
            }
          }
        }
        """
        
        var variables: [String: Any] = [
            "fromLat": from.latitude,
            "fromLon": from.longitude,
            "toLat": to.latitude,
            "toLon": to.longitude,
            "walkSpeed": walkingSpeed,
            "walkReluctance": Self.walkReluctance,
            "numTripPatterns": Self.numTripPatterns
        ]
        if let searchWindow {
            variables["searchWindow"] = searchWindow
        }
        
        let payload: TripData = try await executeGraphQL(query: query, variables: variables)
        let patterns = payload.trip?.tripPatterns ?? []
        
        var trips: [TransitTrip] = []
        var bestWalkTrip: TransitTrip?
        
        for pattern in patterns {
            // Compute walk & wait totals from all legs including foot legs
            let totalWalkSeconds: TimeInterval = pattern.legs.reduce(0) { sum, leg in
                guard leg.mode == .foot,
                      let start = leg.expectedStartTime,
                      let end = leg.expectedEndTime else { return sum }
                return sum + max(0, end.timeIntervalSince(start))
            }
            var totalWaitSeconds: TimeInterval = 0
            for pair in zip(pattern.legs, pattern.legs.dropFirst()) {
                if let prevEnd = pair.0.expectedEndTime, let nextStart = pair.1.expectedStartTime {
                    totalWaitSeconds += max(0, nextStart.timeIntervalSince(prevEnd))
                }
            }
            
            // Extract all transit legs
            let transitLegs = pattern.legs.compactMap { leg -> TransitLeg? in
                guard leg.mode != .foot, let sj = leg.serviceJourney else { return nil }
                let name = leg.line?.publicCode ?? leg.line?.name ?? "Transport"
                return TransitLeg(
                    serviceJourneyId: sj.id,
                    startName: leg.fromPlace?.name,
                    destinationName: leg.toPlace?.name,
                    mode: leg.mode,
                    description: name,
                    expectedStartTime: leg.expectedStartTime,
                    expectedEndTime: leg.expectedEndTime,
                    startQuayId: leg.fromPlace?.quay?.id,
                    destinationQuayId: leg.toPlace?.quay?.id,
                    encodedPolyline: leg.pointsOnLink?.points
                )
            }
            
            // Handle walk-only patterns separately
            guard let firstLeg = transitLegs.first else {
                let walkTrip = TransitTrip(
                    expectedStartTime: pattern.expectedStartTime,
                    expectedEndTime: pattern.expectedEndTime,
                    mainServiceJourneyId: "walk-only",
                    description: "Gå hele veien",
                    mode: .foot,
                    destinationName: pattern.legs.last?.toPlace?.name,
                    transitLegs: [],
                    walkDistanceMeters: pattern.walkDistance,
                    walkDurationSeconds: max(totalWalkSeconds, pattern.expectedEndTime.timeIntervalSince(pattern.expectedStartTime)),
                    waitingSeconds: 0
                )
                if let currentBest = bestWalkTrip {
                    if walkTrip.expectedEndTime < currentBest.expectedEndTime {
                        bestWalkTrip = walkTrip
                    }
                } else {
                    bestWalkTrip = walkTrip
                }
                continue
            }
            
            // The final destination is the destination of the last leg
            let finalDestName = transitLegs.last?.destinationName
            
            let trip = TransitTrip(
                expectedStartTime: pattern.expectedStartTime,
                expectedEndTime: pattern.expectedEndTime,
                mainServiceJourneyId: firstLeg.serviceJourneyId,
                description: firstLeg.description,
                mode: firstLeg.mode,
                destinationName: finalDestName,
                transitLegs: transitLegs,
                walkDistanceMeters: pattern.walkDistance,
                walkDurationSeconds: totalWalkSeconds > 0 ? totalWalkSeconds : nil,
                waitingSeconds: totalWaitSeconds
            )
            
            // Deduplicate by mainServiceJourneyId: keep the one that arrives earliest
            if let existingIndex = trips.firstIndex(where: { $0.mainServiceJourneyId == trip.mainServiceJourneyId }) {
                if trip.expectedEndTime < trips[existingIndex].expectedEndTime {
                    trips[existingIndex] = trip
                }
            } else {
                trips.append(trip)
            }
        }
        
        // Include walk-only option only when competitive (<= 5 min slower than fastest transit)
        // or when no transit trips exist.
        if let walkTrip = bestWalkTrip {
            if let earliestTransitEnd = trips.map(\.expectedEndTime).min() {
                if walkTrip.expectedEndTime <= earliestTransitEnd.addingTimeInterval(Self.maxWalkOnlyOverheadSeconds) {
                    trips.append(walkTrip)
                }
            } else {
                trips.append(walkTrip)
            }
        }
        
        // Sort trips by arrival time (expectedEndTime)
        trips.sort { $0.expectedEndTime < $1.expectedEndTime }
        
        return trips
    }
    
    // MARK: - Helpers
    
    private func executeGraphQL<T: Decodable>(
        query: String,
        variables: [String: Any],
        dateDecodingStrategy: JSONDecoder.DateDecodingStrategy = .iso8601
    ) async throws -> T {
        let requestBody: [String: Any] = [
            "query": query,
            "variables": variables
        ]
        
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = Self.requestTimeoutSeconds
        request.setValue(clientName, forHTTPHeaderField: "ET-Client-Name")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        } catch {
            throw ActiveTransitError.networkError(error)
        }
        
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled && Task.isCancelled {
            throw CancellationError()
        } catch {
            throw ActiveTransitError.networkError(error)
        }
        
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw ActiveTransitError.invalidResponse
        }
        
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = dateDecodingStrategy
        
        let envelope: GraphQLEnvelope<T>
        do {
            envelope = try decoder.decode(GraphQLEnvelope<T>.self, from: data)
        } catch {
            throw ActiveTransitError.decodingError(error)
        }
        
        if let errors = envelope.errors, !errors.isEmpty {
            throw ActiveTransitError.graphQLError(errors.first?.message ?? "Unknown GraphQL Error")
        }
        
        guard let payload = envelope.data else {
            throw ActiveTransitError.invalidResponse
        }
        
        return payload
    }
    
    private static func selectBestStopsList(from lists: [[TransitStop]], referenceDate: Date) -> [TransitStop]? {
        guard !lists.isEmpty else { return nil }
        
        func interval(for stops: [TransitStop]) -> (first: Date, last: Date) {
            let firstStop = stops[0]
            let lastStop = stops[stops.count - 1]
            let firstTime = min(firstStop.expectedArrivalTime, firstStop.expectedDepartureTime ?? firstStop.expectedArrivalTime)
            let lastTime = max(lastStop.expectedArrivalTime, lastStop.expectedDepartureTime ?? lastStop.expectedArrivalTime)
            return (firstTime, lastTime)
        }
        
        func distance(from date: Date, to interval: (first: Date, last: Date)) -> TimeInterval {
            if date < interval.first {
                return interval.first.timeIntervalSince(date)
            } else if date > interval.last {
                return date.timeIntervalSince(interval.last)
            } else {
                return 0
            }
        }
        
        let activeLists = lists.filter { interval(for: $0).last >= referenceDate }
        let pool = activeLists.isEmpty ? lists : activeLists
        
        return pool.min { lhs, rhs in
            distance(from: referenceDate, to: interval(for: lhs)) < distance(from: referenceDate, to: interval(for: rhs))
        }
    }
}

// MARK: - Internal DTOs

fileprivate struct GraphQLEnvelope<T: Decodable>: Decodable {
    let data: T?
    let errors: [GraphQLError]?
}

fileprivate struct GraphQLData: Codable {
    let serviceJourney: ServiceJourney?
}

// Nearest DTOs
fileprivate struct NearestData: Codable {
    let nearest: NearestConnection?
}

fileprivate struct NearestConnection: Codable {
    let edges: [NearestEdge]
}

fileprivate struct NearestEdge: Codable {
    let node: NearestNode
}

fileprivate struct NearestNode: Codable {
    let place: NearestPlace
}

fileprivate struct NearestPlace: Codable {
    let estimatedCalls: [NearestEstimatedCall]?
}

fileprivate struct NearestEstimatedCall: Codable {
    let serviceJourney: NearestServiceJourney
}

fileprivate struct NearestServiceJourney: Codable {
    let id: String
}

fileprivate struct ServiceJourney: Codable {
    let id: String
    let callsYesterday: [EstimatedCall]?
    let callsToday: [EstimatedCall]?
    let callsTomorrow: [EstimatedCall]?
}

// Trip DTOs
fileprivate struct TripData: Codable {
    let trip: TripConnection?
}

fileprivate struct TripConnection: Codable {
    let tripPatterns: [TripPattern]
}

fileprivate struct TripPattern: Codable {
    let expectedStartTime: Date
    let expectedEndTime: Date
    let walkDistance: Double?
    let legs: [TripLeg]
}

fileprivate struct TripLeg: Codable {
    let mode: TransitMode
    let distance: Double?
    let expectedStartTime: Date?
    let expectedEndTime: Date?
    let pointsOnLink: TripPointsOnLink?
    let line: TripLine?
    let serviceJourney: TripServiceJourney?
    let fromPlace: TripPlace?
    let toPlace: TripPlace?
}

fileprivate struct TripPointsOnLink: Codable {
    let points: String
}

fileprivate struct TripPlace: Codable {
    let name: String
    let quay: TripQuay?
}

fileprivate struct TripQuay: Codable {
    let id: String
}

fileprivate struct TripLine: Codable {
    let publicCode: String?
    let name: String?
}

fileprivate struct TripServiceJourney: Codable {
    let id: String
}

fileprivate struct EstimatedCall: Codable {
    let expectedArrivalTime: Date?
    let expectedDepartureTime: Date?
    let forBoarding: Bool?
    let cancellation: Bool?
    let quay: Quay
}

fileprivate struct Quay: Codable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
}

fileprivate struct GraphQLError: Codable {
    let message: String
}
