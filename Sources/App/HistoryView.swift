import SwiftUI
import UniformTypeIdentifiers

/// تبِ «تاریخچه».
struct HistoryTab: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var store: Store
    @State private var q = ""
    @State private var starredOnly = false

    private var list: [Item] {
        store.items.filter { (!starredOnly || $0.starred) && (q.isEmpty || $0.text.contains(q) || $0.source.contains(q) || $0.title.contains(q)) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.items.isEmpty {
                    EmptyState(icon: "clock.arrow.circlepath", text: "ترجمه‌هایت این‌جا می‌ماند (فقط روی همین گوشی).")
                } else {
                    List {
                        Picker("", selection: $starredOnly) { Text("همه").tag(false); Text("نشان‌شده‌ها").tag(true) }
                            .pickerStyle(.segmented).listRowBackground(Color.clear)
                        ForEach(list) { it in
                            NavigationLink(value: Route.item(it.id)) { ItemRow(item: it) }
                                .swipeActions {
                                    Button(role: .destructive) { store.remove(it) } label: { Label("حذف", systemImage: "trash") }
                                    Button { store.toggleStar(it) } label: { Label("نشان", systemImage: "star") }.tint(.orange)
                                }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .searchable(text: $q, prompt: "جست‌وجو در ترجمه‌ها")
                }
            }
            .background(Backdrop())
            .navigationTitle("تاریخچه")
            .walletToolbar(app)
            .tarjomeDestinations()
        }
    }
}

struct ItemRow: View {
    let item: Item
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind.icon).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                .frame(width: 36, height: 36).background(RoundedRectangle(cornerRadius: 10).fill(Theme.gradient))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.heading).font(Theme.font(14, bold: true)).foregroundColor(Theme.text).lineLimit(1)
                Text(item.text.replacingOccurrences(of: "\n", with: " ")).font(Theme.font(12.5)).foregroundColor(Theme.muted).lineLimit(1)
                HStack(spacing: 6) {
                    Text(Langs.name(item.src.isEmpty ? "auto" : item.src) + " ← " + Langs.name(item.dst))
                    Text("·"); Text(Fmt.jalali(item.created))
                }
                .font(Theme.font(10.5)).foregroundColor(Theme.muted.opacity(0.85))
            }
            if item.starred { Image(systemName: "star.fill").foregroundColor(.orange).font(.system(size: 12)) }
        }
        .padding(.vertical, 2)
    }
}

struct ItemView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var app: AppModel
    let id: UUID
    @State private var pdfURL: URL?

    var body: some View {
        ScrollView {
            if let it = store.items.first(where: { $0.id == id }) ?? (Demo.on ? Demo.sampleResult : nil) {
                VStack(alignment: .leading, spacing: 14) {
                    if it.kind == .text || it.kind == .doc {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("متنِ اصلی").font(Theme.font(12, bold: true)).foregroundColor(Theme.muted)
                            LangText(text: it.kind == .doc ? String(it.source.prefix(4000)) + (it.source.count > 4000 ? "…" : "") : it.source,
                                     lang: it.src, size: 14.5, color: Theme.muted)
                        }
                        .card()
                    }
                    ResultCard(item: it)
                    if it.kind == .doc || it.text.count > 600 {
                        SecondaryButton(title: "خروجیِ PDF", icon: "doc.fill") {
                            pdfURL = Html.pdf(Html.doc(title: it.heading, text: it.text, rtl: Langs.by(it.dst)?.rtl ?? true), name: it.heading)
                        }
                    }
                }
                .padding(16)
            }
        }
        .background(Backdrop())
        .navigationTitle("ترجمه").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $pdfURL) { u in ShareSheet(items: [u]) }
    }
}

