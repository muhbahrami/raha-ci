import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var relay = Prefs.relayURL
    @State private var ip = Prefs.manualHostIP
    @State private var keep = Prefs.keepAlive
    @State private var keepLoc = Prefs.keepAliveLocation

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { CellularView() } label: {
                        Label("Cellular", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
                Section("Connection") {
                    LabeledContent("Status", value: model.activeKind == nil ? "Not Connected" : "Connected")
                    LabeledContent("Android", value: model.paired?.name ?? "—")
                    if let k = model.activeKind { LabeledContent("Path", value: k.title) }
                    if let r = model.rttMs { LabeledContent("RTT", value: "\(r) ms") }
                    NavigationLink("Personal Hotspot") { HotspotGuideView() }
                    NavigationLink("Diagnostics") { DiagnosticsView() }
                }
                Section("Advanced") {
                    TextField("Relay URL", text: $relay).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .environment(\.layoutDirection, .leftToRight)
                    TextField("Android IP (optional)", text: $ip).keyboardType(.numbersAndPunctuation)
                        .environment(\.layoutDirection, .leftToRight)
                    Button("Save and Reconnect") {
                        Prefs.relayURL = relay
                        Prefs.manualHostIP = ip
                        model.connectIfPaired()
                    }
                }
                Section(header: Text("Background"),
                        footer: Text("Keeps Pol reachable for incoming calls while it is in the background. Uses about 2–4% battery per hour. Bluetooth nearby is always on.")) {
                    Toggle("Stay Connected (Audio)", isOn: $keep).onChange(of: keep) { v in
                        Prefs.keepAlive = v
                        model.applyKeepAlive()
                    }
                    Toggle("Wake with Location", isOn: $keepLoc).onChange(of: keepLoc) { v in
                        Prefs.keepAliveLocation = v
                        model.applyKeepAlive()
                    }
                }
                Section(header: Text("Backup Notifications"),
                        footer: Text("1. In Safari, tap Share › Add to Home Screen.\n2. Open the web app from the Home Screen.\n3. Tap Enable Call Alerts. (iOS 16.4 or later.)")) {
                    Button("Open in Safari") {
                        if let ps = model.paired?.pairSecret, let u = PolWakeLink.url(pairSecret: ps) {
                            UIApplication.shared.open(u)
                        }
                    }.disabled(model.paired?.pairSecret == nil)
                }
                Section {
                    Button("Pair Again") { model.showPairing = true }
                    Button("Unpair", role: .destructive) { model.unpair() }
                }
                if let e = model.lastError { Section("Last Error") { Text(e) } }
            }
            .navigationTitle("Settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct HotspotGuideView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        List {
            Section("Steps") {
                Text("1. Turn on the hotspot on your Android phone.")
                Text("2. Join that Wi-Fi network on this iPhone.")
                Text("3. Pol connects automatically.")
            }
            if let h = model.hotspot {
                Section("Hotspot") {
                    LabeledContent("Network", value: h.ssid ?? "—")
                    LabeledContent("Password", value: h.pass ?? "—")
                    LabeledContent("On", value: (h.on ?? false) ? "Yes" : "No")
                }
            } else {
                Section { Text("No hotspot info from Android yet.").foregroundColor(.secondary) }
            }
        }
        .navigationTitle("Personal Hotspot")
    }
}

struct DiagnosticsView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        List {
            Section("Status") {
                LabeledContent("Active Path", value: model.activeKind?.title ?? "—")
                LabeledContent("RTT", value: model.rttMs.map { "\($0) ms" } ?? "—")
                Text(model.audio.running ? model.audio.statsLine : "No active call").font(.caption)
            }
            Section("Paths") { ForEach(model.linkRows, id: \.self) { Text($0).font(.caption) } }
            Section("Log") {
                ForEach(Array(model.diagLog.enumerated().reversed()), id: \.offset) { Text($0.element).font(.caption2) }
            }
            Section { Button("Copy Log") { UIPasteboard.general.string = model.diagLog.joined(separator: "\n") } }
        }
        .navigationTitle("Diagnostics")
    }
}
