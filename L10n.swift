import Foundation

/// Centralized string constants for the app.
/// Prepares for future localization via String(localized:) or .strings files.
enum L10n {
    // MARK: - Formatting
    static func formatDistance(meters: Double) -> String {
        if meters >= 1000 {
            let km = String(format: "%.1f", meters / 1000.0).replacingOccurrences(of: ".", with: ",")
            return "\(km) km"
        }
        return "\(Int(round(meters))) m"
    }

    // MARK: - Onboarding
    enum Onboarding {
        static let welcomeTitle = String(localized: "Velkommen til\nAktivOvergang")
        static let welcomeSubtitle = String(localized: "Kollektiv-appen som hjelper deg å nå målet raskest mulig, samtidig som du får gått mest mulig.")
        static let walkingSpeedQuestion = String(localized: "Hvor raskt går du?")
        static let walkingSpeedExplanation = String(localized: "Dette brukes til å beregne hvor langt du rekker å gå før bussen kommer.")
        static let getStarted = String(localized: "Kom i gang")
        static let speedSlow = String(localized: "Rolig")
        static let speedNormal = String(localized: "Normal")
        static let speedFast = String(localized: "Rask")
        static let speedSlowDetail = String(localized: "3,6 km/t · 1,0 m/s")
        static let speedNormalDetail = String(localized: "5,0 km/t · 1,4 m/s")
        static let speedFastDetail = String(localized: "6,5 km/t · 1,8 m/s")
    }

