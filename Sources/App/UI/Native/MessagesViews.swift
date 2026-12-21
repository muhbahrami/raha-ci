import SwiftUI
import UIKit

/// فیلترهای فهرست مثلِ Messages ِ iOS
enum SmsFilter: String, CaseIterable, Identifiable {
    case all = "All Messages", known = "Known Senders", unknown = "Unknown Senders", unread = "Unread Messages"
    var id: String { rawValue }
    var icon: String {
        switch self { case .all: return "tray"; case .known: return "person.crop.circle"; case .unknown: return "person.crop.circle.badge.questionmark"; case .unread: return "message.badge" }
    }
}

/// فهرستِ گفت‌وگوها مثلِ Messages: سنجاق، فیلتر، ویرایش و انتخابِ چندتایی، کشیدن برای حذف/بی‌صدا/خوانده،
/// منوی نگه‌داشتن (سنجاق، خوانده/نخوانده، Hide Alerts، Block، Delete)، Recently Deleted و Blocked Contacts
struct MessagesListView: View {
    @EnvironmentObject var sms: SmsStore
    @EnvironmentObject var contacts: ContactsStore
    @EnvironmentObject var nav: NavState
    @EnvironmentObject var model: AppModel
    @State private var path: [String] = []
    @State private var q = ""
    @State private var composing = false
    @State private var filter: SmsFilter = .all
    @State private var editing = false
    @State private var selected = Set<String>()
    @State private var confirmDelete: [String]? = nil
    @State private var showDeleted = false
    @State private var showBlocked = false

    private func title(_ a: String) -> String { contacts.name(for: a) ?? Fmt.number(a) }

    private var convs: [Conversation] {
        var all = sms.conversations()
        switch filter {
        case .all: break
        case .known: all = all.filter { contacts.name(for: $0.address) != nil }
        case .unknown: all = all.filter { contacts.name(for: $0.address) == nil }
        case .unread: all = all.filter { $0.unread > 0 }
        }
        let t = Fmt.latin(q.trimmingCharacters(in: .whitespaces))
        guard !t.isEmpty else { return all }
        return all.filter { title($0.address).localizedCaseInsensitiveContains(t) || $0.address.contains(t) || sms.thread($0.address).contains { $0.body.localizedCaseInsensitiveContains(t) } }
    }

