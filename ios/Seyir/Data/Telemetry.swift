import UIKit
import Security

/// Anonim kullanım bildirimi (geliştirici paneli için).
/// Gönderilenler: rastgele cihaz kimliği, cihaz türü ve modeli, iOS ve uygulama sürümü,
/// isteğe bağlı cihaz adı, uygulamanın açılış/kapanış saatleri ve o oturumda
/// canlı / film / dizi için toplam izleme süresi.
/// GÖNDERİLMEYENLER: liste adresi, kullanıcı adı, şifre, kanal/film/dizi adları, konum. Sunucu IP kaydetmez.
/// Ayarlar > Cihaz > "Anonim kullanım bildirimi" ile kapatılabilir. Sunucu: seyir/oturum.php
@MainActor
final class Telemetry {
    static let shared = Telemetry()

    private static let endpoint = URL(string: "https://barisguresci.com.tr/seyir/oturum.php")!
    /// Sunucu anahtarı depoda DEĞİL: derlemede GitHub gizli değişkeninden (SEYIR_APP_KEY)
    /// Info.plist'e yazılır. Boşsa hiçbir şey gönderilmez.
    private static var appKey: String {
        (Bundle.main.object(forInfoDictionaryKey: "SeyirAppKey") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }
    private static let queueKey = "telemetry_queue"
    static let enabledKey = "usage_report"
    static let nameKey = "device_name"

    private struct Session: Codable {
        var b: Int          // başlangıç (Unix saniye)
        var s: Int          // bitiş
        var live: Int = 0   // saniye
        var vod: Int = 0
        var ser: Int = 0
    }

    private var current: Session?
    private var sending = false
    private var lastOpenSend = Date.distantPast
    /// Oynatıcı şu an oynuyor mu (küçük pencere ve arka planda ses dahil)
    private var playing = false
    /// Uygulama arka plana geçti ama oynatma sürüyor: oturum oynatma bitince kapanır
    private var endDeferred = false
    private static let openKey = "telemetry_open"

    static var enabled: Bool { AppSettings.flag(enabledKey, default: true) }
    /// Duyurular da aynı sunucu anahtarını kullanır
    static var appKeyValue: String { appKey }

    /// Demo görüntü çekimi ve simülatörde bildirim gönderme
    private var allowed: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return Telemetry.enabled && !Telemetry.appKey.isEmpty && !UserDefaults.standard.bool(forKey: "uiDemo")
        #endif
    }

    // MARK: - Oturum

    /// Uygulama öne geldi
    func sessionStart() {
        guard allowed else { return }
        let now = Int(Date().timeIntervalSince1970)
        if current != nil && endDeferred {
            // Küçük pencereden / arka plandan uygulamaya dönüldü: aynı oturum sürüyor
            endDeferred = false
        }
        if current == nil {
            // Önceki çalışmada kapanmadan kalan oturum (ör. uygulama arka planda sonlandırıldı)
            recoverUnfinished()
            current = Session(b: now, s: now)
        }
        // "Şu an açık" bilgisi ve bekleyen eski oturumlar (çift çağrıda tek gönderim)
        guard Date().timeIntervalSince(lastOpenSend) > 10 else { return }
        lastOpenSend = Date()
        send(includeOpen: true)
    }

    /// Uygulama arka plana geçti
    func sessionEnd() {
        guard current != nil else { return }
        if playing {
            // Küçük pencerede ya da arka planda izleniyor: oynatma bitince kapat
            endDeferred = true
            persistOpen()
            return
        }
        finishCurrent()
    }

    /// Oynatıcı oynamaya başladı / durdu
    func setPlaying(_ p: Bool) {
        playing = p
        if p && current == nil && allowed && UIApplication.shared.applicationState == .background {
            // Küçük pencerede duraklatılıp yeniden oynatıldı: yeni oturum, oynatma bitince kapanır
            let now = Int(Date().timeIntervalSince1970)
            current = Session(b: now, s: now)
            endDeferred = true
            persistOpen()
            return
        }
        if !p && endDeferred {
            endDeferred = false
            finishCurrent()
        }
    }

