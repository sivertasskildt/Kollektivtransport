import SwiftUI
import MapKit
import CoreLocation
import ActiveTransit

struct TransitMapView: View {
    @StateObject private var viewModel = TransitMapViewModel()
    @State private var hasPresentedInitialSheet = false
    @Namespace private var mapScope
    
    @Environment(\.transitRouter) private var transitRouter
    @EnvironmentObject private var locationManager: LocationManager
    @EnvironmentObject private var userSettings: UserSettings
    
    let trip: TransitTrip
    var destinationCoordinate: CLLocationCoordinate2D? = nil
    var startCoordinate: CLLocationCoordinate2D? = nil
    var startName: String = L10n.TripPlanner.myLocation
    var destinationName: String = L10n.Map.destination
    
    private var effectiveLocation: CLLocation? {
        startCoordinate.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) } ?? locationManager.location
    }
    
    private var fetchTriggerKey: String {
        if let start = startCoordinate {
            return "\(trip.id)-custom-\(String(format: "%.5f,%.5f", start.latitude, start.longitude))"
        }
        return "\(trip.id)-\(locationManager.location != nil ? "gps-ready" : "waiting-gps")"
    }
    
    var body: some View {
        ZStack {
            Map(position: $viewModel.cameraPosition, scope: mapScope) {
                UserAnnotation()
                
                // Transitpolylines farget etter transportmiddel
                ForEach(viewModel.transitPolylines) { segment in
                    if segment.coordinates.count >= 2 {
                        MapPolyline(coordinates: segment.coordinates)
                            .stroke(segment.mode.accentColor, lineWidth: 5)
                    }
                }
                
                // Gå-ruter (stiplet grønn, tykkere for Aktiv Overgang)
                ForEach(viewModel.walkingRoutes) { walkingRoute in
                    MapPolyline(walkingRoute.polyline)
                        .stroke(
                            walkingRoute.isActiveTransfer ? Color.green : Color.green.opacity(0.85),
                            style: StrokeStyle(
                                lineWidth: walkingRoute.isActiveTransfer ? 5 : 4,
                                dash: [6, 6]
                            )
                        )
                }
                
                // Vanlige stopp
                ForEach(viewModel.displayRegularStops, id: \.callKey) { stop in
                    Annotation(stop.name, coordinate: stop.coordinate) {
                        Circle()
                            .fill(Color.blue)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .shadow(radius: 2)
                            .accessibilityLabel(L10n.A11y.stopLabel(stop.name))
                    }
                }
                
                // Overgangsstopp (Bytte)
                ForEach(viewModel.displayTransferStops, id: \.callKey) { stop in
                    Annotation(stop.name, coordinate: stop.coordinate) {
                        VStack(spacing: 2) {
                            ZStack {
                                Circle()
                                    .fill(Color.purple)
                                    .frame(width: 32, height: 32)
                                    .shadow(radius: 4)
                                
                                Image(systemName: "arrow.triangle.swap")
                                    .font(.caption)
                                    .foregroundColor(.white)
                            }
                            Text(L10n.Map.transferHere)
                                .font(.caption2)
                                .bold()
                                .foregroundColor(.primary)
                                .padding(2)
                                .background(.ultraThinMaterial)
                                .cornerRadius(4)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(L10n.A11y.transferAt(stop.name))
                    }
                }
                
                // Vanlige påstigningsstopp (uten aktiv overgang)
                ForEach(viewModel.displayRegularBoardingStops, id: \.callKey) { stop in
                    Annotation(stop.name, coordinate: stop.coordinate) {
                        VStack(spacing: 2) {
                            ZStack {
                                Circle()
                                    .fill(Color.blue)
                                    .frame(width: 36, height: 36)
                                    .shadow(radius: 4)
                                
                                Image(systemName: "figure.walk")
                                    .font(.callout)
                                    .foregroundColor(.white)
                            }
                            Text(L10n.Map.walkHere)
                                .font(.caption2)
                                .bold()
                                .foregroundColor(.primary)
                                .padding(3)
                                .background(.ultraThinMaterial)
                                .cornerRadius(4)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(L10n.A11y.walkTo(stop.name))
                    }
                }
                
                // Aktive overgangsstopp
                ForEach(viewModel.displayActiveTransferStops, id: \.callKey) { optimal in
                    Annotation(optimal.name, coordinate: optimal.coordinate) {
                        VStack(spacing: 2) {
                            ZStack {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 44, height: 44)
                                    .shadow(radius: 4)
                                
                                Image(systemName: "figure.walk")
                                    .font(.title2)
                                    .foregroundColor(.white)
                            }
                            Text(L10n.Map.walkHereActiveTransfer)
                                .font(.caption)
                                .bold()
                                .foregroundColor(.primary)
                                .padding(4)
                                .background(.ultraThinMaterial)
                                .cornerRadius(4)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(L10n.A11y.walkToActive(optimal.name))
                    }
                }
                
                // Destinasjon
                if let dest = destinationCoordinate {
                    Annotation(destinationName, coordinate: dest) {
                        VStack(spacing: 2) {
                            ZStack {
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 32, height: 32)
                                    .shadow(radius: 4)
                                
                                Image(systemName: "flag.checkered")
                                    .font(.caption)
                                    .foregroundColor(.white)
                            }
                            Text(destinationName)
                                .font(.caption2)
                                .bold()
                                .foregroundColor(.primary)
                                .padding(2)
                                .background(.ultraThinMaterial)
                                .cornerRadius(4)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(destinationName)
                    }
                }
            }
            .mapControls { }
            .ignoresSafeArea()
            .toolbar {
                if !viewModel.showItinerarySheet {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            viewModel.showItinerarySheet = true
                        } label: {
                            Label(L10n.Map.showItinerary, systemImage: "list.bullet")
                        }
                    }
                }
            }
            .onAppear {
                viewModel.configureRouter(transitRouter)
                locationManager.requestAuthorization()
                if !hasPresentedInitialSheet {
                    hasPresentedInitialSheet = true
                    viewModel.showItinerarySheet = true
                }
            }
            
            // Flytende kartkontroller over bunnpanelet
            VStack(spacing: 10) {
                MapCompass(scope: mapScope)
                
                MapUserLocationButton(scope: mapScope)
                    .buttonBorderShape(.circle)
                    .background(.ultraThinMaterial, in: Circle())
                    .shadow(radius: 3)
                
                Button {
                    viewModel.toggleCameraFit()
                } label: {
                    Image(systemName: viewModel.isShowingWholeJourney ? "figure.walk" : "map")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                        .shadow(radius: 3)
                }
                .accessibilityLabel(L10n.A11y.toggleCameraFit)
                .accessibilityValue(viewModel.isShowingWholeJourney ? L10n.Map.fitWalk : L10n.Map.fitRoute)
                
                Button {
                    Task {
                        await refreshCurrentRoute()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                        .shadow(radius: 3)
                }
                .disabled(viewModel.isLoading)
                .accessibilityLabel(L10n.A11y.refreshRoute)
            }
            .padding(.trailing, 16)
            .padding(.bottom, 140)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            
            // Loading Overlay
            if viewModel.isLoading {
                ProgressView(L10n.Map.calculatingRoute)
                    .padding()
                    .background(.ultraThinMaterial)
                    .cornerRadius(10)
            }
            
            // Feilmelding med "Prøv igjen"-knapp
            if let error = viewModel.errorMessage {
                VStack(spacing: 12) {
                    Text(error)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    
                    Button {
                        Task {
                            await refreshCurrentRoute()
                        }
                    } label: {
                        Label(L10n.Map.retry, systemImage: "arrow.clockwise")
                            .font(.subheadline)
                            .bold()
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.25))
                            .cornerRadius(8)
                    }
                    .accessibilityLabel(L10n.A11y.retryRoute)
                }
                .padding()
                .background(Color.red.opacity(0.9))
                .cornerRadius(12)
                .padding(.horizontal, 24)
                .padding(.top, 50)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .mapScope(mapScope)
        .task(id: fetchTriggerKey) {
            guard !viewModel.hasFetchedRoute else { return }
            guard let loc = effectiveLocation else { return }
            viewModel.configureRouter(transitRouter)
            await viewModel.fetchActiveTransitRoute(
                currentLocation: loc,
                trip: trip,
                destinationCoordinate: destinationCoordinate,
                destinationName: destinationName,
                startName: startName,
                userSettings: userSettings
            )
        }
        .onChange(of: userSettings.walkingSpeed) { _, _ in
            guard viewModel.hasFetchedRoute else { return }
            Task {
                await refreshCurrentRoute()
            }
        }
        .onChange(of: userSettings.safetyMargin) { _, _ in
            guard viewModel.hasFetchedRoute else { return }
            Task {
                await refreshCurrentRoute()
            }
        }
        .sheet(isPresented: $viewModel.showItinerarySheet) {
            ActiveJourneySheetContent(
                viewModel: viewModel,
                onRetry: {
                    Task {
                        await refreshCurrentRoute()
                    }
                }
            )
            .presentationDetents([.height(165), .medium, .large])
            .presentationBackground(.regularMaterial)
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            .interactiveDismissDisabled()
        }
        .onChange(of: viewModel.activeTransferCount) { _, newCount in
            if newCount > 0 {
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.success)
            }
        }
    }
    
    private func refreshCurrentRoute() async {
        guard let loc = effectiveLocation else { return }
        viewModel.configureRouter(transitRouter)
        await viewModel.refreshRoute(
            currentLocation: loc,
            trip: trip,
            destinationCoordinate: destinationCoordinate,
            destinationName: destinationName,
            startName: startName,
            userSettings: userSettings
        )
    }
}

