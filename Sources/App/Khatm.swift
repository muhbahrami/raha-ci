import SwiftUI
import UIKit

struct Khatm: Codable, Identifiable, Equatable {
    var id: String { code }
    let code: String
    let title: String
    let target: Int
    var count: Int
    var members: Int
    var mine: Bool
}

/// ختمِ گروهی: یکی می‌سازد، کد را می‌فرستد، همه ذکرهایشان را به همان ختم اضافه می‌کنند.
@MainActor
final class Khatms: ObservableObject {
    static let shared = Khatms()
    @Published var list: [Khatm] = []
    @Published var activeCode: String? = UserDefaults.standard.string(forKey: "khatm.active") { didSet { UserDefaults.standard.set(activeCode, forKey: "khatm.active") } }
    @Published var error: String?
    private var pending = 0
    private var flushTask: Task<Void, Never>?

    var active: Khatm? { list.first { $0.code == activeCode } }

    init() {
        if Demo.on { list = Demo.khatms; activeCode = list.first?.code; return }
        if let d = UserDefaults.standard.data(forKey: "khatms"), let v = try? JSONDecoder().decode([Khatm].self, from: d) { list = v }
    }
    private func persist() { if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: "khatms") } }

    private func call(_ path: String, _ body: [String: Any]? = nil) async throws -> Khatm {
        var r = URLRequest(url: ToolsApi.url(path))
        if let b = body { r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONSerialization.data(withJSONObject: b) }
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let m = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw ApiError(message: m ?? "ارتباط با سرور برقرار نشد.", code: code)
        }
        return try JSONDecoder().decode(Khatm.self, from: data)
    }

    private func upsert(_ k: Khatm) {
        if let i = list.firstIndex(where: { $0.code == k.code }) { var x = k; x.mine = list[i].mine || k.mine; list[i] = x } else { list.insert(k, at: 0) }
        persist()
    }

    func create(_ title: String, target: Int) async {
        error = nil
        do { let k = try await call("/v1/khatm/create", ["title": title, "target": target]); upsert(k); activeCode = k.code }
        catch { self.error = (error as? ApiError)?.message ?? "ختم ساخته نشد؛ اینترنت را بررسی کن." }
    }

    func join(_ code: String) async {
        error = nil
        let c = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard c.count == 6 else { error = "کد ۶ حرفی است."; return }
        do { let k = try await call("/v1/khatm/\(c)/join", [:]); upsert(k); activeCode = k.code }
        catch { self.error = (error as? ApiError)?.message ?? "ختمی با این کد پیدا نشد." }
    }

    func refresh() async {
        for k in list { if let n = try? await call("/v1/khatm/\(k.code)") { upsert(n) } }
    }

    /// هر ذکر در شمارنده؛ هر ۱۰ ذکر یا ۵ ثانیه یک‌بار به سرور می‌رود.
    func counted() {
        guard activeCode != nil, !Demo.on else { return }
        pending += 1
        if let i = list.firstIndex(where: { $0.code == activeCode }) { list[i].count += 1 }
        if pending >= 10 { flush() } else {
            flushTask?.cancel()
            flushTask = Task { try? await Task.sleep(nanoseconds: 5_000_000_000); if !Task.isCancelled { flush() } }
        }
    }

    func flush() {
        guard let code = activeCode, pending > 0 else { return }
        let n = pending; pending = 0
        Task { if let k = try? await call("/v1/khatm/\(code)/add", ["n": n]) { upsert(k) } else { pending += n } }
    }

    func leave(_ k: Khatm) { list.removeAll { $0.code == k.code }; if activeCode == k.code { activeCode = nil }; persist() }
}

struct KhatmView: View {
    @StateObject private var k = Khatms.shared
    @State private var title = ""
    @State private var target = "14000"
    @State private var code = ""
    @State private var busy = false

    var body: some View {
        List {
            Section {
                Text("با خانواده و دوستان یک ختم بسازید (مثلاً ۱۴ هزار صلوات)؛ کد را بفرست و هر کس با شمارندهٔ خودش ذکر بگوید، همه روی یک عدد جمع می‌شود.")
                    .font(Fa.font(12.5)).foregroundColor(Theme.muted)
            }
            if !k.list.isEmpty {
                Section("ختم‌های من") {
                    ForEach(k.list) { x in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(x.title).font(Fa.font(15, bold: true))
                                Spacer()
                                if k.activeCode == x.code { Text("فعال").font(Fa.font(11, bold: true)).foregroundColor(.white).padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Theme.primary)) }
                            }
                            ProgressView(value: Double(min(x.count, x.target)), total: Double(max(1, x.target))).tint(Theme.primary)
                            HStack {
                                Text(Fa.num(x.count) + " از " + Fa.num(x.target)).font(Fa.font(12.5, bold: true))
                                Spacer()
                                Text(Fa.num(x.members) + " نفر · کد " + x.code).font(Fa.font(12)).foregroundColor(Theme.muted)
                            }
                            HStack(spacing: 14) {
                                Button(k.activeCode == x.code ? "فعال است" : "شمارش برای این ختم") { k.activeCode = x.code }.disabled(k.activeCode == x.code)
                                ShareLink(item: "در ختمِ «\(x.title)» شریک شو 🤲\nدر اپِ «تسبیح» بخشِ ختمِ گروهی، این کد را وارد کن: \(x.code)\nدانلود: https://rahadata.ir/apps/tasbih/") { Text("دعوت") }
                            }.font(Fa.font(13, bold: true)).buttonStyle(.borderless)
                        }.padding(.vertical, 4)
                        .swipeActions { Button(role: .destructive) { k.leave(x) } label: { Label("حذف", systemImage: "trash") } }
                    }
                }
            }
            Section("ختمِ تازه") {
                TextField("عنوان (مثلاً صلوات برای شفای مادر)", text: $title)
                TextField("تعدادِ هدف", text: $target).keyboardType(.numberPad)
                Button("ساختن") {
                    let t = Int(Fa.parse(target) ?? 0)
                    guard title.count >= 2, t > 0 else { return }
                    busy = true; Task { await k.create(title, target: t); busy = false; title = "" }
                }.disabled(busy)
            }
            Section("پیوستن با کد") {
                TextField("کدِ ۶ حرفی", text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
                Button("پیوستن") { busy = true; Task { await k.join(code); busy = false; code = "" } }.disabled(busy)
            }
            if let e = k.error { Section { Text(e).foregroundColor(Theme.danger) } }
            Section { AdBanner(placement: "khatm") }
        }
        .font(Fa.font(14))
        .navigationTitle("ختمِ گروهی")
        .refreshable { await k.refresh() }
        .task { await k.refresh() }
    }
}
