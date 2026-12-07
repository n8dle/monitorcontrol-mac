import AppKit
import SwiftUI

/// Status-bar item whose menu hosts the SwiftUI control panel (same approach as the Ambilight app),
/// so the panel gets the exact system menu chrome.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let app: AppController
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private let panelItem = NSMenuItem()
    private var isMenuOpen = false
    private var previousApp: NSRunningApplication?
    private var openingSettings = false

    init(app: AppController) {
        self.app = app
    }

    static let icon: NSImage = {
        let config = NSImage.SymbolConfiguration(pointSize: 14.75, weight: .medium, scale: .medium)
            .applying(.preferringMonochrome())
        let image = NSImage(systemSymbolName: "display", accessibilityDescription: "MonitorControl")?
            .withSymbolConfiguration(config) ?? NSImage()
        image.isTemplate = true
        return image
    }()

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = Self.icon
        statusItem = item

        menu.addItem(panelItem)
        let settings = NSMenuItem(title: "Settings…", action: #selector(settingsAction), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit MonitorControl", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        menu.delegate = self
        // Attached on click so the app can activate before menu tracking starts.
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    @objc private func statusItemClicked() {
        guard let item = statusItem else { return }
        if !NSApp.isActive {
            previousApp = NSWorkspace.shared.frontmostApplication
            NSApp.activate(ignoringOtherApps: true)
        }
        item.menu = menu
        item.button?.performClick(nil)  // blocks until the menu closes
        item.menu = nil
    }

    @objc private func settingsAction() { openSettings() }

    func openSettings() {
        openingSettings = true
        menu.cancelTracking()
        NSApp.activate()
        app.openSettingsAction?()
    }

    // MARK: NSMenuDelegate

    private func makePanelView() -> NSView {
        let box = WeakView()
        let panel = MainPanel(onSizeChange: { size in
            guard let view = box.view, view.frame.size != size else { return }
            view.frame.size = size
        })
        .environment(app.brightness)
        .environment(app.prefs)
        .environment(app.keys)
        let view = NSHostingView(rootView: AnyView(panel))
        view.frame.size = view.fittingSize
        box.view = view
        return view
    }

    nonisolated func menuNeedsUpdate(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            if panelItem.view == nil { panelItem.view = makePanelView() }
        }
    }

    nonisolated func menuWillOpen(_ menu: NSMenu) {
        MainActor.assumeIsolated { isMenuOpen = true }
    }

    nonisolated func menuDidClose(_ menu: NSMenu) {
        MainActor.assumeIsolated {
            isMenuOpen = false
            // Give focus back unless Settings… needs us to stay active (its action runs after this).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self, !self.isMenuOpen else { return }
                let previous = self.previousApp
                self.previousApp = nil
                if self.openingSettings {
                    self.openingSettings = false
                    return
                }
                guard let previous, !previous.isTerminated, NSApp.isActive else { return }
                NSApp.yieldActivation(to: previous)
                previous.activate()
            }
            // The panel's view graph lives only while the menu is open.
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isMenuOpen else { return }
                self.panelItem.view = nil
            }
        }
    }
}

private final class WeakView {
    weak var view: NSView?
}
