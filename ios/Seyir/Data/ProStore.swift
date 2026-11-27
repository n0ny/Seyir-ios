import Foundation
import StoreKit

/// Seyir Pro (yalnız iOS): yıllık abonelik ya da sınırsız (tek seferlik).
/// Fiyatlar App Store Connect'te belirlenir: yıllık 349 TL, sınırsız 549 TL; yıllığa 1 haftalık ücretsiz deneme.
/// Ücretsiz: canlı kanallar (tek liste + demo), favoriler, arama. Pro: filmler ve diziler, kilit, birden fazla liste, ses güçlendirici.
@MainActor
final class ProStore: ObservableObject {
    /// Pro şimdilik KAPALI (28 Kasım 2026, Barış'ın kararı): her şey ücretsiz, satın alma ekranı gösterilmez.
    /// Açmak için true yap; App Store Connect'te ürünler ve Ücretli Uygulamalar sözleşmesi hazır olmalı.
    static let enabled = false

    static let yearlyID = "com.seyir.iptv.pro.yearly"
    static let lifetimeID = "com.seyir.iptv.pro.lifetime"

    @Published private(set) var products: [Product] = []
    @Published private(set) var storePro: Bool
    /// "lifetime" ya da "yearly"
    @Published private(set) var activePlan: String?
    @Published private(set) var expires: Date?
    @Published private(set) var purchasing = false
    @Published private(set) var loadingProducts = false
    @Published var message: String?

    #if SIDELOAD
    /// Yalnız GitHub'dan (Sideloadly) kurulan test sürümünde: Pro'yu açıp kapatarak denemek için.
    @Published var testPro: Bool {
        didSet { UserDefaults.standard.set(testPro, forKey: "test_pro") }
    }
    #endif

    private var updatesTask: Task<Void, Never>?

    init() {
        storePro = UserDefaults.standard.bool(forKey: "pro_cached")
        #if SIDELOAD
        testPro = (UserDefaults.standard.object(forKey: "test_pro") as? Bool) ?? true
        #endif
        guard ProStore.enabled else { return }
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
        Task { [weak self] in
            await self?.loadProducts()
            await self?.refresh()
        }
    }

    var isPro: Bool {
        if !ProStore.enabled { return true }
        #if SIDELOAD
        return storePro || testPro
        #else
        return storePro
        #endif
    }

    var isSideloadBuild: Bool {
        #if SIDELOAD
        return true
        #else
        return false
        #endif
    }

    var yearly: Product? { products.first { $0.id == ProStore.yearlyID } }
    var lifetime: Product? { products.first { $0.id == ProStore.lifetimeID } }

    func loadProducts() async {
        guard products.isEmpty else { return }
        loadingProducts = true
        defer { loadingProducts = false }
        do {
            products = try await Product.products(for: [ProStore.yearlyID, ProStore.lifetimeID])
        } catch {
            products = []
        }
    }

    /// Geçerli satın alımları App Store'dan okur.
    func refresh() async {
        var plan: String?
        var exp: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil else { continue }
            if t.productID == ProStore.lifetimeID {
                plan = "lifetime"
                exp = nil
            } else if t.productID == ProStore.yearlyID, plan != "lifetime" {
                plan = "yearly"
                exp = t.expirationDate
            }
        }
        activePlan = plan
        expires = exp
        storePro = plan != nil
        UserDefaults.standard.set(storePro, forKey: "pro_cached")
    }

    func buy(_ product: Product) async {
        purchasing = true
        message = nil
        defer { purchasing = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let t) = verification {
                    await t.finish()
                    await refresh()
                    message = loc("Teşekkürler! Seyir Pro açıldı.", "Thank you! Seyir Pro is unlocked.")
                } else {
                    message = loc("Satın alma doğrulanamadı.", "The purchase could not be verified.")
                }
            case .pending:
                message = loc("Satın alma onay bekliyor.", "The purchase is awaiting approval.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = error.localizedDescription
        }
    }

    func restore() async {
        purchasing = true
        message = nil
        defer { purchasing = false }
        do {
            try await StoreKit.AppStore.sync()
            await refresh()
            message = storePro
                ? loc("Satın alımın geri yüklendi.", "Your purchase has been restored.")
                : loc("Bu Apple hesabında Seyir Pro satın alımı bulunamadı.", "No Seyir Pro purchase was found for this Apple account.")
        } catch {
            message = error.localizedDescription
        }
    }
}
