import SwiftUI

// MARK: Favorites
final class FavoritesStore: ObservableObject {
    struct Fav: Codable, Identifiable, Equatable { var id = UUID(); var name: String; var number: String }
    @Published private(set) var items: [Fav] = []
    private let key = "pol.favorites"
    init() { if let d = UserDefaults.standard.data(forKey: key), let l = try? JSONDecoder().decode([Fav].self, from: d) { items = l } }
    private func save() { if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) } }
    func add(name: String, number: String) { guard !contains(number) else { return }; items.append(Fav(name: name, number: number)); save() }
    func remove(at o: IndexSet) { items.remove(atOffsets: o); save() }
    func move(from s: IndexSet, to d: Int) { items.move(fromOffsets: s, toOffset: d); save() }
    func contains(_ n: String) -> Bool { items.contains { ContactsStore.normalize($0.number) == ContactsStore.normalize(n) } }
    func remove(number n: String) { items.removeAll { ContactsStore.normalize($0.number) == ContactsStore.normalize(n) }; save() }
}

struct FavoritesView: View {
    @EnvironmentObject var favs: FavoritesStore
    @EnvironmentObject var calls: CallManager
    @EnvironmentObject var model: AppModel
    @State private var adding = false
    @State private var settings = false

    var body: some View {
        NavigationStack {
            Group {
                if favs.items.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Text("No Favorites").font(.system(size: 22, weight: .bold))
                        Text("Tap + to add a contact to Favorites.").foregroundColor(.iosSecondary)
                        Spacer()
                    }
                } else {
                    List {
                        ForEach(favs.items) { f in
                            Button { calls.startCall(number: f.number) } label: {
                                HStack(spacing: 12) {
                                    Avatar(name: f.name, size: 40)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(f.name).font(.system(size: 17, weight: .semibold)).foregroundColor(.primary)
                                        HStack(spacing: 4) {
                                            Image(systemName: "phone.fill").font(.system(size: 11))
                                            Text(numberLabel(f.number))
                                        }.font(.system(size: 15)).foregroundColor(.iosSecondary)
                                    }
                                    Spacer()
                                }
                            }
                        }
                        .onDelete { favs.remove(at: $0) }
                        .onMove { favs.move(from: $0, to: $1) }
                    }.listStyle(.plain)
                }
            }
            .navigationTitle("Favorites")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    HStack(spacing: 14) {
                        Button { settings = true } label: { Image(systemName: "gearshape") }
                        if !favs.items.isEmpty { EditButton() }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") } }
            }
            .sheet(isPresented: $adding) { ContactPicker { name, num in favs.add(name: name, number: num) } }
            .sheet(isPresented: $settings) { SettingsView() }
        }
    }
}

// MARK: Recents
struct RecentsView: View {
    @EnvironmentObject var calls: CallManager
    @EnvironmentObject var contacts: ContactsStore
    @State private var missedOnly = false
    @State private var detail: CallLogEntry?

    /// ردیف‌های پشت‌سرهمِ یک شماره و یک نوع مثلِ آیفون یکی می‌شوند: «Ali (3)»
    private var rows: [(e: CallLogEntry, count: Int, ids: [UUID])] {
        var out: [(CallLogEntry, Int, [UUID])] = []
        for e in calls.log where !missedOnly || e.missed {
            if let last = out.last, ContactsStore.normalize(last.0.number) == ContactsStore.normalize(e.number),
               last.0.missed == e.missed, last.0.incoming == e.incoming,
               Calendar.current.isDate(last.0.ts, inSameDayAs: e.ts) {
                out[out.count - 1].1 += 1; out[out.count - 1].2.append(e.id)
            } else { out.append((e, 1, [e.id])) }
        }
        return out.map { (e: $0.0, count: $0.1, ids: $0.2) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(rows, id: \.e.id) { r in
                    HStack(spacing: 10) {
                        Image(systemName: "phone.arrow.up.right.fill").font(.system(size: 11)).foregroundColor(.iosSecondary)
                            .opacity(r.e.incoming ? 0 : 1).frame(width: 14)
                        Button { calls.startCall(number: r.e.number) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                (Text(name(r.e)) + Text(r.count > 1 ? " (\(r.count))" : ""))
                                    .font(.system(size: 17, weight: .semibold)).foregroundColor(r.e.missed ? .iosRed : .primary).lineLimit(1)
                                Text(name(r.e) == Fmt.number(r.e.number) ? "unknown" : numberLabel(r.e.number))
                                    .font(.system(size: 15)).foregroundColor(.iosSecondary)
                            }
                        }.buttonStyle(.plain)
                        Spacer()
                        Text(Fmt.short(r.e.ts)).font(.system(size: 15)).foregroundColor(.iosSecondary)
                        Button { detail = r.e } label: { Image(systemName: "info.circle").font(.system(size: 22)) }.buttonStyle(.borderless)
                    }
                    .swipeActions { Button("Delete", role: .destructive) { calls.deleteLog(Set(r.ids)) } }
                }
            }
            .listStyle(.plain)
            .overlay { if rows.isEmpty { Text(missedOnly ? "No Missed Calls" : "No Recents").font(.system(size: 22, weight: .bold)).foregroundColor(.iosSecondary) } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("", selection: $missedOnly) { Text("All").tag(false); Text("Missed").tag(true) }
                        .pickerStyle(.segmented).frame(width: 180)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu("Edit") { Button("Clear All Recents", role: .destructive) { calls.clearLog() } }
                }
            }
            .sheet(item: $detail) { e in
                NavigationStack { ContactDetailView(name: contacts.name(for: e.number), numbers: [e.number], recent: e) }
            }
        }
    }
    private func name(_ e: CallLogEntry) -> String { e.name ?? contacts.name(for: e.number) ?? Fmt.number(e.number) }
}

