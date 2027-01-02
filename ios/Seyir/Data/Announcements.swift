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
    /// Bildirim izni yok: "Bildirimlere izin ver" kartı (24 saatte bir, en çok 5 kez)
    @Published var askPermission = false
    /// Açık oynatıcı sayısı: oynatıcı açıkken izin kartı beklesin (arkada kalıp sayılmasın)
    @Published var playerOpen = 0
    private var askedThisLaunch = false
    private var lastCheck = Date.distantPast
    nonisolated static let permissionKey = "bildirim_izin"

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
    /// İzin durumunu kaydet (panele giden raporda kullanılır); izin yoksa kartı göster
    func checkPermission() async {
        guard !UserDefaults.standard.bool(forKey: "uiDemo") else { return }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        let ok = status == .authorized || status == .provisional || status == .ephemeral
        UserDefaults.standard.set(ok, forKey: AnnouncementCenter.permissionKey)
        // İzin yoksa 24 saatte en çok bir kez, toplam 5 kez; sonra bir daha çıkmaz
        guard !ok, !askedThisLaunch else { return }
        askedThisLaunch = true
        let d = UserDefaults.standard
        let count = d.integer(forKey: AnnouncementCenter.cardCountKey)
        let last = d.double(forKey: AnnouncementCenter.cardLastKey)
        guard count < 5, Date().timeIntervalSince1970 - last >= 24 * 60 * 60 else { return }
        // Açılışta oynatıcı açıksa kart onun arkasında bekler; oynatıcı kapanınca görünür.
        // Sayım kart gerçekten ekrana gelince yapılır (cardShown).
        askPermission = true
    }

    nonisolated static let cardCountKey = "izin_kart_say"
    nonisolated static let cardLastKey = "izin_kart_son"

    /// İzin kartı ekrana geldi: 24 saat / 5 kez sayacı
    func cardShown() {
        let d = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        guard now - d.double(forKey: AnnouncementCenter.cardLastKey) >= 24 * 60 * 60 else { return }
        d.set(d.integer(forKey: AnnouncementCenter.cardCountKey) + 1, forKey: AnnouncementCenter.cardCountKey)
        d.set(now, forKey: AnnouncementCenter.cardLastKey)
    }

    /// "İzin ver": ilk kez sorulacaksa iOS penceresi, daha önce reddedildiyse Ayarlar
    func allowNotifications() {
        askPermission = false
        Task {
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            if status == .notDetermined {
                let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
                UserDefaults.standard.set(ok, forKey: AnnouncementCenter.permissionKey)
                if ok { check(force: true) }
            } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                await UIApplication.shared.open(url)
            }
        }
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
                : a.lines.count == 1 ? a.lines[0] : a.lines.prefix(4).map { "• " + $0 }.joined(separator: "\n")
            c.sound = .default
            c.threadIdentifier = "seyir-duyuru"
            c.userInfo = ["duyuru": a.id, "link": a.link, "tur": a.type]
            // Sağda küçük, basılı tutunca büyük görünen lacivert afiş
            if let file = await AnnouncementCenter.bannerFile(a),
               let att = try? UNNotificationAttachment(identifier: "afis", url: file, options: [
                   // Küçük kare önizlemede yazı değil, sağdaki mavi ışıklar görünsün
                   UNNotificationAttachmentOptionsThumbnailClippingRectKey:
                       CGRect(x: 0.72, y: 0.2, width: 0.28, height: 0.56).dictionaryRepresentation
               ]) {
                c.attachments = [att]
            }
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

// MARK: - Bildirim afişi

extension AnnouncementCenter {
    /// Afişi çizip geçici PNG dosyası olarak verir (bildirim eki olarak taşınır)
    nonisolated static func bannerFile(_ a: Announcement) async -> URL? {
        let data: Data? = await MainActor.run {
            let r = ImageRenderer(content: AnnouncementBanner(a: a).environment(\.theme, AppTheme.all[0]))
            r.scale = 2
            return r.uiImage?.pngData()
        }
        guard let data else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("seyir-afis-\(a.id).png")
        do { try data.write(to: url, options: .atomic) } catch { return nil }
        return url
    }
}

