// Raha Support — shared ticket screen for our iOS apps (source: /home/rasta/raha-support/ios/SupportView.swift; copied into each app).
// Tickets, not chat: the user files a request, support answers; the user may add a follow-up or close it.
// Set once at launch:  SupportDesk.app = "<app id>";  SupportDesk.device = { <the app's device id> }
import PhotosUI
import SwiftUI
import UIKit

enum SupportDesk {
    static var app = ""
    static var device: () -> String = { "" }
    static let base = "https://proj.tizbin.org/support"
    static var showEngageToggle = false   // apps without a settings screen show «یادآوری روزانه» on the support page
    static func font(_ s: CGFloat, bold: Bool = false) -> Font { .custom(bold ? "Vazirmatn-Bold" : "Vazirmatn-Regular", size: s) }
}

struct SupportMessage: Decodable, Identifiable { let id: Int; let who: String; let body: String; let hasImage: Bool; let created: Int }
struct SupportTicket: Decodable, Identifiable {
    let id: String; let no: Int; let category: String; let categoryFa: String; let subject: String
    let status: String; let statusFa: String; let created: Int; let updated: Int; let unread: Bool; let messages: [SupportMessage]
}
private struct TicketList: Decodable { let items: [SupportTicket] }
private struct ErrBody: Decodable { let error: String? }