// MARK: - Active Journey Sheet Content (shared by TripPlannerView & TransitMapView)

struct ActiveJourneySheetContent: View {
    @ObservedObject var viewModel: TransitMapViewModel
    let onRetry: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Glanceable compact header (visible in .height(165) detent)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(viewModel.primaryActionTitle ?? L10n.Map.itinerary)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                    
                    Spacer(minLength: 4)
                    
                    if viewModel.isLoading {
                        ProgressView()
                            .accessibilityLabel(L10n.A11y.loadingItinerary)
                    } else if let departure = viewModel.firstDepartureTime {
                        TimelineView(.periodic(from: .now, by: 15)) { context in
                            let mins = Int(ceil(departure.timeIntervalSince(context.date) / 60))
                            let isDeparted = mins < 0
                            let isUrgent = !isDeparted && mins <= 3
                            Text(isDeparted ? L10n.Map.departedBadge : L10n.Map.departsInMinutes(mins))
                                .font(.caption.bold())
                                .foregroundStyle(isDeparted ? Color.red : (isUrgent ? Color.orange : Color.primary))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    (isDeparted ? Color.red : (isUrgent ? Color.orange : Color.primary))
                                        .opacity(isDeparted || isUrgent ? 0.14 : 0.08),
                                    in: Capsule()
                                )
                        }
                    }
                }
                
                if let comparison = viewModel.comparison {
                    HStack(spacing: 8) {
                        if comparison.savedWaitMinutes > 0 {
                            Label(L10n.Map.savedWaitBadge(comparison.savedWaitMinutes), systemImage: "figure.walk")
                                .font(.caption.bold())
                                .foregroundStyle(.green)
                        } else if comparison.savedArrivalMinutes > 0 {
                            Label(L10n.Map.earlierArrivalBadge(comparison.savedArrivalMinutes), systemImage: "bolt.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.green)
                        }
                        
                        if let arrival = viewModel.arrivalTime {
                            Text(L10n.TripPlanner.arrivesAt(arrival.formatted(date: .omitted, time: .shortened)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        
                        if let total = viewModel.totalDurationMinutes {
                            Text("· \(L10n.TripPlanner.durationMinutes(total))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                }
            }
            .padding(.horizontal)
            .padding(.top, 20)
            .padding(.bottom, 12)
            
            Divider()
            
            if let error = viewModel.errorMessage {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                    Button(action: onRetry) {
                        Label(L10n.Map.retry, systemImage: "arrow.clockwise")
                            .font(.subheadline.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
                .padding(.horizontal)
                .frame(maxWidth: .infinity)
            } else if viewModel.isLoading && viewModel.itinerary.isEmpty {
                VStack {
                    Spacer()
                    ProgressView(L10n.Map.calculatingRoute)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if viewModel.itinerary.isEmpty {
                ContentUnavailableView(
                    L10n.Map.noItinerary,
                    systemImage: "map",
                    description: Text(L10n.Map.couldNotLoad)
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if let comparison = viewModel.comparison {
                            ActiveTransferComparisonCard(comparison: comparison)
                        }
                        
                        ForEach(viewModel.itinerary) { leg in
                            ItineraryLegView(leg: leg)
                        }
                    }
                    .padding()
                }
            }
        }
    }
}

private struct ActiveTransferComparisonCard: View {
    let comparison: JourneyComparison
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: comparison.hasImprovement ? "figure.walk.motion" : "checkmark.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(comparison.hasImprovement ? Color.green : Color.blue)
                
                Text(comparison.hasImprovement ? L10n.Map.comparisonTitleActive : L10n.Map.comparisonTitleOptimal)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
            }
            
            if !comparison.skippedLegDescriptions.isEmpty {
                Text(L10n.Map.skippedLegsLabel(comparison.skippedLegDescriptions))
                    .font(.caption.bold())
                    .foregroundStyle(.green)
            }
            
            HStack(spacing: 12) {
                comparisonColumn(
                    title: "Vanlig",
                    walkMinutes: comparison.baselineWalkMinutes,
                    waitMinutes: comparison.baselineWaitMinutes,
                    accent: .secondary
                )
                
                Divider()
                    .frame(height: 36)
                
                comparisonColumn(
                    title: "Aktiv Overgang",
                    walkMinutes: comparison.activeWalkMinutes,
                    waitMinutes: comparison.activeWaitMinutes,
                    accent: comparison.hasImprovement ? .green : .blue
                )
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(comparison.hasImprovement ? Color.green.opacity(0.10) : Color.blue.opacity(0.08))
        )
    }
    
    private func comparisonColumn(title: String, walkMinutes: Int, waitMinutes: Int, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(accent)
            Text("\(walkMinutes) min gange")
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
            Text("\(waitMinutes) min venting")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ItineraryLegView: View {
    let leg: ItineraryLeg
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Venting og bytteinfo før etappen
            if let station = leg.transferStationName {
                HStack(alignment: .top, spacing: 16) {
                    VStack {
                        Circle().fill(Color.purple).frame(width: 12, height: 12)
                        Rectangle().fill(Color.purple).frame(width: 2, height: 30)
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.Map.transferAt(station))
                            .font(.subheadline)
                            .bold()
                        
                        if leg.skippedStopsCount > 0 {
                            let targetName = leg.optimalBoardingStop?.name ?? (leg.mode == .foot ? leg.alightingStopName : leg.boardingStopName)
                            Text(L10n.Map.activeTransferSummary(
                                waitMinutes: leg.waitTimeMinutes ?? 0,
                                skippedStops: leg.skippedStopsCount,
                                stopName: targetName
                            ))
                            .font(.caption)
                            .foregroundColor(.primary)
                            .bold()
                        } else if let waitTime = leg.waitTimeMinutes {
                            Text(L10n.Map.waitTimeApprox(waitTime))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(transferAccessibilityLabel(station: station))
            }
            
            // Etappen
            HStack(alignment: .top, spacing: 16) {
                VStack {
                    Image(systemName: leg.mode.iconName)
                        .foregroundColor(leg.mode.accentColor)
                    Rectangle()
                        .fill(leg.mode.accentColor)
                        .frame(width: 2, height: leg.mode == .foot ? 52 : 44)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        if let bTime = leg.boardingTime {
                            Text(bTime.formatted(date: .omitted, time: .shortened))
                                .bold()
                        }
                        Text(leg.boardingStopName)
                    }
                    
                    if leg.mode == .foot {
                        walkingCard
                            .padding(.vertical, 4)
                    } else {
                        Text(leg.lineDescription)
                            .font(.caption)
                            .bold()
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(leg.mode.accentColor.opacity(0.15))
                            .foregroundColor(leg.mode.accentColor)
                            .cornerRadius(6)
                            .padding(.top, 4)
                            .padding(.bottom, leg.missedSafetyMargin ? 2 : 6)
                        
                        if leg.isAlreadyDeparted {
                            Label(L10n.Map.alreadyDepartedWarning, systemImage: "xmark.octagon.fill")
                                .font(.caption.weight(.medium))
                                .foregroundColor(.red)
                                .padding(.bottom, 6)
                        } else if leg.missedSafetyMargin {
                            Label(L10n.Map.tightMarginWarning, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundColor(.orange)
                                .padding(.bottom, 6)
                        }
                    }
                    
                    HStack {
                        if let aTime = leg.alightingTime {
                            Text(aTime.formatted(date: .omitted, time: .shortened))
                                .bold()
                                .foregroundColor(.secondary)
                        }
                        Text(leg.alightingStopName)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(legAccessibilityLabel)
        }
    }
    
    @ViewBuilder
    private var walkingCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(leg.lineDescription)
                    .font(.caption)
                    .bold()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(leg.isActiveTransfer ? Color.green : Color.green.opacity(0.15))
                    .foregroundColor(leg.isActiveTransfer ? .white : .green)
                    .cornerRadius(6)
                
                if let meters = leg.walkDistanceMeters, let minutes = leg.walkDurationMinutes {
                    Text(L10n.Map.walkDistanceAndTime(meters: Int(round(meters)), minutes: minutes))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            if leg.isActiveTransfer && leg.skippedStopsCount > 0 {
                if leg.transferStationName != nil {
                    if let savedMinutes = leg.savedWaitMinutes, savedMinutes > 0 {
                        Text(L10n.Map.savedWaitBadge(savedMinutes))
                            .font(.caption2)
                            .bold()
                            .foregroundColor(.green)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.12))
                            .cornerRadius(4)
                    }
                } else {
                    Text(L10n.Map.skippedStopsBadge(leg.skippedStopsCount, savedMinutes: leg.savedWaitMinutes))
                        .font(.caption2)
                        .bold()
                        .foregroundColor(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.12))
                        .cornerRadius(4)
                }
            }
        }
    }
    
    private func transferAccessibilityLabel(station: String) -> String {
        var parts = [L10n.Map.transferAt(station)]
        if leg.skippedStopsCount > 0 {
            let targetName = leg.optimalBoardingStop?.name ?? (leg.mode == .foot ? leg.alightingStopName : leg.boardingStopName)
            parts.append(L10n.Map.activeTransferSummary(
                waitMinutes: leg.waitTimeMinutes ?? 0,
                skippedStops: leg.skippedStopsCount,
                stopName: targetName
            ))
        } else if let waitTime = leg.waitTimeMinutes {
            parts.append(L10n.Map.waitTimeApprox(waitTime))
        }
        return parts.joined(separator: ". ")
    }
    
    private var legAccessibilityLabel: String {
        var parts: [String] = []
        parts.append(leg.lineDescription)
        if leg.mode == .foot, let meters = leg.walkDistanceMeters, let minutes = leg.walkDurationMinutes {
            parts.append(L10n.Map.walkDistanceAndTime(meters: Int(round(meters)), minutes: minutes))
        }
        if leg.isActiveTransfer && leg.skippedStopsCount > 0 {
            parts.append(L10n.Map.skippedStopsBadge(leg.skippedStopsCount, savedMinutes: leg.savedWaitMinutes))
        }
        parts.append(leg.boardingStopName)
        if let bTime = leg.boardingTime {
            parts.append(bTime.formatted(date: .omitted, time: .shortened))
        }
        parts.append(leg.alightingStopName)
        if let aTime = leg.alightingTime {
            parts.append(aTime.formatted(date: .omitted, time: .shortened))
        }
        if leg.missedSafetyMargin {
            parts.append(L10n.Map.tightMarginWarning)
        }
        return parts.joined(separator: ", ")
    }
}

#Preview {
    TransitMapView(
        trip: TransitTrip(
            expectedStartTime: Date(),
            expectedEndTime: Date().addingTimeInterval(1200),
            mainServiceJourneyId: "dummy-id",
            description: "Trikk 11",
            mode: .tram,
            destinationName: "Majorstuen",
            transitLegs: []
        ),
        destinationCoordinate: nil
    )
    .environmentObject(LocationManager())
    .environmentObject(UserSettings())
    .environmentObject(FavoritesManager())
}