    var body: some View {
        NavigationStack(path: $path) {
            let list = convs
            let pins = q.isEmpty ? list.filter { $0.pinned } : []
            let rest = q.isEmpty ? list.filter { !$0.pinned } : list
            List(selection: editing ? $selected : nil) {
                if !pins.isEmpty && !editing {
                    Section {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 14) {
                            ForEach(pins) { c in
                                Button { path = [c.address] } label: {
                                    VStack(spacing: 6) {
                                        ZStack(alignment: .topLeading) {
                                            Avatar(name: contacts.name(for: c.address), size: 76)
                                            if c.unread > 0 { Circle().fill(Color.accentColor).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2)) }
                                        }
                                        Text(title(c.address)).font(.system(size: 13)).foregroundColor(.primary).lineLimit(1)
                                    }
                                }.buttonStyle(.plain)
                                .contextMenu { rowMenu(c) }
                            }
                        }.padding(.vertical, 8)
                    }.listRowSeparator(.hidden)
                }
                ForEach(rest) { c in
                    row(c).tag(c.address)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { confirmDelete = [c.address] } label: { Label("Delete", systemImage: "trash") }
                            Button { sms.toggleMute(c.address) } label: { Label(c.muted ? "Show Alerts" : "Hide Alerts", systemImage: c.muted ? "bell" : "bell.slash") }.tint(.indigo)
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button { c.unread > 0 ? sms.markRead(c.address) : sms.markUnread(c.address) } label: {
                                Label(c.unread > 0 ? "Read" : "Unread", systemImage: c.unread > 0 ? "message" : "message.badge")
                            }.tint(.blue)
                            Button { sms.togglePin(c.address) } label: { Label(c.pinned ? "Unpin" : "Pin", systemImage: c.pinned ? "pin.slash" : "pin") }.tint(.yellow)
                        }
                        .contextMenu { rowMenu(c) }
                        .listRowInsets(EdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 16))
                }
                if list.isEmpty {
                    Text(filter == .all && q.isEmpty ? "No Messages" : "No Results").foregroundColor(.iosSecondary)
                        .frame(maxWidth: .infinity).padding(.top, 40).listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .navigationTitle(filter == .all ? "Messages" : filter.rawValue)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if editing {
                        Button("Done") { editing = false; selected = [] }.fontWeight(.semibold)
                    } else {
                        Menu {
                            Button { editing = true } label: { Label("Select Messages", systemImage: "checkmark.circle") }
                            Section("Filters") {
                                ForEach(SmsFilter.allCases) { f in
                                    Button { filter = f } label: { Label(f.rawValue, systemImage: filter == f ? "checkmark" : f.icon) }
                                }
                            }
                            Section {
                                Button { showDeleted = true } label: { Label("Recently Deleted", systemImage: "trash") }
                                Button { showBlocked = true } label: { Label("Blocked Contacts", systemImage: "hand.raised") }
                            }
                        } label: { Text(filter == .all ? "Edit" : "Filters") }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !editing { Button { composing = true } label: { Image(systemName: "square.and.pencil") } }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    if editing {
                        Button(selected.isEmpty ? "Read All" : "Read") {
                            for a in (selected.isEmpty ? list.map { $0.address } : Array(selected)) { sms.markRead(a) }
                            editing = false; selected = []
                        }
                        Spacer()
                        Button("Delete", role: .destructive) { confirmDelete = Array(selected) }.disabled(selected.isEmpty)
                    }
                }
            }
            .confirmationDialog("", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .hidden) {
                Button("Delete", role: .destructive) {
                    for a in confirmDelete ?? [] { sms.deleteConversation(a) }
                    confirmDelete = nil; editing = false; selected = []
                }
            } message: {
                Text("These conversations will be moved to Recently Deleted. You can recover them for up to 30 days.")
            }
            .navigationDestination(for: String.self) { ThreadView(address: $0) }
            .sheet(isPresented: $composing) { NewMessageView { addr in path = [addr] } }
            .sheet(isPresented: $showDeleted) { RecentlyDeletedView() }
            .sheet(isPresented: $showBlocked) { BlockedContactsView() }
            .onAppear { sms.expireDeleted(); if let t = nav.thread { path = [t]; nav.thread = nil } }
            .onChange(of: nav.thread) { t in if let t { path = [t]; nav.thread = nil } }
        }
    }

    @ViewBuilder private func row(_ c: Conversation) -> some View {
        NavigationLink(value: c.address) {
            HStack(alignment: .top, spacing: 10) {
                Circle().fill(c.unread > 0 ? Color.accentColor : .clear).frame(width: 10, height: 10).padding(.top, 20)
                Avatar(name: contacts.name(for: c.address), size: 44).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(title(c.address)).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                        if sms.isBlocked(c.address) { Image(systemName: "hand.raised.fill").font(.system(size: 12)).foregroundColor(.iosSecondary) }
                        Spacer()
                        if c.muted { Image(systemName: "bell.slash.fill").font(.system(size: 12)).foregroundColor(.iosSecondary) }
                        Text(Fmt.short(Date(timeIntervalSince1970: Double(c.last.ts) / 1000))).font(.system(size: 15)).foregroundColor(.iosSecondary)
                    }
                    Text(c.last.body.displayText).font(.system(size: 15)).foregroundColor(.iosSecondary).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textDirection(of: c.last.body)
                }
            }.padding(.vertical, 2)
        }
    }

    @ViewBuilder private func rowMenu(_ c: Conversation) -> some View {
        Button { sms.togglePin(c.address) } label: { Label(c.pinned ? "Unpin" : "Pin", systemImage: c.pinned ? "pin.slash" : "pin") }
        Button { c.unread > 0 ? sms.markRead(c.address) : sms.markUnread(c.address) } label: {
            Label(c.unread > 0 ? "Mark as Read" : "Mark as Unread", systemImage: c.unread > 0 ? "message" : "message.badge")
        }
        Button { sms.toggleMute(c.address) } label: { Label(c.muted ? "Show Alerts" : "Hide Alerts", systemImage: c.muted ? "bell" : "bell.slash") }
        if sms.isBlocked(c.address) {
            Button { model.setBlocked(c.address, false) } label: { Label("Unblock Contact", systemImage: "hand.raised.slash") }
        } else {
            Button(role: .destructive) { model.setBlocked(c.address, true) } label: { Label("Block Contact", systemImage: "hand.raised") }
        }
        Button(role: .destructive) { confirmDelete = [c.address] } label: { Label("Delete", systemImage: "trash") }
    }
}

