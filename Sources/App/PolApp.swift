import SwiftUI
import Intents
import UIKit

extension Color {
    static let polBlue = Color(red: 0.05, green: 0.40, blue: 0.87)
}

final class PolAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // زبانِ گوشی فارسی است؛ نوارِ ناوبری و تب‌بارِ UIKit هم باید مثلِ اپِ انگلیسیِ iOS چپ‌به‌راست بمانند
        UIView.appearance().semanticContentAttribute = .forceLeftToRight
        UINavigationBar.appearance().semanticContentAttribute = .forceLeftToRight
        UITabBar.appearance().semanticContentAttribute = .forceLeftToRight
        UISearchBar.appearance().semanticContentAttribute = .forceLeftToRight
        // لازم برای state restoration ِ بلوتوث: مدیرِ مرکزی باید هنگامِ راه‌اندازیِ پس‌زمینه ساخته شود
        AppModel.shared.connectIfPaired()
        return true
    }
}

@main
struct PolApp: App {
    @UIApplicationDelegateAdaptor(PolAppDelegate.self) private var delegate
    private let model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.calls)
                .environmentObject(model.sms)
                .environmentObject(model.contacts)
                .environment(\.layoutDirection, .leftToRight)
                .environment(\.locale, Locale(identifier: "en_US"))
                .preferredColorScheme(.light)
                .onContinueUserActivity("INStartCallIntent") { act in model.handleStartCall(act) }
                .onChange(of: phase) { p in
                    if p == .active { model.links.tick() }
                }
        }
    }
}
