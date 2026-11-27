import SwiftUI

/// Gizlilik politikası (uygulamanın içinde, iOS sürümüne göre).
struct PrivacyView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(loc("Son güncelleme: 28 Kasım 2026 · iOS", "Last updated: 28 November 2026 · iOS"))
                        .font(.footnote)
                        .foregroundStyle(theme.textDim)

                    card(loc("Kısaca", "In short"), bullets: [
                        loc("Seyir IPTV hiçbir kanal, film ya da dizi sunmaz. Yalnızca senin kendi servis sağlayıcından aldığın listeyi oynatır.",
                            "Seyir IPTV does not provide any channels, movies or series. It only plays the list you get from your own provider."),
                        loc("Liste adresin, kullanıcı adın ve şifren yalnızca bu cihazda saklanır, bize gönderilmez.",
                            "Your list address, username and password are stored only on this device and are never sent to us."),
                        loc("Uygulamada reklam, reklam takibi ya da üçüncü taraf analiz aracı yoktur. Hesap açman gerekmez.",
                            "There are no ads, ad tracking or third-party analytics. You don't need an account."),
                    ])

                    card(loc("Cihazında kalan bilgiler", "Data that stays on your device"), bullets: [
                        loc("Eklediğin listeler: M3U bağlantısı, Xtream sunucu adresi, kullanıcı adı ve şifre",
                            "Your lists: M3U link, Xtream server address, username and password"),
                        loc("Kanal, film ve dizi listelerinin kopyası", "A copy of your channel, movie and series lists"),
                        loc("Favoriler, son izlenenler, kaldığın yerler, kilit ayarları ve diğer ayarlar",
                            "Favorites, recently watched, resume positions, lock and other settings"),
                        loc("Kilit şifren cihazda yalnızca geri çevrilemez özet (hash) olarak tutulur.",
                            "Your lock PIN is kept only as an irreversible hash."),
                        loc("Uygulamayı silince bunların hepsi silinir.", "Deleting the app deletes all of this."),
                    ])

                    card(loc("Bize gönderilen bilgiler", "Data sent to us"), bullets: [
                        loc("iOS sürümü şu an geliştiriciye hiçbir bilgi göndermez.",
                            "The iOS version currently sends no data to the developer."),
                        loc("İleride bu değişirse (ör. anonim cihaz bilgisi) bu sayfa güncellenir ve uygulamada belirtilir.",
                            "If this changes in the future (e.g. anonymous device info), this page will be updated and noted in the app."),
                    ])

                    card(loc("Bağlanılan yerler", "Connections"), bullets: [
                        loc("Yayınlar, afişler ve kanal logoları doğrudan senin servis sağlayıcından gelir; onun gizlilik kuralları geçerlidir.",
                            "Streams, posters and channel logos come directly from your provider; its privacy rules apply."),
                        loc("\"Demo ile dene\" herkese açık test yayınlarını ve açık lisanslı filmleri yükler.",
                            "\"Try the demo\" loads public test streams and open-license films."),
                    ])

                    card(loc("Diğer", "Other"), bullets: [
                        loc("Seyir Pro satın alımları Apple üzerinden yapılır; ödeme bilgilerin bize ulaşmaz.",
                            "Seyir Pro purchases are handled by Apple; your payment details never reach us."),
                        loc("Uygulama çocuklara yönelik değildir.", "The app is not directed at children."),
                        loc("Sorular ve istekler için: mail@barisguresci.com.tr", "Questions and requests: mail@barisguresci.com.tr"),
                    ])

                    if let url = URL(string: "https://barisguresci.com.tr/seyir/gizlilik.html") {
                        Link(destination: url) {
                            Label(loc("Tüm platformlar için politika (web)", "Policy for all platforms (web)"), systemImage: "safari")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(theme.accent)
                        }
                    }

                    VStack(spacing: 2) {
                        Text("Barış Güreşçi")
                            .font(.custom("SnellRoundhand-Bold", size: 24))
                            .foregroundStyle(theme.accentGradient)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                }
                .padding(16)
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle(loc("Gizlilik politikası", "Privacy policy"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(loc("Kapat", "Close")) { dismiss() }
                }
            }
            .themedBars(theme)
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
    }

    private func card(_ title: String, bullets: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(theme.accent)
            ForEach(bullets, id: \.self) { b in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(theme.text.opacity(0.7))
                        .frame(width: 5, height: 5)
                        .padding(.top, 7)
                    Text(b)
                        .font(.subheadline)
                        .foregroundStyle(theme.text.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