/// یک گفت‌وگو: حباب‌های سبز (SMS) و خاکستری، جداکنندهٔ زمان، «Delivered»، کپیِ کد، نوارِ «Text Message • SMS»،
/// نگه‌داشتنِ حباب: Copy / Forward / Delete؛ لمسِ سربرگ: اطلاعاتِ مخاطب (تماس، Hide Alerts، Block، حذفِ گفت‌وگو)
struct ThreadView: View {
    let address: String
    @EnvironmentObject var sms: SmsStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var contacts: ContactsStore
    @EnvironmentObject var calls: CallManager
    @Environment(\.dismiss) private var dismiss
    @State private var info = false
    @State private var forward: String? = nil
    @State private var selecting = false
    @State private var picked = Set<String>()
    @State private var lineSel: Int? = nil

    var body: some View {
        let items = sms.thread(address).sorted { $0.ts < $1.ts }
        VStack(spacing: 0) {
            if sms.isBlocked(address) {
                Text("You blocked this contact. Messages and calls from this number won't reach you.")
                    .font(.system(size: 12)).foregroundColor(.iosSecondary).multilineTextAlignment(.center)
                    .padding(.horizontal, 24).padding(.vertical, 8).frame(maxWidth: .infinity).background(Color(white: 0.96))
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, m in
                            if i == 0 || m.ts - items[i - 1].ts > 3_600_000 {
                                Text(Fmt.threadHeader(Date(timeIntervalSince1970: Double(m.ts) / 1000)))
                                    .font(.system(size: 11, weight: .medium)).foregroundColor(.iosSecondary).padding(.top, 14).padding(.bottom, 6)
                            }
                            HStack(spacing: 0) {
                                if selecting {
                                    Image(systemName: picked.contains(m.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 22)).foregroundColor(picked.contains(m.id) ? .accentColor : .iosSecondary).padding(.leading, 12)
                                }
                                Bubble(m: m, tail: i == items.count - 1 || items[i + 1].outgoing != m.outgoing,
                                       onForward: { forward = m.body },
                                       onDelete: { sms.delete(ids: [m.id]) },
                                       onMore: { selecting = true; picked = [m.id] })
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { if selecting { if picked.contains(m.id) { picked.remove(m.id) } else { picked.insert(m.id) } } }
                            if m.outgoing && i == items.lastIndex(where: { $0.outgoing }) {
                                Text(m.status == "failed" ? "Not Delivered" : m.status == "sent" ? "Delivered" : "Sending…")
                                    .font(.system(size: 11, weight: .medium)).foregroundColor(m.status == "failed" ? .iosRed : .iosSecondary)
                                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 16)
                            }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }.padding(.vertical, 6)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { sms.markRead(address); proxy.scrollTo("end") }
                .onChange(of: sms.items.count) { _ in sms.markRead(address); withAnimation { proxy.scrollTo("end") } }
            }
            if selecting {
                HStack {
                    Button { sms.delete(ids: picked); selecting = false; picked = [] } label: { Image(systemName: "trash").font(.system(size: 20)) }
                        .disabled(picked.isEmpty).foregroundColor(picked.isEmpty ? .iosSecondary : .iosRed)
                    Spacer()
                    Text(picked.isEmpty ? "" : "\(picked.count) Selected").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button {
                        forward = items.filter { picked.contains($0.id) }.map { $0.body }.joined(separator: "\n")
                        selecting = false; picked = []
                    } label: { Image(systemName: "arrowshape.turn.up.right").font(.system(size: 20)) }.disabled(picked.isEmpty)
                }
                .padding(.horizontal, 20).padding(.vertical, 12).background(Color.white)
            } else {
                VStack(spacing: 0) {
                    LinePicker(selection: $lineSel, fallback: model.smsSlot).padding(.top, 4)
                    ComposerBar { t in model.sendSms(to: address, body: t, sim: lineSel) }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button { info = true } label: {
                    VStack(spacing: 2) {
                        Avatar(name: contacts.name(for: address), size: 34)
                        HStack(spacing: 2) {
                            Text(contacts.name(for: address) ?? Fmt.number(address)).font(.system(size: 11)).foregroundColor(.primary)
                            Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundColor(.iosSecondary)
                        }
                    }
                }.buttonStyle(.plain)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if selecting { Button("Cancel") { selecting = false; picked = [] } }
                else { Button { calls.startCall(number: address) } label: { Image(systemName: "phone") } }
            }
        }
        .sheet(isPresented: $info) {
            ConversationInfoView(address: address) { dismiss() }
        }
        .sheet(item: Binding(get: { forward.map { ForwardText(text: $0) } }, set: { forward = $0?.text })) { f in
            NewMessageView(initialText: f.text) { _ in }
        }
    }
}

