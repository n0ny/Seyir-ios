import SwiftUI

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

    /// Alt menüde seçili sekme (dil/tema değişince ekran yeniden kurulsa da korunur).
    @Published var tab: Int = 0

    init() {
        let lang = UserDefaults.standard.string(forKey: "language") ?? "system"
        language = lang
        themeId = UserDefaults.standard.string(forKey: "theme") ?? AppTheme.all[0].id
        resumeOnLaunch = (UserDefaults.standard.object(forKey: "resume_on_launch") as? Bool) ?? true
        Lang.current = (lang == "system") ? Lang.device : lang
    }

    var lang: String { language == "system" ? Lang.device : language }

    var theme: AppTheme { AppTheme.byId(themeId) }
}
