import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// تبِ «ترجمه»: متن، عکس (دوربین/گالری)، صدا و سند.
struct TranslateView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var store: Store
    @State private var text = Demo.on ? Demo.sampleText : ""
    @State private var busy: Kind?
    @State private var result: Item? = Demo.on ? Demo.sampleResult : nil
    @State private var picking: Side?
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showRecorder = false
    @FocusState private var focused: Bool

    enum Side: Identifiable { case src, dst; var id: Int { self == .src ? 0 : 1 } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LangBar(src: store.src, dst: store.dst, pick: { picking = $0 }, swap: swap)
                    inputCard
                    captureRow
                    styleRow
                    PrimaryButton(title: busy == .text ? "در حالِ ترجمه…" : "ترجمه کن", icon: "arrow.left.arrow.right",
                                  busy: busy == .text, disabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy != nil) {
                        Task { await translate() }
                    }
                    CostLine(kind: "text")
                    if let b = busy, b != .text { ThinkingCard(title: b == .photo ? "متنِ عکس را می‌خوانم و ترجمه می‌کنم…" : "صدا را می‌شنوم و ترجمه می‌کنم…") }
                    if let r = result {
                        ResultCard(item: r, onContinue: { cont(r) })
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(16).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Backdrop())
            .navigationTitle("ترجمه‌یار")
            .walletToolbar(app)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(value: Route.settings) { Image(systemName: "gearshape") }
                }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("بستن") { focused = false } }
            }
            .tarjomeDestinations()
            .sheet(item: $picking) { side in
                LangPicker(selected: side == .src ? store.src : store.dst, allowAuto: side == .src) { code in
                    if side == .src { store.src = code } else { store.dst = code }
                    store.use(code)
                    if store.src == store.dst, store.dst != "fa" { store.src = "auto" }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { img in showCamera = false; if let i = img { Task { await sendPhoto(i) } } }.ignoresSafeArea()
            }
            .sheet(isPresented: $showRecorder) {
                RecorderSheet(dst: store.dst) { data in
                    showRecorder = false
                    if let d = data { Task { await sendVoice(d) } }
                }
                .presentationDetents([.medium])
            }
            .onChange(of: photoItem) { it in
                guard let it else { return }
                Task {
                    if let d = try? await it.loadTransferable(type: Data.self), let img = UIImage(data: d) { await sendPhoto(img) }
                    photoItem = nil
                }
            }
        }
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("متن را بنویس یا بچسبان…").font(Theme.font(15)).foregroundColor(Theme.muted.opacity(0.7))
                        .padding(.horizontal, 5).padding(.vertical, 8)
                }
                TextEditor(text: $text).font(LangText.looksRTL(text) ? Theme.font(16) : .system(size: 16))
                    .scrollContentBackground(.hidden).frame(minHeight: 130, maxHeight: 260)
                    .environment(\.layoutDirection, LangText.looksRTL(text) ? .rightToLeft : .leftToRight)
                    .focused($focused)
            }
            HStack(spacing: 14) {
                Button { if let p = UIPasteboard.general.string { text = p } } label: { Label("چسباندن", systemImage: "doc.on.clipboard") }
                if !text.isEmpty { Button(role: .destructive) { text = ""; result = nil } label: { Label("پاک", systemImage: "xmark") } }
                Spacer()
                Text(Fmt.count(text)).foregroundColor(Theme.muted)
            }
            .font(Theme.font(12, bold: true))
        }
        .card(radius: 20, padding: 12)
    }

    private var captureRow: some View {
        HStack(spacing: 10) {
            CaptureButton(title: "دوربین", icon: "camera.fill") {
                if UIImagePickerController.isSourceTypeAvailable(.camera) { showCamera = true } else { app.say("دوربین در دسترس نیست.") }
            }
            PhotosPicker(selection: $photoItem, matching: .images) {
                CaptureLabel(title: "عکس", icon: "photo.fill")
            }
            .buttonStyle(PressStyle())
            CaptureButton(title: "صدا", icon: "mic.fill") { showRecorder = true }
            NavigationLink(value: Route.doc) { CaptureLabel(title: "سند", icon: "doc.richtext.fill") }.buttonStyle(PressStyle())
        }
        .disabled(busy != nil)
    }

    private var styleRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(styles) { s in Chip(text: s.title, on: store.style == s.id) { store.style = s.id } }
            }
        }
    }

    private func swap() {
        Haptic.tap()
        let s = store.src == "auto" ? (result?.src.isEmpty == false ? result!.src : "fa") : store.src
        store.src = store.dst
        store.dst = s
        if let r = result, !r.text.isEmpty { text = r.text; result = nil }
    }

    private func cont(_ r: Item) {
        text = r.text
        store.src = r.dst
        store.dst = r.src.isEmpty || r.src == r.dst ? (r.dst == "fa" ? "en" : "fa") : r.src
        result = nil
    }

    private func finish(_ r: [String: Any], kind: Kind, source: String) {
        var it = Parse.item(r, kind: kind, dst: store.dst, source: source)
        if it.src.isEmpty, store.src != "auto" { it.src = store.src }
        guard !it.text.isEmpty else {
            app.say(it.notes.isEmpty ? "متنی برای ترجمه پیدا نشد." : it.notes)
            return
        }
        store.add(it)
        Haptic.success()
        withAnimation(.spring()) { result = it }
        app.charged(it.cost)
    }

    private func translate() async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        focused = false
        busy = .text
        defer { busy = nil }
        do { finish(try await Api.shared.translate(t, src: store.src, dst: store.dst, style: store.style), kind: .text, source: t) }
        catch { app.handle(error) }
    }

    private func sendPhoto(_ img: UIImage) async {
        guard let jpeg = img.scaled(maxSide: 1800).jpegData(compressionQuality: 0.82) else { return }
        busy = .photo; result = nil
        defer { busy = nil }
        do { finish(try await Api.shared.photo(jpeg, dst: store.dst, style: store.style), kind: .photo, source: "") }
        catch { app.handle(error) }
    }

    private func sendVoice(_ wav: Data) async {
        busy = .voice; result = nil
        defer { busy = nil }
        do { finish(try await Api.shared.voice(wav, mime: "audio/wav", dst: store.dst, style: store.style), kind: .voice, source: "") }
        catch { app.handle(error) }
    }
}