enum SupportApi {
    static func call<T: Decodable>(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> T {
        var c = URLComponents(string: SupportDesk.base + path)!
        c.queryItems = [URLQueryItem(name: "app", value: SupportDesk.app), URLQueryItem(name: "device", value: SupportDesk.device())]
        var r = URLRequest(url: c.url!, timeoutInterval: 40)
        r.httpMethod = method
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let msg = (try? JSONDecoder().decode(ErrBody.self, from: data))?.error ?? "ارتباط با پشتیبانی برقرار نشد. اینترنت را بررسی کنید."
            throw NSError(domain: "support", code: code, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
    static func list() async throws -> [SupportTicket] { try await (call("GET", "/v1/tickets") as TicketList).items }
    static var deviceInfo: [String: Any] {
        var sys = utsname(); uname(&sys)
        let model = withUnsafePointer(to: &sys.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return ["version": "\(v) (\(b))", "os": "iOS " + UIDevice.current.systemVersion, "model": model]
    }
}

private func supportFaNum(_ n: Int) -> String {
    let f = NumberFormatter(); f.locale = Locale(identifier: "fa_IR"); f.usesGroupingSeparator = false
    return f.string(from: NSNumber(value: n)) ?? "\(n)"
}
private func supportFaDate(_ t: Int) -> String {
    let f = DateFormatter(); f.calendar = Calendar(identifier: .persian); f.locale = Locale(identifier: "fa_IR"); f.dateFormat = "d MMMM، HH:mm"
    return f.string(from: Date(timeIntervalSince1970: TimeInterval(t)))
}
private func supportStatusColor(_ s: String) -> Color {
    switch s { case "answered": return .green; case "closed": return .gray; case "review": return .orange; default: return .blue }
}

private struct StatusChip: View {
    let t: SupportTicket
    var body: some View {
        Text(t.statusFa).font(SupportDesk.font(11, bold: true)).foregroundColor(supportStatusColor(t.status))
            .padding(.horizontal, 8).padding(.vertical, 3).background(supportStatusColor(t.status).opacity(0.12)).clipShape(Capsule())
    }
}

/// Entry point: the user's tickets + «ثبت تیکت جدید».
struct SupportListView: View {
    @State private var items: [SupportTicket] = []
    @State private var loading = true
    @State private var error: String?
    @State private var creating = false

    var body: some View {
        List {
            Section {
                Button { creating = true } label: {
                    Label("ثبت تیکت جدید", systemImage: "square.and.pencil").font(SupportDesk.font(15, bold: true))
                }
            } footer: {
                Text("مشکل، سؤال یا پیشنهادتان را بنویسید؛ پاسخ پشتیبانی همین‌جا زیر تیکت می‌آید. برای پیگیری پرداخت، نیازی به فرستادن اطلاعات کارت نیست.")
                    .font(SupportDesk.font(12))
            }
            if let error { Section { Text(error).font(SupportDesk.font(13)).foregroundColor(.red) } }
            if SupportDesk.showEngageToggle { Section { EngageToggle().font(SupportDesk.font(14)) } }
            if !items.isEmpty {
                Section("تیکت‌های من") {
                    ForEach(items) { t in
                        NavigationLink(destination: SupportTicketView(ticket: t, onChange: { await load() })) {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    if t.unread { Circle().fill(Color.red).frame(width: 8, height: 8) }
                                    Text(t.subject).font(SupportDesk.font(14.5, bold: true)).lineLimit(1)
                                    Spacer(); StatusChip(t: t)
                                }
                                Text("تیکت " + supportFaNum(t.no) + " · " + t.categoryFa + " · " + supportFaDate(t.updated))
                                    .font(SupportDesk.font(11.5)).foregroundColor(.secondary)
                            }.padding(.vertical, 3)
                        }
                    }
                }
            } else if !loading && error == nil {
                Section { Text("هنوز تیکتی ثبت نکرده‌اید.").font(SupportDesk.font(13)).foregroundColor(.secondary) }
            }
        }
        .overlay(Group { if loading && items.isEmpty { ProgressView() } })
        .navigationTitle("پشتیبانی").navigationBarTitleDisplayMode(.inline)
        .environment(\.layoutDirection, .rightToLeft)
        .refreshable { await load() }
        .task { await load() }
        .sheet(isPresented: $creating) { NavigationView { NewTicketView { await load() } }.navigationViewStyle(.stack) }
    }

    func load() async {
        loading = true; defer { loading = false }
        do { items = try await SupportApi.list(); error = nil } catch { self.error = error.localizedDescription }
    }
}

/// New ticket form: category, subject, description, optional screenshot.
struct NewTicketView: View {
    var done: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var category = "bug"
    @State private var subject = ""
    @State private var text = ""
    @State private var picking = false
    @State private var image: UIImage?
    @State private var sending = false
    @State private var error: String?
    private let cats = [("bug", "مشکل یا خطا"), ("payment", "پرداخت"), ("question", "سؤال"), ("idea", "پیشنهاد")]

    var body: some View {
        Form {
            Section("موضوع") {
                Picker("نوع", selection: $category) { ForEach(cats, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented)
                TextField("عنوان کوتاه", text: $subject).font(SupportDesk.font(14))
            }
            Section {
                TextEditor(text: $text).font(SupportDesk.font(14)).frame(minHeight: 150)
            } header: { Text("توضیح") } footer: {
                Text(category == "bug" ? "بگویید چه کاری می‌کردید، چه انتظاری داشتید و چه شد. اگر پیام خطا دیدید، عینِ آن را بنویسید یا عکس صفحه بفرستید."
                     : category == "payment" ? "مبلغ و زمان تقریبی پرداخت را بنویسید. اطلاعات کارت یا رمز را هرگز نفرستید." : "")
                    .font(SupportDesk.font(12))
            }
            Section("تصویر (اختیاری)") {
                Button { picking = true } label: { Label(image == nil ? "افزودن عکس صفحه" : "تغییر عکس", systemImage: "photo") }
                if let image { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: 10)) }
            }
            if let error { Section { Text(error).foregroundColor(.red).font(SupportDesk.font(13)) } }
        }
        .font(SupportDesk.font(14))
        .environment(\.layoutDirection, .rightToLeft)
        .navigationTitle("تیکت جدید").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("انصراف") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                if sending { ProgressView() } else {
                    Button("ارسال") { Task { await send() } }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).count < 5)
                }
            }
        }
        .sheet(isPresented: $picking) { SupportImagePicker(image: $image) }
    }

    func send() async {
        sending = true; defer { sending = false }
        var b = SupportApi.deviceInfo
        b["category"] = category; b["subject"] = subject; b["body"] = text
        if let image, let j = supportJPEG(image) { b["image"] = j }
        do {
            let _: SupportTicket = try await SupportApi.call("POST", "/v1/tickets", body: b)
            await done(); dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

func supportJPEG(_ img: UIImage) -> String? {
    let maxSide: CGFloat = 1600
    let s = min(1, maxSide / max(img.size.width, img.size.height))
    let size = CGSize(width: img.size.width * s, height: img.size.height * s)
    let r = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
    return r.jpegData(compressionQuality: 0.7)?.base64EncodedString()
}

/// One ticket: the request and the answers, stacked as cards (not a chat).
struct SupportTicketView: View {
    @State var ticket: SupportTicket
    var onChange: () async -> Void
    @State private var adding = false
    @State private var error: String?
    @State private var poll = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ticket.subject).font(SupportDesk.font(16, bold: true))
                        Text("تیکت " + supportFaNum(ticket.no) + " · " + ticket.categoryFa).font(SupportDesk.font(12)).foregroundColor(.secondary)
                    }
                    Spacer(); StatusChip(t: ticket)
                }
                ForEach(ticket.messages) { m in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label(m.who == "user" ? "شما" : "پشتیبانی", systemImage: m.who == "user" ? "person.fill" : "headphones")
                                .font(SupportDesk.font(12.5, bold: true)).foregroundColor(m.who == "user" ? .secondary : .accentColor)
                            Spacer()
                            Text(supportFaDate(m.created)).font(SupportDesk.font(11)).foregroundColor(.secondary)
                        }
                        Text(m.body).font(SupportDesk.font(14.5)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        if m.hasImage { Label("یک تصویر پیوست شده", systemImage: "paperclip").font(SupportDesk.font(11.5)).foregroundColor(.secondary) }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(m.who == "user" ? Color(.secondarySystemBackground) : Color.accentColor.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                if ticket.status == "open" {
                    HStack(spacing: 8) { ProgressView(); Text("در حال آماده‌کردن پاسخ…").font(SupportDesk.font(13)).foregroundColor(.secondary) }
                }
                if let error { Text(error).font(SupportDesk.font(13)).foregroundColor(.red) }
                if ticket.status != "closed" {
                    VStack(spacing: 10) {
                        Button { adding = true } label: {
                            Label("افزودن توضیح", systemImage: "plus.bubble").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent)
                        Button(role: .destructive) { Task { await close() } } label: {
                            Text("مشکلم حل شد، تیکت را ببند").frame(maxWidth: .infinity)
                        }.buttonStyle(.bordered)
                    }.font(SupportDesk.font(14, bold: true)).padding(.top, 6)
                }
            }.padding(16)
        }
        .environment(\.layoutDirection, .rightToLeft)
        .navigationTitle("تیکت").navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task {
            if ticket.unread { let _: [String: Bool]? = try? await SupportApi.call("POST", "/v1/tickets/\(ticket.id)/seen") }
            // while the first answer is being prepared, check again every few seconds
            var tries = 0
            while ticket.status == "open" && tries < 20 { try? await Task.sleep(nanoseconds: 4_000_000_000); tries += 1; await reload() }
        }
        .sheet(isPresented: $adding) {
            NavigationView { FollowUpView(ticketId: ticket.id) { t in ticket = t; Task { await onChange() } } }.navigationViewStyle(.stack)
        }
    }

    func reload() async {
        do { ticket = try await SupportApi.call("GET", "/v1/tickets/\(ticket.id)"); error = nil } catch { self.error = error.localizedDescription }
    }
    func close() async {
        do { ticket = try await SupportApi.call("POST", "/v1/tickets/\(ticket.id)/close"); await onChange() } catch { self.error = error.localizedDescription }
    }
}

