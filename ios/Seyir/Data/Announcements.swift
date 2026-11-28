import SwiftUI
import UserNotifications
import BackgroundTasks

/// Panelden gönderilen duyuru ya da yeni sürüm haberi
struct Announcement: Identifiable, Equatable {
    let id: String
    let type: String      // "guncelleme" ya da "duyuru"
    let title: String
    let text: String
    let button: String
    let link: String

    var isUpdate: Bool { type == "guncelleme" }
    var lines: [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.hasPrefix("-") || $0.hasPrefix("•") ? String($0.dropFirst()).trimmingCharacters(in: .whitespaces) : $0 }
            .filter { !$0.isEmpty }
    }
}

/// Duyurular: açılışta, uygulamaya dönünce ve açıkken 30 dakikada bir duyuru.php'ye sorar;
/// yeni duyuru varsa şık bir kartta gösterir. Kapalıyken iOS fırsat buldukça (arka plan yenileme)
/// sorar ve bildirim olarak gösterir. Sunucuya giden: cihaz kimliği ve uygulama sürümü.
@MainActor
final class AnnouncementCenter: ObservableObject {
    static let shared = AnnouncementCenter()
    nonisolated static let taskId = "com.seyir.iptv.duyuru"

    @Published private(set) var current: Announcement?
    private var lastCheck = Date.distantPast

    nonisolated private static let endpoint = URL(string: "https://barisguresci.com.tr/seyir/duyuru.php")!
    nonisolated private static let seenKey = "duyuru_gorulen"
    nonisolated private static let notifiedKey = "duyuru_bildirilen"

    // MARK: - Kontrol

    func check(force: Bool = false) {
        guard Telemetry.appKeyValue != "", !UserDefaults.standard.bool(forKey: "uiDemo") else { return }
        guard force || Date().timeIntervalSince(lastCheck) > 300 else { return }
        lastCheck = Date()
        Task {
            guard let list = await AnnouncementCenter.fetch() else { return }
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            if status == .authorized || status == .provisional {
                // Üstten inen bildirim (uygulama açıkken de görünür)
                await AnnouncementCenter.notifyNew(list)
                return
            }
            // Bildirim izni yoksa uygulama içi kart
            let seen = Set(UserDefaults.standard.stringArray(forKey: AnnouncementCenter.seenKey) ?? [])
            if current == nil, let next = list.first(where: { !seen.contains($0.id) }) {
                current = next
            }
        }
    }

    /// Kart kapandı. act: ana düğmeye basıldı
    func close(act: Bool) {
        guard let a = current else { return }
        current = nil
        AnnouncementCenter.markSeen(a.id)
        if act, let u = URL(string: a.link), !a.link.isEmpty {
            UIApplication.shared.open(u)
        }
    }

    // MARK: - Sunucu

