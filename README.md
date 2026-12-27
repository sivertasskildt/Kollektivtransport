# AktivOvergang (Active Transit)

**Slutt å vente. Begynn å gå.** 

AktivOvergang is a modern iOS journey planner for Norway that flips the traditional public transport model on its head. Instead of standing at a bus stop waiting for 15 minutes, this app calculates whether you can walk to a stop further along the route and catch the exact same bus there. 

Transform dead waiting time into active walking time, reach your step goals, and arrive at your destination at the exact same time!

## Features

- **Active Transfers (Aktiv Overgang):** Powered by `ActiveJourneyPlanner`, the core engine intercepts standard routing results and calculates if you can walk to a subsequent stop before the bus/tram/metro departs.
- **Earliest Arrival, Not Least Walking:** Trip search treats walking as equal to riding (`walkReluctance: 1.0`) and uses your own walking speed, so routes where you walk further to a more distant stop are suggested when they get you there sooner.
- **Color-Coded Transit Modes:** Distinct Norwegian transit colors for bus, tram, metro, rail, ferry, and walking legs on both the map and itinerary views.
- **Live Autocomplete Place Search:** Powered by `MKLocalSearchCompleter` (`PlaceSearchService`) biased to your current location (or Norway) for fast address and POI selection when planning trips or editing favorites.
- **Visualized Walking Routes:** Uses Apple's `MKDirections` to calculate and draw exact walking paths (green dashed lines) on the map, guiding you through streets and intersections to your optimal boarding stop.
- **Dynamic Routing:** Built on top of the Norwegian national journey planner (Entur) API.
- **Interactive Map & "Liquid Glass" UI:** A sleek, fully interactive `MapKit` integration with beautiful glassmorphism (`.ultraThinMaterial`) UI elements, custom map annotations, and responsive bottom sheets.
- **Favorites System:** Save your most visited destinations (like home or work) and access them instantly from the map search.
- **Personalized Settings:** Configure your walking speed (Rolig, Normal, Rask) and your "Safety Margin" (0s - 2min) to guarantee you always reach the stop before the bus leaves.
- **Live Itineraries:** Shows exact departure/arrival times, transfer points, and total duration for all trips.

## Tech Stack

- **UI Framework:** SwiftUI
- **Mapping & Location:** MapKit, CoreLocation, MKLocalSearchCompleter, MKLocalSearch, MKDirections
- **Concurrency:** Swift `async/await`
- **Architecture:** MVVM-inspired, with the core routing engine completely isolated in a local Swift Package (`ActiveTransit`) for ultimate testability and modularity.
- **Data Source:** Entur OpenTripPlanner (OTP) GraphQL API

## Project Structure

The project is divided into two main parts:
1. **The iOS App (`KollektivApp`):** Handles the UI (SwiftUI), Map rendering, Favorites, and User Settings (`@AppStorage` / `@EnvironmentObject`).
2. **The ActiveTransit Package:** A standalone Swift Package containing the `ActiveTransitRouter` and `ActiveJourneyPlanner` engine, network clients, and data models. This enforces strict separation of concerns.

## Getting Started

1. Clone the repository.
2. Open the project in **Xcode 15+**.
3. *Note on Simulators:* If you experience crashes when panning the map in the iOS Simulator, disable **Metal API Validation** in your Xcode Scheme settings (this is a known Apple Simulator bug related to `MapPolyline`).
4. Build and run on an iOS Simulator or physical device running iOS 17+.

## Acknowledgements

Routing data is provided by [Entur API](https://developer.entur.org/). 
