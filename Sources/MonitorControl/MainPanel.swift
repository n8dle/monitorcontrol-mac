import AppKit
import SwiftUI

/// Control panel shown inside the status-bar menu, in the style of the Ambilight / SoundSticks apps:
/// the brightness slider and the three preset tiles. Preset values are edited in Settings.
struct MainPanel: View {
    var onSizeChange: (CGSize) -> Void = { _ in }

    @Environment(BrightnessController.self) private var controller
    @Environment(Preferences.self) private var prefs
    @Environment(MediaKeyTap.self) private var keys
    @Environment(\.openSettings) private var openSettings

    private let inset: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Slider(value: Binding(get: { controller.brightness }, set: { controller.setManual($0) }), in: 0...100)
                .padding(.horizontal, inset)
            HStack(spacing: 6) {
                ForEach(Phase.allCases) { presetTile($0) }
            }
            .padding(.horizontal, inset - 3)  // tiles carry a 3 pt ring gap
            .padding(.top, 10)
            warnings
                .padding(.horizontal, inset)
        }
        .padding(.top, 6)
        .padding(.bottom, 12)
        .frame(width: 300)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { geo in
            Color.clear.onChange(of: geo.size, initial: true) { _, size in onSizeChange(size) }
        })
        .tint(Color(nsColor: .secondaryLabelColor))
        .onAppear { AppController.shared.openSettingsAction = openSettings }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("MonitorControl").font(.headline)
            Spacer()
            Text(controller.displayFound ? "\(Int(controller.brightness.rounded()))%" : "No display")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, inset)
        .padding(.bottom, 10)
    }

    // MARK: Presets

    /// Preset tile (as in the Ambilight app): the phase's sky as a gradient and its symbol.
    /// The preset in use gets an outer ring; none has it after a manual change to another level.
    private func presetTile(_ phase: Phase) -> some View {
        let selected = controller.selectedPreset == phase
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { controller.applyPreset(phase) } label: {
            ZStack {
                LinearGradient(stops: phase.tileGradient, startPoint: .top, endPoint: .bottom)
                Image(systemName: phase.tileSymbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .offset(phase.tileSymbolOffset)
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.black.opacity(0.12)))
            .frame(height: 40)
            .padding(3)
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(selected ? Color.primary : .clear, lineWidth: 2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(phase.name) preset, \(prefs.brightness(for: phase))%")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Warnings

    @ViewBuilder
    private var warnings: some View {
        if !keys.isTrusted {
            notice("F1/F2 need Accessibility access.", button: "Open Settings") { keys.openAccessibilitySettings() }
        }
        if prefs.latitude == nil {
            notice("No location: using 07:00 / 18:00 instead of sunrise and sunset.", button: "Settings…") {
                AppController.shared.statusBar.openSettings()
            }
        }
    }

    private func notice(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(button, action: action)
                .buttonStyle(.link)
                .font(.caption)
        }
        .padding(.top, 12)
    }
}

private extension Phase {
    var tileSymbol: String {
        switch self {
        case .day: "sun.max.fill"
        case .evening: "sunset.fill"
        case .night: "moon.stars.fill"
        }
    }

    /// Tile gradients sampled from the macOS "Solar Gradients" wallpaper:
    /// Day = frame 9 (midday sky), Evening = frame 12 (sunset), Night = frame 1 (night sky).
    var tileGradient: [Gradient.Stop] {
        let stops: [(Double, UInt32)] = switch self {
        case .day: [(0, 0x5E80FF), (0.4, 0x6285FF), (0.6, 0x6B8BFF), (0.75, 0x7899FF),
                    (0.85, 0x8DA9FF), (0.92, 0xA7B7FF), (1, 0xC1C2EB)]
        case .evening: [(0, 0x4D3D88), (0.2, 0x554492), (0.4, 0x6652A1), (0.6, 0x7F67AE),
                        (0.75, 0xA584B4), (0.85, 0xCC969D), (0.92, 0xF2A374), (1, 0xFFA933)]
        case .night: [(0, 0x04072C), (0.4, 0x090A3E), (0.6, 0x0F0F51), (0.75, 0x1B176C),
                      (0.85, 0x271E85), (0.92, 0x32279B), (1, 0x3933AE)]
        }
        return stops.map { location, hex in
            Gradient.Stop(color: Color(red: Double(hex >> 16 & 0xFF) / 255,
                                       green: Double(hex >> 8 & 0xFF) / 255,
                                       blue: Double(hex & 0xFF) / 255),
                          location: location)
        }
    }

    /// Moves each symbol so its visual weight, not its bounding box, sits in the tile's centre:
    /// the sunset's thin arrow makes it bottom-heavy, the moon's small stars leave it heavy at bottom left.
    var tileSymbolOffset: CGSize {
        switch self {
        case .day: .zero
        case .evening: CGSize(width: 0, height: -1.5)
        case .night: CGSize(width: 1.5, height: -1)
        }
    }
}
