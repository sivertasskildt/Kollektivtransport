import Foundation
import MapKit
import CoreLocation

@MainActor
final class PlaceSearchService: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var suggestions: [MKLocalSearchCompletion] = []
    @Published var isSearching = false
    @Published var errorMessage: String?

    private static let osloCenter = CLLocationCoordinate2D(latitude: 59.9139, longitude: 10.7522)

    private let completer = MKLocalSearchCompleter()
    private var activeSearch: MKLocalSearch?

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest, .query]
    }

    func updateQuery(_ query: String, near location: CLLocation?) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clear()
            return
        }

        completer.region = searchRegion(near: location)
        isSearching = true
        errorMessage = nil
        completer.queryFragment = trimmed
    }

    func resolve(_ completion: MKLocalSearchCompletion) async -> MKMapItem? {
        activeSearch?.cancel()
        let request = MKLocalSearch.Request(completion: completion)
        let search = MKLocalSearch(request: request)
        activeSearch = search
        errorMessage = nil

        do {
            let response = try await search.start()
            if activeSearch === search {
                activeSearch = nil
            }
            guard !Task.isCancelled else { return nil }
            return response.mapItems.first
        } catch {
            if activeSearch === search {
                activeSearch = nil
            }
            if Self.isBenignCancellation(error) || Task.isCancelled {
                return nil
            }
            errorMessage = L10n.TripPlanner.searchError
            return nil
        }
    }

    func searchImmediate(query: String, near location: CLLocation?) async -> MKMapItem? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        activeSearch?.cancel()
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        request.region = searchRegion(near: location)

        let search = MKLocalSearch(request: request)
        activeSearch = search
        errorMessage = nil

        do {
            let response = try await search.start()
            if activeSearch === search {
                activeSearch = nil
            }
            guard !Task.isCancelled else { return nil }

            let norwegianItems = response.mapItems.filter { item in
                let placemark = item.placemark
                let countryCode = placemark.countryCode?.uppercased()
                let country = placemark.country
                return countryCode == "NO" || country == "Norway" || country == "Norge" || countryCode == nil
            }

            if let location {
                return norwegianItems.min { lhs, rhs in
                    let lhsDistance = lhs.placemark.location?.distance(from: location) ?? .greatestFiniteMagnitude
                    let rhsDistance = rhs.placemark.location?.distance(from: location) ?? .greatestFiniteMagnitude
                    return lhsDistance < rhsDistance
                }
            }
            return norwegianItems.first
        } catch {
            if activeSearch === search {
                activeSearch = nil
            }
            if Self.isBenignCancellation(error) || Task.isCancelled {
                return nil
            }
            errorMessage = L10n.TripPlanner.searchError
            return nil
        }
    }

    func clear() {
        activeSearch?.cancel()
        activeSearch = nil
        suggestions = []
        isSearching = false
        errorMessage = nil
        completer.queryFragment = ""
    }

    // MARK: - MKLocalSearchCompleterDelegate

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = completer.results
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard !self.completer.queryFragment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.suggestions = []
                self.isSearching = false
                return
            }
            self.suggestions = Self.prioritizeNorwegianSuggestions(results)
            self.isSearching = false
            self.errorMessage = nil
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isSearching = false

            let queryEmpty = self.completer.queryFragment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if queryEmpty {
                self.suggestions = []
                self.errorMessage = nil
                return
            }

            if Self.isBenignCancellation(error) {
                return
            }

            if let mkError = error as? MKError, mkError.code == .placemarkNotFound {
                self.suggestions = []
                self.errorMessage = nil
                return
            }

            self.errorMessage = L10n.TripPlanner.searchError
        }
    }

    // MARK: - Helpers

    private func searchRegion(near location: CLLocation?) -> MKCoordinateRegion {
        if let location {
            return MKCoordinateRegion(
                center: location.coordinate,
                latitudinalMeters: 50_000,
                longitudinalMeters: 50_000
            )
        }
        return MKCoordinateRegion(
            center: Self.osloCenter,
            latitudinalMeters: 300_000,
            longitudinalMeters: 300_000
        )
    }

    private static func isBenignCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return true
        }
        if let mkError = error as? MKError, mkError.code == .loadingThrottled {
            return true
        }
        return false
    }

    /// Sorterer norske forslag (og forslag uten tydelig utenlandsk land-suffiks) først,
    /// slik at topp 5 i autocomplete prioriterer treff i Norge.
    private static func prioritizeNorwegianSuggestions(_ results: [MKLocalSearchCompletion]) -> [MKLocalSearchCompletion] {
        let foreignMarkers = [
            "sverige", "sweden", "danmark", "denmark", "finland",
            "tyskland", "germany", "storbritannia", "united kingdom", "usa", "united states",
            "frankrike", "france", "spania", "spain", "italia", "italy", "polen", "poland",
            "nederland", "netherlands"
        ]

        func rank(_ completion: MKLocalSearchCompletion) -> Int {
            let subtitle = completion.subtitle.lowercased()
            if subtitle.contains("norge") || subtitle.contains("norway") {
                return 0
            }
            if foreignMarkers.contains(where: { subtitle.hasSuffix($0) || subtitle.contains(", \($0)") }) {
                return 2
            }
            return 1
        }

        return results.enumerated()
            .sorted { lhs, rhs in
                let lhsRank = rank(lhs.element)
                let rhsRank = rank(rhs.element)
                return lhsRank == rhsRank ? lhs.offset < rhs.offset : lhsRank < rhsRank
            }
            .map(\.element)
    }
}
