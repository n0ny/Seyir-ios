import SwiftUI
import AVFoundation

@main
struct SeyirApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var store = AppStore()

    init() {
        // Sessiz anahtarı açıkken de ses gelsin
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        // Kanal logoları için önbellek
        URLCache.shared = URLCache(memoryCapacity: 40 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024, directory: nil)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(store)
        }
    }
}

@MainActor
struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let theme = settings.theme
        ZStack {
            theme.background.ignoresSafeArea()
            if store.playlists.isEmpty {
                WelcomeView()
            } else {
                MainTabs()
            }
        }
        .environment(\.theme, theme)
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .tint(theme.accent)
        // Dil ya da tema değişince bütün metinler yeniden çizilsin
        .id(settings.lang + "|" + theme.id)
    }
}

@MainActor
struct MainTabs: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.theme) private var theme

    var body: some View {
        TabView(selection: $settings.tab) {
            LiveView()
                .tabItem { Label(loc("Canlı", "Live"), systemImage: "dot.radiowaves.left.and.right") }
                .tag(0)
            SettingsView()
                .tabItem { Label(loc("Ayarlar", "Settings"), systemImage: "gearshape") }
                .tag(1)
        }
    }
}