    nonisolated static func fetch() async -> [Announcement]? {
        let key = await Telemetry.appKeyValue
        guard !key.isEmpty else { return nil }
        var c = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        c.queryItems = [
            URLQueryItem(name: "k", value: key),
            URLQueryItem(name: "p", value: "ios"),
            URLQueryItem(name: "id", value: await Telemetry.deviceId),
            URLQueryItem(name: "v", value: version),
            URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970))),
        ]
        guard let url = c.url,
              let result = try? await URLSession.shared.data(from: url),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any],
              let arr = obj["duyurular"] as? [[String: Any]] else { return nil }
        return arr.compactMap { d in
            guard let id = d["id"] as? String, !id.isEmpty else { return nil }
            return Announcement(id: id, type: d["tur"] as? String ?? "duyuru", title: d["baslik"] as? String ?? "",
                                text: d["metin"] as? String ?? "", button: d["buton"] as? String ?? "",
                                link: d["link"] as? String ?? "")
        }
    }

    static func markSeen(_ id: String) {
        var seen = UserDefaults.standard.stringArray(forKey: seenKey) ?? []
        guard !seen.contains(id) else { return }
        seen.append(id)
        UserDefaults.standard.set(Array(seen.suffix(200)), forKey: seenKey)
        let key = Telemetry.appKeyValue
        guard !key.isEmpty else { return }
        var req = URLRequest(url: endpoint, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["k": key, "id": Telemetry.deviceId, "gordu": id])
        URLSession.shared.dataTask(with: req).resume()
    }

    // MARK: - Bildirim izni ve arka plan

    /// Bildirim iznini bir kez sor (ilk duyuru gelmeden önce; liste eklendikten sonra)
    static func askPermissionOnce() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "duyuru_izin_soruldu"), !d.bool(forKey: "uiDemo") else { return }
        d.set(true, forKey: "duyuru_izin_soruldu")
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Arka plan yenilemeyi kaydet (AppDelegate'te, açılışta bir kez)
    nonisolated static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: nil) { task in
            guard let t = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            scheduleBackgroundCheck()
            let work = Task {
                await notifyNew()
                t.setTaskCompleted(success: true)
            }
            t.expirationHandler = { work.cancel() }
        }
    }

    /// Uygulama arka plana geçince bir sonraki kontrolü iste (iOS uygun gördüğü zaman çalıştırır)
    nonisolated static func scheduleBackgroundCheck() {
        let r = BGAppRefreshTaskRequest(identifier: taskId)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 3 * 3600)
        try? BGTaskScheduler.shared.submit(r)
    }

    /// Yeni duyuruları üstten inen bildirim olarak göster (her duyuru bir kez)
    nonisolated static func notifyNew(_ given: [Announcement]? = nil) async {
        let fetched: [Announcement]?
        if let given { fetched = given } else { fetched = await fetch() }
        guard let list = fetched, !list.isEmpty else { return }
        let d = UserDefaults.standard
        let seen = Set(d.stringArray(forKey: seenKey) ?? [])
        var notified = d.stringArray(forKey: notifiedKey) ?? []
        for a in list.reversed() where !seen.contains(a.id) && !notified.contains(a.id) {
            let c = UNMutableNotificationContent()
            c.title = a.title
            c.body = a.lines.isEmpty
                ? (a.isUpdate ? loc("Yeni sürüm hazır", "A new version is ready") : "")
                : a.lines.prefix(4).map { "• " + $0 }.joined(separator: "\n")
            c.sound = .default
            c.userInfo = ["duyuru": a.id, "link": a.link, "tur": a.type]
            let req = UNNotificationRequest(identifier: "duyuru-" + a.id, content: c, trigger: nil)
            do {
                try await UNUserNotificationCenter.current().add(req)
                notified.append(a.id)
                await markSeen(a.id) // panelde "gördü" sayılsın
            } catch {}
        }
        d.set(Array(notified.suffix(200)), forKey: notifiedKey)
    }
}

// MARK: - Kart

/// Panelden gelen duyuru / yeni sürüm kartı (ekranın ortasında, arkası karartılmış)
struct AnnouncementOverlay: View {
    @ObservedObject var center = AnnouncementCenter.shared
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            if let a = center.current {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .transition(.opacity)
                card(a)
                    .padding(22)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: center.current)
    }

    private func card(_ a: Announcement) -> some View {
        let primary = !a.button.isEmpty ? a.button : (!a.link.isEmpty ? loc("Aç", "Open") : loc("Tamam", "OK"))
        let showLater = !a.link.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    EyeLogo(size: 54)
                    VStack(alignment: .leading, spacing: 5) {
                        (Text("Seyir ").foregroundColor(theme.text) + Text("IPTV").foregroundColor(theme.accent))
                            .font(.title3.weight(.heavy))
                        Text(a.isUpdate ? loc("YENİ SÜRÜM", "NEW VERSION") : loc("DUYURU", "NEWS"))
                            .font(.caption2.weight(.heavy))
                            .tracking(1)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(theme.accentGradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
                Text(a.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.top, 26)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [theme.accent.opacity(0.30), theme.surface], startPoint: .top, endPoint: .bottom)
            )

            if !a.lines.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(a.lines.prefix(12).enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .top, spacing: 12) {
                                Circle().fill(theme.accent).frame(width: 7, height: 7).padding(.top, 7)
                                Text(line)
                                    .font(.subheadline)
                                    .foregroundStyle(theme.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 10)
                }
                .frame(maxHeight: 280)
                .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Button(primary) { center.close(act: true) }
                    .buttonStyle(PrimaryButtonStyle())
                if showLater {
                    Button(loc("Sonra", "Later")) { center.close(act: false) }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: 460)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(theme.textDim.opacity(0.25), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 30, y: 12)
    }
}
