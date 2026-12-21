import Foundation
import UserNotifications
import Intents
import UIKit

struct SmsItem: Codable, Identifiable, Equatable {
    var id: String
    var address: String
    var body: String
    var ts: Int64
    var outgoing: Bool
    var otp: String?
    /// sent / pending / failed
    var status: String
}

/// یک کلیدِ واحد برای شماره‌های هم‌ارز: +98912… ، 0098912… ، 98912… ، 0912… و 912… همه «0912…»
/// فرستنده‌های متنی (مثلِ «Irancell») دست نمی‌خورند.
enum PhoneKey {
    static func canon(_ raw: String) -> String {
        let map: [Character: Character] = ["۰":"0","۱":"1","۲":"2","۳":"3","۴":"4","۵":"5","۶":"6","۷":"7","۸":"8","۹":"9",
                                           "٠":"0","١":"1","٢":"2","٣":"3","٤":"4","٥":"5","٦":"6","٧":"7","٨":"8","٩":"9"]
        let t = String(raw.map { map[$0] ?? $0 }).trimmingCharacters(in: .whitespaces)
        let body = t.filter { !" -()\u{200E}\u{200F}\u{202A}\u{202C}".contains($0) }
        guard !body.isEmpty, body.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "+") }) else { return t }
        var d = body.filter { $0.isNumber }
        if body.hasPrefix("+") || d.hasPrefix("00") {
            if d.hasPrefix("00") { d.removeFirst(2) }
            if d.hasPrefix("98"), d.count == 12 { return "0" + d.dropFirst(2) }
            return "+" + d
        }
        if d.hasPrefix("98"), d.count == 12 { return "0" + d.dropFirst(2) }
        if d.hasPrefix("9"), d.count == 10 { return "0" + d }
        return d
    }
}

struct Conversation: Identifiable {
    var id: String { address }
    var address: String
    var last: SmsItem
    var unread: Int
    var pinned = false
    var muted = false
}

/// پیامِ پاک‌شده تا ۳۰ روز در «Recently Deleted» می‌ماند
struct DeletedSms: Codable, Identifiable, Equatable {
    var item: SmsItem
    var deletedAt: Int64
    var id: String { item.id }
}

