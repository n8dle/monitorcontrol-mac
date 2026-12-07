import AppKit
import Observation
import SwiftUI

/// Brightness indicator drawn like the macOS 26 "Display" indicator (Liquid Glass panel under the
/// menu bar, top right), but with a level that fills. The system one stays empty for external
/// monitors, because it takes no level from other apps.
@MainActor
enum BrightnessOSD {
    @Observable
    @MainActor
    final class Model {
        var level: Double = 0.5
    }

    private static let model = Model()
    private static var panel: NSPanel?
    private static var hideTask: Task<Void, Never>?
    private static let size = NSSize(width: 292, height: 62)

    static func show(_ brightness: Double) {
        let wasVisible = panel?.isVisible == true && (panel?.alphaValue ?? 0) > 0.99
        let panel = panel ?? makePanel()
        self.panel = panel

        if wasVisible {
            withAnimation(.easeOut(duration: 0.15)) { model.level = brightness / 100 }
        } else {
            model.level = brightness / 100
            position(panel)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                panel.animator().alphaValue = 1
            }
        }

        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.3
                panel.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated {
                    if panel.alphaValue == 0 { panel.orderOut(nil) }
                }
            }
        }
    }

    /// Top right of the external monitor, just under the menu bar, like the system indicator.
    private static func position(_ panel: NSPanel) {
        let screen = NSScreen.screens.first { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
            return CGDisplayIsBuiltin(id) == 0
        } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let f = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: f.maxX - size.width - 8, y: f.maxY - size.height - 6))
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let content = NSHostingView(rootView: OSDView(model: model))
        content.frame = NSRect(origin: .zero, size: size)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: size))
            glass.style = .clear
            glass.cornerRadius = 20
            glass.contentView = content
            panel.contentView = glass
        } else {
            let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
            blur.material = .hudWindow
            blur.state = .active
            blur.wantsLayer = true
            blur.layer?.cornerRadius = 18
            blur.layer?.masksToBounds = true
            blur.addSubview(content)
            panel.contentView = blur
        }
        return panel
    }
}

/// Layout measured from the system volume indicator on macOS 26: title at the top left,
/// filled white symbols at both ends of a thin track, faint dots under the track.
private struct OSDView: View {
    let model: BrightnessOSD.Model
    private let ticks = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Display")
                .font(.system(size: 13, weight: .semibold))
                .frame(height: 16)
                .padding(.top, 11)
            HStack(spacing: 7) {
                Image(systemName: "sun.min.fill")
                    .font(.system(size: 11, weight: .semibold))
                track
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 14, weight: .semibold))
            }
            .padding(.top, 5)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var track: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(.white)
                    .frame(width: max(3, g.size.width * model.level))
            }
        }
        .frame(height: 3.5)
        .overlay(alignment: .top) {
            HStack(spacing: 0) {
                ForEach(0..<ticks, id: \.self) { i in
                    Circle().fill(.white.opacity(0.22)).frame(width: 1.75, height: 1.75)
                    if i < ticks - 1 { Spacer(minLength: 0) }
                }
            }
            .padding(.horizontal, 5)
            .offset(y: 7)
        }
    }
}