struct ForwardText: Identifiable { let text: String; var id: String { text } }

/// اطلاعاتِ گفت‌وگو مثلِ صفحهٔ «info» در Messages
struct ConversationInfoView: View {
    let address: String
    let deletedConversation: () -> Void
    @EnvironmentObject var sms: SmsStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var contacts: ContactsStore
    @EnvironmentObject var calls: CallManager
    @Environment(\.dismiss) private var dismiss
    @State private var askBlock = false
    @State private var askDelete = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        Avatar(name: contacts.name(for: address), size: 90)
                        Text(contacts.name(for: address) ?? Fmt.number(address)).font(.system(size: 22, weight: .semibold))
                        if contacts.name(for: address) != nil { Text(Fmt.number(address)).foregroundColor(.iosSecondary) }
                        HStack(spacing: 12) {
                            actionTile("phone.fill", "call") { dismiss(); calls.startCall(number: address) }
                            actionTile("doc.on.doc.fill", "copy") { UIPasteboard.general.string = address; Haptic.tap() }
                        }.padding(.top, 6)
                    }.frame(maxWidth: .infinity).padding(.vertical, 8)
                }.listRowBackground(Color.clear)
                Section {
                    Toggle("Hide Alerts", isOn: Binding(get: { sms.isMuted(address) }, set: { _ in sms.toggleMute(address) }))
                    Toggle("Pin", isOn: Binding(get: { sms.isPinned(address) }, set: { _ in sms.togglePin(address) }))
                }
                Section {
                    if sms.isBlocked(address) {
                        Button("Unblock this Caller") { model.setBlocked(address, false) }
                    } else {
                        Button("Block this Caller", role: .destructive) { askBlock = true }
                    }
                    Button("Delete Conversation", role: .destructive) { askDelete = true }
                }
            }
            .navigationTitle("Details").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("You will not receive phone calls or text messages from people on the block list.", isPresented: $askBlock, titleVisibility: .visible) {
                Button("Block Contact", role: .destructive) { model.setBlocked(address, true) }
            }
            .confirmationDialog("", isPresented: $askDelete, titleVisibility: .hidden) {
                Button("Delete Conversation", role: .destructive) { sms.deleteConversation(address); dismiss(); deletedConversation() }
            } message: { Text("This conversation will be moved to Recently Deleted.") }
        }
    }

    private func actionTile(_ icon: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18))
                Text(label).font(.system(size: 12))
            }.frame(width: 72, height: 54).background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
        }.buttonStyle(.plain).foregroundColor(.accentColor)
    }
}

/// «Recently Deleted»: بازیابی یا حذفِ همیشگی، تا ۳۰ روز
struct RecentlyDeletedView: View {
    @EnvironmentObject var sms: SmsStore
    @EnvironmentObject var contacts: ContactsStore
    @Environment(\.dismiss) private var dismiss
    @State private var picked = Set<String>()
    @State private var askPurge = false

