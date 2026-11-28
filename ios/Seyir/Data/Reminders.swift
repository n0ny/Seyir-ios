import Foundation
import UIKit
import UserNotifications

/// Program hatırlatıcısı: başlamadan 5 dakika önce yerel bildirim.
struct Reminder: Codable, Identifiable, Hashable {
    var id: String
    var playlistId: String
    var channelKey: String
    var channelName: String
    var title: String
    var start: Double
}

@MainActor
final class ReminderStore: ObservableObject {
    static let shared = ReminderStore()

    @Published private(set) var items: [Reminder] = []

    private let key = "reminders"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([Reminder].self, from: data) {
            items = list
        }
        prune()
    }

    static func makeId(playlistId: String, channelKey: String, start: Double) -> String {
        "\(playlistId)|\(channelKey)|\(Int(start))"
    }

    func has(playlistId: String?, channel: Channel, program: EPGProgram) -> Bool {
        guard let pid = playlistId else { return false }
        let id = ReminderStore.makeId(playlistId: pid, channelKey: channel.key, start: program.start)
        return items.contains { $0.id == id }
    }

    /// Ekler ya da kaldırır. Hata/uyarı metni döner (izin verilmediyse).
    func toggle(playlistId: String?, channel: Channel, program: EPGProgram) async -> String? {
        guard let pid = playlistId else { return nil }
        let id = ReminderStore.makeId(playlistId: pid, channelKey: channel.key, start: program.start)
        if let existing = items.first(where: { $0.id == id }) {
            remove(existing)
            return loc("Hatırlatıcı kaldırıldı.", "Reminder removed.")
        }
        guard program.start > Date().timeIntervalSince1970 else {
            return loc("Bu program başladı.", "This program has already started.")
        }
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else {
            return loc("Bildirim izni kapalı. Ayarlar > Bildirimler > Seyir IPTV'den açabilirsin.",
                       "Notifications are off. Turn them on in Settings > Notifications > Seyir IPTV.")
        }
        let r = Reminder(id: id, playlistId: pid, channelKey: channel.key, channelName: channel.name,
                         title: program.title, start: program.start)
        let content = UNMutableNotificationContent()
        content.title = program.title
        let minutes = max(0, Int((program.start - Date().timeIntervalSince1970) / 60))
        content.body = minutes <= 5
            ? loc("\(channel.name) kanalında başlıyor. İzlemek için dokun.", "Starting on \(channel.name). Tap to watch.")
            : loc("5 dakika sonra \(channel.name) kanalında başlıyor. İzlemek için dokun.", "Starts in 5 minutes on \(channel.name). Tap to watch.")
        content.sound = .default
        content.userInfo = ["channelKey": channel.key, "playlistId": pid]
        let fireIn = max(program.start - 300 - Date().timeIntervalSince1970, 3)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: fireIn, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        } catch {
            return error.localizedDescription
        }
        items.append(r)
        items.sort { $0.start < $1.start }
        save()
        return loc("Hatırlatıcı kuruldu: başlamadan 5 dakika önce bildirim gelecek.",
                   "Reminder set: you'll be notified 5 minutes before it starts.")
    }

    func remove(_ r: Reminder) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [r.id])
        items.removeAll { $0.id == r.id }
        save()
    }

    func prune() {
        let now = Date().timeIntervalSince1970
        let before = items.count
        items.removeAll { $0.start < now - 600 }
        if items.count != before { save() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// Bildirime dokununca açılacak kanal
final class NotificationRouter: ObservableObject {
    static let shared = NotificationRouter()
    @Published var openChannel: (playlistId: String, channelKey: String)?
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Duyurular: iOS fırsat buldukça arka planda kontrol eder
        AnnouncementCenter.registerBackgroundTask()
        return true
    }

    // Uygulama açıkken de bildirim görünsün
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if info["duyuru"] != nil, let link = info["link"] as? String, let url = URL(string: link), !link.isEmpty {
            // Duyuru bildirimine dokunuldu: bağlantı varsa aç
            DispatchQueue.main.async { UIApplication.shared.open(url) }
        }
        if let key = info["channelKey"] as? String, let pid = info["playlistId"] as? String {
            DispatchQueue.main.async {
                NotificationRouter.shared.openChannel = (pid, key)
            }
        }
        completionHandler()
    }
}
