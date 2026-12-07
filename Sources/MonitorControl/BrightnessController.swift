import AppKit
import CoreGraphics
import Observation

/// Owns the display brightness: follows the Day / Evening / Night schedule, takes manual changes
/// (F1/F2, the menu slider, a preset picked in the menu) as an override that lasts until the next
/// phase change or the next sleep / monitor reconnect, and fades scheduled changes over
/// `prefs.phaseTransition` seconds.
@Observable
@MainActor
final class BrightnessController {
    /// Current brightness, 0...100.
    private(set) var brightness: Double = 50
    private(set) var phase: Phase = .day
    /// Preset in use: the current phase's on schedule, another one picked in the menu or matched by
    /// a manual level; nil after a manual change to any other level. Reset by the next phase change,
    /// sleep or reconnect.
    private(set) var selectedPreset: Phase? = .day
    private(set) var todaySunrise: Date?
    private(set) var todaySunset: Date?
    private(set) var displayFound = true

    @ObservationIgnored private let prefs: Preferences
    @ObservationIgnored private let ddc = DDC()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private var reapplyTask: Task<Void, Never>?
    @ObservationIgnored private var sunDay: Date?

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    func start() {
        prefs.onPresetChange = { [weak self] changed in
            guard let self else { return }
            if changed == self.selectedPreset {
                self.fadeTask?.cancel()
                self.write(Double(self.prefs.brightness(for: changed)))
            } else if self.selectedPreset == nil {
                self.selectedPreset = self.presetMatchingBrightness()
            }
        }
        prefs.onScheduleChange = { [weak self] in
            self?.sunDay = nil
            self?.tick()
        }

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                Log.info("Wake")
                self?.reapplyPreset(reason: "wake")
            }
        }
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sunDay = nil
                self?.tick()
            }
        }
        CGDisplayRegisterReconfigurationCallback({ display, flags, _ in
            guard flags.contains(.addFlag) || flags.contains(.removeFlag), CGDisplayIsBuiltin(display) == 0 else { return }
            let added = flags.contains(.addFlag)
            DispatchQueue.main.async {
                AppController.shared.brightness.externalDisplayChanged(added: added)
            }
        }, nil)

        updateSunTimes()
        phase = currentPhase()
        selectedPreset = phase
        write(Double(prefs.brightness(for: phase)))
        Log.info("Launch: \(phase.name) \(Int(brightness))%")
        checkDisplay()

        let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Manual control

    /// Slider in the menu.
    func setManual(_ value: Double) {
        fadeTask?.cancel()
        reapplyTask?.cancel()
        write(value)
        selectedPreset = presetMatchingBrightness()
    }

    /// A manual level equal to a preset's selects that preset (the current phase's first).
    private func presetMatchingBrightness() -> Phase? {
        let level = Int(brightness.rounded())
        return ([phase] + Phase.allCases).first { prefs.brightness(for: $0) == level }
    }

    /// F1/F2: 16 steps like the built-in display, 64 with ⌥⇧.
    func step(up: Bool, fine: Bool) {
        let size = fine ? 100.0 / 64 : 100.0 / 16
        let index = (brightness / size).rounded() + (up ? 1 : -1)
        setManual(max(0, min(100, index * size)))
    }

    /// A preset picked in the menu, applied at once. The current phase's preset ends the override.
    func applyPreset(_ preset: Phase) {
        fadeTask?.cancel()
        reapplyTask?.cancel()
        selectedPreset = preset
        write(Double(prefs.brightness(for: preset)))
    }

    // MARK: Schedule

    private func tick() {
        updateSunTimes()
        let now = currentPhase()
        guard now != phase else { return }
        Log.info("Phase: \(phase.name) → \(now.name)")
        phase = now
        selectedPreset = now
        fade(to: Double(prefs.brightness(for: now)), duration: prefs.phaseTransition)
    }

    private func updateSunTimes() {
        let today = Calendar.current.startOfDay(for: Date())
        guard sunDay != today else { return }
        sunDay = today
        if let lat = prefs.latitude, let lon = prefs.longitude {
            todaySunrise = SunCalculator.time(of: .sunrise, on: today, latitude: lat, longitude: lon)
            todaySunset = SunCalculator.time(of: .sunset, on: today, latitude: lat, longitude: lon)
        } else {
            todaySunrise = nil
            todaySunset = nil
        }
    }

    /// Day: sunrise → sunset; Evening: sunset → night start; Night: night start → sunrise.
    /// Without a location: 07:00 / 18:00.
    private func currentPhase(at date: Date = Date()) -> Phase {
        let cal = Calendar.current
        func minutes(_ d: Date) -> Int {
            let c = cal.dateComponents([.hour, .minute], from: d)
            return (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
        let m = minutes(date)
        let rise = todaySunrise.map(minutes) ?? 7 * 60
        let set = todaySunset.map(minutes) ?? 18 * 60
        let night = prefs.nightStartMinutes
        if m >= rise && m < set { return .day }
        if night > set { return (m >= set && m < night) ? .evening : .night }   // night starts before midnight
        if night <= rise { return (m >= set || m < night) ? .evening : .night } // night starts after midnight
        return .night                                                           // night start set inside the day
    }

    // MARK: Sleep / monitor reconnect

    fileprivate func externalDisplayChanged(added: Bool) {
        ddc.invalidate()
        if added {
            Log.info("External display connected")
            reapplyPreset(reason: "display")
        } else {
            Log.info("External display disconnected")
            fadeTask?.cancel()
            reapplyTask?.cancel()
            displayFound = false
        }
    }

    /// After wake or reconnect the manual override ends and the preset is set again, without a fade.
    /// Repeated a few times: right after wake the monitor may ignore DDC for a few seconds.
    private func reapplyPreset(reason: String) {
        fadeTask?.cancel()
        reapplyTask?.cancel()
        sunDay = nil
        updateSunTimes()
        phase = currentPhase()
        selectedPreset = phase
        reapplyTask = Task { @MainActor in
            for delay in [1.0, 3.0, 6.0] {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled, self.selectedPreset == self.phase else { return }
                self.ddc.invalidate()
                self.write(Double(self.prefs.brightness(for: self.phase)))
            }
            Log.info("Preset applied after \(reason): \(self.phase.name) \(Int(self.brightness))%")
            self.checkDisplay()
        }
    }

    // MARK: Output

    private func fade(to target: Double, duration: TimeInterval) {
        fadeTask?.cancel()
        let start = brightness
        let delta = target - start
        guard abs(delta) >= 0.5, duration > 0 else {
            write(target)
            return
        }
        // One DDC write per whole percent, but at most 10 per second.
        let steps = max(1, min(Int(abs(delta).rounded()), Int(duration * 10)))
        let interval = duration / Double(steps)
        fadeTask = Task { @MainActor in
            for i in 1...steps {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self.write(start + delta * Double(i) / Double(steps))
            }
        }
    }

    private func write(_ value: Double) {
        brightness = max(0, min(100, value))
        ddc.setBrightness(Int(brightness.rounded()))
    }

    private func checkDisplay() {
        ddc.checkAvailable { [weak self] found in
            MainActor.assumeIsolated {
                self?.displayFound = found
                if !found { Log.info("No external display found for DDC") }
            }
        }
    }
}