// MARK: - اجزا

struct LangBar: View {
    let src: String
    let dst: String
    let pick: (TranslateView.Side) -> Void
    let swap: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            side(src, .src)
            Button(action: swap) {
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                    .frame(width: 40, height: 40).background(Circle().fill(Theme.gradient))
            }
            .buttonStyle(PressStyle()).accessibilityLabel("جابه‌جاییِ زبان‌ها")
            side(dst, .dst)
        }
    }
    private func side(_ code: String, _ s: TranslateView.Side) -> some View {
        Button { pick(s) } label: {
            HStack(spacing: 6) {
                Text(code == "auto" ? "✨" : (Langs.by(code)?.flag ?? "🌐"))
                Text(Langs.name(code)).font(Theme.font(14, bold: true)).foregroundColor(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundColor(Theme.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke))
        }
        .buttonStyle(PressStyle())
    }
}

struct CaptureLabel: View {
    let title: String
    let icon: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.gradient)
            Text(title).font(Theme.font(12, bold: true)).foregroundColor(Theme.text)
        }
        .frame(maxWidth: .infinity, minHeight: 66)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.stroke))
    }
}

struct CaptureButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    var body: some View {
        Button(action: { Haptic.tap(); action() }) { CaptureLabel(title: title, icon: icon) }.buttonStyle(PressStyle())
    }
}

struct CostLine: View {
    @EnvironmentObject private var app: AppModel
    let kind: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: app.wallet.freeAvailable ? "gift.fill" : "info.circle")
            Text(app.wallet.freeAvailable ? "اولین ترجمه‌ات رایگان است."
                 : "هزینه به‌اندازهٔ طولِ متن از کیف‌پول کم می‌شود؛ اگر ناموفق شد برمی‌گردد.")
        }
        .font(Theme.font(11.5)).foregroundColor(Theme.muted)
    }
}

