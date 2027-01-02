import SwiftUI

enum PosterSize: String, CaseIterable, Identifiable {
    case large, medium, small
    var id: String { rawValue }

    var label: String {
        switch self {
        case .large: return loc("Büyük", "Large")
        case .medium: return loc("Orta", "Medium")
        case .small: return loc("Küçük", "Small")
        }
    }

    /// Bir afişin en az genişliği ve aradaki boşluk
    func grid(pad: Bool) -> (width: CGFloat, spacing: CGFloat) {
        switch self {
        case .large: return pad ? (160, 18) : (104, 12)
        case .medium: return pad ? (124, 16) : (74, 10)
        case .small: return pad ? (98, 12) : (58, 8)
        }
    }
}

enum StartPage: String, CaseIterable, Identifiable {
    case home, live, favorites
    var id: String { rawValue }
    /// MainTabs'teki sekme numarası
    var tab: Int {
        switch self {
        case .home: return 5
        case .live: return 0
        case .favorites: return 4
        }
    }

    var label: String {
        switch self {
        case .home: return loc("Ana sayfa", "Home")
        case .live: return loc("Canlı", "Live")
        case .favorites: return loc("Favoriler", "Favorites")
        }
    }
}

/// Görünüm ve dil ayarları (cihazda, UserDefaults).
final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    /// "system", "tr" ya da "en"
    @Published var language: String {
        didSet {
            defaults.set(language, forKey: "language")
            Lang.current = lang
        }
    }

    @Published var themeId: String {
        didSet { defaults.set(themeId, forKey: "theme") }
    }

    /// Uygulama açılınca son izlenen kanal kendiliğinden açılsın.
    @Published var resumeOnLaunch: Bool {
        didSet { defaults.set(resumeOnLaunch, forKey: "resume_on_launch") }
    }

    // MARK: Oynatıcı

    /// Oynatıcı açılırken ses güçlendirici kademesi (0 kapalı, 1–3). Varsayılan 1.
    @Published var boostDefault: Int {
        didSet { defaults.set(boostDefault, forKey: "boost_default") }
    }
    /// Arabellek (ms): 1000 hızlı, 1500 normal, 3000 kararlı, 5000 çok kararlı
    @Published var bufferMs: Int {
        didSet { defaults.set(bufferMs, forKey: "buffer_ms") }
    }
    /// Xtream canlı yayın biçimi: "ts" ya da "m3u8"
    @Published var liveFormat: String {
        didSet { defaults.set(liveFormat, forKey: "live_format") }
    }
    /// Tercih edilen ses dili: "" (yayının varsayılanı), "tr", "en"
    @Published var audioLang: String {
        didSet { defaults.set(audioLang, forKey: "audio_lang") }
    }
    /// Uygulamadan çıkınca ses devam etsin
    @Published var bgAudio: Bool {
        didSet { defaults.set(bgAudio, forKey: "bg_audio") }
    }
    /// Bölüm bitince sonrakini kendiliğinden başlat
    @Published var autoNext: Bool {
        didSet { defaults.set(autoNext, forKey: "auto_next") }
    }

    /// Film ve dizi sayfasında TMDB bilgisi (oyuncular, fragman, geniş görsel)
    @Published var richInfo: Bool {
        didSet { defaults.set(richInfo, forKey: "rich_info") }
    }
    /// Filmler ve Diziler'de afişlerin büyüklüğü
    @Published var posterSize: PosterSize {
        didSet { defaults.set(posterSize.rawValue, forKey: "poster_size") }
    }
    /// Uygulama açılınca ilk görünen sayfa
    @Published var startPage: StartPage {
        didSet { defaults.set(startPage.rawValue, forKey: "start_page") }
    }

    // MARK: Yayın akışı

    @Published var epgEnabled: Bool {
        didSet { defaults.set(epgEnabled, forKey: "epg_enabled") }
    }
    /// Saat farkı (−12…+12)
    @Published var epgShift: Int {
        didSet { defaults.set(epgShift, forKey: "epg_shift") }
    }
    /// Canlı listede yalnız yayın akışı olan kanallar
    @Published var onlyWithEPG: Bool {
        didSet { defaults.set(onlyWithEPG, forKey: "only_with_epg") }
    }

    /// Alt menüde seçili sekme (dil/tema değişince ekran yeniden kurulsa da korunur).
    @Published var tab: Int = 0
    /// Ayarlar sayfası açık mı (sekmelerin üstünde açılır)
    @Published var settingsOpen = false
    /// Ana sayfadaki "Tümü"nden gelen istek: o sekme bu süzgeçle açılır
    @Published var liveRequest: ChannelFilter?
    @Published var movieRequest: LibraryFilter?
    @Published var seriesRequest: LibraryFilter?

    init() {
        let lang = UserDefaults.standard.string(forKey: "language") ?? "system"
        language = lang
        themeId = AppSettings.savedTheme()
        resumeOnLaunch = AppSettings.flag("resume_on_launch", default: true)
        let d = UserDefaults.standard
        boostDefault = (d.object(forKey: "boost_default") as? Int) ?? 1
        bufferMs = (d.object(forKey: "buffer_ms") as? Int) ?? 1500
        liveFormat = d.string(forKey: "live_format") ?? "ts"
        audioLang = d.string(forKey: "audio_lang") ?? ""
        autoNext = AppSettings.flag("auto_next", default: true)
        bgAudio = AppSettings.flag("bg_audio", default: true)
        epgEnabled = AppSettings.flag("epg_enabled", default: true)
        epgShift = d.integer(forKey: "epg_shift")
        onlyWithEPG = d.bool(forKey: "only_with_epg")
        richInfo = AppSettings.flag("rich_info", default: true)
        posterSize = PosterSize(rawValue: d.string(forKey: "poster_size") ?? "") ?? .large
        startPage = StartPage(rawValue: d.string(forKey: "start_page") ?? "") ?? .home
        Lang.current = (lang == "system") ? Lang.device : lang
        // Son kanal açılacaksa Canlı'dan başlanır; oynatıcı kapanınca seçilen sayfaya geçilir
        if !resumeOnLaunch { tab = startPage.tab }
    }

    var lang: String { language == "system" ? Lang.device : language }

    /// Yeni kurulum Gün ışığı ile başlar; temaya hiç dokunmamış eski kullanıcıda Gece kalır
    private static func savedTheme() -> String {
        let d = UserDefaults.standard
        if let t = d.string(forKey: "theme") { return t }
        let t = d.string(forKey: "active_playlist") == nil ? AppTheme.defaultId : "gece"
        d.set(t, forKey: "theme")
        return t
    }

    /// Yedekten geri yükledikten sonra ayarları yeniden oku
    func reloadFromDefaults() {
        let d = UserDefaults.standard
        language = d.string(forKey: "language") ?? "system"
        themeId = AppSettings.savedTheme()
        resumeOnLaunch = AppSettings.flag("resume_on_launch", default: true)
        boostDefault = (d.object(forKey: "boost_default") as? Int) ?? 1
        bufferMs = (d.object(forKey: "buffer_ms") as? Int) ?? 1500
        liveFormat = d.string(forKey: "live_format") ?? "ts"
        audioLang = d.string(forKey: "audio_lang") ?? ""
        autoNext = AppSettings.flag("auto_next", default: true)
        bgAudio = AppSettings.flag("bg_audio", default: true)
        epgEnabled = AppSettings.flag("epg_enabled", default: true)
        epgShift = d.integer(forKey: "epg_shift")
        onlyWithEPG = d.bool(forKey: "only_with_epg")
        richInfo = AppSettings.flag("rich_info", default: true)
        posterSize = PosterSize(rawValue: d.string(forKey: "poster_size") ?? "") ?? .large
        startPage = StartPage(rawValue: d.string(forKey: "start_page") ?? "") ?? .home
    }

    /// Kayıtlı açık/kapalı ayar (yoksa varsayılan). Açılış parametresi "YES/NO" metni de doğru okunur.
    static func flag(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) == nil ? value : UserDefaults.standard.bool(forKey: key)
    }

    var theme: AppTheme { AppTheme.byId(themeId) }
}
