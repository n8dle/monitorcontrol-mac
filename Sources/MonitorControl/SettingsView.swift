import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(Preferences.self) private var prefs
    @Environment(BrightnessController.self) private var controller
    @Environment(MediaKeyTap.self) private var keys
    @State private var latText = ""
    @State private var lonText = ""
    @State private var locating = false
    @State private var locationError: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                ForEach(Phase.allCases) { phase in
                    LabeledContent {
                        HStack(spacing: 8) {
                            Slider(value: Binding(get: { Double(prefs.brightness(for: phase)) },
                                                  set: { prefs.setBrightness(Int($0.rounded()), for: phase) }),
                                   in: 0...100)
                            Text("\(prefs.brightness(for: phase))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 38, alignment: .trailing)
                        }
                        .frame(width: 220)
                    } label: {
                        Label(phase.name, systemImage: phase.symbol)
                    }
                    .settingsRow()
                }
                DatePicker("Night starts at", selection: nightStart, displayedComponents: .hourAndMinute)
                    .settingsRow()
                LabeledContent("Today", value: todaySummary)
                    .settingsRow()
            } header: {
                Text("Presets")
            } footer: {
                Text("Day: sunrise → sunset. Evening: sunset → night start. Night: night start → sunrise. A scheduled change fades over 10 seconds. A manual change (F1/F2, the menu slider or another preset) lasts until the next change, sleep or monitor reconnect.")
            }

            Section {
                LabeledContent("Location") {
                    HStack {
                        Text(locationSummary).foregroundStyle(.secondary)
                        Button(locating ? "Locating…" : "Use My Location", action: locate).disabled(locating)
                    }
                }
                .settingsRow()
                TextField("Latitude", text: $latText)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveManual)
                    .settingsRow()
                TextField("Longitude", text: $lonText)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(saveManual)
                    .settingsRow()
                if let locationError { Text(locationError).foregroundStyle(.red) }
            } header: {
                Text("Daylight")
            } footer: {
                Text("Sun times are calculated on this Mac; your location is looked up only when you press “Use My Location”.")
            }

            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                    .settingsRow()
                if let loginError { Text(loginError).foregroundStyle(.red) }
                LabeledContent("Brightness keys") {
                    if keys.isTrusted {
                        Text("Active").foregroundStyle(.secondary)
                    } else {
                        Button("Allow Accessibility…") { keys.openAccessibilitySettings() }
                    }
                }
                .settingsRow()
                LabeledContent("Log file") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Log.fileURL]) }
                }
                .settingsRow()
            } header: {
                Text("General")
            } footer: {
                Text("F1/F2 change brightness in 16 steps; hold ⌥⇧ for finer steps.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 680)
        .onAppear {
            latText = prefs.latitude.map { String($0) } ?? ""
            lonText = prefs.longitude.map { String($0) } ?? ""
        }
    }

    private var nightStart: Binding<Date> {
        Binding(
            get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(prefs.nightStartMinutes) * 60) },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                prefs.nightStartMinutes = (c.hour ?? 23) * 60 + (c.minute ?? 0)
            }
        )
    }

    private var todaySummary: String {
        guard let rise = controller.todaySunrise, let set = controller.todaySunset else { return "No location" }
        return "Sunrise \(rise.formatted(date: .omitted, time: .shortened)) · Sunset \(set.formatted(date: .omitted, time: .shortened))"
    }

    private var locationSummary: String {
        guard let lat = prefs.latitude, let lon = prefs.longitude else { return "Not set" }
        return String(format: "%.2f, %.2f", lat, lon)
    }

    private func saveManual() {
        guard let lat = Double(latText.replacingOccurrences(of: ",", with: ".")), (-90...90).contains(lat),
              let lon = Double(lonText.replacingOccurrences(of: ",", with: ".")), (-180...180).contains(lon) else {
            locationError = "Enter latitude (−90…90) and longitude (−180…180)."
            return
        }
        locationError = nil
        prefs.latitude = lat
        prefs.longitude = lon
    }

    private func locate() {
        locating = true
        locationError = nil
        AppController.shared.location.requestOnce { result in
            locating = false
            switch result {
            case .success(let c):
                prefs.latitude = c.latitude
                prefs.longitude = c.longitude
                latText = String(c.latitude)
                lonText = String(c.longitude)
            case .failure(let error):
                locationError = error.localizedDescription
            }
        }
    }
}

extension View {
    /// Same height for every settings row, for an even rhythm (as in the Ambilight app).
    func settingsRow() -> some View { frame(minHeight: 24) }
}
