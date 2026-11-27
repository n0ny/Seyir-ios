import SwiftUI

/// İlk açılış: liste yokken.
@MainActor
struct WelcomeView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.theme) private var theme
    @State private var showAdd = false
    @State private var demoLoading = false
    @State private var demoError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                LanguageButton()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            Spacer()

            EyeLogo(size: 150)
                .padding(.bottom, 28)

            Text("Seyir IPTV")
                .font(.system(size: 38, weight: .heavy, design: .rounded))
                .foregroundStyle(theme.text)

            Text(loc("Kendi listeni ekle, izlemeye başla.", "Add your own list and start watching."))
                .font(.callout)
                .foregroundStyle(theme.textDim)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .padding(.horizontal, 32)

            Spacer()

            VStack(spacing: 12) {
                Button {
                    showAdd = true
                } label: {
                    Label(loc("Liste ekle", "Add list"), systemImage: "plus.circle.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    Task { await addDemo() }
                } label: {
                    HStack(spacing: 8) {
                        if demoLoading { ProgressView().tint(theme.text) }
                        Text(loc("Demo ile dene", "Try the demo"))
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(demoLoading)

                if let demoError {
                    Text(demoError)
                        .font(.footnote)
                        .foregroundStyle(Color.red.opacity(0.9))
                        .multilineTextAlignment(.center)
                }

                Text(loc("Seyir IPTV bir oynatıcıdır; içinde hazır kanal ya da liste yoktur. Liste bilgilerin yalnızca bu cihazda kalır.",
                         "Seyir IPTV is a player; it does not include any channels or lists. Your list details stay on this device."))
                    .font(.caption)
                    .foregroundStyle(theme.textDim)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
        }
        .sheet(isPresented: $showAdd) {
            AddPlaylistView()
                .environmentObject(store)
                .environment(\.theme, theme)
        }
    }

    @MainActor
    private func addDemo() async {
        demoLoading = true
        demoError = nil
        let p = Playlist(name: "Demo", kind: .m3u, server: AppStore.demoURL)
        do {
            let r = try await AppStore.fetch(p)
            store.add(p, channels: r.channels, account: r.account)
        } catch {
            demoError = error.localizedDescription
        }
        demoLoading = false
    }
}
