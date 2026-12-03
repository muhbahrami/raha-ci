import AVFoundation
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main
struct KamhajmApp: App {
    init() {
        Kit.setup(app: "kamhajm", name: "کم‌حجم", accent: Theme.primary)
        let std = UINavigationBarAppearance(); std.configureWithDefaultBackground()
        std.titleTextAttributes = [.font: Fa.uiFont(17, bold: true)]; std.largeTitleTextAttributes = [.font: Fa.uiFont(30, bold: true)]
        let edge = UINavigationBarAppearance(); edge.configureWithTransparentBackground()
        edge.titleTextAttributes = std.titleTextAttributes; edge.largeTitleTextAttributes = std.largeTitleTextAttributes
        UINavigationBar.appearance().standardAppearance = std
        UINavigationBar.appearance().scrollEdgeAppearance = edge
        UISegmentedControl.appearance().setTitleTextAttributes([.font: Fa.uiFont(13, bold: true)], for: .normal)
    }
    var body: some Scene {
        WindowGroup {
            Home().rtl().tint(Theme.primary)
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : nil)
        }
    }
}

/// ویدیو از گالری به‌صورتِ فایل (کپی در پوشهٔ موقت).
struct Movie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { m in SentTransferredFile(m.url) } importing: { f in
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + (f.file.pathExtension.isEmpty ? "mov" : f.file.pathExtension))
            try FileManager.default.copyItem(at: f.file, to: dst)
            return Movie(url: dst)
        }
    }
}

struct Item: Identifiable {
    let id = UUID()
    var isVideo: Bool
    var thumb: UIImage?
    var before: Int64
    var after: Int64?
    var out: URL?
    var progress: Double = 0
    var failed = false
    var source: URL?          // ویدیو
    var image: UIImage?       // عکس
}

@MainActor
final class Job: ObservableObject {
    static let shared = Job()
    @Published var items: [Item] = Demo.items
    @Published var running = false
    @Published var saved = false
    @Published var quality = UserDefaults.standard.object(forKey: "q") as? Int ?? 1 { didSet { UserDefaults.standard.set(quality, forKey: "q") } }   // ۰ کیفیتِ بالا … ۲ کم‌حجم‌ترین
    @Published var maxSide = UserDefaults.standard.object(forKey: "max") as? Int ?? 1600 { didSet { UserDefaults.standard.set(maxSide, forKey: "max") } }
    @Published var videoPreset = UserDefaults.standard.object(forKey: "vp") as? Int ?? 1 { didSet { UserDefaults.standard.set(videoPreset, forKey: "vp") } }   // ۴۸۰p / ۷۲۰p / ۱۰۸۰p

    var totalBefore: Int64 { items.reduce(0) { $0 + $1.before } }
    var totalAfter: Int64 { items.reduce(0) { $0 + ($1.after ?? $1.before) } }
    var done: Bool { !items.isEmpty && items.allSatisfy { $0.after != nil || $0.failed } }

