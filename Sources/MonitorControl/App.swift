import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class AppController {
    static let shared = AppController()
    let prefs = Preferences()
    lazy var brightness = BrightnessController(prefs: prefs)
    lazy var keys = MediaKeyTap()
    /// Created on first use only (CoreLocation is not loaded otherwise).
    lazy var location = LocationProvider()
    lazy var statusBar = StatusBarController(app: self)
    /// Captured from the panel's SwiftUI environment; opens the Settings scene.
    var openSettingsAction: OpenSettingsAction?
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            Log.info("App launched")
            let app = AppController.shared
            app.prefs.importLocationFromOtherApps()
            app.statusBar.install()
            app.brightness.start()
            app.keys.onBrightness = { up, fine in
                app.brightness.step(up: up, fine: fine)
                BrightnessOSD.show(app.brightness.brightness)
            }
            app.keys.start()

            if app.prefs.latitude == nil {
                app.location.requestOnce { result in
                    if case .success(let c) = result {
                        app.prefs.latitude = c.latitude
                        app.prefs.longitude = c.longitude
                    }
                }
            }

            // First launch from /Applications or ~/Applications: start at login (can be turned off in Settings).
            if !app.prefs.didSetUpLoginItem, Bundle.main.bundlePath.contains("/Applications/") {
                do {
                    try SMAppService.mainApp.register()
                    Log.info("Login item registered")
                } catch {
                    Log.info("Login item: \(error.localizedDescription)")
                }
                app.prefs.didSetUpLoginItem = true
            }
        }
    }
}

@main
struct MonitorControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // The control panel lives in the status-bar menu (StatusBarController).
    var body: some Scene {
        Settings {
            SettingsView()
                .environment(AppController.shared.prefs)
                .environment(AppController.shared.brightness)
                .environment(AppController.shared.keys)
        }
    }
}