    // MARK: - Trip Planner
    enum TripPlanner {
        static let appTitle = String(localized: "AktivOvergang")
        static let fromPrefix = String(localized: "Fra:")
        static let myLocation = String(localized: "Min posisjon")
        static let fromMyLocation = String(localized: "Fra: Min posisjon")
        static let whereToPlaceholder = String(localized: "Hvor vil du reise?")
        static let selectedPlace = String(localized: "Valgt sted")
        static let fetchingAddress = String(localized: "Henter adresse...")
        static let mapPosition = String(localized: "Kartposisjon")
        static let searching = String(localized: "Søker i Entur...")
        static let selectDeparture = String(localized: "Velg avgang for Aktiv Overgang:")
        static let direct = String(localized: "Direkte")
        static func transfers(_ count: Int) -> String {
            count == 1 ? String(localized: "1 bytte") : String(localized: "\(count) bytter")
        }
        static func showRoutes(to destination: String, count: Int) -> String {
            if count > 0 {
                let routeWord = count == 1 ? "rute" : "ruter"
                return String(localized: "Vis \(count) \(routeWord) til \(destination)")
            }
            return String(localized: "Vis ruter til \(destination)")
        }
        static let noRoutes = String(localized: "Fant ingen ruter.")
        static let alreadyAtDestination = String(localized: "Du er allerede ved destinasjonen.")
        static let tomorrowPrefix = String(localized: "I morgen")
        static let outsideNorway = String(localized: "AktivOvergang dekker kun Norge. Velg et startsted i Norge (f.eks. Jernbanetorget, Oslo) for å søke ruter.")
        static let missingDestination = String(localized: "Mangler destinasjon.")
        static let missingStartLocation = String(localized: "Mangler startposisjon.")
        static let locationDeniedTitle = String(localized: "Lokasjon er avslått")
        static let locationDeniedMessage = String(localized: "Slå på lokasjon i Innstillinger eller velg et startsted manuelt.")
        static let openSettings = String(localized: "Åpne Innstillinger")
        static let unknownPlace = String(localized: "Ukjent sted")
        static let searchError = String(localized: "Klarte ikke å søke opp stedet.")
        static let walkEntireWay = String(localized: "Gå hele veien")
        static func durationMinutes(_ minutes: Int) -> String {
            String(localized: "\(minutes) min")
        }
        static func walkAndWaitMeta(walkMinutes: Int?, waitMinutes: Int?) -> String? {
            var parts: [String] = []
            if let walkMinutes, walkMinutes > 0 {
                parts.append(String(localized: "\(walkMinutes) min gange"))
            }
            if let waitMinutes, waitMinutes > 0 {
                parts.append(String(localized: "\(waitMinutes) min venting"))
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        static let swapLocations = String(localized: "Bytt start og mål")
        static let refresh = String(localized: "Oppdater")
        static let cancelSearch = String(localized: "Avbryt")
        static let backToRoutes = String(localized: "Ruter")
        static let previewingRoute = String(localized: "Forhåndsvisning")
        static func departsIn(_ minutes: Int) -> String {
            minutes <= 0 ? String(localized: "Gå nå") : String(localized: "Om \(minutes) min")
        }
        static func arrivesAt(_ time: String) -> String {
            String(localized: "Fremme \(time)")
        }
    }

    // MARK: - Map & Itinerary
    enum Map {
        static let calculatingRoute = String(localized: "Beregner rute...")
        static let destination = String(localized: "Destinasjon")
        static let activeTransfer = String(localized: "Aktiv Overgang")
        static let walkHere = String(localized: "Gå hit")
        static let walkHereActiveTransfer = String(localized: "Gå hit (Aktiv Overgang)")
        static let transferHere = String(localized: "Bytt her")
        static let itinerary = String(localized: "Reiseplan")
        static let showItinerary = String(localized: "Reiseplan")
        static let noItinerary = String(localized: "Ingen reiseplan")
        static let couldNotLoad = String(localized: "Kunne ikke laste inn ruten.")
        static let walkToDestination = String(localized: "Gå til destinasjonen")
        static let walkEntireJourney = String(localized: "Gå hele veien")
        static let retry = String(localized: "Prøv igjen")
        static func totalMinutes(_ minutes: Int) -> String {
            String(localized: "\(minutes) min totalt")
        }
        static func transferAt(_ station: String) -> String {
            String(localized: "Bytt på \(station)")
        }
        static func activeTransferSummary(waitMinutes: Int, skippedStops: Int, stopName: String) -> String {
            if skippedStops > 0 {
                return String(localized: "\(waitMinutes) min ventetid omgjort til gange · hopper over \(skippedStops) stopp til \(stopName)")
            }
            return String(localized: "\(waitMinutes) min ventetid omgjort til gange til \(stopName)")
        }
        static func waitTimeApprox(_ minutes: Int) -> String {
            String(localized: "Ca. \(minutes) min ventetid")
        }
        static func walkDistanceAndTime(meters: Int, minutes: Int) -> String {
            let formatted = L10n.formatDistance(meters: Double(meters))
            return String(localized: "\(formatted), ca. \(minutes) min")
        }
        static func savedWaitBadge(_ minutes: Int) -> String {
            String(localized: "\(minutes) min mindre venting")
        }
        static func skippedStopsBadge(_ count: Int, savedMinutes: Int?) -> String {
            let stopsText = count == 1 ? "1 stopp forbi" : "\(count) stopp forbi"
            if let savedMinutes, savedMinutes > 0 {
                return String(localized: "\(stopsText) · \(savedMinutes) min spart")
            }
            return String(localized: "\(stopsText)")
        }
        static let tightMarginWarning = String(localized: "Rekker ikke marginen — gå direkte til stoppet.")
        static let alreadyDepartedWarning = String(localized: "Denne avgangen har allerede kjørt — trykk oppdater eller velg en ny avgang.")
        static let departedBadge = String(localized: "Avgått")
        static func actionWalkTo(minutes: Int, stopName: String) -> String {
            String(localized: "Gå \(minutes) min til \(stopName)")
        }
        static func actionWalkEntire(minutes: Int) -> String {
            String(localized: "Gå hele veien (\(minutes) min)")
        }
        static func actionSkipAndWalk(legs: [String], stopName: String) -> String {
            String(localized: "Hopp over \(legs.joined(separator: ", ")) · Gå til \(stopName)")
        }
        static func earlierArrivalBadge(_ minutes: Int) -> String {
            String(localized: "\(minutes) min tidligere fremme")
        }
        static let comparisonTitleActive = String(localized: "Aktiv Overgang anbefalt")
        static let comparisonTitleOptimal = String(localized: "Allerede optimal rute")
        static func skippedLegsLabel(_ legs: [String]) -> String {
            String(localized: "Hopp over linje \(legs.joined(separator: ", "))")
        }
        static func comparisonStats(baselineWalk: Int, baselineWait: Int, activeWalk: Int, activeWait: Int) -> String {
            String(localized: "Vanlig: \(baselineWalk) min gange · \(baselineWait) min venting\nAktiv: \(activeWalk) min gange · \(activeWait) min venting")
        }
        static func departsInMinutes(_ minutes: Int) -> String {
            if minutes <= 0 {
                return String(localized: "Går nå")
            }
            return String(localized: "Avgang om \(minutes) min")
        }
        static let fitWalk = String(localized: "Vis gåtur")
        static let fitRoute = String(localized: "Vis hele")
        static let refreshRoute = String(localized: "Oppdater rute")
    }

    // MARK: - Settings
    enum Settings {
        static let title = String(localized: "Innstillinger")
        static let walkingSpeed = String(localized: "Gå-hastighet")
        static let walkingSpeedQuestion = String(localized: "Hvor raskt går du?")
        static let safetyMargin = String(localized: "Sikkerhetsmargin")
        static let timeBeforeDeparture = String(localized: "Tid før avgang")
        static let favorites = String(localized: "Favoritter")
        static let noSavedFavorites = String(localized: "Ingen lagrede favoritter.")
        static let done = String(localized: "Ferdig")
        static let speedSlowOption = String(localized: "Rolig (3,6 km/t)")
        static let speedNormalOption = String(localized: "Normal (5,0 km/t)")
        static let speedFastOption = String(localized: "Rask (6,5 km/t)")
        static let safetyMarginFooter = String(localized: "Ekstra buffer før avgang så du slipper å løpe til bussen.")
        static let margin0 = String(localized: "0 sek (Ingen margin)")
        static let margin20 = String(localized: "20 sekunder (Aktiv)")
        static let margin45 = String(localized: "45 sekunder")
        static let margin60 = String(localized: "1 minutt")
        static let margin120 = String(localized: "2 minutter")
        static let about = String(localized: "Om AktivOvergang")
        static let version = String(localized: "Versjon")
        static let enturAttribution = String(localized: "Rutedata levert av Entur (NLOD 2.0)")
        static let privacyTitle = String(localized: "Personvern")
        static let privacyClose = String(localized: "Lukk")
        static let privacyBody = String(localized: "AktivOvergang bruker posisjonen din kun når du søker etter kollektivruter eller beregner gangvei. Koordinatene sendes til Entur for ruteforslag og til Apple Maps for gangruter og adressesøk, og knyttes ikke til deg som person.\n\nInnstillinger (ganghastighet og sikkerhetsmargin) og lagrede favorittsteder lagres kun lokalt på enheten din.\n\nAppen inneholder ingen brukerkonto, reklame, sporing eller tredjepartsanalyse.")
    }

    // MARK: - Favorites
    enum Favorites {
        static let saveTitle = String(localized: "Lagre favoritt")
        static let editTitle = String(localized: "Rediger favoritt")
        static let placeSection = String(localized: "Sted")
        static let namePlaceholder = String(localized: "Navn på favoritt")
        static let categorySection = String(localized: "Kategori")
        static let changeLocationSection = String(localized: "Endre lokasjon")
        static let changeLocationFooter = String(localized: "Søk for å oppdatere posisjonen til favoritten.")
        static let searchAddressPlaceholder = String(localized: "Søk etter ny adresse/sted")
        static let locationUpdatedHint = String(localized: "Lokasjon er oppdatert! Husk å lagre.")
        static let cancel = String(localized: "Avbryt")
        static let save = String(localized: "Lagre")
    }

    // MARK: - Errors
    enum Errors {
        static func fetchError(_ detail: String) -> String {
            String(localized: "Feil ved henting: \(detail)")
        }
        static func activeTransitError(_ detail: String) -> String {
            String(localized: "Feil med Aktiv Overgang: \(detail)")
        }
        static func unexpectedError(_ detail: String) -> String {
            String(localized: "En uventet feil oppstod: \(detail)")
        }
    }

    // MARK: - Accessibility
    enum A11y {
        static let settings = String(localized: "Innstillinger")
        static let retrySearch = String(localized: "Prøv søket på nytt")
        static let retryRoute = String(localized: "Prøv å laste ruten på nytt")
        static let loadingItinerary = String(localized: "Laster reiseplan")
        static let saveFavorite = String(localized: "Lagre som favoritt")
        static func walkAndWaitMeta(walkMinutes: Int?, waitMinutes: Int?) -> String? {
            var parts: [String] = []
            if let walkMinutes, walkMinutes > 0 {
                parts.append(String(localized: "\(walkMinutes) min gange"))
            }
            if let waitMinutes, waitMinutes > 0 {
                parts.append(String(localized: "\(waitMinutes) min venting"))
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        static let swapLocations = String(localized: "Bytt start og mål")
        static let refreshRoute = String(localized: "Oppdater rute")
        static let toggleCameraFit = String(localized: "Bytt kartutsnitt")
        static func stopLabel(_ name: String) -> String {
            String(localized: "Stopp: \(name)")
        }
        static func transferAt(_ name: String) -> String {
            String(localized: "Bytt transport ved \(name)")
        }
        static func walkTo(_ name: String) -> String {
            String(localized: "Gå til \(name)")
        }
        static func walkToActive(_ name: String) -> String {
            String(localized: "Gå til \(name) for aktiv overgang")
        }
    }
}
