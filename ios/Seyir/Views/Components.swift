import SwiftUI

// MARK: - Göz logosu (göz bebeğinde oynat işareti)

struct EyeShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.midY), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.5))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.midY), control: CGPoint(x: r.midX, y: r.maxY + r.height * 0.5))
        p.closeSubpath()
        return p
    }
}

struct PlayTriangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.12, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.12, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct EyeLogo: View {
    @Environment(\.theme) private var theme
    var size: CGFloat = 96

    var body: some View {
        ZStack {
            EyeShape()
                .fill(theme.surface)
            EyeShape()
                .stroke(theme.text, lineWidth: size * 0.045)
            Circle()
                .fill(theme.accentGradient)
                .frame(width: size * 0.46, height: size * 0.46)
            PlayTriangle()
                .fill(Color.white)
                .frame(width: size * 0.15, height: size * 0.17)
                .offset(x: size * 0.012)
        }
        .frame(width: size, height: size * 0.56)
        .shadow(color: theme.accent.opacity(0.45), radius: size * 0.18)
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
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFit().padding(size * 0.1)
                    default:
                        initials
                    }
                }
            } else {
                initials
            }
        }
        .frame(width: size, height: size)
    }

    private var initials: some View {
        Text(String(channel.name.prefix(2)).uppercased(with: Locale(identifier: "tr_TR")))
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
            .foregroundStyle(Color.white)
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