    var body: some View {
        NavigationStack {
            let groups = Dictionary(grouping: sms.deleted, by: { $0.item.address })
                .map { (addr: $0.key, list: $0.value.sorted { $0.item.ts > $1.item.ts }) }
                .sorted { ($0.list.first?.deletedAt ?? 0) > ($1.list.first?.deletedAt ?? 0) }
            List(selection: $picked) {
                if groups.isEmpty {
                    Text("No Messages").foregroundColor(.iosSecondary).frame(maxWidth: .infinity).padding(.top, 40).listRowSeparator(.hidden)
                } else {
                    Text("Messages are available here for 30 days. After that time, messages will be permanently deleted.")
                        .font(.system(size: 13)).foregroundColor(.iosSecondary).listRowSeparator(.hidden)
                }
                ForEach(groups, id: \.addr) { g in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(contacts.name(for: g.addr) ?? Fmt.number(g.addr)).font(.system(size: 17, weight: .semibold))
                            Spacer()
                            let days = max(0, 30 - Int((Date().timeIntervalSince1970 * 1000 - Double(g.list.first?.deletedAt ?? 0)) / 86_400_000))
                            Text("\(days) days").font(.system(size: 13)).foregroundColor(.iosSecondary)
                        }
                        Text(g.list.first?.item.body ?? "").font(.system(size: 15)).foregroundColor(.iosSecondary).lineLimit(2)
                        if g.list.count > 1 { Text("\(g.list.count) messages").font(.system(size: 12)).foregroundColor(.iosSecondary) }
                    }.tag(g.addr)
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Recently Deleted").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(picked.isEmpty ? "Delete All" : "Delete", role: .destructive) { askPurge = true }.disabled(sms.deleted.isEmpty)
                    Spacer()
                    Button(picked.isEmpty ? "Recover All" : "Recover") {
                        sms.recover(ids: ids(picked.isEmpty ? Set(groups.map { $0.addr }) : picked, groups)); picked = []
                    }.disabled(sms.deleted.isEmpty)
                }
            }
            .confirmationDialog("", isPresented: $askPurge, titleVisibility: .hidden) {
                Button("Delete Permanently", role: .destructive) {
                    sms.purge(ids: ids(picked.isEmpty ? Set(groups.map { $0.addr }) : picked, groups)); picked = []
                }
            } message: { Text("These messages will be permanently deleted. This action cannot be undone.") }
        }
    }

    private func ids(_ addrs: Set<String>, _ groups: [(addr: String, list: [DeletedSms])]) -> Set<String> {
        Set(groups.filter { addrs.contains($0.addr) }.flatMap { $0.list.map { $0.id } })
    }
}

/// «Blocked Contacts»: فهرست، آزادکردن با کشیدن، افزودنِ شمارهٔ تازه
struct BlockedContactsView: View {
    @EnvironmentObject var sms: SmsStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var contacts: ContactsStore
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var newNumber = ""

    var body: some View {
        NavigationStack {
            List {
                Section(footer: Text("You will not receive phone calls or text messages from people on the block list.")) {
                    ForEach(sms.blocked, id: \.self) { n in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(contacts.name(for: n) ?? Fmt.number(n))
                            if contacts.name(for: n) != nil { Text(Fmt.number(n)).font(.system(size: 13)).foregroundColor(.iosSecondary) }
                        }
                        .swipeActions { Button("Unblock") { model.setBlocked(n, false) }.tint(.iosRed) }
                    }
                    Button("Add New…") { adding = true }
                }
            }
            .navigationTitle("Blocked Contacts").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { model.refreshBlocked() }
            .alert("Block Number", isPresented: $adding) {
                TextField("Phone number", text: $newNumber).keyboardType(.phonePad)
                Button("Cancel", role: .cancel) { newNumber = "" }
                Button("Block") {
                    let n = Fmt.latin(newNumber).filter { $0.isNumber || $0 == "+" }
                    if n.count >= 3 { model.setBlocked(n, true) }
                    newNumber = ""
                }
            }
        }
    }
}