extension URL: Identifiable { public var id: String { absoluteString } }

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// ترجمهٔ سند: PDF یا متنِ بلند؛ ترجمه در سرور انجام می‌شود و پیشرفت نمایش داده می‌شود.
struct DocTranslateView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var store: Store
    @State private var pdf: Data?
    @State private var name = ""
    @State private var text = ""
    @State private var picking = false
    @State private var job: String?
    @State private var progress = 0.0
    @State private var done: Item?
    @State private var starting = false
    @State private var picker: TranslateView.Side?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                InfoBlock(title: "ترجمهٔ سند", icon: "doc.richtext.fill") {
                    Text("فایلِ PDF (متنی، نه اسکن) یا متنِ بلند تا حدودِ ۵۰ صفحه. ساختارِ پاراگراف‌ها حفظ می‌شود و خروجیِ PDF می‌گیری. هزینه به‌اندازهٔ طولِ سند است.")
                        .font(Theme.font(13)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Text("ترجمه به:").font(Theme.font(13.5, bold: true))
                    Button { picker = .dst } label: { Pill(text: (Langs.by(store.dst)?.flag ?? "") + " " + Langs.name(store.dst), icon: "chevron.down") }
                    Spacer()
                }
                if let _ = pdf {
                    HStack {
                        Image(systemName: "doc.fill").foregroundColor(Theme.primary)
                        Text(name).font(Theme.font(13.5, bold: true)).lineLimit(1)
                        Spacer()
                        Button(role: .destructive) { pdf = nil; name = "" } label: { Image(systemName: "xmark.circle.fill") }
                    }
                    .card(radius: 16, padding: 12)
                } else {
                    SecondaryButton(title: "انتخابِ فایلِ PDF", icon: "folder.fill") { picking = true }
                    Text("یا متن را این‌جا بچسبان:").font(Theme.font(12.5)).foregroundColor(Theme.muted)
                    TextEditor(text: $text).font(Theme.font(14)).frame(minHeight: 160).scrollContentBackground(.hidden)
                        .padding(8).background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke))
                }
                if let j = job, done == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("در حالِ ترجمه… " + Fmt.num(Int(progress * 100)) + "٪").font(Theme.font(14, bold: true))
                        ProgressView(value: progress).tint(Theme.primary)
                        Text("می‌توانی از این صفحه بیرون بروی؛ نتیجه در تاریخچه ذخیره می‌شود.").font(Theme.font(11.5)).foregroundColor(Theme.muted)
                    }
                    .card().id(j)
                } else if done == nil {
                    PrimaryButton(title: "شروعِ ترجمه", icon: "play.fill", busy: starting,
                                  disabled: pdf == nil && text.trimmingCharacters(in: .whitespacesAndNewlines).count < 20) { Task { await start() } }
                }
                if let d = done {
                    ResultCard(item: d)
                    SecondaryButton(title: "خروجیِ PDF", icon: "doc.fill") {
                        if let u = Html.pdf(Html.doc(title: d.heading, text: d.text, rtl: Langs.by(d.dst)?.rtl ?? true), name: d.heading) {
                            let vc = UIActivityViewController(activityItems: [u], applicationActivities: nil)
                            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController?
                                .topMost.present(vc, animated: true)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Backdrop())
        .navigationTitle("ترجمهٔ سند").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf]) { r in
            guard case .success(let u) = r else { return }
            let ok = u.startAccessingSecurityScopedResource()
            defer { if ok { u.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: u) {
                if d.count > 20_000_000 { app.say("فایل بیش از ۲۰ مگابایت است."); return }
                pdf = d; name = u.deletingPathExtension().lastPathComponent
            }
        }
        .sheet(item: $picker) { _ in
            LangPicker(selected: store.dst, allowAuto: false) { store.dst = $0; store.use($0) }
        }
    }

    private func start() async {
        starting = true
        defer { starting = false }
        do {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let n = pdf != nil ? name : String(t.prefix(40))
            let r = try await Api.shared.docStart(pdf: pdf, text: pdf == nil ? t : nil, name: n, dst: store.dst, style: store.style)
            job = r.job; progress = 0
            await poll(r.job, title: n, source: t)
        } catch { app.handle(error) }
    }

    private func poll(_ j: String, title: String, source: String) async {
        for _ in 0..<600 {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let s = try? await Api.shared.docStatus(j) else { continue }
            progress = (s["progress"] as? NSNumber)?.doubleValue ?? progress
            let st = s["status"] as? String ?? "running"
            if st == "done" {
                var it = Item(kind: .doc, src: "", dst: store.dst, source: s["source"] as? String ?? source, text: s["text"] as? String ?? "")
                it.title = title; it.cost = (s["cost_rial"] as? NSNumber)?.intValue ?? 0
                store.add(it); done = it; job = nil
                Haptic.success(); app.charged(it.cost)
                return
            }
            if st == "failed" { job = nil; app.say(s["error"] as? String ?? "ترجمه انجام نشد."); return }
        }
    }
}

