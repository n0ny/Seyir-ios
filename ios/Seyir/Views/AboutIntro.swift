import SwiftUI

/// Hakkında kartının girişi: göz açılır, kırpar, sağa ve sola bakar; uygulamanın adı harf harf gelir,
/// ardından geliştiricinin adı imza gibi yazılır ve altı çizilir. İki bölüm de kendisi ekrana gelince oynar.
/// Sonra yazılar sabit kalır, göz arada bir kırpar. "Hareketi azalt" açıksa doğrudan son hâli görünür.
struct AboutIntro: View {
    let version: String
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still

    // Liste satırı ekrandan çıkıp dönünce yeniden oynamasın
    private static var eyePlayed = false
    private static var signPlayed = false

    @State private var eyeStart: Date?
    @State private var eyeOn = false
    @State private var signOn = false

    var body: some View {
        VStack(spacing: 0) {
            hero
            Rectangle().fill(theme.accent).frame(height: 3)
            signature
        }
    }

    // Üst: temadan bağımsız lacivert (logo renkleri)
    private var hero: some View {
        VStack(spacing: 0) {
            LivingEye(start: eyeStart, still: still)
                .frame(width: 190, height: 190 * 72 / 112)
                .opacity(eyeOn ? 1 : 0)
                .animation(.easeInOut(duration: 0.3), value: eyeOn)
            HStack(spacing: 0) {
                ForEach(Array("Seyir\u{00A0}IPTV".enumerated()), id: \.offset) { i, letter in
                    Text(String(letter))
                        .foregroundStyle(i > 5 ? Color(hex: 0xFFB547) : .white)
                        .opacity(eyeOn ? 1 : 0)
                        .animation(.easeInOut(duration: 0.25).delay(1.3 + Double(i) * 0.09), value: eyeOn)
                }
            }
            .font(.system(size: 29, weight: .bold, design: .rounded))
            .padding(.top, 8)
            .padding(.bottom, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Seyir IPTV")
            Text(version)
                .font(.footnote.weight(.medium).monospacedDigit())
                .foregroundStyle(Color(hex: 0xDBE2FF))
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.12), in: Capsule())
                .opacity(eyeOn ? 1 : 0)
                .animation(.easeInOut(duration: 0.4).delay(2.4), value: eyeOn)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .background(LinearGradient(colors: [Color(hex: 0x0B1020), Color(hex: 0x1B254D)], startPoint: .top, endPoint: .bottom))
        .background(WhenSeen(action: playEye))
    }

    // Alt: temanın renklerinde imza
    private var signature: some View {
        VStack(spacing: 0) {
            Text(loc("GELİŞTİREN", "DEVELOPED BY"))
                .font(.system(size: 11))
                .kerning(4)
                .foregroundStyle(theme.textDim)
            // Ölçü sabit: imza süs olduğu için yazı boyutu ayarıyla büyüyüp taşmaz
            Text("Barış Güreşçi")
                .font(.custom("Caveat-SemiBold", fixedSize: 50))
                .foregroundStyle(theme.isDark ? Color.white : Color(hex: 0x1B254D))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .mask(alignment: .leading) {
                    Rectangle().scaleEffect(x: signOn ? 1 : 0, anchor: .leading)
                        .animation(.easeInOut(duration: 1.5), value: signOn)
                }
            Underline()
                .trim(from: 0, to: signOn ? 1 : 0)
                .stroke(theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .frame(width: 250, height: 14)
                .animation(.easeInOut(duration: 0.5).delay(1.4), value: signOn)
            VStack(spacing: 12) {
                Text(loc("Daima ücretsiz. Daima reklamsız.", "Always free. Always ad-free."))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(theme.accent)
                    .multilineTextAlignment(.center)
                HStack(spacing: 7) {
                    TurkishFlag(height: 13)
                    Text(loc("Türkiye'de geliştirildi", "Made in Türkiye"))
                        .font(.caption)
                        .foregroundStyle(theme.textDim)
                }
            }
            .padding(.top, 12)
            .opacity(signOn ? 1 : 0)
            .animation(.easeInOut(duration: 0.5).delay(1.9), value: signOn)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(WhenSeen(action: playSignature))
    }

    private func playEye() {
        guard !eyeOn else { return }
        // Göz daha önce oynadıysa açılış atlanır, yalnız arada bir kırpar
        let done = still || AboutIntro.eyePlayed
        eyeStart = done ? Date().addingTimeInterval(-LivingEye.introEnd) : Date()
        show(done) { eyeOn = true }
        AboutIntro.eyePlayed = true
    }

    private func playSignature() {
        guard !signOn else { return }
        let done = still || AboutIntro.signPlayed
        // İlk açılışta göz sağa sola bakarken imza yazılmaya başlar
        let wait = done ? 0 : max(0, 2.7 - Date().timeIntervalSince(eyeStart ?? Date()))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            show(done) { signOn = true }
            AboutIntro.signPlayed = true
        }
    }

    private func show(_ instantly: Bool, _ change: () -> Void) {
        var t = Transaction()
        t.disablesAnimations = instantly
        withTransaction(t, change)
    }
}

private struct Underline: Shape {
    func path(in r: CGRect) -> Path {
        let s = r.width / 250
        var p = Path()
        p.move(to: CGPoint(x: 4 * s, y: 7 * s))
        p.addQuadCurve(to: CGPoint(x: 246 * s, y: 3 * s), control: CGPoint(x: 120 * s, y: 14 * s))
        return p
    }
}

/// Bölümün dörtte üçü ekranda görününce bir kez haber verir
private struct WhenSeen: View {
    let action: () -> Void

