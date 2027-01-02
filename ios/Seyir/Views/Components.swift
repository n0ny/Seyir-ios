import SwiftUI

// MARK: - Göz logosu

/// Marka logosu temadan bağımsız: lacivert zemin, beyaz göz, mavi-mor göz bebeği (uygulama simgesiyle aynı)
struct EyeLogo: View {
    var size: CGFloat = 60

    var body: some View {
        Canvas { ctx, _ in
            let s = size / 120
            let c = CGPoint(x: 60 * s, y: 60 * s)
            func disc(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r * s, y: c.y - r * s, width: 2 * r * s, height: 2 * r * s)) }
            ctx.fill(disc(52), with: .radialGradient(Gradient(colors: [Color(hex: 0x2A4592, alpha: 0.5), Color(hex: 0x2A4592, alpha: 0)]),
                                                     center: c, startRadius: 0, endRadius: 52 * s))
            var eye = Path()
            eye.move(to: CGPoint(x: 15.6 * s, y: c.y))
            eye.addQuadCurve(to: CGPoint(x: 104.4 * s, y: c.y), control: CGPoint(x: c.x, y: 9.9 * s))
            eye.addQuadCurve(to: CGPoint(x: 15.6 * s, y: c.y), control: CGPoint(x: c.x, y: 110.1 * s))
            eye.closeSubpath()
            ctx.fill(eye, with: .color(Color(hex: 0x121A38)))
            ctx.stroke(eye, with: .color(.white), style: StrokeStyle(lineWidth: 4 * s, lineJoin: .miter))
            ctx.fill(disc(20.5), with: .color(Color(hex: 0x4F8CFF)))
            ctx.fill(disc(16.4), with: .color(Color(hex: 0x6D5CF6)))
            var play = Path()
            play.move(to: CGPoint(x: 54 * s, y: 51.55 * s))
            play.addLine(to: CGPoint(x: 68.7 * s, y: c.y))
            play.addLine(to: CGPoint(x: 54 * s, y: 68.45 * s))
            play.closeSubpath()
            ctx.fill(play, with: .color(.white))
        }
        .frame(width: size, height: size)
        .background(LinearGradient(colors: [Color(hex: 0x0B1020), Color(hex: 0x1B254D)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - Türk bayrağı

struct StarShape: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let outer = min(r.width, r.height) / 2
        let inner = outer * 0.382
        var p = Path()
        for i in 0..<10 {
            let radius = i.isMultiple(of: 2) ? outer : inner
            // İlk uç sola baksın (hilalin açık tarafı sağda, yıldız uçlarından biri hilale bakar)
            let angle = Double(i) * .pi / 5 + .pi
            let pt = CGPoint(x: c.x + CGFloat(cos(angle)) * radius, y: c.y + CGFloat(sin(angle)) * radius)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// Bayrak Kanunu oranlarına yakın çizim (en:boy 3:2).
struct TurkishFlag: View {
    var height: CGFloat = 28

    var body: some View {
        let G = height
        let red = Color(hex: 0xE30A17)
        ZStack(alignment: .topLeading) {
            red
            // Beyaz hilal: dış çember çapı G/2, merkezi uçkurdan G/2
            Circle().fill(Color.white)
                .frame(width: G * 0.5, height: G * 0.5)
                .position(x: G * 0.5, y: G * 0.5)
            // İç kırmızı çember: çap 0.4G, merkez 0.0625G sağda
            Circle().fill(red)
                .frame(width: G * 0.4, height: G * 0.4)
                .position(x: G * 0.5625, y: G * 0.5)
            // Yıldız: çevre çemberi çapı G/4; iç çember merkezinden 1/3G sonra başlar
            StarShape().fill(Color.white)
                .frame(width: G * 0.25, height: G * 0.25)
                .position(x: G * 0.5625 + G / 3 + G * 0.125, y: G * 0.5)
        }
        .frame(width: G * 1.5, height: G)
        .clipShape(RoundedRectangle(cornerRadius: G * 0.08, style: .continuous))
    }
}

// MARK: - İmza (giriş ekranı ve gizlilik sayfasının altı)

struct MadeInTurkiye: View {
    @Environment(\.theme) private var theme

    var body: some View {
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
}

// MARK: - Kanal logosu

struct ChannelLogo: View {
    @Environment(\.theme) private var theme
    let channel: Channel
    var size: CGFloat = 46

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(theme.surface2)
            if let url = channel.logoURL {
                RemoteImage(url: url, pixels: 320) { $0.resizable().scaledToFit().padding(size * 0.1) } placeholder: { initials }
            } else {
                initials
            }
        }
        .frame(width: size, height: size)
    }

    private var initials: some View {
        Text(String(channel.name.prefix(2)).uppercased())
            .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
            .foregroundStyle(theme.textDim)
    }
}

// MARK: - Düğmeler

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(theme.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(theme.accentGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(theme.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.accent.opacity(0.35), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// Dil düğmesi: bayrak + kısa ad, basınca TR ⇄ EN.
struct LanguageButton: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.theme) private var theme

    var body: some View {
        Button {
            settings.language = (settings.lang == "tr") ? "en" : "tr"
        } label: {
            HStack(spacing: 6) {
                Text(settings.lang == "tr" ? "🇹🇷" : "🇬🇧")
                Text(settings.lang == "tr" ? "Türkçe" : "English")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(theme.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(theme.surface, in: Capsule())
        }
    }
}

extension View {
    /// Üst çubuğu olmayan sayfada kayan yazılar saatin altına girmesin
    func statusBarCover(_ color: Color) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(color, ignoresSafeAreaEdges: .top)
        }
    }

    /// Alt menü ve üst çubuk tema rengini alsın.
    func themedBars(_ theme: AppTheme) -> some View {
        self
            .toolbarBackground(theme.bgTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(theme.surface, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
            .toolbarColorScheme(theme.isDark ? .dark : .light, for: .navigationBar, .tabBar)
    }
}
