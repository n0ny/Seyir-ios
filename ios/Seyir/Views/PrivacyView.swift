import SwiftUI

/// Gizlilik politikası (uygulamanın içinde, iOS sürümüne göre).
struct PrivacyView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(loc("Son güncelleme: 2 Ocak 2027 · iOS", "Last updated: 2 January 2027 · iOS"))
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

                    card(loc("Bize gönderilen bilgiler (anonim)", "Data sent to us (anonymous)"), bullets: [
                        loc("Uygulamanın ürettiği rastgele bir cihaz kimliği. Adınla, Apple kimliğinle ya da reklam kimliğiyle bağı yoktur.",
                            "A random device ID created by the app. It is not linked to your name, Apple ID or advertising ID."),
                        loc("Cihaz türü ve modeli (ör. iPhone 15, iPad Air), iOS sürümü, uygulama sürümü ve dili; Ayarlar'da yazdıysan cihaz adı.",
                            "Device type and model (e.g. iPhone 15, iPad Air), iOS version, app version and language; the device name if you entered one in Settings."),
                        loc("Uygulamayı açıp kapattığın saatler ve o sırada canlı yayın, film ve dizi için toplam izleme süresi.",
                            "When you open and close the app, and the total watching time for live TV, movies and series during that time."),
                        loc("İzlediğin kanal, film ya da dizinin adı, liste bilgilerin ve konumun gönderilmez. Sunucu IP adresini kaydetmez.",
                            "The names of channels, movies or series you watch, your list details and your location are not sent. The server does not store IP addresses."),
                        loc("Amaç: uygulamanın hangi cihazlarda ve ne kadar kullanıldığını görüp geliştirmek. Bilgiler kimseyle paylaşılmaz, satılmaz.",
                            "Purpose: seeing which devices use the app and how much, to improve it. The data is never shared or sold."),
                        loc("Ayarlar > Cihaz > \"Anonim kullanım bildirimi\" ile kapatabilirsin. Silinmesini istersen mail@barisguresci.com.tr adresine yaz.",
                            "You can turn it off in Settings > Device > \"Anonymous usage report\". To have your data deleted, write to mail@barisguresci.com.tr."),
                    ])

                    card(loc("Bağlanılan yerler", "Connections"), bullets: [
                        loc("Yayınlar, afişler ve kanal logoları doğrudan senin servis sağlayıcından gelir; onun gizlilik kuralları geçerlidir.",
                            "Streams, posters and channel logos come directly from your provider; its privacy rules apply."),
                        loc("\"Demo ile dene\" herkese açık test yayınlarını ve açık lisanslı filmleri yükler.",
                            "\"Try the demo\" loads public test streams and open-license films."),
                        loc("\"Zengin film bilgisi\" açıksa film ve dizi adları oyuncu, fragman ve görsel için sunucumuz üzerinden TMDB'de aranır; kim olduğun ve listen gönderilmez. Ayarlar'dan kapatabilirsin.",
                            "If \"Rich movie details\" is on, movie and series titles are looked up on TMDB through our server for cast, trailers and images; who you are and your list are not sent. You can turn it off in Settings."),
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

                    MadeInTurkiye()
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