    var body: some View {
        GeometryReader { g in
            let f = g.frame(in: .global)
            let screen = UIScreen.main.bounds
            let seen = min(f.maxY, screen.maxY) - max(f.minY, 0) >= min(f.height * 0.75, screen.height * 0.4)
            Color.clear
                .onAppear { if seen { action() } }
                .onChange(of: seen) { if $0 { action() } }
        }
    }
}

/// Logodaki gözün canlısı: kapağı açılıp kapanır, göz bebeği sağa sola kayar (120 birimlik logo ölçüsü).
private struct LivingEye: View {
    /// Açılışın süresi (saniye)
    static let introEnd = 4.9
    private static let blinkEvery = 4.8
    private static let blinkLength = 0.24

    // (saniye, değer). Kapak: 0 kapalı, 1 açık. Bakış: + sağ, − sol.
    private static let lid: [(Double, Double)] = [(0.3, 0), (0.9, 1), (1.25, 1), (1.36, 0), (1.5, 1), (4.6, 1), (4.7, 0), (4.84, 1)]
    private static let look: [(Double, Double)] = [(1.75, 0), (2.1, 17), (2.75, 17), (3.2, -17), (3.85, -17), (4.25, 0)]
    private static let blink: [(Double, Double)] = [(0, 1), (0.1, 0), (0.24, 1)]

    let start: Date?
    let still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: start == nil || still)) { tl in
            Canvas { ctx, size in
                let t = still ? LivingEye.introEnd : max(0, tl.date.timeIntervalSince(start ?? tl.date))
                draw(&ctx, size, lid: lidAt(t), look: LivingEye.track(LivingEye.look, t))
            }
        }
        .accessibilityHidden(true)
    }

    private func lidAt(_ t: Double) -> Double {
        if t < LivingEye.introEnd { return LivingEye.track(LivingEye.lid, t) }
        if still { return 1 }
        let inCycle = (t - LivingEye.introEnd).truncatingRemainder(dividingBy: LivingEye.blinkEvery + LivingEye.blinkLength)
        return inCycle < LivingEye.blinkEvery ? 1 : LivingEye.track(LivingEye.blink, inCycle - LivingEye.blinkEvery)
    }

    /// Verilen andaki değer; iki nokta arasında yumuşak geçer
    private static func track(_ keys: [(Double, Double)], _ t: Double) -> Double {
        guard let first = keys.first, let last = keys.last else { return 0 }
        if t <= first.0 { return first.1 }
        for i in 1..<keys.count where t < keys[i].0 {
            let a = keys[i - 1], b = keys[i]
            let x = (t - a.0) / (b.0 - a.0)
            return a.1 + (b.1 - a.1) * x * x * (3 - 2 * x)
        }
        return last.1
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, lid: Double, look: Double) {
        let s = size.width / 112
        let left = -4 * s, mid = 36 * s, open = 50.1 * s * lid
        var eye = Path()
        eye.move(to: CGPoint(x: left + 15.6 * s, y: mid))
        eye.addQuadCurve(to: CGPoint(x: left + 104.4 * s, y: mid), control: CGPoint(x: left + 60 * s, y: mid - open))
        eye.addQuadCurve(to: CGPoint(x: left + 15.6 * s, y: mid), control: CGPoint(x: left + 60 * s, y: mid + open))
        eye.closeSubpath()
        ctx.fill(eye, with: .color(Color(hex: 0x121A38)))
        let x = left + (60 + look) * s
        var inner = ctx
        inner.clip(to: eye)
        func disc(_ r: Double, _ c: UInt32) {
            inner.fill(Path(ellipseIn: CGRect(x: x - r * s, y: mid - r * s, width: 2 * r * s, height: 2 * r * s)), with: .color(Color(hex: c)))
        }
        disc(20.5, 0x4F8CFF)
        disc(16.4, 0x6D5CF6)
        var play = Path()
        play.move(to: CGPoint(x: x - 6 * s, y: mid - 8.45 * s))
        play.addLine(to: CGPoint(x: x + 8.7 * s, y: mid))
        play.addLine(to: CGPoint(x: x - 6 * s, y: mid + 8.45 * s))
        play.closeSubpath()
        inner.fill(play, with: .color(.white))
        ctx.stroke(eye, with: .color(.white), style: StrokeStyle(lineWidth: 4 * s, lineCap: .round, lineJoin: .round))
    }
}
