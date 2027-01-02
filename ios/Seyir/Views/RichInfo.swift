import SwiftUI

/// Film ve dizi sayfasında TMDB'den gelen oyuncular: fotoğraf, ad, rol
struct CastRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var hSize
    let cast: [TmdbInfo.Cast]

    var body: some View {
        let size: CGFloat = hSize == .regular ? 84 : 66
        VStack(alignment: .leading, spacing: 10) {
            Text(loc("Oyuncular", "Cast"))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(theme.text)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(cast.prefix(12).enumerated()), id: \.offset) { _, p in
                        VStack(spacing: 5) {
                            photo(p)
                                .frame(width: size, height: size)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(theme.border, lineWidth: 1))
                            Text(p.ad)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(theme.text)
                                .lineLimit(2)
                            if let r = p.rol, !r.isEmpty {
                                Text(r)
                                    .font(.caption2)
                                    .foregroundStyle(theme.textDim)
                                    .lineLimit(1)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .frame(width: size + 20)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 16)
            }
            // Satır ekranın kenarına kadar kayar
            .padding(.horizontal, -16)
        }
    }

    private func photo(_ p: TmdbInfo.Cast) -> some View {
        let empty = theme.surface2.overlay(Image(systemName: "person.fill").font(.title3).foregroundStyle(theme.textDim))
        return Group {
            if let f = p.foto, let url = URL(string: f) {
                // Yüz üstte kalsın
                RemoteImage(url: url, pixels: 300) { img in
                    Color.clear.overlay(alignment: .top) { img.resizable().scaledToFill() }
                } placeholder: { empty }
            } else {
                empty
            }
        }
    }
}

/// "Fragman" düğmesi: YouTube'daki resmi fragmanı uygulamadan çıkmadan açar
struct TrailerButton: View {
    @Environment(\.theme) private var theme
    let url: URL
    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Label(loc("Fragmanı izle", "Watch the trailer"), systemImage: "play.rectangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $show) { InAppBrowser(url: url).ignoresSafeArea() }
    }
}

/// Bilginin kaynağı ve "Bu bilgi yanlış" seçeneği
struct TmdbNote: View {
    @Environment(\.theme) private var theme
    let how: String?
    let onWrong: () -> Void
    @State private var ask = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "checkmark.seal")
            Text(source)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(loc("Bu bilgi yanlış", "This is wrong")) { ask = true }
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.accent)
                .fixedSize()
        }
        .font(.caption)
        .foregroundStyle(theme.textDim)
        .confirmationDialog(loc("TMDB bilgisi bu içerikten kaldırılsın mı?", "Remove the TMDB details from this title?"),
                            isPresented: $ask, titleVisibility: .visible) {
            Button(loc("Kaldır", "Remove"), role: .destructive) { onWrong() }
            Button(loc("Vazgeç", "Cancel"), role: .cancel) {}
        } message: {
            Text(loc("Sağlayıcının gönderdiği bilgiler gösterilir.", "The details sent by your provider will be shown."))
        }
    }

    private var source: String {
        switch how {
        case "kimlik": return loc("Bilgiler TMDB'den, sağlayıcının verdiği kimlikle eşleşti", "Details from TMDB, matched by your provider's ID")
        case "sure": return loc("Bilgiler TMDB'den, ad ve süreyle eşleşti", "Details from TMDB, matched by title and running time")
        default: return loc("Bilgiler TMDB'den, ad ve yılla eşleşti", "Details from TMDB, matched by title and year")
        }
    }
}