    func load(_ picks: [PhotosPickerItem]) async {
        items = []; saved = false
        for p in picks {
            if p.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                if let m = try? await p.loadTransferable(type: Movie.self) {
                    let size = (try? m.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    items.append(Item(isVideo: true, thumb: await Self.videoThumb(m.url), before: Int64(size), source: m.url))
                }
            } else if let d = try? await p.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                items.append(Item(isVideo: false, thumb: img.preparingThumbnail(of: CGSize(width: 200, height: 200)), before: Int64(d.count), image: img))
            }
        }
    }

    static func videoThumb(_ u: URL) async -> UIImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 300, height: 300)
        return (try? g.copyCGImage(at: .zero, actualTime: nil)).map { UIImage(cgImage: $0) }
    }

    func run() async {
        guard !running else { return }
        running = true; saved = false
        defer { running = false }
        for i in items.indices where items[i].after == nil {
            if items[i].isVideo { await video(i) } else { photo(i) }
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func photo(_ i: Int) {
        guard let img = items[i].image else { items[i].failed = true; return }
        let side = CGFloat(maxSide)
        let k = min(1, side / max(img.size.width * img.scale, img.size.height * img.scale))
        let sz = CGSize(width: (img.size.width * img.scale * k).rounded(), height: (img.size.height * img.scale * k).rounded())
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let small = UIGraphicsImageRenderer(size: sz, format: f).image { _ in img.draw(in: CGRect(origin: .zero, size: sz)) }
        let q: CGFloat = [0.82, 0.68, 0.5][quality]
        guard let d = small.jpegData(compressionQuality: q) else { items[i].failed = true; return }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("kamhajm-\(i)-\(UUID().uuidString.prefix(4)).jpg")
        try? d.write(to: u)
        if Int64(d.count) >= items[i].before {   // بزرگ‌تر نشود
            items[i].after = items[i].before; items[i].out = nil
        } else { items[i].after = Int64(d.count); items[i].out = u }
        items[i].progress = 1
    }

    private func video(_ i: Int) async {
        guard let src = items[i].source else { items[i].failed = true; return }
        let preset = [AVAssetExportPreset640x480, AVAssetExportPreset1280x720, AVAssetExportPreset1920x1080][videoPreset]
        let asset = AVURLAsset(url: src)
        guard let ex = AVAssetExportSession(asset: asset, presetName: preset) else { items[i].failed = true; return }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("kamhajm-\(UUID().uuidString.prefix(6)).mp4")
        ex.outputURL = out; ex.outputFileType = .mp4; ex.shouldOptimizeForNetworkUse = true
        let tick = Task { @MainActor in
            while !Task.isCancelled { items[i].progress = Double(ex.progress); try? await Task.sleep(nanoseconds: 300_000_000) }
        }
        await ex.export()
        tick.cancel()
        if ex.status == .completed, let sz = try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            if Int64(sz) >= items[i].before { items[i].after = items[i].before } else { items[i].after = Int64(sz); items[i].out = out }
            items[i].progress = 1
        } else { items[i].failed = true }
    }

    func saveAll() {
        let outs = items.compactMap { $0.out }
        guard !outs.isEmpty else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in
            guard st == .authorized || st == .limited else { return }
            PHPhotoLibrary.shared().performChanges({
                for u in outs {
                    let r = PHAssetCreationRequest.forAsset()
                    r.addResource(with: u.pathExtension == "mp4" ? .video : .photo, fileURL: u, options: nil)
                }
            }) { ok, _ in Task { @MainActor in self.saved = ok } }
        }
    }
}

