import AppKit
import ApplicationServices
import Observation

/// Catches the brightness keys (F1/F2 on Apple-layout keyboards) before macOS shows its
/// "not supported" indicator, and hands them to the app. Needs the Accessibility permission.
@Observable
@MainActor
final class MediaKeyTap {
    private(set) var isTrusted = AXIsProcessTrusted()

    @ObservationIgnored var onBrightness: ((_ up: Bool, _ fine: Bool) -> Void)?
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var trustTimer: Timer?

    // NX_SYSDEFINED event type, NX_SUBTYPE_AUX_CONTROL_BUTTONS, NX_KEYTYPE_BRIGHTNESS_UP / _DOWN.
    private static let systemDefined: UInt32 = 14
    private static let auxControlButtons: Int16 = 8
    private static let brightnessUp = 2
    private static let brightnessDown = 3

    func start() {
        if AXIsProcessTrusted() {
            install()
            return
        }
        // Ask once, then wait until the switch in System Settings is turned on.
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        Log.info("Keys: waiting for Accessibility permission")
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, AXIsProcessTrusted() else { return }
                self.trustTimer?.invalidate()
                self.trustTimer = nil
                self.install()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        trustTimer = t
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func install() {
        isTrusted = true
        guard tap == nil else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << CGEventMask(Self.systemDefined),
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()
                return MainActor.assumeIsolated { me.handle(type, event) }
            },
            userInfo: refcon
        ) else {
            Log.info("Keys: could not create event tap")
            return
        }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Log.info("Keys: brightness keys active")
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == Self.systemDefined,
              let ns = NSEvent(cgEvent: event),
              ns.subtype.rawValue == Self.auxControlButtons else {
            return Unmanaged.passUnretained(event)
        }
        let data = ns.data1
        let key = (data & 0xFFFF_0000) >> 16
        guard key == Self.brightnessUp || key == Self.brightnessDown else {
            return Unmanaged.passUnretained(event)
        }
        let keyDown = (data & 0xFF00) >> 8 == 0x0A
        if keyDown {
            let fine = ns.modifierFlags.contains([.option, .shift])
            onBrightness?(key == Self.brightnessUp, fine)
        }
        return nil // swallow both down and up
    }
}