/// کارتِ نتیجه: ترجمه، جایگزین‌ها، توضیح و دکمه‌ها.
struct ResultCard: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var store: Store
    let item: Item
    var onContinue: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Pill(text: (Langs.by(item.dst)?.flag ?? "") + " " + Langs.name(item.dst), icon: nil)
                if !item.src.isEmpty { Text("از " + Langs.name(item.src)).font(Theme.font(11.5)).foregroundColor(Theme.muted) }
                Spacer()
                if item.cost > 0 { Text(Fmt.toman(rial: item.cost)).font(Theme.font(11)).foregroundColor(Theme.muted) }
            }
            if !item.source.isEmpty && item.kind != .text {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.kind == .voice ? "شنیده‌شده:" : "متنِ عکس:").font(Theme.font(11.5, bold: true)).foregroundColor(Theme.muted)
                    LangText(text: item.source, lang: item.src, size: 13.5, color: Theme.muted)
                }
                Divider()
            }
            if item.lines.isEmpty {
                LangText(text: item.text, lang: item.dst, size: 18, bold: false)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(item.lines.enumerated()), id: \.offset) { _, l in
                        VStack(alignment: .leading, spacing: 3) {
                            LangText(text: l.dst, lang: item.dst, size: 15.5, bold: true)
                            LangText(text: l.src, lang: item.src, size: 12.5, color: Theme.muted)
                            if !l.note.isEmpty { Text(l.note).font(Theme.font(12.5)).foregroundColor(Theme.primary).fixedSize(horizontal: false, vertical: true) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface2.opacity(0.6)))
                    }
                }
            }
            if !item.alts.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ترجمه‌های دیگر").font(Theme.font(12, bold: true)).foregroundColor(Theme.muted)
                    ForEach(item.alts, id: \.self) { a in
                        Button { UIPasteboard.general.string = a; app.say("کپی شد") } label: {
                            LangText(text: "• " + a, lang: item.dst, size: 14.5, color: Theme.text)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !item.notes.isEmpty {
                Label { Text(item.notes).font(Theme.font(12.5)).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "lightbulb.fill") }
                    .foregroundColor(Theme.warnText).padding(10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.warnBg))
            }
            HStack(spacing: 10) {
                action("کپی", "doc.on.doc") { UIPasteboard.general.string = item.text; app.say("کپی شد") }
                ShareLink(item: item.text) { actionLabel("اشتراک", "square.and.arrow.up") }
                action(isStarred ? "نشان‌شده" : "نشان", isStarred ? "star.fill" : "star") { store.toggleStar(item) }
                if let c = onContinue { action("ادامه", "arrow.uturn.backward") { c() } }
            }
        }
        .card()
    }

    private var isStarred: Bool { store.items.first { $0.id == item.id }?.starred ?? item.starred }

    private func action(_ t: String, _ i: String, _ f: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); f() } label: { actionLabel(t, i) }.buttonStyle(PressStyle())
    }
    private func actionLabel(_ t: String, _ i: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: i).font(.system(size: 15, weight: .semibold))
            Text(t).font(Theme.font(11, bold: true))
        }
        .foregroundColor(Theme.primary).frame(maxWidth: .infinity, minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface2))
    }
}

/// انتخابِ زبان: اخیر + همه، با جست‌وجو.
struct LangPicker: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: Store
    let selected: String
    let allowAuto: Bool
    let done: (String) -> Void
    @State private var q = ""

    var body: some View {
        NavigationStack {
            List {
                if allowAuto && q.isEmpty { row("auto", "✨", "تشخیصِ خودکار") }
                if q.isEmpty {
                    Section("اخیر") { ForEach(store.recent.compactMap(Langs.by)) { l in row(l.id, l.flag, l.name) } }
                }
                Section(q.isEmpty ? "همهٔ زبان‌ها" : "نتیجه") {
                    ForEach(Langs.all.filter { q.isEmpty || $0.name.contains(q) || $0.id.contains(q.lowercased()) }) { l in row(l.id, l.flag, l.name) }
                }
            }
            .searchable(text: $q, prompt: "جست‌وجوی زبان")
            .navigationTitle("انتخابِ زبان").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("بستن") { dismiss() } } }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .font(Theme.font(15))
    }

    private func row(_ code: String, _ flag: String, _ name: String) -> some View {
        Button { done(code); dismiss() } label: {
            HStack {
                Text(flag); Text(name).foregroundColor(Theme.text)
                Spacer()
                if code == selected { Image(systemName: "checkmark").foregroundColor(Theme.primary) }
            }
        }
    }
}

