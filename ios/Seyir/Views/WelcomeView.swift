import SwiftUI

/// İlk açılış: liste yokken.
@MainActor
struct WelcomeView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.theme) private var theme
    @State private var busy = false
    @State private var demoLoading = false
    @State private var demoError: String?

    var body: some View {
        ZStack(alignment: .top) {
            // Üstte hafif bir vurgu ışıltısı
            LinearGradient(colors: [theme.accent.opacity(0.13), theme.bgTop.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 300)
                .ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    hero
                    formCard
                    features
                    VStack(spacing: 18) {
                        ListPrivacyNote()
                        madeIn
                    }
                    .padding(.horizontal, 6)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: 0)
                    .background(theme.accent.opacity(0.13), ignoresSafeAreaEdges: .top)
                    .background(theme.bgTop, ignoresSafeAreaEdges: .top)
            }
        }
    }

    // MARK: - Üst

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                EyeLogo(size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    (Text("Seyir ").foregroundColor(theme.text) + Text("IPTV").foregroundColor(theme.accent))
                        .font(.system(size: 30, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(loc("iPhone ve iPad için IPTV oynatıcı", "IPTV player for iPhone and iPad"))
                        .font(.footnote)
                        .foregroundStyle(theme.textDim)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                LanguageButton()
            }
            Text(loc("Listeni ekle, gerisini biz düzenleyelim. Gruplar, akıllı arama, yayın akışı ve favoriler tek yerde.",
                     "Add your list and we'll organize the rest. Groups, smart search, TV guide and favorites, all in one place."))
                .font(.subheadline)
                .foregroundStyle(theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Form

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(loc("Listeni ekle", "Add your list"))
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(theme.text)
                Text(loc("Seyir IPTV hiçbir kanal ya da içerik sunmaz. Servis sağlayıcından aldığın bilgileri gir.",
                         "Seyir IPTV doesn't provide any channels or content. Enter the details you got from your service provider."))
                    .font(.footnote)
                    .foregroundStyle(theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AddPlaylistForm(busy: $busy, inCard: true) {}
            demoBox
        }
        .padding(20)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(theme.border, lineWidth: 1))
    }

    private var demoBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(loc("Listen yok mu?", "No list?")).font(.subheadline.weight(.bold)).foregroundStyle(theme.text)
                Text(loc("Seyir IPTV'yi telifsiz örnek yayınlar ve açık lisanslı filmlerle dene.",
                         "Try Seyir IPTV with free sample streams and open-license films."))
                    .font(.caption)
                    .foregroundStyle(theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                Task { await addDemo() }
            } label: {
                HStack(spacing: 8) {
                    if demoLoading { ProgressView().tint(theme.text) }
                    Text(loc("Demo ile dene", "Try the demo"))
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(theme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(theme.border, lineWidth: 1))
            }
            .disabled(demoLoading || busy)
            if let demoError {
                Text(demoError).font(.footnote).foregroundStyle(Color.red.opacity(0.9))
            }
        }
        .padding(14)
        .background(theme.bgTop, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Neden Seyir IPTV

    private var features: some View {
        let items: [(String, String, String)] = [
            ("checkmark.seal.fill", loc("Reklamsız", "Ad-free"), loc("Ücretsiz, üyeliksiz", "Free, no sign-up")),
            ("airplayvideo", loc("Büyük ekran", "Big screen"), loc("AirPlay ile TV'ye", "Send to TV with AirPlay")),
            ("magnifyingglass", loc("Akıllı arama", "Smart search"), loc("Türkçe karakterle", "Typo tolerant")),
            ("calendar", loc("Yayın akışı", "TV guide"), loc("Hatırlatıcılı", "With reminders")),
        ]
        return VStack(alignment: .leading, spacing: 8) {
            Text(loc("NEDEN SEYİR IPTV?", "WHY SEYIR IPTV?"))
                .font(.system(size: 11, weight: .heavy))
                .kerning(1.2)
                .foregroundStyle(theme.accent)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(0..<2, id: \.self) { r in
                    if r > 0 { Rectangle().fill(theme.border.opacity(0.7)).frame(height: 1) }
                    HStack(spacing: 0) {
                        feature(items[r * 2])
                        Rectangle().fill(theme.border.opacity(0.7)).frame(width: 1)
                        feature(items[r * 2 + 1])
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.border, lineWidth: 1))
        }
    }

    private func feature(_ f: (String, String, String)) -> some View {
        HStack(spacing: 10) {
            Image(systemName: f.0)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 30, height: 30)
                .background(theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(f.1).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.text)
                Text(f.2).font(.system(size: 11)).foregroundStyle(theme.textDim)
            }
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: - Alt

    private var madeIn: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Rectangle().fill(theme.border).frame(height: 1)
                TurkishFlag(height: 13)
                Text(loc("TÜRKİYE'DE GELİŞTİRİLDİ", "MADE IN TÜRKİYE"))
                    .font(.system(size: 11, weight: .semibold))
                    .kerning(1.2)
                    .foregroundStyle(theme.textDim)
                    .fixedSize()
                Rectangle().fill(theme.border).frame(height: 1)
            }
            Text("Barış Güreşçi")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(theme.text)
                .padding(.top, 10)
            Text(loc("Daima ücretsiz. Daima reklamsız.", "Always free. Always ad-free."))
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.accent)
                .padding(.top, 4)
        }
        .padding(.bottom, 12)
    }

    @MainActor
    private func addDemo() async {
        demoLoading = true
        demoError = nil
        let p = Playlist(name: "Demo", kind: .m3u, server: AppStore.demoURL)
        do {
            let r = try await AppStore.fetch(p)
            store.add(p, library: r.library, account: r.account)
        } catch {
            demoError = error.localizedDescription
        }
        demoLoading = false
    }
}
