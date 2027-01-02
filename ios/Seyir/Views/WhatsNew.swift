import SwiftUI

/// "Bu sürümde neler yeni": güncellemeden sonra bir kez, ayrıca Ayarlar'dan açılır. Yeni kurulumda gösterilmez.
enum WhatsNew {
    /// Yeni maddeler yazılınca bir artırılır
    static let revision = 2
    private static let key = "yenilik_gorulen"

    static var pending: Bool { UserDefaults.standard.integer(forKey: key) < revision }
    static func markSeen() { UserDefaults.standard.set(revision, forKey: key) }

    static var items: [String] {
        [
            loc("Bağlantı kopunca ya da kanal donunca kendiliğinden yeniden bağlanır; film kaldığı yerden sürer", "Reconnects on its own when the connection drops or a channel freezes; movies continue where they stopped"),
            loc("Açılmayan yayında sebebi yazar: kanal kapalı, sağlayıcı izin vermiyor ya da internet yok", "When a stream won't open, it tells you why: channel offline, denied by your provider or no internet"),
            loc("Film ve dizi sayfasında oyuncular, fragman ve geniş görsel var", "Movie and series pages show the cast, the trailer and a wide image"),
            loc("Ana sayfadaki büyük kart artık filmin geniş görselini gösteriyor", "The big card on the home page now shows the movie's wide image"),
            loc("Liste adresi http ile açılmazsa https, https ile açılmazsa http kendiliğinden denenir", "If your list address doesn't open with http, https is tried automatically, and the other way round"),
        ]
    }
}

/// Güncellemeden sonraki ilk açılışta bir kez
@MainActor
struct WhatsNewOverlay: View {
    @ObservedObject private var center = AnnouncementCenter.shared
    @State private var show = false

    var body: some View {
        ZStack {
            if show && center.current == nil && !center.askPermission && center.playerOpen == 0 {
                WhatsNewCard {
                    WhatsNew.markSeen()
                    show = false
                }
            }
        }
        .onAppear {
            if WhatsNew.pending && !UserDefaults.standard.bool(forKey: "uiDemo") { show = true }
        }
    }
}

@MainActor
struct WhatsNewCard: View {
    let close: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                EyeLogo(size: 58)
                Text(loc("Bu sürümde neler yeni", "What's new in this version"))
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(theme.text)
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        ForEach(WhatsNew.items, id: \.self) { line in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(theme.isDark ? Color(hex: 0x4CC26B) : Color(hex: 0x1E7B34)).padding(.top, 2)
                                Text(line).font(.callout).foregroundStyle(theme.text).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                .frame(maxHeight: 360)
                .fixedSize(horizontal: false, vertical: true)
                Button(loc("Tamam", "OK"), action: close).buttonStyle(PrimaryButtonStyle())
            }
            .padding(24)
            .frame(maxWidth: 460)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(theme.border, lineWidth: 1))
            .padding(22)
        }
    }
}
