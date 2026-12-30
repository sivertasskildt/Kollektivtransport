import Foundation
import CoreLocation

/// Decodes Google Encoded Polyline strings returned by Entur's `pointsOnLink.points`.
public enum PolylineDecoder {
    public static func decode(_ encoded: String) -> [PlannedCoordinate] {
        guard !encoded.isEmpty else { return [] }
        
        let bytes = Array(encoded.utf8)
        var index = 0
        var lat = 0
        var lon = 0
        var coordinates: [PlannedCoordinate] = []
        coordinates.reserveCapacity(bytes.count / 4)
        
        while index < bytes.count {
            guard let dLat = decodeNextValue(bytes: bytes, index: &index),
                  let dLon = decodeNextValue(bytes: bytes, index: &index) else {
                break
            }
            lat += dLat
            lon += dLon
            let latitude = Double(lat) / 1e5
            let longitude = Double(lon) / 1e5
            if abs(latitude) <= 90 && abs(longitude) <= 180 {
                coordinates.append(PlannedCoordinate(latitude: latitude, longitude: longitude))
            }
        }
        
        return coordinates
    }
    
    /// Slices an encoded polyline between the points closest to `start` and `end`,
    /// preserving driving/walking direction. Returns nil if the polyline is too short or invalid.
    public static func slice(
        _ coordinates: [PlannedCoordinate],
        from start: PlannedCoordinate,
        to end: PlannedCoordinate
    ) -> [PlannedCoordinate]? {
        guard coordinates.count >= 2 else { return nil }
        
        func nearestIndex(to target: PlannedCoordinate, in range: Range<Int>) -> Int {
            var bestIdx = range.lowerBound
            var bestDist = Double.greatestFiniteMagnitude
            let targetLoc = target.clLocation
            for i in range {
                let d = targetLoc.distance(from: coordinates[i].clLocation)
                if d < bestDist {
                    bestDist = d
                    bestIdx = i
                }
            }
            return bestIdx
        }
        
        let startIdx = nearestIndex(to: start, in: 0..<coordinates.count)
        let endIdx = nearestIndex(to: end, in: startIdx..<coordinates.count)
        guard startIdx < endIdx else { return nil }
        
        var sliced = Array(coordinates[startIdx...endIdx])
        // Anchor exact endpoints to the stop coordinates so polylines snap cleanly to pins.
        sliced[0] = start
        sliced[sliced.count - 1] = end
        return sliced
    }
    
    /// Slices an Entur `pointsOnLink` polyline that already covers `originalBoarding...alighting`.
    /// When `isOriginalBoarding` is `true`, preserves the full polyline (preventing loop routes
    /// whose start and end are close together from collapsing to two points).
    /// When `isOriginalBoarding` is `false`, cuts from the point closest to `boarding` through the end.
    public static func sliceFromBoarding(
        _ coordinates: [PlannedCoordinate],
        boarding: PlannedCoordinate,
        alighting: PlannedCoordinate,
        isOriginalBoarding: Bool
    ) -> [PlannedCoordinate]? {
        guard coordinates.count >= 2 else { return nil }
        
        if isOriginalBoarding {
            var full = coordinates
            full[0] = boarding
            full[full.count - 1] = alighting
            return full
        }
        
        var bestIdx = 0
        var bestDist = Double.greatestFiniteMagnitude
        let boardingLoc = boarding.clLocation
        for i in 0..<(coordinates.count - 1) {
            let d = boardingLoc.distance(from: coordinates[i].clLocation)
            if d < bestDist {
                bestDist = d
                bestIdx = i
            }
        }
        
        var sliced = Array(coordinates[bestIdx..<coordinates.count])
        sliced[0] = boarding
        sliced[sliced.count - 1] = alighting
        return sliced
    }
    
    private static func decodeNextValue(bytes: [UInt8], index: inout Int) -> Int? {
        var result = 0
        var shift = 0
        
        while true {
            guard index < bytes.count else { return nil }
            let raw = Int(bytes[index]) - 63
            index += 1
            guard raw >= 0 else { return nil }
            result |= (raw & 0x1f) << shift
            shift += 5
            if raw < 0x20 {
                break
            }
            if shift > 60 {
                return nil
            }
        }
        
        return (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
    }
}
