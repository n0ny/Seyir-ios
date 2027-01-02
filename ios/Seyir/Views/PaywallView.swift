import SwiftUI
import StoreKit

/// Seyir Pro satın alma ekranı.
@MainActor
struct PaywallView: View {
    @EnvironmentObject private var pro: ProStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var showPrivacy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 10) {
                        EyeLogo(size: 110)
                            .padding(.top, 10)
                        (Text("Seyir ").foregroundColor(theme.text) + Text("Pro").foregroundColor(theme.accent))
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                        Text(loc("Canlı kanallar her zaman ücretsiz. Pro ile her şey açılır.",
                                 "Live channels are always free. Pro unlocks everything else."))
                            .font(.subheadline)
                            .foregroundStyle(theme.textDim)
                            .multilineTextAlignment(.center)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        feature("film.stack", loc("Filmler ve diziler", "Movies and series"),
                                loc("Afişler, sezonlar, bölümler", "Posters, seasons, episodes"))
                        feature("play.circle", loc("Kaldığın yerden devam", "Resume where you left off"),
                                loc("Sonraki bölüm kendiliğinden başlar", "Next episode starts automatically"))
                        feature("lock.fill", loc("Kilit ve Kilitli bölümü", "Lock and Locked section"),
                                loc("Kanal, film, dizi ve grupları şifreyle koru", "Protect channels, movies, series and groups with a PIN"))
                        feature("list.bullet.rectangle", loc("Birden fazla liste", "Multiple lists"),
                                loc("Tüm listelerini tek uygulamada kullan", "Use all your lists in one app"))
                        feature("speaker.wave.3.fill", loc("Ses güçlendirici", "Volume boost"),
                                loc("Kısık yayınları 3 kademeye kadar yükselt", "Boost quiet streams up to 3 levels"))
                        feature("sparkles", loc("Gelecek tüm Pro özellikleri", "All future Pro features"), nil)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    if pro.storePro {
                        Label(pro.activePlan == "lifetime" ? loc("Seyir Pro (Sınırsız) etkin", "Seyir Pro (Lifetime) is active")
                                                            : loc("Seyir Pro (Yıllık) etkin", "Seyir Pro (Yearly) is active"),
                              systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(theme.accent)
                    } else {
                        plans
                    }

                    if let msg = pro.message {
                        Text(msg)
                            .font(.footnote)
                            .foregroundStyle(theme.text)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        Task { await pro.restore() }
                    } label: {
                        Text(loc("Satın alımları geri yükle", "Restore purchases"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.accent)
                    }
                    .disabled(pro.purchasing)

                    terms
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(theme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("Kapat", "Close")) { dismiss() }
                }
            }
            .themedBars(theme)
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .task { await pro.loadProducts() }
        .sheet(isPresented: $showPrivacy) {
            PrivacyView().environment(\.theme, theme)
        }
    }

    @ViewBuilder
    private var plans: some View {
        if pro.products.isEmpty {
            VStack(spacing: 8) {
                if pro.loadingProducts {
                    ProgressView()
                } else {
                    Image(systemName: "bag.badge.questionmark")
                        .font(.title)
                        .foregroundStyle(theme.textDim)
                    Text(loc("Mağaza şu an kullanılamıyor. Satın alma yalnızca App Store'dan indirilen uygulamada yapılabilir.",
                             "The store is not available right now. Purchases work only in the app downloaded from the App Store."))
                        .font(.footnote)
                        .foregroundStyle(theme.textDim)
                        .multilineTextAlignment(.center)
                    Button(loc("Tekrar dene", "Try again")) {
                        Task { await pro.loadProducts() }
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .padding(.vertical, 8)
        } else {
            VStack(spacing: 12) {
                if let p = pro.lifetime {
                    planButton(p, title: loc("Sınırsız", "Lifetime"),
                               detail: loc("Tek sefer öde, hep senin", "Pay once, keep forever"), highlighted: true)
                }
                if let p = pro.yearly {
                    planButton(p, title: loc("Yıllık", "Yearly"),
                               detail: yearlyDetail(p), highlighted: false)
                }
            }
        }
    }

    private func yearlyDetail(_ p: Product) -> String {
        if let offer = p.subscription?.introductoryOffer, offer.paymentMode == .freeTrial {
            return loc("Ücretsiz deneme ile başla, her yıl yenilenir", "Starts with a free trial, renews yearly")
        }
        return loc("Her yıl yenilenir, istediğin zaman iptal et", "Renews yearly, cancel anytime")
    }

    private func planButton(_ p: Product, title: String, detail: String, highlighted: Bool) -> some View {
        Button {
            Task { await pro.buy(p) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).opacity(0.85)
                }
                Spacer()
                if pro.purchasing {
                    ProgressView().tint(highlighted ? .white : theme.text)
                } else {
                    Text(p.displayPrice).font(.title3.weight(.heavy))
                }
            }
            .foregroundStyle(highlighted ? theme.onAccent : theme.text)
            .padding(16)
            .background {
                if highlighted {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.accentGradient)
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surface)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(theme.accent.opacity(highlighted ? 0 : 0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(pro.purchasing)
    }

    private var terms: some View {
        VStack(spacing: 8) {
            Text(loc("Yıllık abonelik, dönem bitmeden en az 24 saat önce iptal edilmezse kendiliğinden yenilenir. Ödeme Apple hesabından alınır. Aboneliği App Store > hesabın > Abonelikler'den yönetebilir ya da iptal edebilirsin. Seyir Pro yalnızca uygulama özelliklerini açar; kanal, film ya da liste içermez.",
                     "The yearly subscription renews automatically unless cancelled at least 24 hours before the end of the period. Payment is charged to your Apple account. Manage or cancel it in App Store > your account > Subscriptions. Seyir Pro only unlocks app features; it does not include any channels, movies or lists."))
                .font(.caption2)
                .foregroundStyle(theme.textDim)
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Button(loc("Gizlilik", "Privacy")) { showPrivacy = true }
                if let url = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") {
                    Link(loc("Kullanım koşulları", "Terms of use"), destination: url)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(theme.accent)
        }
    }

    private func feature(_ icon: String, _ title: String, _ detail: String?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(theme.text)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(theme.textDim)
                }
            }
        }
    }
}

