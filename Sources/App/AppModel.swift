import SwiftUI

/// وضعیتِ سراسری: کیف‌پول، پیام‌های کوتاه، و پنجرهٔ «موجودی کافی نیست».
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var wallet = WalletInfo()
    @Published var walletLoaded = false
    @Published var showWallet = false
    @Published var toast: String?
    @Published var lowBalance: ApiError?          // موجودی کافی نیست → پیشنهادِ شارژ

    func refreshWallet() async {
        if Demo.on { Demo.fillWallet(self); return }
        if let w = try? await Api.shared.wallet() { wallet = w; walletLoaded = true }
    }

    func say(_ text: String) {
        guard !text.isEmpty else { return }
        withAnimation(.spring()) { toast = text }
        let t = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            if self?.toast == t { withAnimation { self?.toast = nil } }
        }
    }

    /// خطای هر عملیات: کمبودِ موجودی پنجرهٔ شارژ را باز می‌کند؛ بقیه پیامِ کوتاه.
    func handle(_ error: Error) {
        if let e = error as? ApiError, e.wallet {
            Haptic.error()
            lowBalance = e
            Task { await refreshWallet() }
            return
        }
        say(errorText(error))
    }

    /// هزینهٔ کسرشده از کیف‌پول (اگر بود) را نشان می‌دهد و موجودی را تازه می‌کند.
    func charged(_ rial: Int) {
        guard rial > 0 else {
            Task { await refreshWallet() }
            return
        }
        say("از کیف‌پول کم شد: " + Fmt.toman(rial: rial))
        Task { await refreshWallet() }
    }

    func estimate(_ kind: String) -> String? {
        guard let e = wallet.estimates[kind], e > 0 else { return nil }
        return "حداکثر " + Fmt.toman(rial: e)
    }
}
