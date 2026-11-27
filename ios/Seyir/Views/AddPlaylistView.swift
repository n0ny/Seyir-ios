import SwiftUI

@MainActor
struct AddPlaylistView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var kind: PlaylistKind = .xtream
    @State private var name = ""
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var m3uURL = ""
    @State private var showPassword = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Picker("", selection: $kind) {
                            Text("Xtream Codes").tag(PlaylistKind.xtream)
                            Text(loc("M3U bağlantısı", "M3U link")).tag(PlaylistKind.m3u)
                        }
                        .pickerStyle(.segmented)

                        field(loc("Liste adı (isteğe bağlı)", "List name (optional)"), text: $name, icon: "tag")

                        if kind == .xtream {
                            field(loc("Sunucu adresi", "Server address"), text: $server, icon: "server.rack",
                                  placeholder: "http://alanadi.com:8080", keyboard: .URL)
                            field(loc("Kullanıcı adı", "Username"), text: $username, icon: "person")
                            passwordField
                        } else {
                            field(loc("Liste bağlantısı", "List link"), text: $m3uURL, icon: "link",
                                  placeholder: "http://…/get.php?…&type=m3u_plus", keyboard: .URL)
                        }

                        if let error {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(Color.red.opacity(0.9))
                        }

                        Button {
                            Task { await connect() }
                        } label: {
                            HStack(spacing: 8) {
                                if busy { ProgressView().tint(.white) }
                                Text(busy ? loc("Bağlanıyor…", "Connecting…") : loc("Bağlan", "Connect"))
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(busy || !canConnect)
                        .opacity(canConnect ? 1 : 0.5)

                        Label(loc("Liste adresi, kullanıcı adı ve şifre yalnızca bu cihazda saklanır; hiçbir yere gönderilmez.",
                                  "The list address, username and password are stored only on this device and are never sent anywhere."),
                              systemImage: "lock.shield")
                            .font(.caption)
                            .foregroundStyle(theme.textDim)
                    }
                    .padding(20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(loc("Liste ekle", "Add list"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("Vazgeç", "Cancel")) { dismiss() }
                }
            }
            .themedBars(theme)
        }
        .interactiveDismissDisabled(busy)
    }

    private var canConnect: Bool {
        switch kind {
        case .xtream:
            if XtreamAPI.parseFullLink(server) != nil { return true }
            return !server.trimmed.isEmpty && !username.trimmed.isEmpty && !password.trimmed.isEmpty
        case .m3u:
            return !m3uURL.trimmed.isEmpty
        }
    }

    private var passwordField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(loc("Şifre", "Password"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textDim)
            HStack {
                Image(systemName: "key")
                    .foregroundStyle(theme.accent)
                    .frame(width: 22)
                Group {
                    if showPassword {
                        TextField("", text: $password)
                    } else {
                        SecureField("", text: $password)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(theme.text)
                Button {
                    showPassword.toggle()
                } label: {
                    Image(systemName: showPassword ? "eye.slash" : "eye")
                        .foregroundStyle(theme.textDim)
                }
                .accessibilityLabel(loc("Şifreyi göster", "Show password"))
            }
            .padding(14)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func field(_ title: String, text: Binding<String>, icon: String,
                       placeholder: String = "", keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textDim)
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(theme.accent)
                    .frame(width: 22)
                TextField(placeholder, text: text)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(theme.text)
            }
            .padding(14)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    @MainActor
    private func connect() async {
        error = nil
        busy = true
        defer { busy = false }

        let p: Playlist
        switch kind {
        case .xtream:
            var s = server, u = username, pw = password
            if let full = XtreamAPI.parseFullLink(server) {
                s = full.server; u = full.user; pw = full.pass
            }
            let host = URL(string: XtreamAPI.normalize(s))?.host ?? "Xtream"
            p = Playlist(name: name.trimmed.isEmpty ? host : name.trimmed,
                         kind: .xtream,
                         server: XtreamAPI.normalize(s),
                         username: u.trimmed,
                         password: pw.trimmed)
        case .m3u:
            var link = m3uURL.trimmed
            if !link.lowercased().hasPrefix("http://") && !link.lowercased().hasPrefix("https://") {
                link = "http://" + link
            }
            let host = URL(string: link)?.host ?? "M3U"
            p = Playlist(name: name.trimmed.isEmpty ? host : name.trimmed, kind: .m3u, server: link)
        }

        do {
            let r = try await AppStore.fetch(p)
            store.add(p, channels: r.channels, account: r.account)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