// MARK: - دوربین و صدا

struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coord { Coord(done) }
    final class Coord: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(_ d: @escaping (UIImage?) -> Void) { done = d }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

extension UIImage {
    func scaled(maxSide: CGFloat) -> UIImage {
        let m = max(size.width, size.height)
        guard m > maxSide else { return self }
        let k = maxSide / m
        let s = CGSize(width: (size.width * k).rounded(), height: (size.height * k).rounded())
        let f = UIGraphicsImageRendererFormat.default(); f.scale = 1
        return UIGraphicsImageRenderer(size: s, format: f).image { _ in draw(in: CGRect(origin: .zero, size: s)) }
    }
}

/// ضبطِ صدا (WAVِ ۱۶ کیلوهرتز، حداکثر ۲ دقیقه و نیم) و ارسال برای ترجمه.
@MainActor
final class Recorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published var seconds = 0
    @Published var level: Float = 0
    @Published var recording = false
    @Published var denied = false
    private var rec: AVAudioRecorder?
    private var timer: Timer?
    static let maxSeconds = 150
    private var url: URL { FileManager.default.temporaryDirectory.appendingPathComponent("tarjome-voice.wav") }

    func start() async {
        let ok = await withCheckedContinuation { c in AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) } }
        guard ok else { denied = true; return }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth])
            try s.setActive(true)
            let r = try AVAudioRecorder(url: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
                                                            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                                                            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false])
            r.isMeteringEnabled = true
            r.record()
            rec = r; recording = true; seconds = 0
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let r = self.rec else { return }
                    r.updateMeters()
                    self.level = max(0, (r.averagePower(forChannel: 0) + 50) / 50)
                    self.seconds = Int(r.currentTime)
                    if self.seconds >= Recorder.maxSeconds { _ = self.stop() }
                }
            }
        } catch { recording = false }
    }

    func stop() -> Data? {
        timer?.invalidate(); timer = nil
        rec?.stop(); rec = nil; recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        return try? Data(contentsOf: url)
    }

    func cancel() { _ = stop() }
}

struct RecorderSheet: View {
    let dst: String
    let done: (Data?) -> Void
    @StateObject private var r = Recorder()

    var body: some View {
        VStack(spacing: 18) {
            Text(r.denied ? "اجازهٔ میکروفون داده نشده" : (r.recording ? "در حالِ شنیدن…" : "آماده"))
                .font(Theme.font(17, bold: true)).foregroundColor(Theme.text).padding(.top, 22)
            Text("به هر زبانی صحبت کن؛ به «\(Langs.name(dst))» ترجمه می‌شود.").font(Theme.font(13)).foregroundColor(Theme.muted)
            ZStack {
                Circle().fill(Theme.primary.opacity(0.12)).frame(width: 120 + CGFloat(r.level) * 60)
                    .animation(.easeOut(duration: 0.1), value: r.level)
                Button {
                    if r.recording { let d = r.stop(); done(d.flatMap { $0.count > 8000 ? $0 : nil }) }
                    else { Task { await r.start() } }
                } label: {
                    Image(systemName: r.recording ? "stop.fill" : "mic.fill").font(.system(size: 34, weight: .bold)).foregroundColor(.white)
                        .frame(width: 96, height: 96).background(Circle().fill(Theme.gradient))
                }
                .buttonStyle(PressStyle())
            }
            .frame(height: 190)
            Text(Fmt.num(r.seconds / 60) + ":" + Fmt.fa(String(format: "%02d", r.seconds % 60)) + "  /  ۲:۳۰")
                .font(Theme.font(14, bold: true)).foregroundColor(Theme.muted)
            if r.denied {
                Button("بازکردنِ تنظیمات") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    .font(Theme.font(14, bold: true))
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .task { if !Demo.on { await r.start() } }
        .onDisappear { if r.recording { r.cancel() } }
    }
}
