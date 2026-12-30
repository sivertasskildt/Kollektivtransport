import XCTest
import CoreLocation
@testable import ActiveTransit

final class MockEnturNetworkClient: EnturClientProtocol, @unchecked Sendable {
    var mockedStops: [TransitStop] = []
    var mockedTrips: [TransitTrip] = []
    var shouldThrowError = false
    
    func fetchSubsequentStops(for serviceJourneyId: String) async throws -> [TransitStop] {
        if shouldThrowError {
            throw ActiveTransitError.invalidResponse
        }
        return mockedStops
    }
    
    func fetchNearestActiveServiceJourney(currentLocation: CLLocation) async throws -> String? {
        if shouldThrowError {
            throw ActiveTransitError.invalidResponse
        }
        return nil
    }
    
    func fetchTrips(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walkingSpeed: Double) async throws -> [TransitTrip] {
        if shouldThrowError {
            throw ActiveTransitError.invalidResponse
        }
        return mockedTrips
    }
}

/// Thread-safe URLProtocol mock keyed by ET-Client-Name for isolated EnturNetworkClient tests.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    
    static func register(clientName: String, handler: @escaping Handler) {
        lock.lock()
        handlers[clientName] = handler
        lock.unlock()
    }
    
    static func unregister(clientName: String) {
        lock.lock()
        handlers.removeValue(forKey: clientName)
        lock.unlock()
    }
    
    private static func handler(for request: URLRequest) -> Handler? {
        guard let clientName = request.value(forHTTPHeaderField: "ET-Client-Name") else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return handlers[clientName]
    }
    
    override class func canInit(with request: URLRequest) -> Bool {
        true
    }
    
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }
    
    override func startLoading() {
        guard let handler = Self.handler(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    
    override func stopLoading() {}
}

/// Teller hvor mange presise gangtid-oppslag routeren gjør.
actor CallCounter {
    private(set) var count = 0
    func increment() { count += 1 }
}

final class ActiveTransitTests: XCTestCase {
    
    func testRouterFindsOptimalStop() async throws {
        let mockNetwork = MockEnturNetworkClient()
        
        // Simulate stops ahead in time
        let now = Date()
        let stop1 = TransitStop(id: "1", name: "Stop 1", latitude: 59.911, longitude: 10.750, expectedArrivalTime: now.addingTimeInterval(300)) // 5 mins
        let stop2 = TransitStop(id: "2", name: "Stop 2", latitude: 59.915, longitude: 10.755, expectedArrivalTime: now.addingTimeInterval(600)) // 10 mins
        let stop3 = TransitStop(id: "3", name: "Stop 3", latitude: 59.920, longitude: 10.760, expectedArrivalTime: now.addingTimeInterval(900)) // 15 mins
        
        mockNetwork.mockedStops = [stop1, stop2, stop3]
        
        let router = ActiveTransitRouter(networkClient: mockNetwork, router: ActiveRouter())
        
        // User is at a specific location
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        
        let optimalStop = try await router.findOptimalBoardingStop(
            for: "journey123",
            currentPosition: currentPos,
            walkingSpeed: 1.4,
            safetyMargin: 60 // 1 min safety
        )
        
        // Given distances, it should at least pick a valid stop.
        XCTAssertNotNil(optimalStop)
    }
    
    func testRouterThrowsErrorWhenNoStopIsReachable() async {
        let mockNetwork = MockEnturNetworkClient()
        
        // Simulate a stop that is too close in time but far in distance
        let now = Date()
        let stop1 = TransitStop(id: "1", name: "Stop 1", latitude: 60.0, longitude: 11.0, expectedArrivalTime: now.addingTimeInterval(10)) // 10 seconds away, impossible to walk
        
        mockNetwork.mockedStops = [stop1]
        let router = ActiveTransitRouter(networkClient: mockNetwork, router: ActiveRouter())
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        
        do {
            _ = try await router.findOptimalBoardingStop(for: "journey123", currentPosition: currentPos)
            XCTFail("Should have thrown ActiveTransitError.noBetterStopFound")
        } catch let error as ActiveTransitError {
            if case .noBetterStopFound = error {
                // Success
            } else {
                XCTFail("Wrong error thrown: \(error)")
            }
        } catch {
            XCTFail("Wrong error thrown: \(error)")
        }
    }
    
    func testNetworkErrorPropagates() async {
        let mockNetwork = MockEnturNetworkClient()
        mockNetwork.shouldThrowError = true
        
        let router = ActiveTransitRouter(networkClient: mockNetwork, router: ActiveRouter())
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        
        do {
            _ = try await router.findOptimalBoardingStop(for: "journey123", currentPosition: currentPos)
            XCTFail("Should have thrown error")
        } catch {
            // Expected
        }
    }
    
    // MARK: - Optimal Stop Selection
    
    func testRouterPicksFurthestReachableStop() async throws {
        let mockNetwork = MockEnturNetworkClient()
        let now = Date()
        
        // Three nearby stops with plenty of time — should pick the furthest reachable
        let stop1 = TransitStop(id: "A", name: "Nær", latitude: 59.9111, longitude: 10.7501, expectedArrivalTime: now.addingTimeInterval(600))
        let stop2 = TransitStop(id: "B", name: "Midt", latitude: 59.9115, longitude: 10.7510, expectedArrivalTime: now.addingTimeInterval(900))
        let stop3 = TransitStop(id: "C", name: "Langt", latitude: 59.9120, longitude: 10.7520, expectedArrivalTime: now.addingTimeInterval(1200))
        
        mockNetwork.mockedStops = [stop1, stop2, stop3]
        let router = ActiveTransitRouter(networkClient: mockNetwork, router: ActiveRouter())
        let currentPos = CLLocation(latitude: 59.911, longitude: 10.750)
        
        let optimal = try await router.findOptimalBoardingStop(
            stops: [stop1, stop2, stop3],
            currentPosition: currentPos,
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 60
        )
        
        // Should pick the furthest reachable stop (stop3), not the nearest
        XCTAssertEqual(optimal.id, "C", "Should pick the furthest reachable stop")
    }
    
    func testRouterHandlesEmptyStops() async {
        let mockNetwork = MockEnturNetworkClient()
        mockNetwork.mockedStops = []
        let router = ActiveTransitRouter(networkClient: mockNetwork, router: ActiveRouter())
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        
        do {
            _ = try await router.findOptimalBoardingStop(for: "journey123", currentPosition: currentPos)
            XCTFail("Should have thrown invalidServiceJourney for empty stops")
        } catch let error as ActiveTransitError {
            if case .invalidServiceJourney = error {
                // Expected
            } else {
                XCTFail("Wrong error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }
    
    func testRouterSkipsAlreadyDepartedStops() async throws {
        let mockNetwork = MockEnturNetworkClient()
        let now = Date()
        
        // First two stops already departed, third is reachable
        let departedStop1 = TransitStop(id: "1", name: "Passed 1", latitude: 59.911, longitude: 10.750, expectedArrivalTime: now.addingTimeInterval(-60))
        let departedStop2 = TransitStop(id: "2", name: "Passed 2", latitude: 59.912, longitude: 10.751, expectedArrivalTime: now.addingTimeInterval(-10))
        let futureStop = TransitStop(id: "3", name: "Future", latitude: 59.913, longitude: 10.752, expectedArrivalTime: now.addingTimeInterval(600))
        
        mockNetwork.mockedStops = [departedStop1, departedStop2, futureStop]
        let router = ActiveTransitRouter(networkClient: mockNetwork, router: ActiveRouter())
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        
        let optimal = try await router.findOptimalBoardingStop(
            stops: [departedStop1, departedStop2, futureStop],
            currentPosition: currentPos,
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 30
        )
        
        XCTAssertEqual(optimal.id, "3", "Should skip departed stops and pick the future one")
    }
    
    func testRouterHandlesLoopRoute() async throws {
        let now = Date()
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        
        // Simulate a loop: stop2 is far away (unreachable), but stop3 comes back close (reachable)
        let stop1 = TransitStop(id: "1", name: "Close Start", latitude: 59.9121, longitude: 10.7521, expectedArrivalTime: now.addingTimeInterval(300))
        let stop2 = TransitStop(id: "2", name: "Far Loop", latitude: 60.0, longitude: 11.0, expectedArrivalTime: now.addingTimeInterval(600))
        let stop3 = TransitStop(id: "3", name: "Back Close", latitude: 59.9125, longitude: 10.7530, expectedArrivalTime: now.addingTimeInterval(900))
        
        let activeRouter = ActiveRouter()
        
        let optimal = try await activeRouter.calculateOptimalStop(
            currentPosition: currentPos,
            startTime: now,
            stops: [stop1, stop2, stop3],
            walkingSpeed: 1.4,
            safetyMargin: 60
        )
        
        // With the consecutive-miss buffer, it should still find stop3 even after stop2 is unreachable
        XCTAssertEqual(optimal.id, "3", "Should handle loop routes by looking past unreachable stops")
    }
    
    func testRouterHandlesLoopRouteWithManyUnreachableStops() async throws {
        let now = Date()
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        
        // Ring-linje: 5 utilgjengelige stopp på rad før ruten kommer tilbake nær brukeren.
        var stops = [TransitStop(id: "start", name: "Start", latitude: 59.9121, longitude: 10.7521, expectedArrivalTime: now.addingTimeInterval(300))]
        for i in 1...5 {
            stops.append(TransitStop(id: "far\(i)", name: "Far \(i)", latitude: 60.0, longitude: 11.0, expectedArrivalTime: now.addingTimeInterval(300 + Double(i) * 60)))
        }
        stops.append(TransitStop(id: "back", name: "Back Close", latitude: 59.9125, longitude: 10.7530, expectedArrivalTime: now.addingTimeInterval(1200)))
        
        let optimal = try await ActiveRouter().calculateOptimalStop(
            currentPosition: currentPos,
            startTime: now,
            stops: stops,
            walkingSpeed: 1.4,
            safetyMargin: 60
        )
        
        XCTAssertEqual(optimal.id, "back", "Should not give up after a fixed number of unreachable stops")
    }
    
    // MARK: - Precise Walk Time Verification
    
    /// Brukerposisjon og tre stopp rett nord, alle heuristisk innenfor rekkevidde.
    private func makeStraightLineScenario(now: Date) -> (CLLocation, [TransitStop]) {
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        let stops = [
            TransitStop(id: "A", name: "A", latitude: 59.9125, longitude: 10.752, expectedArrivalTime: now.addingTimeInterval(600)),
            TransitStop(id: "B", name: "B", latitude: 59.9130, longitude: 10.752, expectedArrivalTime: now.addingTimeInterval(900)),
            TransitStop(id: "C", name: "C", latitude: 59.9135, longitude: 10.752, expectedArrivalTime: now.addingTimeInterval(1200))
        ]
        return (currentPos, stops)
    }
    
    func testPreciseRejectionFallsBackToNextRankedStop() async throws {
        let now = Date()
        let (currentPos, stops) = makeStraightLineScenario(now: now)
        
        // C har en elv i veien (umulig), B og A er greie.
        let optimal = try await ActiveRouter().calculateOptimalStop(
            currentPosition: currentPos,
            startTime: now,
            stops: stops,
            walkingSpeed: 1.4,
            safetyMargin: 60,
            preciseWalkTimeProvider: { _, stop in stop.id == "C" ? 10_000 : 60 }
        )
        
        XCTAssertEqual(optimal.id, "B", "Should pick the furthest stop that passes the precise check")
    }
    
    func testNeverReturnsStopRejectedByPreciseCheck() async {
        let now = Date()
        let (currentPos, stops) = makeStraightLineScenario(now: now)
        
        do {
            let stop = try await ActiveRouter().calculateOptimalStop(
                currentPosition: currentPos,
                startTime: now,
                stops: stops,
                walkingSpeed: 1.4,
                safetyMargin: 60,
                preciseWalkTimeProvider: { _, _ in 10_000 }
            )
            XCTFail("Returned \(stop.id) although every stop was rejected by the precise check")
        } catch let error as ActiveTransitError {
            guard case .noBetterStopFound = error else { return XCTFail("Wrong error: \(error)") }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
    
    /// Ett stopp nært (100 m) og ett lenger unna (500 m) som bare nås hvis gaten er nesten rett.
    private func makeTightScenario(now: Date) -> (CLLocation, [TransitStop]) {
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        let stops = [
            TransitStop(id: "near", name: "Near", latitude: 59.9129, longitude: 10.752, expectedArrivalTime: now.addingTimeInterval(300)),
            // 500 m: 357 s ved 1.0x (OK innen 450 s med 60 s margin), 500 s ved 1.4x (for sent)
            TransitStop(id: "tight", name: "Tight", latitude: 59.9165, longitude: 10.752, expectedArrivalTime: now.addingTimeInterval(450))
        ]
        return (currentPos, stops)
    }
    
    func testPreciseCheckCanApproveStopOutsideConservativeEstimate() async throws {
        let now = Date()
        let (currentPos, stops) = makeTightScenario(now: now)
        
        // Rett gate: MapKit bekrefter at det tar ~360 s.
        let optimal = try await ActiveRouter().calculateOptimalStop(
            currentPosition: currentPos,
            startTime: now,
            stops: stops,
            walkingSpeed: 1.4,
            safetyMargin: 60,
            preciseWalkTimeProvider: { location, stop in location.distance(from: stop.location) / 1.4 }
        )
        
        XCTAssertEqual(optimal.id, "tight", "Lossless pruning should keep stops along straight streets")
    }
    
    func testPreciseErrorFallsBackToConservativeEstimate() async throws {
        let now = Date()
        let (currentPos, stops) = makeTightScenario(now: now)
        
        // MapKit feiler (f.eks. rate limit): "tight" kan ikke bekreftes og er for stramt for forsiktig estimat.
        let optimal = try await ActiveRouter().calculateOptimalStop(
            currentPosition: currentPos,
            startTime: now,
            stops: stops,
            walkingSpeed: 1.4,
            safetyMargin: 60,
            preciseWalkTimeProvider: { _, _ in throw URLError(.timedOut) }
        )
        
        XCTAssertEqual(optimal.id, "near", "Unverifiable stops must pass the conservative estimate")
    }
    
    func testWithoutPreciseProviderUsesConservativeEstimate() async throws {
        let now = Date()
        let (currentPos, stops) = makeTightScenario(now: now)
        
        let optimal = try await ActiveRouter().calculateOptimalStop(
            currentPosition: currentPos,
            startTime: now,
            stops: stops,
            walkingSpeed: 1.4,
            safetyMargin: 60
        )
        
        XCTAssertEqual(optimal.id, "near")
    }
    
    func testPreciseLookupsAreBudgeted() async throws {
        let now = Date()
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        
        // 10 stopp nær brukeren med god tid – alle er heuristiske kandidater.
        let stops = (0..<10).map { i in
            TransitStop(id: "\(i)", name: "Stop \(i)", latitude: 59.912 + Double(i) * 0.0001, longitude: 10.752, expectedArrivalTime: now.addingTimeInterval(600 + Double(i) * 60))
        }
        let counter = CallCounter()
        
        // MapKit avviser alt den blir spurt om.
        let optimal = try await ActiveRouter().calculateOptimalStop(
            currentPosition: currentPos,
            startTime: now,
            stops: stops,
            walkingSpeed: 1.4,
            safetyMargin: 60,
            preciseWalkTimeProvider: { _, _ in
                await counter.increment()
                return 10_000
            }
        )
        
        let calls = await counter.count
        XCTAssertEqual(calls, 6, "Should stop after the lookup budget")
        // Stopp 9...4 er avvist. Av de uverifiserte velges det høyest rangerte som består forsiktig estimat.
        XCTAssertEqual(optimal.id, "3")
    }
    
    // MARK: - TransitTrip via Mock
    
    func testFetchTripsReturnsMockedData() async throws {
        let mockNetwork = MockEnturNetworkClient()
        let now = Date()
        
        let trip = TransitTrip(
            expectedStartTime: now,
            expectedEndTime: now.addingTimeInterval(1800),
            mainServiceJourneyId: "sj-1",
            description: "Trikk 11",
            mode: .tram,
            destinationName: "Majorstuen"
        )
        mockNetwork.mockedTrips = [trip]
        
        let router = ActiveTransitRouter(networkClient: mockNetwork, router: ActiveRouter())
        let trips = try await router.fetchTrips(
            from: CLLocationCoordinate2D(latitude: 59.91, longitude: 10.75),
            to: CLLocationCoordinate2D(latitude: 59.93, longitude: 10.77)
        )
        
        XCTAssertEqual(trips.count, 1)
        XCTAssertEqual(trips.first?.mainServiceJourneyId, "sj-1")
        XCTAssertEqual(trips.first?.mode, .tram)
    }
    
    // MARK: - TransitMode Decoding
    
    func testTransitModeDecodesKnownValues() throws {
        let decoder = JSONDecoder()
        
        let busJSON = Data("\"bus\"".utf8)
        let tramJSON = Data("\"tram\"".utf8)
        let metroJSON = Data("\"metro\"".utf8)
        
        XCTAssertEqual(try decoder.decode(TransitMode.self, from: busJSON), .bus)
        XCTAssertEqual(try decoder.decode(TransitMode.self, from: tramJSON), .tram)
        XCTAssertEqual(try decoder.decode(TransitMode.self, from: metroJSON), .metro)
    }
    
    func testTransitModeDecodesCaseInsensitive() throws {
        let decoder = JSONDecoder()
        
        let upperJSON = Data("\"BUS\"".utf8)
        let mixedJSON = Data("\"Tram\"".utf8)
        
        XCTAssertEqual(try decoder.decode(TransitMode.self, from: upperJSON), .bus)
        XCTAssertEqual(try decoder.decode(TransitMode.self, from: mixedJSON), .tram)
    }
    
    func testTransitModeDecodesUnknownAsUnknown() throws {
        let decoder = JSONDecoder()
        let unknownJSON = Data("\"helicopter\"".utf8)
        
        XCTAssertEqual(try decoder.decode(TransitMode.self, from: unknownJSON), .unknown)
    }
    
    func testTransitModeSafeRawValue() {
        XCTAssertEqual(TransitMode(safeRawValue: "RAIL"), .rail)
        XCTAssertEqual(TransitMode(safeRawValue: "Water"), .water)
        XCTAssertEqual(TransitMode(safeRawValue: "nonsense"), .unknown)
    }
    
    // MARK: - TransitStop Backwards-Compatible Decoding & Helpers
    
    func testTransitStopDecodesLegacyJSONWithDefaults() throws {
        let json = """
        {
          "id": "NSR:Quay:123",
          "name": "Jernbanetorget",
          "latitude": 59.912,
          "longitude": 10.750,
          "expectedArrivalTime": "2026-06-01T12:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let stop = try decoder.decode(TransitStop.self, from: Data(json.utf8))
        
        XCTAssertEqual(stop.id, "NSR:Quay:123")
        XCTAssertNil(stop.expectedDepartureTime)
        XCTAssertTrue(stop.forBoarding)
        XCTAssertFalse(stop.isCancelled)
        XCTAssertEqual(stop.coordinate.latitude, 59.912, accuracy: 0.0001)
        XCTAssertEqual(stop.coordinate.longitude, 10.750, accuracy: 0.0001)
        XCTAssertEqual(stop.callKey, "NSR:Quay:123@\(Int(stop.expectedArrivalTime.timeIntervalSince1970))")
    }
    
    // MARK: - ActiveRouter Edge Cases
    
    func testRouterThrowsNoBetterStopFoundWhenWalkingSpeedIsNonPositive() async {
        let now = Date()
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        let stop = TransitStop(id: "1", name: "Close", latitude: 59.912, longitude: 10.752, expectedArrivalTime: now.addingTimeInterval(600))
        
        for speed in [0.0, -1.4] {
            do {
                _ = try await ActiveRouter().calculateOptimalStop(
                    currentPosition: currentPos,
                    startTime: now,
                    stops: [stop],
                    walkingSpeed: speed,
                    safetyMargin: 20
                )
                XCTFail("Expected noBetterStopFound for walkingSpeed=\(speed)")
            } catch let error as ActiveTransitError {
                guard case .noBetterStopFound = error else {
                    return XCTFail("Wrong error: \(error)")
                }
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
    }
    
    func testRouterSkipsNonBoardingAndCancelledStops() async throws {
        let now = Date()
        let currentPos = CLLocation(latitude: 59.912, longitude: 10.752)
        
        let validStop = TransitStop(id: "1", name: "Valid", latitude: 59.9121, longitude: 10.7521, expectedArrivalTime: now.addingTimeInterval(300))
        let dropOffOnly = TransitStop(id: "2", name: "DropOffOnly", latitude: 59.9122, longitude: 10.7522, expectedArrivalTime: now.addingTimeInterval(600), forBoarding: false)
        let cancelled = TransitStop(id: "3", name: "Cancelled", latitude: 59.9123, longitude: 10.7523, expectedArrivalTime: now.addingTimeInterval(900), isCancelled: true)
        
        let optimal = try await ActiveRouter().calculateOptimalStop(
            currentPosition: currentPos,
            startTime: now,
            stops: [validStop, dropOffOnly, cancelled],
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        XCTAssertEqual(optimal.id, "1")
    }
    
    // MARK: - EnturNetworkClient with URLProtocol Mock
    
    private func makeMockClient(clientName: String, handler: @escaping MockURLProtocol.Handler) -> EnturNetworkClient {
        MockURLProtocol.register(clientName: clientName, handler: handler)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        return EnturNetworkClient(clientName: clientName, urlSession: session)
    }
    
    private static func okResponse(for request: URLRequest) -> HTTPURLResponse {
        HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
    }
    
    func testFetchSubsequentStopsSelectsYesterdayForActiveNightRoute() async throws {
        let clientName = "test-night-route-\(UUID().uuidString)"
        defer { MockURLProtocol.unregister(clientName: clientName) }
        
        // 2026-06-02 00:30 Europe/Oslo (CEST, UTC+2) -> 2026-06-01T22:30:00Z
        let iso = ISO8601DateFormatter()
        let referenceDate = iso.date(from: "2026-06-01T22:30:00Z")!
        
        let json = """
        {
          "data": {
            "serviceJourney": {
              "id": "RUT:ServiceJourney:Night1",
              "callsYesterday": [
                {
                  "expectedArrivalTime": "2026-06-01T21:50:00Z",
                  "expectedDepartureTime": "2026-06-01T21:51:00Z",
                  "forBoarding": true,
                  "cancellation": false,
                  "quay": { "id": "Q1", "name": "Start Yesterday", "latitude": 59.91, "longitude": 10.75 }
                },
                {
                  "expectedArrivalTime": "2026-06-01T22:50:00Z",
                  "expectedDepartureTime": "2026-06-01T22:50:00Z",
                  "forBoarding": false,
                  "cancellation": true,
                  "quay": { "id": "Q2", "name": "End Yesterday", "latitude": 59.92, "longitude": 10.76 }
                }
              ],
              "callsToday": [
                {
                  "expectedArrivalTime": "2026-06-02T21:50:00Z",
                  "expectedDepartureTime": "2026-06-02T21:51:00Z",
                  "forBoarding": true,
                  "cancellation": false,
                  "quay": { "id": "Q1", "name": "Start Today", "latitude": 59.91, "longitude": 10.75 }
                }
              ],
              "callsTomorrow": []
            }
          }
        }
        """
        
        let client = makeMockClient(clientName: clientName) { req in
            (Self.okResponse(for: req), Data(json.utf8))
        }
        
        let stops = try await client.fetchSubsequentStops(for: "RUT:ServiceJourney:Night1", referenceDate: referenceDate)
        XCTAssertEqual(stops.count, 2)
        XCTAssertEqual(stops[0].name, "Start Yesterday")
        XCTAssertEqual(stops[0].expectedDepartureTime, iso.date(from: "2026-06-01T21:51:00Z"))
        XCTAssertTrue(stops[0].forBoarding)
        XCTAssertFalse(stops[0].isCancelled)
        XCTAssertEqual(stops[1].name, "End Yesterday")
        XCTAssertFalse(stops[1].forBoarding)
        XCTAssertTrue(stops[1].isCancelled)
    }
    
    func testFetchSubsequentStopsWrapsTransportErrorInNetworkError() async {
        let clientName = "test-net-err-\(UUID().uuidString)"
        defer { MockURLProtocol.unregister(clientName: clientName) }
        
        let client = makeMockClient(clientName: clientName) { _ in
            throw URLError(.notConnectedToInternet)
        }
        
        do {
            _ = try await client.fetchSubsequentStops(for: "sj-1", referenceDate: Date())
            XCTFail("Expected ActiveTransitError.networkError")
        } catch let error as ActiveTransitError {
            guard case .networkError = error else {
                return XCTFail("Expected networkError, got \(error)")
            }
        } catch {
            XCTFail("Expected ActiveTransitError, got \(error)")
        }
    }
    
    func testFetchSubsequentStopsPropagatesCancellationError() async {
        let clientName = "test-cancel-\(UUID().uuidString)"
        defer { MockURLProtocol.unregister(clientName: clientName) }
        
        let client = makeMockClient(clientName: clientName) { _ in
            throw CancellationError()
        }
        
        let task = Task {
            try await client.fetchSubsequentStops(for: "sj-1", referenceDate: Date())
        }
        task.cancel()
        
        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Expected CancellationError untouched, got \(error)")
        }
    }
    
    func testFetchTripsIncludesCompetitiveWalkOnlyAndDeduplicatesTransit() async throws {
        let clientName = "test-trips-keep-walk-\(UUID().uuidString)"
        defer { MockURLProtocol.unregister(clientName: clientName) }
        
        let json = """
        {
          "data": {
            "trip": {
              "tripPatterns": [
                {
                  "expectedStartTime": "2026-06-01T12:00:00Z",
                  "expectedEndTime": "2026-06-01T12:20:00Z",
                  "walkDistance": 200.5,
                  "legs": [
                    {
                      "mode": "bus",
                      "distance": 3000,
                      "expectedStartTime": "2026-06-01T12:02:00Z",
                      "expectedEndTime": "2026-06-01T12:18:00Z",
                      "fromPlace": { "name": "A" },
                      "toPlace": { "name": "B" },
                      "line": { "publicCode": "37", "name": "Helsfyr" },
                      "serviceJourney": { "id": "SJ-1" }
                    }
                  ]
                },
                {
                  "expectedStartTime": "2026-06-01T12:00:00Z",
                  "expectedEndTime": "2026-06-01T12:15:00Z",
                  "walkDistance": 350.0,
                  "legs": [
                    {
                      "mode": "bus",
                      "distance": 2500,
                      "expectedStartTime": "2026-06-01T12:04:00Z",
                      "expectedEndTime": "2026-06-01T12:14:00Z",
                      "fromPlace": { "name": "A2" },
                      "toPlace": { "name": "B" },
                      "line": { "publicCode": "37", "name": "Helsfyr" },
                      "serviceJourney": { "id": "SJ-1" }
                    }
                  ]
                },
                {
                  "expectedStartTime": "2026-06-01T12:00:00Z",
                  "expectedEndTime": "2026-06-01T12:19:00Z",
                  "walkDistance": 1500.0,
                  "legs": [
                    {
                      "mode": "foot",
                      "distance": 1500.0,
                      "expectedStartTime": "2026-06-01T12:00:00Z",
                      "expectedEndTime": "2026-06-01T12:19:00Z",
                      "fromPlace": { "name": "Start" },
                      "toPlace": { "name": "Goal" }
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        
        let client = makeMockClient(clientName: clientName) { req in
            (Self.okResponse(for: req), Data(json.utf8))
        }
        
        let trips = try await client.fetchTrips(
            from: CLLocationCoordinate2D(latitude: 59.91, longitude: 10.75),
            to: CLLocationCoordinate2D(latitude: 59.92, longitude: 10.76),
            walkingSpeed: 1.4
        )
        
        XCTAssertEqual(trips.count, 2)
        XCTAssertEqual(trips[0].mainServiceJourneyId, "SJ-1")
        XCTAssertEqual(trips[0].walkDistanceMeters, 350.0)
        XCTAssertEqual(trips[0].durationMinutes, 15)
        XCTAssertTrue(trips[1].isWalkOnly)
        XCTAssertEqual(trips[1].walkDistanceMeters, 1500.0)
        XCTAssertEqual(trips[1].destinationName, "Goal")
    }
    
    func testFetchTripsDropsSlowWalkOnlyOption() async throws {
        let clientName = "test-trips-drop-walk-\(UUID().uuidString)"
        defer { MockURLProtocol.unregister(clientName: clientName) }
        
        let json = """
        {
          "data": {
            "trip": {
              "tripPatterns": [
                {
                  "expectedStartTime": "2026-06-01T12:00:00Z",
                  "expectedEndTime": "2026-06-01T12:15:00Z",
                  "walkDistance": 100.0,
                  "legs": [
                    {
                      "mode": "metro",
                      "distance": 4000,
                      "expectedStartTime": "2026-06-01T12:02:00Z",
                      "expectedEndTime": "2026-06-01T12:14:00Z",
                      "fromPlace": { "name": "A" },
                      "toPlace": { "name": "B" },
                      "line": { "publicCode": "1", "name": "Frognerseteren" },
                      "serviceJourney": { "id": "SJ-M1" }
                    }
                  ]
                },
                {
                  "expectedStartTime": "2026-06-01T12:00:00Z",
                  "expectedEndTime": "2026-06-01T12:25:00Z",
                  "walkDistance": 2100.0,
                  "legs": [
                    {
                      "mode": "foot",
                      "distance": 2100.0,
                      "fromPlace": { "name": "Start" },
                      "toPlace": { "name": "Goal" }
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        
        let client = makeMockClient(clientName: clientName) { req in
            (Self.okResponse(for: req), Data(json.utf8))
        }
        
        let trips = try await client.fetchTrips(
            from: CLLocationCoordinate2D(latitude: 59.91, longitude: 10.75),
            to: CLLocationCoordinate2D(latitude: 59.94, longitude: 10.78),
            walkingSpeed: 1.4
        )
        
        XCTAssertEqual(trips.count, 1)
        XCTAssertFalse(trips[0].isWalkOnly)
    }
    
    func testFetchTripsRetriesWithExtendedSearchWindowWhenEmpty() async throws {
        let clientName = "test-trips-fallback-window-\(UUID().uuidString)"
        defer { MockURLProtocol.unregister(clientName: clientName) }
        
        let emptyJSON = """
        { "data": { "trip": { "tripPatterns": [] } } }
        """
        let morningJSON = """
        {
          "data": {
            "trip": {
              "tripPatterns": [
                {
                  "expectedStartTime": "2026-12-28T04:09:00+01:00",
                  "expectedEndTime": "2026-12-28T05:14:00+01:00",
                  "walkDistance": 450.0,
                  "legs": [
                    {
                      "mode": "rail",
                      "distance": 40000,
                      "expectedStartTime": "2026-12-28T04:15:00+01:00",
                      "expectedEndTime": "2026-12-28T05:05:00+01:00",
                      "fromPlace": { "name": "Drammen" },
                      "toPlace": { "name": "Nationaltheatret" },
                      "line": { "publicCode": "RE11", "name": "Eidsvoll" },
                      "serviceJourney": { "id": "SJ-MORNING" }
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        
        final class WindowBox: @unchecked Sendable {
            private let lock = NSLock()
            private var windows: [Int?] = []
            func append(_ window: Int?) -> Int {
                lock.withLock {
                    windows.append(window)
                    return windows.count
                }
            }
            func snapshot() -> [Int?] {
                lock.withLock { windows }
            }
        }
        let box = WindowBox()
        
        let client = makeMockClient(clientName: clientName) { req in
            let bodyData = req.httpBody ?? req.httpBodyStream.flatMap { stream -> Data? in
                stream.open()
                defer { stream.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let read = stream.read(&buffer, maxLength: buffer.count)
                    if read <= 0 { break }
                    data.append(buffer, count: read)
                }
                return data
            } ?? Data()
            
            let parsed = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
            let variables = parsed?["variables"] as? [String: Any]
            let window = variables?["searchWindow"] as? Int
            let attempt = box.append(window)
            
            if attempt == 1 {
                return (Self.okResponse(for: req), Data(emptyJSON.utf8))
            } else {
                return (Self.okResponse(for: req), Data(morningJSON.utf8))
            }
        }
        
        let trips = try await client.fetchTrips(
            from: CLLocationCoordinate2D(latitude: 59.744, longitude: 10.204),
            to: CLLocationCoordinate2D(latitude: 59.927, longitude: 10.718),
            walkingSpeed: 1.4
        )
        
        let windowsSnapshot = box.snapshot()
        
        XCTAssertEqual(windowsSnapshot.count, 2)
        XCTAssertNil(windowsSnapshot[0])
        XCTAssertEqual(windowsSnapshot[1], 720)
        XCTAssertEqual(trips.count, 1)
        XCTAssertEqual(trips[0].mainServiceJourneyId, "SJ-MORNING")
    }
    
    func testFetchTripsDoesNotRetryWhenInitialQueryHasResults() async throws {
        let clientName = "test-trips-no-retry-\(UUID().uuidString)"
        defer { MockURLProtocol.unregister(clientName: clientName) }
        
        let json = """
        {
          "data": {
            "trip": {
              "tripPatterns": [
                {
                  "expectedStartTime": "2026-06-01T12:00:00Z",
                  "expectedEndTime": "2026-06-01T12:15:00Z",
                  "walkDistance": 100.0,
                  "legs": [
                    {
                      "mode": "metro",
                      "distance": 4000,
                      "expectedStartTime": "2026-06-01T12:02:00Z",
                      "expectedEndTime": "2026-06-01T12:14:00Z",
                      "fromPlace": { "name": "A" },
                      "toPlace": { "name": "B" },
                      "line": { "publicCode": "1", "name": "Frognerseteren" },
                      "serviceJourney": { "id": "SJ-M1" }
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        
        final class CounterBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func increment() { lock.withLock { value += 1 } }
            func get() -> Int { lock.withLock { value } }
        }
        let counter = CounterBox()
        
        let client = makeMockClient(clientName: clientName) { req in
            counter.increment()
            return (Self.okResponse(for: req), Data(json.utf8))
        }
        
        let trips = try await client.fetchTrips(
            from: CLLocationCoordinate2D(latitude: 59.91, longitude: 10.75),
            to: CLLocationCoordinate2D(latitude: 59.94, longitude: 10.78),
            walkingSpeed: 1.4
        )
        
        XCTAssertEqual(counter.get(), 1)
        XCTAssertEqual(trips.count, 1)
    }
    
    // MARK: - ActiveJourneyPlanner
    
    func testPlannerNormalActiveTransfer() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        // S1 is 0m away (bus in 7 min = 420s wait).
        // S3 is ~334m away (~468m detour -> ~334s walk), bus arrives in 8 min (+480s -> ~146s wait).
        // Saved wait ≈ 274s -> ~5 min.
        let stops = [
            TransitStop(id: "S1", name: "Start", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(420)),
            TransitStop(id: "S2", name: "Middle", latitude: 59.9115, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(450)),
            TransitStop(id: "S3", name: "Next", latitude: 59.9130, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(480)),
            TransitStop(id: "S4", name: "End", latitude: 59.9200, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(900))
        ]
        let leg = TransitLeg(serviceJourneyId: "sj1", startName: "Start", destinationName: "End", mode: .tram, description: "11", expectedStartTime: stops[0].expectedArrivalTime, expectedEndTime: stops[3].expectedArrivalTime)
        let trip = TransitTrip(expectedStartTime: now, expectedEndTime: stops[3].expectedArrivalTime, mainServiceJourneyId: "sj1", description: "11", mode: .tram, destinationName: "End", transitLegs: [leg])
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9100, longitude: 10.7500),
            startName: "Hjem",
            destinationCoordinate: nil,
            destinationName: "Mål",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        XCTAssertEqual(journey.steps.count, 2)
        guard case .walk(let walkStep) = journey.steps[0],
              case .transit(let transitStep) = journey.steps[1] else {
            return XCTFail("Expected walk then transit")
        }
        XCTAssertEqual(walkStep.kind, .toFirstStop)
        XCTAssertTrue(walkStep.isActiveTransfer)
        XCTAssertEqual(walkStep.skippedStopsCount, 2)
        XCTAssertNotNil(walkStep.savedWaitMinutes)
        XCTAssertGreaterThan(walkStep.savedWaitMinutes ?? 0, 0)
        XCTAssertTrue(transitStep.isActiveTransfer)
        XCTAssertEqual(transitStep.boardingStop.id, "S3")
        XCTAssertEqual(journey.activeTransferStops.map(\.id), ["S3"])
        XCTAssertTrue(journey.regularBoardingStops.isEmpty)
    }
    
    func testPlannerNoSkippedStopsGoesToRegularBoardingStops() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let stops = [
            TransitStop(id: "S1", name: "Start", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(300)),
            TransitStop(id: "S2", name: "Far", latitude: 59.9500, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(360)),
            TransitStop(id: "S3", name: "End", latitude: 59.9600, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(600))
        ]
        let leg = TransitLeg(serviceJourneyId: "sj1", startName: "Start", destinationName: "End", mode: .bus, description: "20", expectedStartTime: stops[0].expectedArrivalTime, expectedEndTime: stops[2].expectedArrivalTime)
        let trip = TransitTrip(expectedStartTime: now, expectedEndTime: stops[2].expectedArrivalTime, mainServiceJourneyId: "sj1", description: "20", mode: .bus, destinationName: "End", transitLegs: [leg])
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9100, longitude: 10.7500),
            startName: "Hjem",
            destinationCoordinate: nil,
            destinationName: "Mål",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        guard case .transit(let transitStep) = journey.steps.first(where: { if case .transit = $0 { return true }; return false }) else {
            return XCTFail("Expected transit step")
        }
        XCTAssertFalse(transitStep.isActiveTransfer)
        XCTAssertEqual(transitStep.skippedStopsCount, 0)
        XCTAssertTrue(journey.activeTransferStops.isEmpty)
        XCTAssertEqual(journey.regularBoardingStops.map(\.id), ["S1"])
    }
    
    func testPlannerWalkPastEntireSingleLegTrip() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let stops = [
            TransitStop(id: "S1", name: "Start", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(300)),
            TransitStop(id: "S2", name: "End", latitude: 59.9110, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(900))
        ]
        let leg = TransitLeg(serviceJourneyId: "sj1", startName: "Start", destinationName: "End", mode: .bus, description: "37", expectedStartTime: stops[0].expectedArrivalTime, expectedEndTime: stops[1].expectedArrivalTime)
        let trip = TransitTrip(expectedStartTime: now, expectedEndTime: stops[1].expectedArrivalTime, mainServiceJourneyId: "sj1", description: "37", mode: .bus, destinationName: "End", transitLegs: [leg])
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9100, longitude: 10.7500),
            startName: "Start",
            destinationCoordinate: CLLocationCoordinate2D(latitude: 59.9110, longitude: 10.7500),
            destinationName: "Goal",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        XCTAssertEqual(journey.steps.count, 1)
        guard case .walk(let walkStep) = journey.steps[0] else {
            return XCTFail("Expected single walk step")
        }
        XCTAssertEqual(walkStep.kind, .walkEntireJourney)
        XCTAssertFalse(walkStep.isActiveTransfer)
        XCTAssertTrue(journey.transitPolylines.isEmpty)
    }
    
    func testPlannerWalkPastLastLegInTwoLegTrip() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let leg1Stops = [
            TransitStop(id: "A1", name: "Origin", latitude: 59.9000, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(120)),
            TransitStop(id: "A2", name: "Hub", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(420))
        ]
        let leg2Stops = [
            TransitStop(id: "B1", name: "Hub", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(600)),
            TransitStop(id: "B2", name: "Final", latitude: 59.9110, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(1200))
        ]
        let leg1 = TransitLeg(serviceJourneyId: "L1", startName: "Origin", destinationName: "Hub", mode: .metro, description: "1", expectedStartTime: leg1Stops[0].expectedArrivalTime, expectedEndTime: leg1Stops[1].expectedArrivalTime)
        let leg2 = TransitLeg(serviceJourneyId: "L2", startName: "Hub", destinationName: "Final", mode: .bus, description: "30", expectedStartTime: leg2Stops[0].expectedArrivalTime, expectedEndTime: leg2Stops[1].expectedArrivalTime)
        let trip = TransitTrip(expectedStartTime: now, expectedEndTime: leg2Stops[1].expectedArrivalTime, mainServiceJourneyId: "L1", description: "1", mode: .metro, destinationName: "Final", transitLegs: [leg1, leg2])
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [leg1Stops, leg2Stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9000, longitude: 10.7500),
            startName: "Origin",
            destinationCoordinate: CLLocationCoordinate2D(latitude: 59.9110, longitude: 10.7500),
            destinationName: "Goal",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        let transitSteps = journey.steps.compactMap { step -> PlannedTransitStep? in
            if case .transit(let t) = step { return t }
            return nil
        }
        XCTAssertEqual(transitSteps.count, 1)
        XCTAssertEqual(transitSteps[0].serviceJourneyId, "L1")
        
        guard case .walk(let finalWalk) = journey.steps.last else {
            return XCTFail("Expected final walk step")
        }
        XCTAssertEqual(finalWalk.kind, .truncateToDestination)
        XCTAssertTrue(finalWalk.isActiveTransfer)
    }
    
    func testPlannerFutureTripDoesNotSuggestHoursLongWalk() async {
        // 00:11 reference time, departure at 04:09 (nearly 4h later), arrival at 05:14, destination ~12 km away
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let departure = now.addingTimeInterval(4 * 3600 - 120)
        let arrival = departure.addingTimeInterval(65 * 60)
        
        let stops = [
            TransitStop(id: "Q1", name: "Start Station", latitude: 59.9000, longitude: 10.7500, expectedArrivalTime: departure.addingTimeInterval(300)),
            TransitStop(id: "Q2", name: "Mid Station", latitude: 59.9500, longitude: 10.7500, expectedArrivalTime: departure.addingTimeInterval(1800)),
            TransitStop(id: "Q3", name: "Dest Station", latitude: 60.0080, longitude: 10.7500, expectedArrivalTime: arrival)
        ]
        let leg = TransitLeg(
            serviceJourneyId: "SJ-MORNING",
            startName: "Start Station",
            destinationName: "Dest Station",
            mode: .rail,
            description: "RE11",
            expectedStartTime: stops[0].expectedArrivalTime,
            expectedEndTime: stops[2].expectedArrivalTime,
            startQuayId: "Q1",
            destinationQuayId: "Q3"
        )
        let trip = TransitTrip(
            expectedStartTime: departure,
            expectedEndTime: arrival,
            mainServiceJourneyId: "SJ-MORNING",
            description: "RE11",
            mode: .rail,
            destinationName: "Dest Station",
            transitLegs: [leg]
        )
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.8990, longitude: 10.7500),
            startName: "Hjem",
            destinationCoordinate: CLLocationCoordinate2D(latitude: 60.0080, longitude: 10.7500),
            destinationName: "Mål",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        let transitSteps = journey.steps.compactMap { step -> PlannedTransitStep? in
            if case .transit(let t) = step { return t }
            return nil
        }
        XCTAssertEqual(transitSteps.count, 1, "Should keep the morning transit leg instead of suggesting an overnight walk")
        XCTAssertEqual(journey.steps.first?.startTime, departure, "First walk should anchor to trip.expectedStartTime when > 30 min ahead")
    }
    
    func testPlannerMatchesStopsByQuayIdEvenWhenNamesDiffer() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let stops = [
            TransitStop(id: "Q0", name: "First", latitude: 59.9000, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(60)),
            TransitStop(id: "Q1", name: "Oslo S spor 12", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(300)),
            TransitStop(id: "Q2", name: "Nationaltheatret", latitude: 59.9150, longitude: 10.7350, expectedArrivalTime: now.addingTimeInterval(600)),
            TransitStop(id: "Q3", name: "Majorstuen U", latitude: 59.9290, longitude: 10.7150, expectedArrivalTime: now.addingTimeInterval(900)),
            TransitStop(id: "Q4", name: "Last", latitude: 59.9500, longitude: 10.7000, expectedArrivalTime: now.addingTimeInterval(1500))
        ]
        let leg = TransitLeg(
            serviceJourneyId: "SJ-QUAY",
            startName: "Jernbanetorget", // deliberately different from quay name
            destinationName: "Majorstuen", // deliberately different from quay name
            mode: .metro,
            description: "5",
            expectedStartTime: stops[1].expectedArrivalTime,
            expectedEndTime: stops[3].expectedArrivalTime,
            startQuayId: "Q1",
            destinationQuayId: "Q3"
        )
        let trip = TransitTrip(
            expectedStartTime: now,
            expectedEndTime: stops[3].expectedArrivalTime,
            mainServiceJourneyId: "SJ-QUAY",
            description: "5",
            mode: .metro,
            destinationName: "Majorstuen",
            transitLegs: [leg]
        )
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9100, longitude: 10.7500),
            startName: "Start",
            destinationCoordinate: nil,
            destinationName: "End",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        guard case .transit(let transitStep) = journey.steps.first(where: { if case .transit = $0 { return true }; return false }) else {
            return XCTFail("Expected transit step")
        }
        XCTAssertEqual(transitStep.originalBoardingStop.id, "Q1")
        XCTAssertEqual(transitStep.alightingStop.id, "Q3")
    }
    
    // MARK: - Next-leg Skip, Departure Deadline, PolylineDecoder
    
    func testPolylineDecoderDecodesEnturSampleAndSlices() {
        // Real Entur polyline returned for Tram 12 in Oslo
        let coords = PolylineDecoder.decode("etvlJ_lt`A??T?@?JAL?")
        XCTAssertGreaterThanOrEqual(coords.count, 2)
        // Oslo latitude ~59.92, longitude ~10.76
        XCTAssertEqual(coords[0].latitude, 59.92, accuracy: 0.05)
        XCTAssertEqual(coords[0].longitude, 10.76, accuracy: 0.05)
        
        // Invalid/empty strings never crash
        XCTAssertTrue(PolylineDecoder.decode("").isEmpty)
        XCTAssertTrue(PolylineDecoder.decode("!!!").isEmpty)
        
        // Slice anchors endpoints cleanly
        let line = [
            PlannedCoordinate(latitude: 59.910, longitude: 10.750),
            PlannedCoordinate(latitude: 59.912, longitude: 10.752),
            PlannedCoordinate(latitude: 59.915, longitude: 10.755),
            PlannedCoordinate(latitude: 59.920, longitude: 10.760)
        ]
        let start = PlannedCoordinate(latitude: 59.9121, longitude: 10.7521)
        let end = PlannedCoordinate(latitude: 59.9199, longitude: 10.7599)
        let sliced = PolylineDecoder.slice(line, from: start, to: end)
        XCTAssertEqual(sliced?.count, 3)
        XCTAssertEqual(sliced?.first, start)
        XCTAssertEqual(sliced?.last, end)
    }
    
    func testRouterUsesDepartureTimeAtHubStop() async throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let currentPos = CLLocation(latitude: 59.9100, longitude: 10.7500)
        // Stop 2 is ~450m away (~630m detour = ~450s walk).
        // Arrives at +400s (too tight vs arrival), departs at +520s (comfortable with 20s margin!).
        let stop1 = TransitStop(id: "S1", name: "Near", latitude: 59.9102, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(200))
        let stop2 = TransitStop(
            id: "S2",
            name: "Hub",
            latitude: 59.9140,
            longitude: 10.7500,
            expectedArrivalTime: now.addingTimeInterval(400),
            expectedDepartureTime: now.addingTimeInterval(520)
        )
        
        let optimal = try await ActiveRouter().calculateOptimalStop(
            currentPosition: currentPos,
            startTime: now,
            stops: [stop1, stop2],
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        XCTAssertEqual(optimal.id, "S2")
    }
    
    func testPlannerSkipsShortFirstLegToWalkDirectlyToNextLegDeparture() async {
        // Real Grünerløkka -> Majorstuen scenario:
        // Tram 12 leaves Olaf Ryes plass at 14:09 and arrives Storgata at 14:14 (can't beat tram to Storgata).
        // Metro 1 departs Jernbanetorget at 14:22 (18 min from now -> ~1.1 km walk takes ~13 min, EASILY catches Metro 1!).
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let tramStops = [
            TransitStop(id: "T1", name: "Olaf Ryes plass", latitude: 59.9225, longitude: 10.7590, expectedArrivalTime: now.addingTimeInterval(300)),
            TransitStop(id: "T2", name: "Storgata", latitude: 59.9135, longitude: 10.7520, expectedArrivalTime: now.addingTimeInterval(600))
        ]
        let metroStops = [
            TransitStop(id: "M1", name: "Jernbanetorget", latitude: 59.9115, longitude: 10.7505, expectedArrivalTime: now.addingTimeInterval(1080)),
            TransitStop(id: "M2", name: "Majorstuen", latitude: 59.9290, longitude: 10.7150, expectedArrivalTime: now.addingTimeInterval(1440))
        ]
        let leg1 = TransitLeg(
            serviceJourneyId: "TRAM12",
            startName: "Olaf Ryes plass",
            destinationName: "Storgata",
            mode: .tram,
            description: "12",
            expectedStartTime: tramStops[0].expectedArrivalTime,
            expectedEndTime: tramStops[1].expectedArrivalTime,
            startQuayId: "T1",
            destinationQuayId: "T2"
        )
        let leg2 = TransitLeg(
            serviceJourneyId: "METRO1",
            startName: "Jernbanetorget",
            destinationName: "Majorstuen",
            mode: .metro,
            description: "1",
            expectedStartTime: metroStops[0].expectedArrivalTime,
            expectedEndTime: metroStops[1].expectedArrivalTime,
            startQuayId: "M1",
            destinationQuayId: "M2"
        )
        let trip = TransitTrip(
            expectedStartTime: now.addingTimeInterval(250),
            expectedEndTime: metroStops[1].expectedArrivalTime,
            mainServiceJourneyId: "TRAM12",
            description: "12",
            mode: .tram,
            destinationName: "Majorstuen",
            transitLegs: [leg1, leg2],
            walkDurationSeconds: 500,
            waitingSeconds: 300
        )
        
        // Use exact walking distance 1100 m from Grünerløkka to Jernbanetorget (~785s = 13 min)
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [tramStops, metroStops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9225, longitude: 10.7590),
            startName: "Grünerløkka",
            destinationCoordinate: CLLocationCoordinate2D(latitude: 59.9290, longitude: 10.7150),
            destinationName: "Majorstuen",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20,
            preciseWalkDistanceProvider: { start, end in
                let d = CLLocation(latitude: start.latitude, longitude: start.longitude)
                    .distance(from: CLLocation(latitude: end.latitude, longitude: end.longitude))
                return d * 1.1
            }
        )
        
        let transitSteps = journey.steps.compactMap { step -> PlannedTransitStep? in
            if case .transit(let t) = step { return t }
            return nil
        }
        XCTAssertEqual(transitSteps.count, 1, "Should skip Tram 12 and take only Metro 1")
        XCTAssertEqual(transitSteps[0].serviceJourneyId, "METRO1")
        XCTAssertEqual(transitSteps[0].boardingStop.id, "M1")
        XCTAssertEqual(journey.comparison?.skippedLegDescriptions, ["Trikk 12"])
        XCTAssertTrue(journey.comparison?.hasImprovement ?? false)
    }
    
    func testDirectTripComparisonReportsBaselineWaitAndSavedWait() async {
        // Direct bus departs in 12 minutes from S1 (0m away).
        // User walks to S3 (~334m straight -> ~468m detour -> ~334s = 5.6 min walk), bus arrives at S3 in 14 min (+840s).
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let stops = [
            TransitStop(id: "S1", name: "Start", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(720)),
            TransitStop(id: "S2", name: "Mid", latitude: 59.9115, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(780)),
            TransitStop(id: "S3", name: "Ahead", latitude: 59.9130, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(840)),
            TransitStop(id: "S4", name: "End", latitude: 59.9200, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(1200))
        ]
        let leg = TransitLeg(
            serviceJourneyId: "BUS37",
            startName: "Start",
            destinationName: "End",
            mode: .bus,
            description: "37",
            expectedStartTime: stops[0].expectedArrivalTime,
            expectedEndTime: stops[3].expectedArrivalTime,
            startQuayId: "S1",
            destinationQuayId: "S4"
        )
        let trip = TransitTrip(
            expectedStartTime: stops[0].expectedArrivalTime,
            expectedEndTime: stops[3].expectedArrivalTime,
            mainServiceJourneyId: "BUS37",
            description: "37",
            mode: .bus,
            destinationName: "End",
            transitLegs: [leg],
            walkDurationSeconds: 60,
            waitingSeconds: 0
        )
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9100, longitude: 10.7500),
            startName: "Start",
            destinationCoordinate: nil,
            destinationName: "End",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        guard let comp = journey.comparison else {
            return XCTFail("Expected comparison")
        }
        XCTAssertEqual(comp.baselineWaitMinutes, 12, "Direct trip waiting 12 min before departure must NOT report 0 min wait")
        XCTAssertGreaterThan(comp.savedWaitMinutes, 0)
        XCTAssertGreaterThan(comp.activeWalkMinutes, comp.baselineWalkMinutes)
        XCTAssertEqual(comp.skippedStopsCount, 2)
    }
    
    func testTruncatedTripComparisonCountsTruncatedWalkAndArrivalSavings() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let leg1Stops = [
            TransitStop(id: "A1", name: "Origin", latitude: 59.9000, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(120)),
            TransitStop(id: "A2", name: "Hub", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(420))
        ]
        let leg2Stops = [
            TransitStop(id: "B1", name: "Hub", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(720)),
            TransitStop(id: "B2", name: "Final", latitude: 59.9125, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(1200))
        ]
        let leg1 = TransitLeg(serviceJourneyId: "L1", startName: "Origin", destinationName: "Hub", mode: .metro, description: "1", expectedStartTime: leg1Stops[0].expectedArrivalTime, expectedEndTime: leg1Stops[1].expectedArrivalTime, startQuayId: "A1", destinationQuayId: "A2")
        let leg2 = TransitLeg(serviceJourneyId: "L2", startName: "Hub", destinationName: "Final", mode: .bus, description: "30", expectedStartTime: leg2Stops[0].expectedArrivalTime, expectedEndTime: leg2Stops[1].expectedArrivalTime, startQuayId: "B1", destinationQuayId: "B2")
        let trip = TransitTrip(
            expectedStartTime: now.addingTimeInterval(120),
            expectedEndTime: now.addingTimeInterval(1200),
            mainServiceJourneyId: "L1",
            description: "1",
            mode: .metro,
            destinationName: "Final",
            transitLegs: [leg1, leg2],
            walkDurationSeconds: 60,
            waitingSeconds: 300
        )
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [leg1Stops, leg2Stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9000, longitude: 10.7500),
            startName: "Origin",
            destinationCoordinate: CLLocationCoordinate2D(latitude: 59.9125, longitude: 10.7500),
            destinationName: "Goal",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        guard let comp = journey.comparison else {
            return XCTFail("Expected comparison")
        }
        XCTAssertGreaterThan(comp.activeWalkMinutes, 0, "Truncated walk must be included in activeWalkMinutes")
        XCTAssertGreaterThan(comp.savedArrivalMinutes, 0, "Should record earlier arrival when walking beats leg 2")
    }
    
    func testPlannerSkipsLegZeroToBoardLaterStopOnLegOne() async {
        // Bislett -> Majorstuen (leg 0: Bus 21), then Metro 5 from Majorstuen -> Nationaltheatret -> Stortinget.
        // User cannot reach Majorstuen (M1) before departure, OR beats leg 0's end time,
        // BUT can walk straight to Nationaltheatret (M2) and catch the exact same Metro 5!
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let busStops = [
            TransitStop(id: "B1", name: "Bislett", latitude: 59.9240, longitude: 10.7330, expectedArrivalTime: now.addingTimeInterval(240)),
            TransitStop(id: "B2", name: "Majorstuen", latitude: 59.9290, longitude: 10.7150, expectedArrivalTime: now.addingTimeInterval(480))
        ]
        let metroStops = [
            TransitStop(id: "M1", name: "Majorstuen", latitude: 59.9290, longitude: 10.7150, expectedArrivalTime: now.addingTimeInterval(500)),
            TransitStop(id: "M2", name: "Nationaltheatret", latitude: 59.9150, longitude: 10.7350, expectedArrivalTime: now.addingTimeInterval(900)),
            TransitStop(id: "M3", name: "Stortinget", latitude: 59.9130, longitude: 10.7420, expectedArrivalTime: now.addingTimeInterval(1100))
        ]
        let leg0 = TransitLeg(
            serviceJourneyId: "BUS21",
            startName: "Bislett",
            destinationName: "Majorstuen",
            mode: .bus,
            description: "21",
            expectedStartTime: busStops[0].expectedArrivalTime,
            expectedEndTime: busStops[1].expectedArrivalTime,
            startQuayId: "B1",
            destinationQuayId: "B2"
        )
        let leg1 = TransitLeg(
            serviceJourneyId: "METRO5",
            startName: "Majorstuen",
            destinationName: "Stortinget",
            mode: .metro,
            description: "5",
            expectedStartTime: metroStops[0].expectedArrivalTime,
            expectedEndTime: metroStops[2].expectedArrivalTime,
            startQuayId: "M1",
            destinationQuayId: "M3"
        )
        let trip = TransitTrip(
            expectedStartTime: busStops[0].expectedArrivalTime,
            expectedEndTime: metroStops[2].expectedArrivalTime,
            mainServiceJourneyId: "BUS21",
            description: "21",
            mode: .bus,
            destinationName: "Stortinget",
            transitLegs: [leg0, leg1],
            walkDurationSeconds: 120,
            waitingSeconds: 120
        )
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [busStops, metroStops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9240, longitude: 10.7330),
            startName: "Bislett",
            destinationCoordinate: CLLocationCoordinate2D(latitude: 59.9130, longitude: 10.7420),
            destinationName: "Stortinget",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20,
            preciseWalkDistanceProvider: { start, end in
                // Make Majorstuen unreachable (2000m), but Nationaltheatret easily reachable (1000m).
                if abs(end.latitude - 59.9290) < 0.001 && abs(end.longitude - 10.7150) < 0.001 {
                    return 2000
                }
                if abs(end.latitude - 59.9150) < 0.001 && abs(end.longitude - 10.7350) < 0.001 {
                    return 1000
                }
                let d = CLLocation(latitude: start.latitude, longitude: start.longitude)
                    .distance(from: CLLocation(latitude: end.latitude, longitude: end.longitude))
                return d * 1.2
            }
        )
        
        let transitSteps = journey.steps.compactMap { step -> PlannedTransitStep? in
            if case .transit(let t) = step { return t }
            return nil
        }
        XCTAssertEqual(transitSteps.count, 1)
        XCTAssertEqual(transitSteps[0].serviceJourneyId, "METRO5")
        XCTAssertEqual(transitSteps[0].boardingStop.id, "M2", "Should skip Bus 21 and board Metro 5 at Nationaltheatret")
        XCTAssertEqual(journey.comparison?.skippedLegDescriptions, ["Buss 21"])
    }
    
    func testPolylineSliceFromBoardingPreservesLoopRouteWhenOriginalBoarding() {
        let start = PlannedCoordinate(latitude: 59.9200, longitude: 10.7500)
        let loop = [
            start,
            PlannedCoordinate(latitude: 59.9250, longitude: 10.7600),
            PlannedCoordinate(latitude: 59.9300, longitude: 10.7500),
            PlannedCoordinate(latitude: 59.9250, longitude: 10.7400),
            PlannedCoordinate(latitude: 59.9201, longitude: 10.7501)
        ]
        let end = loop[loop.count - 1]
        
        let full = PolylineDecoder.sliceFromBoarding(
            loop,
            boarding: start,
            alighting: end,
            isOriginalBoarding: true
        )
        XCTAssertEqual(full?.count, 5, "Original boarding must preserve full loop geometry")
        
        let mid = PlannedCoordinate(latitude: 59.9301, longitude: 10.7501)
        let trimmed = PolylineDecoder.sliceFromBoarding(
            loop,
            boarding: mid,
            alighting: end,
            isOriginalBoarding: false
        )
        XCTAssertEqual(trimmed?.count, 3)
        XCTAssertEqual(trimmed?.first, mid)
        XCTAssertEqual(trimmed?.last, end)
    }
    
    func testPlannerMarksAlreadyDepartedStopAsAlreadyDeparted() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let stops = [
            TransitStop(id: "S1", name: "OldStart", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(-120)),
            TransitStop(id: "S2", name: "OldEnd", latitude: 59.9200, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(300))
        ]
        let leg = TransitLeg(serviceJourneyId: "PAST1", startName: "OldStart", destinationName: "OldEnd", mode: .bus, description: "31", expectedStartTime: stops[0].expectedArrivalTime, expectedEndTime: stops[1].expectedArrivalTime, startQuayId: "S1", destinationQuayId: "S2")
        let trip = TransitTrip(expectedStartTime: stops[0].expectedArrivalTime, expectedEndTime: stops[1].expectedArrivalTime, mainServiceJourneyId: "PAST1", description: "31", mode: .bus, destinationName: "OldEnd", transitLegs: [leg])
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9100, longitude: 10.7500),
            startName: "Start",
            destinationCoordinate: nil,
            destinationName: "End",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        guard case .transit(let transitStep) = journey.steps.first(where: { if case .transit = $0 { return true }; return false }) else {
            return XCTFail("Expected transit step")
        }
        XCTAssertTrue(transitStep.isAlreadyDeparted)
    }
    
    func testPlannerLoopRouteDisambiguatesDuplicateQuayByCallKey() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        // Same quay id "LOOP-Q" visited twice: at +200s and +700s.
        let stops = [
            TransitStop(id: "S0", name: "Start", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(100)),
            TransitStop(id: "LOOP-Q", name: "LoopStop", latitude: 59.9105, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(200)),
            TransitStop(id: "FAR", name: "FarAway", latitude: 59.9500, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(450)),
            TransitStop(id: "LOOP-Q", name: "LoopStop", latitude: 59.9105, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(700)),
            TransitStop(id: "END", name: "End", latitude: 59.9200, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(900))
        ]
        let leg = TransitLeg(serviceJourneyId: "loop-sj", startName: "Start", destinationName: "End", mode: .tram, description: "12", expectedStartTime: stops[0].expectedArrivalTime, expectedEndTime: stops[4].expectedArrivalTime)
        let trip = TransitTrip(expectedStartTime: now, expectedEndTime: stops[4].expectedArrivalTime, mainServiceJourneyId: "loop-sj", description: "12", mode: .tram, destinationName: "End", transitLegs: [leg])
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9105, longitude: 10.7500),
            startName: "Start",
            destinationCoordinate: nil,
            destinationName: "End",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20
        )
        
        guard case .transit(let transitStep) = journey.steps.first(where: { if case .transit = $0 { return true }; return false }) else {
            return XCTFail("Expected transit step")
        }
        XCTAssertEqual(transitStep.boardingStop.callKey, stops[3].callKey, "Must pick the second visit by callKey")
        XCTAssertEqual(transitStep.skippedStopsCount, 3)
        XCTAssertEqual(transitStep.stops.count, 2)
    }
    
    func testPlannerTruncationRespectsPreciseWalkDistance() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let leg1Stops = [
            TransitStop(id: "A1", name: "Origin", latitude: 59.9000, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(60)),
            TransitStop(id: "A2", name: "Hub", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(300))
        ]
        let leg2Stops = [
            TransitStop(id: "B1", name: "Hub", latitude: 59.9100, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(600)),
            TransitStop(id: "B2", name: "Final", latitude: 59.9120, longitude: 10.7500, expectedArrivalTime: now.addingTimeInterval(900))
        ]
        let leg1 = TransitLeg(serviceJourneyId: "L1", startName: "Origin", destinationName: "Hub", mode: .metro, description: "1", expectedStartTime: leg1Stops[0].expectedArrivalTime, expectedEndTime: leg1Stops[1].expectedArrivalTime)
        let leg2 = TransitLeg(serviceJourneyId: "L2", startName: "Hub", destinationName: "Final", mode: .bus, description: "30", expectedStartTime: leg2Stops[0].expectedArrivalTime, expectedEndTime: leg2Stops[1].expectedArrivalTime)
        // Trip ends at +900s. After leg1 (at +300s), user has 600s to walk (max ~840m at 1.4 m/s).
        // Air distance from Hub to Goal (~222m) passes lower bound.
        let trip = TransitTrip(expectedStartTime: now, expectedEndTime: leg2Stops[1].expectedArrivalTime, mainServiceJourneyId: "L1", description: "1", mode: .metro, destinationName: "Final", transitLegs: [leg1, leg2])
        let dest = CLLocationCoordinate2D(latitude: 59.9120, longitude: 10.7500)
        
        // 1. Precise distance too long (2000m = 1428s > 600s) -> truncation REJECTED, leg2 kept.
        let rejected = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [leg1Stops, leg2Stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9000, longitude: 10.7500),
            startName: "Origin",
            destinationCoordinate: dest,
            destinationName: "Goal",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20,
            preciseWalkDistanceProvider: { from, to in
                // Huge detour to destination, normal distance otherwise
                if abs(to.latitude - dest.latitude) < 0.0001 {
                    return 2000
                }
                return CLLocation(latitude: from.latitude, longitude: from.longitude)
                    .distance(from: CLLocation(latitude: to.latitude, longitude: to.longitude))
            }
        )
        let rejectedTransits = rejected.steps.compactMap { step -> PlannedTransitStep? in
            if case .transit(let t) = step { return t }
            return nil
        }
        XCTAssertEqual(rejectedTransits.count, 2)
        XCTAssertEqual(rejectedTransits[1].transferStationName, "Hub")
        
        // 2. Precise distance short (400m = 285s <= 600s) -> truncation ACCEPTED.
        let accepted = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [leg1Stops, leg2Stops],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9000, longitude: 10.7500),
            startName: "Origin",
            destinationCoordinate: dest,
            destinationName: "Goal",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20,
            preciseWalkDistanceProvider: { _, to in
                if abs(to.latitude - dest.latitude) < 0.0001 {
                    return 400
                }
                return 0
            }
        )
        let acceptedTransits = accepted.steps.compactMap { step -> PlannedTransitStep? in
            if case .transit(let t) = step { return t }
            return nil
        }
        XCTAssertEqual(acceptedTransits.count, 1)
        guard case .walk(let walk) = accepted.steps.last else {
            return XCTFail("Expected truncate walk")
        }
        XCTAssertEqual(walk.kind, .truncateToDestination)
        XCTAssertEqual(walk.distanceMeters, 400)
        XCTAssertTrue(walk.isPrecise)
    }
    
    func testPlannerHandlesPureWalkOnlyTrip() async {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let trip = TransitTrip(
            expectedStartTime: now,
            expectedEndTime: now.addingTimeInterval(600),
            mainServiceJourneyId: "walk-only",
            description: "Gå hele veien",
            mode: .foot,
            destinationName: "Goal",
            transitLegs: [],
            walkDistanceMeters: 800
        )
        
        let journey = await ActiveJourneyPlanner().plan(
            trip: trip,
            stopsByLeg: [],
            startCoordinate: CLLocationCoordinate2D(latitude: 59.9100, longitude: 10.7500),
            startName: "Start",
            destinationCoordinate: CLLocationCoordinate2D(latitude: 59.9150, longitude: 10.7500),
            destinationName: "Goal",
            startTime: now,
            walkingSpeed: 1.4,
            safetyMargin: 20,
            preciseWalkDistanceProvider: { _, _ in 800 }
        )
        
        XCTAssertEqual(journey.steps.count, 1)
        guard case .walk(let walk) = journey.steps[0] else {
            return XCTFail("Expected walk step")
        }
        XCTAssertEqual(walk.kind, .walkEntireJourney)
        XCTAssertEqual(walk.distanceMeters, 800)
        XCTAssertTrue(walk.isPrecise)
        XCTAssertTrue(journey.transitPolylines.isEmpty)
        XCTAssertNil(journey.finalAlightingStop)
    }
}