struct Home: View {
    @StateObject private var job = Job.shared
    @State private var picks: [PhotosPickerItem] = []
    @State private var settings = false
    @State private var share = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    KitNoticeBar()
                    if job.items.isEmpty { hero } else { results }
                    options
                    AdBanner(placement: "home")
                }.padding(16)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("کم‌حجم")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button { settings = true } label: { Image(systemName: "gearshape") } }
                if !job.items.isEmpty {
                    ToolbarItem(placement: .navigationBarLeading) {
                        PhotosPicker(selection: $picks, maxSelectionCount: 30, matching: .any(of: [.images, .videos])) { Image(systemName: "plus") }
                    }
                }
            }
            .onChange(of: picks) { p in guard !p.isEmpty else { return }; Task { await job.load(p); picks = []; await job.run() } }
            .sheet(isPresented: $share) { ShareSheet(items: job.items.compactMap { $0.out }) }
            .sheet(isPresented: $settings) {
                NavigationStack { KitSettingsView(shareText: "کم‌حجم؛ حجمِ عکس و ویدیو را برای فرستادن چند برابر کم کن، رایگان: https://rahadata.ir/apps/kamhajm/") }.rtl()
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("عکس و ویدیو را سبک کن").font(Fa.font(20, bold: true)).foregroundColor(.white)
            Text("برای فرستادن در پیام‌رسان، آپلود در سایت یا آزاد کردنِ جای گوشی؛ همه روی خودِ گوشی، بدونِ آپلود.")
                .font(Fa.font(13)).foregroundColor(.white.opacity(0.92)).fixedSize(horizontal: false, vertical: true)
            PhotosPicker(selection: $picks, maxSelectionCount: 30, matching: .any(of: [.images, .videos])) {
                Label("انتخابِ عکس یا ویدیو", systemImage: "photo.stack").font(Fa.font(15, bold: true)).foregroundColor(Theme.gradC)
                    .padding(.horizontal, 18).padding(.vertical, 11).background(Capsule().fill(.white))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.gradient))
    }

    private var results: some View {
        VStack(spacing: 12) {
            let saving = job.totalBefore > 0 ? Double(job.totalBefore - job.totalAfter) / Double(job.totalBefore) * 100 : 0
            VStack(spacing: 6) {
                Text(job.done ? "\(Fa.num(saving)) ٪ کم‌حجم‌تر" : "در حالِ کم‌حجم‌کردن…").font(Fa.font(26, bold: true)).foregroundColor(Theme.primary)
                Text("\(Fa.bytes(job.totalBefore))  ←  \(Fa.bytes(job.totalAfter))").font(Fa.font(14, bold: true)).foregroundColor(Theme.muted)
            }.frame(maxWidth: .infinity).card()
            ForEach(job.items) { it in
                HStack(spacing: 12) {
                    Image(uiImage: it.thumb ?? UIImage()).resizable().scaledToFill().frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(alignment: .bottomLeading) { if it.isVideo { Image(systemName: "video.fill").font(.system(size: 11)).foregroundColor(.white).padding(4) } }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Fa.bytes(it.before) + (it.after.map { "  ←  " + Fa.bytes($0) } ?? "")).font(Fa.font(14, bold: true))
                        if it.failed { Text("انجام نشد").font(Fa.font(12)).foregroundColor(Theme.danger) }
                        else if it.after == nil { ProgressView(value: it.progress) }
                        else if it.out == nil { Text("همین حالا هم کم‌حجم است").font(Fa.font(12)).foregroundColor(Theme.muted) }
                        else { Text("−" + Fa.num(Double(it.before - (it.after ?? 0)) / Double(max(1, it.before)) * 100) + "٪").font(Fa.font(12, bold: true)).foregroundColor(Color(hex: 0x10B981)) }
                    }
                    Spacer()
                }.card(10)
            }
            if job.done {
                HStack(spacing: 10) {
                    BigButton(title: job.saved ? "در گالری ذخیره شد ✓" : "ذخیره در گالری", icon: "square.and.arrow.down") { job.saveAll() }
                    Button { share = true } label: { Image(systemName: "square.and.arrow.up").font(.system(size: 20, weight: .bold)).frame(width: 54, height: 54)
                        .background(RoundedRectangle(cornerRadius: 17).fill(Theme.surface2)) }
                }
                Button("شروعِ دوباره") { job.items = [] }.font(Fa.font(14, bold: true))
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("تنظیمات").font(Fa.font(15, bold: true))
            Text("کیفیتِ عکس").font(Fa.font(12.5)).foregroundColor(Theme.muted)
            Picker("", selection: $job.quality) { Text("بالا").tag(0); Text("متوسط").tag(1); Text("کم‌حجم‌ترین").tag(2) }.pickerStyle(.segmented)
            Text("بیشترین اندازهٔ عکس").font(Fa.font(12.5)).foregroundColor(Theme.muted)
            Picker("", selection: $job.maxSide) { Text("۱۰۸۰").tag(1080); Text("۱۶۰۰").tag(1600); Text("۲۰۴۸").tag(2048); Text("اصلی").tag(10000) }.pickerStyle(.segmented)
            Text("کیفیتِ ویدیو").font(Fa.font(12.5)).foregroundColor(Theme.muted)
            Picker("", selection: $job.videoPreset) { Text("۴۸۰p").tag(0); Text("۷۲۰p").tag(1); Text("۱۰۸۰p").tag(2) }.pickerStyle(.segmented)
        }.card(14)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