final class SmsStore: ObservableObject {
    @Published private(set) var items: [SmsItem] = []
    @Published private(set) var readUpTo: [String: Int64] = [:]
    @Published private(set) var deleted: [DeletedSms] = []
    @Published private(set) var blocked: [String] = []
    @Published private(set) var pinned: [String] = []
    @Published private(set) var muted: Set<String> = []
    @Published private(set) var forcedUnread: Set<String> = []
    /// شناسه‌ها و امضاهای پیام‌های پاک‌شده تا همگام‌سازی دوباره نیاوردشان
    private var tombstones: Set<String> = []
    private let url: URL
    private let delURL: URL
    private let ud = UserDefaults.standard

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("sms.json")
        delURL = dir.appendingPathComponent("sms-deleted.json")
        if let d = try? Data(contentsOf: delURL), let l = try? JSONDecoder().decode([DeletedSms].self, from: d) { deleted = l }
        blocked = (ud.stringArray(forKey: "smsBlocked") ?? []).map(PhoneKey.canon)
        pinned = (ud.stringArray(forKey: "smsPinned") ?? []).map(PhoneKey.canon)
        muted = Set((ud.stringArray(forKey: "smsMuted") ?? []).map(PhoneKey.canon))
        forcedUnread = Set(ud.stringArray(forKey: "smsForcedUnread") ?? [])
        tombstones = Set(ud.stringArray(forKey: "smsTombstones") ?? [])
        if let d = try? Data(contentsOf: url), let l = try? JSONDecoder().decode([SmsItem].self, from: d) {
            items = l.map { var m = $0; m.address = PhoneKey.canon(m.address); return m }
        }
        if let r = UserDefaults.standard.dictionary(forKey: "smsRead") as? [String: Int64] {
            var c = [String: Int64]()
            for (k, v) in r { let kk = PhoneKey.canon(k); c[kk] = max(c[kk] ?? 0, v) }
            readUpTo = c
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: url, options: .atomic) }
    }
    private func saveMeta() {
        if let d = try? JSONEncoder().encode(deleted) { try? d.write(to: delURL, options: .atomic) }
        ud.set(blocked, forKey: "smsBlocked"); ud.set(pinned, forKey: "smsPinned")
        ud.set(Array(muted), forKey: "smsMuted"); ud.set(Array(forcedUnread), forKey: "smsForcedUnread")
        ud.set(Array(tombstones.suffix(5000)), forKey: "smsTombstones")
    }
    private func sig(_ m: SmsItem) -> String { "\(m.address)|\(m.ts / 60_000)|\(m.body.hashValue)" }

    // MARK: مسدود، سنجاق، بی‌صدا
    func isBlocked(_ a: String) -> Bool { blocked.contains(PhoneKey.canon(a)) }
    func setBlocked(_ a: String, _ on: Bool) {
        let k = PhoneKey.canon(a)
        blocked.removeAll { $0 == k }
        if on { blocked.insert(k, at: 0) }
        saveMeta()
    }
    func replaceBlocked(_ list: [String]) {
        var seen = Set<String>(); blocked = list.map(PhoneKey.canon).filter { seen.insert($0).inserted }; saveMeta()
    }
    func isPinned(_ a: String) -> Bool { pinned.contains(PhoneKey.canon(a)) }
    func togglePin(_ a: String) {
        let k = PhoneKey.canon(a)
        if pinned.contains(k) { pinned.removeAll { $0 == k } } else { pinned.append(k) }
        saveMeta()
    }
    func isMuted(_ a: String) -> Bool { muted.contains(PhoneKey.canon(a)) }
    func toggleMute(_ a: String) {
        let k = PhoneKey.canon(a)
        if muted.contains(k) { muted.remove(k) } else { muted.insert(k) }
        saveMeta()
    }
    func markUnread(_ a: String) { forcedUnread.insert(PhoneKey.canon(a)); saveMeta() }

    // MARK: حذف و بازیابی
    func delete(ids: Set<String>) {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let gone = items.filter { ids.contains($0.id) }
        guard !gone.isEmpty else { return }
        items.removeAll { ids.contains($0.id) }
        for m in gone { deleted.append(DeletedSms(item: m, deletedAt: now)); tombstones.insert(m.id); tombstones.insert(sig(m)) }
        save(); saveMeta()
    }
    func deleteConversation(_ a: String) { let k = PhoneKey.canon(a); delete(ids: Set(items.filter { $0.address == k }.map { $0.id })) }
    func recover(ids: Set<String>) {
        let back = deleted.filter { ids.contains($0.id) }
        deleted.removeAll { ids.contains($0.id) }
        for d in back {
            tombstones.remove(d.item.id); tombstones.remove(sig(d.item))
            if !items.contains(where: { $0.id == d.item.id }) { items.append(d.item) }
        }
        items.sort { $0.ts < $1.ts }
        save(); saveMeta()
    }
    func purge(ids: Set<String>) { deleted.removeAll { ids.contains($0.id) }; saveMeta() }
    /// پاک‌شده‌های قدیمی‌تر از ۳۰ روز
    func expireDeleted() {
        let cut = Int64(Date().timeIntervalSince1970 * 1000) - 30 * 86_400_000
        let n = deleted.count
        deleted.removeAll { $0.deletedAt < cut }
        if deleted.count != n { saveMeta() }
    }

    /// true اگر پیامِ تازه بود
    @discardableResult
    func add(_ m0: SmsItem) -> Bool {
        var m = m0; m.address = PhoneKey.canon(m0.address)
        if items.contains(where: { $0.id == m.id }) { return false }
        if !m.outgoing && (blocked.contains(m.address) || tombstones.contains(m.id) || tombstones.contains(sig(m))) { return false }
        // همان پیامِ ورودی که زنده رسیده، در همگام‌سازی با id ِ پایگاهِ داده دوباره می‌آید
        if !m.outgoing, items.contains(where: { !$0.outgoing && $0.address == m.address && $0.body == m.body && abs($0.ts - m.ts) < 120_000 }) { return false }
        items.append(m)
        items.sort { $0.ts < $1.ts }
        save()
        return true
    }

    func setStatus(id: String, status: String) {
        if let i = items.firstIndex(where: { $0.id == id }) {
            items[i].status = status
            save()
        }
    }

    func markRead(_ a: String) {
        let address = PhoneKey.canon(a)
        let t = items.filter { $0.address == address }.map { $0.ts }.max() ?? 0
        readUpTo[address] = t
        UserDefaults.standard.set(readUpTo, forKey: "smsRead")
        if forcedUnread.remove(address) != nil { saveMeta() }
    }

    func conversations() -> [Conversation] {
        var by = [String: [SmsItem]]()
        for i in items { by[i.address, default: []].append(i) }
        return by.map { (addr, list) -> Conversation in
            let last = list.max(by: { $0.ts < $1.ts })!
            let ru = readUpTo[addr] ?? 0
            var unread = list.filter { !$0.outgoing && $0.ts > ru }.count
            if unread == 0 && forcedUnread.contains(addr) { unread = 1 }
            return Conversation(address: addr, last: last, unread: unread, pinned: pinned.contains(addr), muted: muted.contains(addr))
        }.sorted { $0.last.ts > $1.last.ts }
    }

    func thread(_ address: String) -> [SmsItem] { let k = PhoneKey.canon(address); return items.filter { $0.address == k } }
}