    private func finishCurrent() {
        guard var s = current else { return }
        current = nil
        UserDefaults.standard.removeObject(forKey: Telemetry.openKey)
        guard allowed else { return }
        s.s = Int(Date().timeIntervalSince1970)
        // 3 saniyeden kısa açılışları sayma
        if s.s - s.b >= 3 || s.live + s.vod + s.ser > 0 {
            var q = loadQueue()
            q.append(s)
            if q.count > 300 { q.removeFirst(q.count - 300) }
            saveQueue(q)
        }
        // Arka planda gönderim için kısa süre iste
        var task: UIBackgroundTaskIdentifier = .invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "seyir-oturum") {
            UIApplication.shared.endBackgroundTask(task)
        }
        send(includeOpen: false) {
            if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
        }
    }

    /// Oynatıcı oynarken çağrılır (yalnız süre; içerik adı yok)
    func addWatch(_ kind: WatchKind, seconds: Int) {
        guard current != nil else { return }
        switch kind {
        case .live: current?.live += seconds
        case .vod: current?.vod += seconds
        case .ser: current?.ser += seconds
        }
        current?.s = Int(Date().timeIntervalSince1970)
        // Arka planda iOS uygulamayı sonlandırırsa bu oturum kaybolmasın
        if endDeferred { persistOpen() }
    }

    private func persistOpen() {
        guard let c = current, let d = try? JSONEncoder().encode(c) else { return }
        UserDefaults.standard.set(d, forKey: Telemetry.openKey)
    }

    /// Kapanmadan kalmış oturumu son izleme anıyla kapatıp kuyruğa ekler
    private func recoverUnfinished() {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: Telemetry.openKey),
              let s = try? JSONDecoder().decode(Session.self, from: data) else { return }
        d.removeObject(forKey: Telemetry.openKey)
        guard s.s > s.b || s.live + s.vod + s.ser > 0 else { return }
        var q = loadQueue()
        q.append(s)
        if q.count > 300 { q.removeFirst(q.count - 300) }
        saveQueue(q)
    }

    // MARK: - Gönderim

    private func send(includeOpen: Bool, done: (() -> Void)? = nil) {
        guard !sending else { done?(); return }
        let queue = loadQueue()
        var body: [String: Any] = Telemetry.deviceInfo()
        body["k"] = Telemetry.appKey
        body["oturumlar"] = queue.map { ["b": $0.b, "s": $0.s, "live": $0.live, "vod": $0.vod, "ser": $0.ser] }
        if includeOpen, let c = current { body["acik"] = c.b }
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { done?(); return }

        var req = URLRequest(url: Telemetry.endpoint, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        sending = true
        let sentCount = queue.count
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            let ok = (resp as? HTTPURLResponse)?.statusCode == 200
            Task { @MainActor in
                self.sending = false
                if ok && sentCount > 0 {
                    // Gönderim sırasında eklenenleri koru
                    var q = self.loadQueue()
                    q.removeFirst(min(sentCount, q.count))
                    self.saveQueue(q)
                }
                done?()
            }
        }.resume()
    }

    private func loadQueue() -> [Session] {
        guard let d = UserDefaults.standard.data(forKey: Telemetry.queueKey),
              let q = try? JSONDecoder().decode([Session].self, from: d) else { return [] }
        return q
    }

    private func saveQueue(_ q: [Session]) {
        if let d = try? JSONEncoder().encode(q) { UserDefaults.standard.set(d, forKey: Telemetry.queueKey) }
    }

    // MARK: - Cihaz bilgisi

    static func deviceInfo() -> [String: Any] {
        let d = UIDevice.current
        let info = Bundle.main.infoDictionary ?? [:]
        let name = (UserDefaults.standard.string(forKey: nameKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [String: Any] = [
            "id": deviceId,
            "tur": d.userInterfaceIdiom == .pad ? "ipad" : "iphone",
            "model": modelIdentifier,
            "os": d.systemVersion,
            "surum": info["CFBundleShortVersionString"] as? String ?? "",
            "paket": Bundle.main.bundleIdentifier ?? "",
            "ad": String(name.prefix(40)),
            "dil": Lang.current,
        ]
        // Bildirim izni (panelde "açık / izin kapalı"); henüz bilinmiyorsa gönderilmez
        if UserDefaults.standard.object(forKey: AnnouncementCenter.permissionKey) != nil {
            out["bildirim"] = UserDefaults.standard.bool(forKey: AnnouncementCenter.permissionKey) ? 1 : 0
        }
        return out
    }

    /// "iPhone16,1" gibi; panelde pazarlama adına çevrilir
    static var modelIdentifier: String {
        var u = utsname()
        uname(&u)
        let s = withUnsafeBytes(of: &u.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return s
    }

    /// Rastgele, kalıcı kimlik. Anahtar zincirinde tutulur (uygulama silinip kurulsa da aynı kalır);
    /// kişiyle, Apple kimliğiyle ya da reklam kimliğiyle ilgisi yoktur.
    static var deviceId: String {
        let account = "seyir-device-id"
        if let v = keychainGet(account) { return v }
        if let v = UserDefaults.standard.string(forKey: account) {
            keychainSet(account, v)
            return v
        }
        let v = UUID().uuidString.lowercased()
        keychainSet(account, v)
        UserDefaults.standard.set(v, forKey: account)
        return v
    }

    private static func keychainGet(_ account: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "seyir",
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let s = String(data: data, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    private static func keychainSet(_ account: String, _ value: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "seyir",
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}
