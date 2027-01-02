import SwiftUI
import UniformTypeIdentifiers

/// Yedek dosyası: listeler (adres, kullanıcı adı, şifre dahil), favoriler, kaldığın yerler, kilitler, şifre özeti ve ayarlar.
struct BackupFile: Codable {
    var app = "Seyir IPTV"
    var version = 1
    var created: Double
    var playlists: [Playlist]
    var activeId: String?
    var states: [String: PlaylistState]
    var settings: [String: String]
}

enum Backup {
    /// Yedeğe giren ayar anahtarları (PIN özeti dahil: geri yüklenince kilitler korunsun)
    static let settingKeys = ["theme", "language", "boost_default", "buffer_ms", "live_format", "audio_lang",
                              "auto_next", "bg_audio", "epg_enabled", "epg_shift", "only_with_epg",
                              "resume_on_launch", "aspect_mode", "sort_movies", "sort_series", "poster_size", "start_page", "rich_info",
                              SubtitleLook.sizeKey, SubtitleLook.colorKey, SubtitleLook.backgroundKey, "hide_locked", "pin_ask", "pin_hash", "pin_salt"]

    static func make() -> Data? {
        let playlists = Disk.load([Playlist].self, from: "playlists.json") ?? []
        var states: [String: PlaylistState] = [:]
        for p in playlists {
            if let st = Disk.load(PlaylistState.self, from: "state-\(p.id).json") { states[p.id] = st }
        }
        var settings: [String: String] = [:]
        let d = UserDefaults.standard
        for k in settingKeys {
            if let v = d.object(forKey: k) { settings[k] = "\(v)" }
        }
        let file = BackupFile(created: Date().timeIntervalSince1970, playlists: playlists,
                              activeId: d.string(forKey: "active_playlist"), states: states, settings: settings)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(file)
    }

    /// Yedeği yazar; başarılıysa liste sayısını döner.
    static func restore(_ data: Data) throws -> Int {
        guard let file = try? JSONDecoder().decode(BackupFile.self, from: data), file.app == "Seyir IPTV" else {
            throw BackupError.invalid
        }
        Disk.save(file.playlists, to: "playlists.json")
        for (id, st) in file.states { Disk.save(st, to: "state-\(id).json") }
        let d = UserDefaults.standard
        if let a = file.activeId { d.set(a, forKey: "active_playlist") }
        let ints: Set<String> = ["boost_default", "buffer_ms", "epg_shift"]
        let bools: Set<String> = ["auto_next", "bg_audio", "epg_enabled", "only_with_epg", "resume_on_launch", "hide_locked", "rich_info"]
        for (k, v) in file.settings where settingKeys.contains(k) {
            if ints.contains(k) { d.set(Int(v) ?? 0, forKey: k) }
            else if bools.contains(k) { d.set(v == "1" || v.lowercased() == "true", forKey: k) }
            else { d.set(v, forKey: k) }
        }
        return file.playlists.count
    }

    static var fileName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "Seyir-yedek-\(f.string(from: Date()))"
    }
}

enum BackupError: LocalizedError {
    case invalid
    var errorDescription: String? {
        loc("Bu dosya bir Seyir IPTV yedeği değil ya da bozuk.", "This file is not a Seyir IPTV backup or it is damaged.")
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}


/// Dosya seçici (UIKit, doğrudan sunulur). SwiftUI'nin fileImporter'ı aynı listedeki
/// fileExporter ile çakışıp dosya seçtirmiyordu; sayfa içinde sunmak da sonraki pencereleri engelliyordu.
enum FilePick {
    private static var current: Handler?

    static func open(types: [UTType], completion: @escaping (URL?) -> Void) {
        guard let top = topController() else { completion(nil); return }
        let c = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        c.allowsMultipleSelection = false
        let h = Handler { url in
            current = nil
            completion(url)
        }
        current = h
        c.delegate = h
        top.present(c, animated: true)
    }

    struct PickedList {
        let name: String
        let data: Data
    }

    /// Liste dosyası (.m3u, .m3u8, .txt) seçtirir. Seçilen dosya okunamazsa nil döner.
    static func openList(_ completion: @escaping (PickedList?) -> Void) {
#if DEBUG
        // Deneme: -uiFile /yol/liste.m3u
        if let path = UserDefaults.standard.string(forKey: "uiFile"), let d = FileManager.default.contents(atPath: path) {
            completion(PickedList(name: (path as NSString).lastPathComponent, data: d))
            return
        }
#endif
        var types: [UTType] = [.m3uPlaylist, .plainText, .text, .data]
        if let m3u8 = UTType(filenameExtension: "m3u8") { types.insert(m3u8, at: 1) }
        open(types: types) { url in
            guard let url else { completion(nil); return }
            let ok = url.startAccessingSecurityScopedResource()
            let data = try? Data(contentsOf: url)
            if ok { url.stopAccessingSecurityScopedResource() }
            completion(data.map { PickedList(name: url.lastPathComponent, data: $0) })
        }
    }

    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var vc = window?.rootViewController
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }

    private final class Handler: NSObject, UIDocumentPickerDelegate {
        let done: (URL?) -> Void
        init(_ done: @escaping (URL?) -> Void) { self.done = done }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            done(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            done(nil)
        }
    }
}