/// Lacivert, ışıklı, logolu afiş (2:1)
struct AnnouncementBanner: View {
    let a: Announcement

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(red: 0x0B / 255, green: 0x12 / 255, blue: 0x30 / 255)
            Circle().fill(Color(red: 0x1D / 255, green: 0x3B / 255, blue: 0x9C / 255).opacity(0.55))
                .frame(width: 330, height: 330).offset(x: 380, y: -140)
            Circle().fill(Color(red: 0x2D / 255, green: 0x6C / 255, blue: 0xF6 / 255).opacity(0.37))
                .frame(width: 190, height: 190).offset(x: 360, y: 70)
            Circle().fill(Color(red: 0x7F / 255, green: 0xA6 / 255, blue: 0xFF / 255).opacity(0.22))
                .frame(width: 90, height: 90).offset(x: 330, y: 160)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    EyeLogo(size: 44)
                    (Text("Seyir ").foregroundColor(.white) + Text("IPTV").foregroundColor(Color(red: 0x7F / 255, green: 0xA6 / 255, blue: 1)))
                        .font(.system(size: 22, weight: .heavy))
                }
                Text(a.isUpdate ? loc("YENİ SÜRÜM", "NEW VERSION") : loc("DUYURU", "NEWS"))
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(1.4)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color(red: 0x2D / 255, green: 0x6C / 255, blue: 0xF6 / 255), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(.top, 22)
                Text(a.title)
                    .font(.system(size: 31, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: 330, alignment: .leading)
                    .padding(.top, 10)
                if !a.lines.isEmpty {
                    Text(a.lines.prefix(2).joined(separator: " · "))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color(red: 0xB9 / 255, green: 0xC6 / 255, blue: 0xEA / 255))
                        .lineLimit(1)
                        .frame(maxWidth: 330, alignment: .leading)
                        .padding(.top, 8)
                }
            }
            .padding(.leading, 32)
            .padding(.top, 26)
        }
        .frame(width: 512, height: 256)
        .clipped()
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
            } else if center.askPermission && center.playerOpen == 0 {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .transition(.opacity)
                permissionCard
                    .padding(22)
                    .onAppear { center.cardShown() }
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: center.current)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: center.askPermission)
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    EyeLogo(size: 54)
                    (Text("Seyir ").foregroundColor(theme.text) + Text("IPTV").foregroundColor(theme.accent))
                        .font(.title3.weight(.heavy))
                }
                Text(loc("🔔 Bildirimlere izin ver", "🔔 Allow notifications"))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(theme.text)
            }
            .padding(.horizontal, 24)
            .padding(.top, 26)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [theme.accent.opacity(0.30), theme.surface], startPoint: .top, endPoint: .bottom)
            )
            Text(loc("Yeni sürüm çıktığında ve önemli bir duyuru olduğunda haberin olsun. Reklam yok, yalnızca önemli haberler.",
                     "Find out when a new version is out or there's important news. No ads, only what matters."))
                .font(.subheadline)
                .foregroundStyle(theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .padding(.top, 10)
            HStack(spacing: 10) {
                Button(loc("İzin ver", "Allow")) { center.allowNotifications() }
                    .buttonStyle(PrimaryButtonStyle())
                Button(loc("Sonra", "Later")) { center.askPermission = false }
                    .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: 520)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(theme.textDim.opacity(0.25), lineWidth: 1))
        // Gölge yalnız kartın kendisine; içindeki yazı ve düğmelere değil
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(theme.surface).shadow(color: .black.opacity(0.4), radius: 30, y: 12))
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
                            .foregroundStyle(theme.onAccent)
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
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(theme.textDim.opacity(0.25), lineWidth: 1))
        // Gölge yalnız kartın kendisine; içindeki yazı ve düğmelere değil
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(theme.surface).shadow(color: .black.opacity(0.4), radius: 30, y: 12))
    }
}