// MARK: Contacts
struct ContactsListView: View {
    @EnvironmentObject var contacts: ContactsStore
    @State private var q = ""

    private var filtered: [ContactItem] {
        let t = Fmt.latin(q.trimmingCharacters(in: .whitespaces))
        guard !t.isEmpty else { return contacts.items }
        return contacts.items.filter { $0.name.localizedCaseInsensitiveContains(t) || $0.numbers.contains { Fmt.latin($0).filter { $0.isNumber }.contains(t.filter { $0.isNumber }.isEmpty ? "#" : t.filter { $0.isNumber }) } }
    }
    private var sections: [(String, [ContactItem])] {
        let g = Dictionary(grouping: filtered) { c -> String in
            guard let f = c.name.trimmingCharacters(in: .whitespaces).first else { return "#" }
            return f.isLetter ? String(f).uppercased() : "#"
        }
        return g.keys.sorted { a, b in a == "#" ? false : b == "#" ? true : a.localizedCompare(b) == .orderedAscending }.map { ($0, g[$0]!) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(sections, id: \.0) { sec in
                    Section(sec.0) {
                        ForEach(sec.1, id: \.name) { c in
                            NavigationLink { ContactDetailView(name: c.name, numbers: c.numbers) } label: {
                                Text(c.name).font(.system(size: 17))
                            }
                        }
                    }
                }
                if !filtered.isEmpty {
                    Text("\(filtered.count) Contacts").font(.system(size: 15)).foregroundColor(.iosSecondary)
                        .frame(maxWidth: .infinity).listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .navigationTitle("Contacts")
        }
    }
}

struct ContactDetailView: View {
    let name: String?
    let numbers: [String]
    var recent: CallLogEntry? = nil
    @EnvironmentObject var calls: CallManager
    @EnvironmentObject var favs: FavoritesStore
    @EnvironmentObject var nav: NavState

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Avatar(name: name, size: 96)
                    Text(name ?? Fmt.number(numbers.first ?? "")).font(.system(size: 28, weight: .regular)).multilineTextAlignment(.center)
                    HStack(spacing: 8) {
                        action("message.fill", "message") { nav.openThread(numbers.first ?? "") }
                        action("phone.fill", "call") { calls.startCall(number: numbers.first ?? "") }
                        action("video.fill", "video", enabled: false) {}
                        action("envelope.fill", "mail", enabled: false) {}
                    }.padding(.top, 6)
                }
                .frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
            if let r = recent {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Fmt.threadHeader(r.ts)).font(.system(size: 15, weight: .semibold))
                        Text(r.missed ? "Missed Call" : r.incoming ? "Incoming Call" : "Outgoing Call").font(.system(size: 15)).foregroundColor(r.missed ? .iosRed : .primary)
                    }
                }
            }
            Section {
                ForEach(numbers, id: \.self) { n in
                    Button { calls.startCall(number: n) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(numberLabel(n)).font(.system(size: 15)).foregroundColor(.primary)
                            Text(Fmt.number(n)).font(.system(size: 17)).foregroundColor(.accentColor)
                        }
                    }
                }
            }
            Section {
                Button("Send Message") { nav.openThread(numbers.first ?? "") }
                if let n = numbers.first {
                    if favs.contains(n) { Button("Remove from Favorites", role: .destructive) { favs.remove(number: n) } }
                    else { Button("Add to Favorites") { favs.add(name: name ?? Fmt.number(n), number: n) } }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func action(_ icon: String, _ label: String, enabled: Bool = true, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18))
                Text(label).font(.system(size: 11))
            }
            .foregroundColor(enabled ? .accentColor : .iosSecondary)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
        }.buttonStyle(.plain).disabled(!enabled)
    }
}

/// انتخابِ مخاطب (برای Favorites و پیامِ جدید)
struct ContactPicker: View {
    let pick: (String, String) -> Void
    @EnvironmentObject var contacts: ContactsStore
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    var body: some View {
        NavigationStack {
            List {
                ForEach(contacts.items.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }, id: \.name) { c in
                    ForEach(c.numbers, id: \.self) { n in
                        Button { pick(c.name, n); dismiss() } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.name).foregroundColor(.primary)
                                Text("\(numberLabel(n))  \(Fmt.number(n))").font(.system(size: 13)).foregroundColor(.iosSecondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("Contacts").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// پیمایشِ میانِ تب‌ها (مثلاً «message» در کارتِ مخاطب → تبِ Messages با همان گفت‌وگو)
final class NavState: ObservableObject {
    @Published var tab = 3
    @Published var thread: String?
    func openThread(_ n: String) { guard !n.isEmpty else { return }; thread = n; tab = 4 }
}
