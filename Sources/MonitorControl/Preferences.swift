import Foundation
import Observation

/// Part of the day; each has its own brightness preset.
enum Phase: String, CaseIterable, Identifiable {
    case day, evening, night
    var id: String { rawValue }
    var name: String {
        switch self {
        case .day: "Day"
        case .evening: "Evening"
        case .night: "Night"
        }
    }
    var symbol: String {
        switch self {
        case .day: "sun.max"
        case .evening: "sunset"
        case .night: "moon"
        }
    }
}

/// App settings persisted in UserDefaults.
@Observable
@MainActor
final class Preferences {
    @ObservationIgnored private let d = UserDefaults.standard

    /// Preset brightness, 0...100.
    var dayBrightness: Int { didSet { d.set(dayBrightness, forKey: "dayBrightness"); onPresetChange?(.day) } }
    var eveningBrightness: Int { didSet { d.set(eveningBrightness, forKey: "eveningBrightness"); onPresetChange?(.evening) } }
    var nightBrightness: Int { didSet { d.set(nightBrightness, forKey: "nightBrightness"); onPresetChange?(.night) } }
    /// Evening → Night, minutes after midnight (23:00 by default).
    var nightStartMinutes: Int { didSet { d.set(nightStartMinutes, forKey: "nightStart"); onScheduleChange?() } }
    var latitude: Double? { didSet { d.set(latitude, forKey: "latitude"); onScheduleChange?() } }
    var longitude: Double? { didSet { d.set(longitude, forKey: "longitude"); onScheduleChange?() } }
    /// Login item is registered automatically once, on the first launch from /Applications.
    var didSetUpLoginItem: Bool { didSet { d.set(didSetUpLoginItem, forKey: "didSetUpLoginItem") } }

    /// Seconds a scheduled phase change takes to fade.
    let phaseTransition: TimeInterval = 10

    @ObservationIgnored var onPresetChange: ((Phase) -> Void)?
    @ObservationIgnored var onScheduleChange: (() -> Void)?

    init() {
        d.register(defaults: [
            "dayBrightness": 70,
            "eveningBrightness": 45,
            "nightBrightness": 30,
            "nightStart": 23 * 60,
        ])
        dayBrightness = d.integer(forKey: "dayBrightness")
        eveningBrightness = d.integer(forKey: "eveningBrightness")
        nightBrightness = d.integer(forKey: "nightBrightness")
        nightStartMinutes = d.integer(forKey: "nightStart")
        latitude = d.object(forKey: "latitude") as? Double
        longitude = d.object(forKey: "longitude") as? Double
        didSetUpLoginItem = d.bool(forKey: "didSetUpLoginItem")
    }

    func brightness(for phase: Phase) -> Int {
        switch phase {
        case .day: dayBrightness
        case .evening: eveningBrightness
        case .night: nightBrightness
        }
    }

    func setBrightness(_ value: Int, for phase: Phase) {
        let v = max(0, min(100, value))
        switch phase {
        case .day: dayBrightness = v
        case .evening: eveningBrightness = v
        case .night: nightBrightness = v
        }
    }

    /// Reuses the location saved by the Ambilight or SoundSticks app, if any,
    /// so the sun schedule works at once without asking for Location Services.
    func importLocationFromOtherApps() {
        guard latitude == nil else { return }
        for suite in ["local.ambilight.controller", "local.soundsticks.controller"] {
            guard let other = UserDefaults(suiteName: suite),
                  let lat = other.object(forKey: "latitude") as? Double,
                  let lon = other.object(forKey: "longitude") as? Double else { continue }
            latitude = lat
            longitude = lon
            Log.info("Location taken from \(suite)")
            return
        }
    }
}