private struct FollowUpView: View {
    let ticketId: String
    var done: (SupportTicket) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var picking = false
    @State private var image: UIImage?
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("توضیح بیشتر") { TextEditor(text: $text).font(SupportDesk.font(14)).frame(minHeight: 130) }
            Section {
                Button { picking = true } label: { Label(image == nil ? "افزودن عکس" : "تغییر عکس", systemImage: "photo") }
                if let image { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 160) }
            }
            if let error { Section { Text(error).foregroundColor(.red).font(SupportDesk.font(13)) } }
        }
        .font(SupportDesk.font(14))
        .environment(\.layoutDirection, .rightToLeft)
        .navigationTitle("افزودن توضیح").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("انصراف") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                if sending { ProgressView() } else {
                    Button("ارسال") { Task { await send() } }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                }
            }
        }
        .sheet(isPresented: $picking) { SupportImagePicker(image: $image) }
    }

    func send() async {
        sending = true; defer { sending = false }
        var b: [String: Any] = ["body": text]
        if let image, let j = supportJPEG(image) { b["image"] = j }
        do { let t: SupportTicket = try await SupportApi.call("POST", "/v1/tickets/\(ticketId)/reply", body: b); done(t); dismiss() }
        catch { self.error = error.localizedDescription }
    }
}

/// Photo picker that works on iOS 15 (PHPicker runs out of process: no photo-library permission needed).
struct SupportImagePicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var c = PHPickerConfiguration(); c.filter = .images; c.selectionLimit = 1
        let p = PHPickerViewController(configuration: c); p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ vc: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: SupportImagePicker
        init(_ p: SupportImagePicker) { parent = p }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.dismiss()
            guard let item = results.first?.itemProvider, item.canLoadObject(ofClass: UIImage.self) else { return }
            item.loadObject(ofClass: UIImage.self) { obj, _ in
                if let img = obj as? UIImage { DispatchQueue.main.async { self.parent.image = img } }
            }
        }
    }
}