struct Bubble: View {
    let m: SmsItem
    let tail: Bool
    var onForward: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var onMore: (() -> Void)? = nil
    var body: some View {
        HStack {
            if m.outgoing { Spacer(minLength: 60) }
            VStack(alignment: .leading, spacing: 6) {
                Text(m.body.displayText)
                    .font(.system(size: m.body.isRTLText ? 16.5 : 17))
                    .lineSpacing(m.body.isRTLText ? 5 : 1)
                    .textSelection(.enabled).textDirection(of: m.body)
                if let o = m.otp, !m.outgoing {
                    Button { UIPasteboard.general.string = o; Haptic.tap() } label: {
                        Label("Copy \(o)", systemImage: "doc.on.doc").font(.system(size: 14, weight: .semibold))
                    }.buttonStyle(.plain).foregroundColor(.accentColor)
                }
            }
            .padding(.horizontal, 13).padding(.vertical, m.body.isRTLText ? 9 : 7)
            .foregroundColor(m.outgoing ? .white : .black)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(m.outgoing ? (m.status == "failed" ? Color.iosGreen.opacity(0.5) : Color.iosGreen) : Color.iosBubbleGray))
            .contextMenu {
                Button { UIPasteboard.general.string = m.body } label: { Label("Copy", systemImage: "doc.on.doc") }
                if let f = onForward { Button(action: f) { Label("Forward", systemImage: "arrowshape.turn.up.right") } }
                if let mo = onMore { Button(action: mo) { Label("More…", systemImage: "ellipsis.circle") } }
                if let d = onDelete { Button(role: .destructive, action: d) { Label("Delete", systemImage: "trash") } }
            }
            if !m.outgoing { Spacer(minLength: 60) }
        }
        .padding(.horizontal, 12).padding(.bottom, tail ? 6 : 0)
    }
}

/// نوارِ نوشتن مثلِ Messages: فیلدِ گرد «Text Message • SMS» و دکمهٔ ↑ سبز
struct ComposerBar: View {
    var initial: String = ""
    let send: (String) -> Void
    @State private var text = ""
    @State private var seeded = false
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            HStack(alignment: .bottom) {
                TextField("Text Message • SMS", text: $text, axis: .vertical).lineLimit(1...6)
                    .font(.system(size: 17)).padding(.vertical, 7).padding(.leading, 12)
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        let t = text.trimmingCharacters(in: .whitespacesAndNewlines); text = ""; send(t)
                    } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 29)).foregroundColor(.iosGreen) }
                        .padding(.trailing, 3).padding(.bottom, 3)
                }
            }
            .background(RoundedRectangle(cornerRadius: 18).stroke(Color(white: 0.8), lineWidth: 1))
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.white)
        .onAppear { if !seeded { text = initial; seeded = true } }
    }
}

/// «New Message»: سطرِ «To:» با پیشنهادِ مخاطب و شماره، سپس همان نوارِ نوشتن
struct NewMessageView: View {
    var initialText: String = ""
    let opened: (String) -> Void
    @EnvironmentObject var contacts: ContactsStore
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var to = ""
    @State private var chosen: (name: String, number: String)?
    @FocusState private var focus: Bool

    private var suggestions: [(String, String)] {
        let t = Fmt.latin(to.trimmingCharacters(in: .whitespaces))
        guard !t.isEmpty, chosen == nil else { return [] }
        let digits = t.filter { $0.isNumber }
        var out: [(String, String)] = []
        for c in contacts.items {
            for n in c.numbers where c.name.localizedCaseInsensitiveContains(t) || (!digits.isEmpty && Fmt.latin(n).filter { $0.isNumber }.contains(digits)) {
                out.append((c.name, n)); if out.count >= 30 { return out }
            }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text("To:").foregroundColor(.iosSecondary)
                    if let c = chosen {
                        Text(c.name).padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Color.accentColor.opacity(0.15)))
                            .onTapGesture { chosen = nil; to = "" }
                        Spacer()
                    } else {
                        TextField("", text: $to).keyboardType(.default).focused($focus).autocorrectionDisabled()
                    }
                }
                .font(.system(size: 17)).padding(.horizontal, 16).padding(.vertical, 10)
                Divider()
                if !suggestions.isEmpty {
                    List(suggestions, id: \.1) { s in
                        Button { chosen = (s.0, s.1) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.0).foregroundColor(.primary)
                                Text("\(numberLabel(s.1))  \(Fmt.number(s.1))").font(.system(size: 13)).foregroundColor(.iosSecondary)
                            }
                        }
                    }.listStyle(.plain)
                } else { Spacer() }
                ComposerBar(initial: initialText) { t in
                    let n = chosen?.number ?? Fmt.latin(to).filter { $0.isNumber || $0 == "+" }
                    guard n.count >= 3 else { return }
                    model.sendSms(to: n, body: t)
                    dismiss(); opened(n)
                }
            }
            .navigationTitle("New Message").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { focus = true }
        }
    }
}