/// Pro gerektiren sekmelerin tanıtım ekranı (Filmler / Diziler).
@MainActor
struct ProTeaserView: View {
    let kind: LibraryKind
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var pro: ProStore
    @Environment(\.theme) private var theme
    @State private var showPaywall = false

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                VStack(spacing: 16) {
                    Image(systemName: kind == .vod ? "film.stack" : "play.rectangle.on.rectangle")
                        .font(.system(size: 52, weight: .light))
                        .foregroundStyle(theme.accentGradient)
                    Text(kind == .vod ? loc("Filmler Seyir Pro ile açılır", "Movies come with Seyir Pro")
                                      : loc("Diziler Seyir Pro ile açılır", "Series come with Seyir Pro"))
                        .font(.title3.weight(.bold))
                        .foregroundStyle(theme.text)
                        .multilineTextAlignment(.center)
                    let count = kind == .vod ? store.movies.count : store.series.count
                    if count > 0 {
                        Text(kind == .vod ? loc("Listende \(count) film var.", "Your list has \(count) movies.")
                                          : loc("Listende \(count) dizi var.", "Your list has \(count) series."))
                            .font(.subheadline)
                            .foregroundStyle(theme.textDim)
                    }
                    Button {
                        showPaywall = true
                    } label: {
                        Label(loc("Seyir Pro'yu gör", "See Seyir Pro"), systemImage: "sparkles")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .frame(maxWidth: 300)
                }
                .padding(32)
            }
            .navigationTitle(kind == .vod ? loc("Filmler", "Movies") : loc("Diziler", "Series"))
            .navigationBarTitleDisplayMode(.inline)
            .themedBars(theme)
        }
        .paywall($showPaywall, pro: pro, theme: theme)
    }
}

extension View {
    /// Seyir Pro ekranını bu görünümden açar.
    func paywall(_ isPresented: Binding<Bool>, pro: ProStore, theme: AppTheme) -> some View {
        sheet(isPresented: isPresented) {
            PaywallView()
                .environmentObject(pro)
                .environment(\.theme, theme)
        }
    }
}
