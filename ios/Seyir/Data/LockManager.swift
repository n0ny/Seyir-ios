import Foundation
import CryptoKit

/// Şifre ne sıklıkla sorulsun (Android'deki PinAsk ile aynı).
enum PinAsk: String, CaseIterable, Identifiable {
    case every
    case fifteen
    case session

    var id: String { rawValue }

    var label: String {
        switch self {
        case .every: return loc("Her seferinde", "Every time")
        case .fifteen: return loc("15 dakikada bir", "Every 15 minutes")
        case .session: return loc("Uygulama kapanana kadar", "Until the app closes")
        }
    }

    var rule: String {
        switch self {
        case .every: return loc("Şifre her seferinde sorulur.", "The PIN is asked every time.")
        case .fifteen: return loc("Şifre 15 dakikada bir sorulur.", "The PIN is asked every 15 minutes.")
        case .session: return loc("Şifre uygulama kapanana kadar bir kez sorulur.", "The PIN is asked once until the app closes.")
        }
    }
}

/// 4 haneli PIN. Cihazda tuzlu SHA-256 özeti olarak saklanır; şifrenin kendisi saklanmaz.
/// Uygulama arka plana geçince her durumda yeniden kilitlenir.
final class LockManager: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published private(set) var hasPin: Bool
    @Published var ask: PinAsk {
        didSet {
            defaults.set(ask.rawValue, forKey: "pin_ask")
            lockNow()
        }
    }
    @Published var hideLocked: Bool {
        didSet { defaults.set(hideLocked, forKey: "hide_locked") }
    }
    /// 15 dakika seçeneğinde kilidin kendiliğinden kapanacağı an
    @Published private(set) var unlockedUntil: Date?
    /// "Uygulama kapanana kadar" seçeneğinde açık mı
    @Published private(set) var sessionUnlocked = false

    init() {
        hasPin = UserDefaults.standard.string(forKey: "pin_hash") != nil
        ask = PinAsk(rawValue: UserDefaults.standard.string(forKey: "pin_ask") ?? "") ?? .every
        hideLocked = UserDefaults.standard.bool(forKey: "hide_locked")
    }

    /// Yedekten geri yükledikten sonra
    func reload() {
        hasPin = defaults.string(forKey: "pin_hash") != nil
        ask = PinAsk(rawValue: defaults.string(forKey: "pin_ask") ?? "") ?? .every
        hideLocked = defaults.bool(forKey: "hide_locked")
        lockNow()
    }

    /// Şu an şifre sormadan kilitli içeriğe girilebilir mi?
    var isUnlocked: Bool {
        switch ask {
        case .every: return false
        case .fifteen: return (unlockedUntil ?? .distantPast) > Date()
        case .session: return sessionUnlocked
        }
    }

    /// "Kilit açık · 12 dk" etiketi için (kilit kapalıysa nil)
    var openLabel: String? {
        guard isUnlocked else { return nil }
        if ask == .fifteen, let until = unlockedUntil {
            let mins = max(1, Int(ceil(until.timeIntervalSinceNow / 60)))
            return loc("Kilit açık · \(mins) dk", "Unlocked · \(mins) min")
        }
        return loc("Kilit açık", "Unlocked")
    }

    func setPin(_ pin: String) {
        let salt = UUID().uuidString
        defaults.set(salt, forKey: "pin_salt")
        defaults.set(LockManager.hash(pin, salt: salt), forKey: "pin_hash")
        hasPin = true
    }

    func verify(_ pin: String) -> Bool {
        guard let salt = defaults.string(forKey: "pin_salt"),
              let stored = defaults.string(forKey: "pin_hash") else { return false }
        return LockManager.hash(pin, salt: salt) == stored
    }

    /// Doğru şifreden sonra seçilen sıklığa göre kilidi açık tut.
    func markUnlocked() {
        switch ask {
        case .every: break
        case .fifteen: unlockedUntil = Date().addingTimeInterval(15 * 60)
        case .session: sessionUnlocked = true
        }
    }

    func lockNow() {
        unlockedUntil = nil
        sessionUnlocked = false
    }

    private static func hash(_ pin: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + ":" + pin).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// Kilit anahtarları (Android'deki biçimle aynı mantık).
enum LockKey {
    static func channel(_ c: Channel) -> String { "ch:" + c.key }
    static func movie(_ m: VodItem) -> String { "vod:" + m.key }
    static func series(_ s: SeriesItem) -> String { "ser:" + s.id }
    static func group(_ kind: LibraryKind, _ g: String) -> String { "g:\(kind.rawValue):" + g }
}

enum LibraryKind: String {
    case live
    case vod
    case ser
}
