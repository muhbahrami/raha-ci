import SwiftUI

/// مثلِ «Settings › Cellular» ِ آیفون، برای گوشیِ اندروید: حالتِ پرواز (Wi-Fi روشن می‌ماند)، دادهٔ همراه،
/// خطِ داده، خطِ پیش‌فرضِ تماس و پیامک و کدهای دستوری
struct CellularView: View {
    @EnvironmentObject var model: AppModel

    private var d: DevMsg? { model.device }
    private var name: String { model.paired?.name ?? "Android" }

    var body: some View {
        Form {
            Section(footer: Text("Turns off only the SIM radio on \(name). Wi-Fi and Bluetooth stay on, so Pol stays connected. Calls and texts won't arrive while it's on.")) {
                Toggle(isOn: Binding(get: { d?.airplane ?? false }, set: { model.setDevice(airplane: $0) })) {
                    Label { Text("Airplane Mode") } icon: { tile("airplane", .orange) }
                }
                LabeledContent {
                    Text(d?.wifi == true ? "Connected" : "Not Connected").foregroundColor(.iosSecondary)
                } label: { Label { Text("Wi-Fi") } icon: { tile("wifi", .blue) } }
            }
            Section(footer: Text(d?.wifi == true ? "Mobile data on \(name)." : "\(name) is using mobile data for Pol. Connect it to Wi-Fi before turning Cellular Data off.")) {
                Toggle(isOn: Binding(get: { d?.data ?? true }, set: { model.setDevice(data: $0) })) {
                    Label { Text("Cellular Data") } icon: { tile("antenna.radiowaves.left.and.right", .green) }
                }
                if model.sims.count >= 2 {
                    Picker("Cellular Data", selection: Binding(get: { d?.dataSlot ?? model.sims.first?.slot ?? 0 }, set: { model.setDevice(dataSlot: $0) })) {
                        ForEach(model.sims) { s in Text(model.simName(s.slot)).tag(s.slot) }
                    }
                }
            }
            Section(header: Text("SIMs"), footer: Text("Choose which line Pol uses by default. You can still pick a line for each call or message.")) {
                ForEach(model.sims) { s in
                    HStack {
                        Image(systemName: s.slot == 0 ? "1.square.fill" : "2.square.fill").foregroundColor(.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.simName(s.slot))
                            if let c = s.carrier, !c.isEmpty, c != s.label { Text(c).font(.system(size: 13)).foregroundColor(.iosSecondary) }
                        }
                        Spacer()
                        if d?.dataSlot == s.slot { Text("Data").font(.system(size: 13)).foregroundColor(.iosSecondary) }
                    }
                }
                if model.sims.isEmpty { Text("No active SIM").foregroundColor(.iosSecondary) }
                if model.sims.count >= 2 {
                    Picker("Default Voice Line", selection: $model.voiceSlot) {
                        Text("Same as \(name)").tag(-1)
                        ForEach(model.sims) { s in Text(model.simName(s.slot)).tag(s.slot) }
                    }
                    Picker("Text Messages", selection: $model.smsSlot) {
                        Text("Same as \(name)").tag(-1)
                        ForEach(model.sims) { s in Text(model.simName(s.slot)).tag(s.slot) }
                    }
                }
            }
        }
        .navigationTitle("Cellular").navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .top) { if model.devBusy { ProgressView().padding(.top, 8) } }
        .onAppear { model.refreshDevice() }
        .refreshable { model.refreshDevice() }
        .alert("Couldn't Change Setting", isPresented: Binding(get: { model.devError != nil }, set: { if !$0 { model.devError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.devError ?? "") }
    }

    private func tile(_ icon: String, _ c: Color) -> some View {
        Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
            .frame(width: 29, height: 29).background(RoundedRectangle(cornerRadius: 7).fill(c))
    }
}