extension UIViewController {
    var topMost: UIViewController { presentedViewController?.topMost ?? self }
}

struct ChatMsg: Identifiable, Codable, Hashable { var id = UUID(); var user: Bool; var text: String }

/// تبِ «معلمِ زبان»: پرسش دربارهٔ واژه، اصطلاح، تلفظ و دستورِ زبان.
struct AskTab: View {
    @EnvironmentObject private var app: AppModel
    @State private var msgs: [ChatMsg] = Demo.on ? Demo.chat : []
    @State private var q = ""
    @State private var busy = false
    private let samples = ["فرقِ «affect» و «effect» چیست؟", "«Break a leg» یعنی چه؟", "در ترکی چطور مؤدبانه آدرس بپرسم؟", "حروفِ اضافهٔ in/on/at را ساده توضیح بده"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if msgs.isEmpty {
                                InfoBlock(title: "از معلمِ زبان بپرس", icon: "graduationcap.fill") {
                                    Text("معنای واژه و اصطلاح، تلفظ، دستورِ زبان و اینکه یک جمله را چطور طبیعی‌تر بگویی.")
                                        .font(Theme.font(13)).foregroundColor(Theme.muted)
                                    Flow(spacing: 8) { ForEach(samples, id: \.self) { s in Chip(text: s) { q = s } } }
                                }
                            }
                            ForEach(msgs) { m in bubble(m).id(m.id) }
                            if busy { WaitCard(text: "در حالِ نوشتنِ پاسخ…") }
                        }
                        .padding(16)
                    }
                    .onChange(of: msgs.count) { _ in if let l = msgs.last { withAnimation { proxy.scrollTo(l.id, anchor: .bottom) } } }
                }
                HStack(spacing: 8) {
                    TextField("سؤالت را بنویس…", text: $q, axis: .vertical).font(Theme.font(15)).lineLimit(1...4)
                        .padding(10).background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.stroke))
                    Button { Task { await send() } } label: {
                        Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                            .frame(width: 42, height: 42).background(Circle().fill(Theme.gradient))
                    }
                    .disabled(q.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                }
                .padding(12).background(.ultraThinMaterial)
            }
            .background(Backdrop())
            .navigationTitle("معلمِ زبان").navigationBarTitleDisplayMode(.inline)
            .walletToolbar(app)
            .toolbar { if !msgs.isEmpty { ToolbarItem(placement: .navigationBarTrailing) { Button("گفت‌وگوی تازه") { msgs = [] } } } }
        }
    }

    private func bubble(_ m: ChatMsg) -> some View {
        HStack {
            if !m.user { Spacer(minLength: 30) }
            Text(m.text).font(Theme.font(14.5)).foregroundColor(m.user ? .white : Theme.text).lineSpacing(4).textSelection(.enabled)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(m.user ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.surface)))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(m.user ? .clear : Theme.stroke))
            if m.user { Spacer(minLength: 30) }
        }
    }

    private func send() async {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let hist = msgs.suffix(6).map { ["role": $0.user ? "user" : "assistant", "text": $0.text] }
        msgs.append(ChatMsg(user: true, text: t)); q = ""
        busy = true
        defer { busy = false }
        do {
            let (a, cost) = try await Api.shared.ask(question: t, context: "", history: hist)
            msgs.append(ChatMsg(user: false, text: a))
            app.charged(cost)
        } catch {
            app.handle(error)
            if msgs.last?.user == true { q = msgs.removeLast().text }
        }
    }
}