/// اعلانِ محلیِ پیامک، دکمهٔ «کپیِ کد»، پاسخ از اعلان و Communication Notification
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let catSms = "pol.sms"
    static let catOtp = "pol.sms.otp"
    static let actReply = "pol.reply"
    static let actCopy = "pol.copy"

    var onReply: ((String, String) -> Void)?   // (address, text)

    func setup() {
        let c = UNUserNotificationCenter.current()
        c.delegate = self
        let reply = UNTextInputNotificationAction(identifier: NotificationManager.actReply, title: "Reply",
                                                  options: [], textInputButtonTitle: "Send", textInputPlaceholder: "Text Message")
        let copy = UNNotificationAction(identifier: NotificationManager.actCopy, title: "Copy Code", options: [])
        c.setNotificationCategories([
            UNNotificationCategory(identifier: NotificationManager.catSms, actions: [reply], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: NotificationManager.catOtp, actions: [copy, reply], intentIdentifiers: [], options: [])
        ])
        c.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func post(_ m: SmsItem, displayName: String?) {
        var content = UNMutableNotificationContent()
        content.title = displayName ?? m.address
        content.body = m.body
        content.sound = .default
        content.categoryIdentifier = m.otp != nil ? NotificationManager.catOtp : NotificationManager.catSms
        content.threadIdentifier = m.address
        var info: [String: String] = ["address": m.address]
        if let o = m.otp { info["otp"] = o }
        content.userInfo = info

        let handle = INPersonHandle(value: m.address, type: .phoneNumber)
        let person = INPerson(personHandle: handle, nameComponents: nil, displayName: displayName ?? m.address,
                              image: nil, contactIdentifier: nil, customIdentifier: m.address)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText, content: m.body,
                                         speakableGroupName: nil, conversationIdentifier: m.address, serviceName: nil,
                                         sender: person, attachments: nil)
        let inter = INInteraction(intent: intent, response: nil)
        inter.direction = .incoming
        inter.donate(completion: nil)
        // نیازمندِ entitlement ِ communication؛ اگر نبود همان اعلانِ ساده می‌ماند
        if let upd = try? content.updating(from: intent), let mc = upd.mutableCopy() as? UNMutableNotificationContent {
            content = mc
        }
        let req = UNNotificationRequest(identifier: "sms-\(m.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if response.actionIdentifier == NotificationManager.actCopy, let o = info["otp"] as? String {
            UIPasteboard.general.string = o
        } else if response.actionIdentifier == NotificationManager.actReply,
                  let r = response as? UNTextInputNotificationResponse, let a = info["address"] as? String {
            onReply?(a, r.userText)
        }
        completionHandler()
    }
}

final class ContactsStore: ObservableObject {
    @Published private(set) var items: [ContactItem] = []
    private let url: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("contacts.json")
        if let d = try? Data(contentsOf: url), let l = try? JSONDecoder().decode([ContactItem].self, from: d) { items = l }
    }

    func merge(_ batch: [ContactItem]) {
        var byName = Dictionary(items.map { ($0.name + "|" + ($0.numbers.first ?? ""), $0) }, uniquingKeysWith: { _, b in b })
        for c in batch { byName[c.name + "|" + (c.numbers.first ?? "")] = c }
        items = byName.values.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: url, options: .atomic) }
    }

    static func normalize(_ s: String) -> String {
        let digits = s.filter { $0.isNumber }
        return String(digits.suffix(10))
    }

    func name(for number: String) -> String? {
        let n = ContactsStore.normalize(number)
        guard n.count >= 7 else { return nil }
        return items.first { c in c.numbers.contains { ContactsStore.normalize($0) == n } }?.name
    }
}
