import SwiftUI
import UIKit

@main
struct HesabApp: App {
    init() {
        Kit.setup(app: "hesabyar", name: "حساب‌یار", accent: Theme.primary)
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

enum Calc: String, CaseIterable, Identifiable, Hashable {
    case loan, deposit, percent, vat, gold, currency, dates, split
    var id: String { rawValue }
    var title: String {
        switch self {
        case .loan: return "قسطِ وام"
        case .deposit: return "سودِ سپرده"
        case .percent: return "درصد و تخفیف"
        case .vat: return "ارزشِ افزوده"
        case .gold: return "طلا، سکه و مهریه"
        case .currency: return "تبدیلِ ارز"
        case .dates: return "سن و فاصلهٔ تاریخ"
        case .split: return "دنگ و تقسیمِ هزینه"
        }
    }
    var note: String {
        switch self {
        case .loan: return "قسطِ ماهانه، سود و جدولِ اقساط"
        case .deposit: return "سودِ ماهانه و سرِ رسید"
        case .percent: return "تخفیف، درصدِ تغییر، سهم"
        case .vat: return "افزودن یا کسرِ مالیات"
        case .gold: return "به قیمتِ روزِ بازار"
        case .currency: return "دلار، یورو، درهم، لیر…"
        case .dates: return "سنِ دقیق و روزهای بین دو تاریخ"
        case .split: return "سهمِ هر نفر از صورتحساب"
        }
    }
    var icon: String {
        switch self {
        case .loan: return "building.columns.fill"
        case .deposit: return "banknote.fill"
        case .percent: return "percent"
        case .vat: return "doc.text.fill"
        case .gold: return "circle.hexagongrid.fill"
        case .currency: return "dollarsign.arrow.circlepath"
        case .dates: return "calendar"
        case .split: return "person.3.fill"
        }
    }
    var color: Color {
        switch self {
        case .loan: return Color(hex: 0x0EA5E9)
        case .deposit: return Color(hex: 0x10B981)
        case .percent: return Color(hex: 0xEC4899)
        case .vat: return Color(hex: 0x6366F1)
        case .gold: return Color(hex: 0xEAB308)
        case .currency: return Color(hex: 0x14B8A6)
        case .dates: return Color(hex: 0xF97316)
        case .split: return Color(hex: 0x8B5CF6)
        }
    }
    @ViewBuilder var view: some View {
        switch self {
        case .loan: LoanView()
        case .deposit: DepositView()
        case .percent: PercentView()
        case .vat: VatView()
        case .gold: GoldView()
        case .currency: CurrencyView()
        case .dates: DatesView()
        case .split: SplitView()
        }
    }
}

struct Home: View {
    @State private var path: [Calc] = Demo.open.map { [$0] } ?? []
    @State private var settings = false
    private let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    KitNoticeBar()
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(Calc.allCases) { c in
                            NavigationLink(value: c) {
                                VStack(alignment: .leading, spacing: 10) {
                                    Image(systemName: c.icon).font(.system(size: 24, weight: .semibold)).foregroundColor(.white)
                                        .frame(width: 50, height: 50).background(RoundedRectangle(cornerRadius: 15).fill(c.color))
                                    Text(c.title).font(Fa.font(15, bold: true)).foregroundColor(Theme.text)
                                    Text(c.note).font(Fa.font(11.5)).foregroundColor(Theme.muted).lineLimit(2).multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading).card(14)
                            }.buttonStyle(Press())
                        }
                    }
                    AdBanner(placement: "home")
                }.padding(16)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("حساب‌یار")
            .navigationDestination(for: Calc.self) { c in
                ScrollView { VStack(spacing: 14) { c.view; AdBanner(placement: c.rawValue) }.padding(16) }
                    .background(Theme.bg.ignoresSafeArea())
                    .navigationTitle(c.title).navigationBarTitleDisplayMode(.inline)
                    .scrollDismissesKeyboard(.interactively)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("تمام") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                                .font(Fa.font(15, bold: true))
                        }
                    }
            }
            .toolbar { ToolbarItem(placement: .primaryAction) { Button { settings = true } label: { Image(systemName: "gearshape") } } }
            .sheet(isPresented: $settings) {
                NavigationStack { KitSettingsView(shareText: "حساب‌یار؛ قسط وام، سود سپرده، مهریه و طلا به نرخ روز، ارز، درصد و دنگ، رایگان: https://rahadata.ir/apps/hesabyar/") }.rtl()
            }
        }
    }
}
