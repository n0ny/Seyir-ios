import SwiftUI

@MainActor
struct AddPlaylistView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        AddPlaylistForm(busy: $busy) { dismiss() }
                        ListPrivacyNote()
                    }
                    .padding(20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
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
}

struct ListPrivacyNote: View {
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.fill").font(.subheadline).foregroundStyle(theme.accent)
            Text(loc("Liste adresin, kullanıcı adın ve şifren yalnızca bu cihazda saklanır. Seyir IPTV bunları hiçbir sunucuya göndermez.",
                     "Your list address, username and password are stored only on this device. Seyir IPTV never sends them to any server."))
                .font(.footnote)
                .foregroundStyle(theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Liste bilgileri: giriş ekranındaki kartta ve "Liste ekle" sayfasında aynı form
@MainActor
struct AddPlaylistForm: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.theme) private var theme
    @Binding var busy: Bool
    /// Kartın içinde alanların zemini sayfa rengidir
    var inCard = false
    let onDone: () -> Void

    enum Source { case xtream, link, file }

    @State private var kind: Source = .xtream
    @State private var file: FilePick.PickedList?
    @State private var name = ""
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var m3uURL = ""
    @State private var showPassword = false
    @State private var error: String?

    private var fieldColor: Color { inCard ? theme.bgTop : theme.surface }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("", selection: $kind) {
                Text("Xtream Codes").tag(Source.xtream)
                Text(loc("M3U bağlantısı", "M3U link")).tag(Source.link)
                Text(loc("Dosya", "File")).tag(Source.file)
            }
            .pickerStyle(.segmented)

            field(loc("Liste adı (isteğe bağlı)", "List name (optional)"), text: $name, icon: "tag")

            if kind == .xtream {
                field(loc("Sunucu adresi", "Server address"), text: $server, icon: "server.rack",
                      placeholder: "http://alanadi.com:8080", keyboard: .URL)
                field(loc("Kullanıcı adı", "Username"), text: $username, icon: "person")
                passwordField
            } else if kind == .file {
                filePicker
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
                    if busy { ProgressView().tint(theme.onAccent) }
                    if kind == .file {
                        Text(busy ? loc("Ekleniyor…", "Adding…") : loc("Listeyi ekle", "Add list"))
                    } else {
                        Text(busy ? loc("Bağlanıyor…", "Connecting…") : loc("Bağlan", "Connect"))
                    }
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(busy || !canConnect)
            .opacity(canConnect ? 1 : 0.5)
        }
    }

    private var canConnect: Bool {
        switch kind {
        case .xtream:
            if XtreamAPI.parseFullLink(server) != nil { return true }
            return !server.trimmed.isEmpty && !username.trimmed.isEmpty && !password.trimmed.isEmpty
        case .link:
            return !m3uURL.trimmed.isEmpty
        case .file:
            return file != nil
        }
    }

    private var filePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(loc("Liste dosyası", "List file"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textDim)
            Button {
                FilePick.openList { f in
                    guard let f else { return }
                    file = f
                    error = nil
                }
            } label: {
                HStack {
                    Image(systemName: file == nil ? "folder" : "doc.text")
                        .foregroundStyle(theme.accent)
                        .frame(width: 22)
                    if let f = file {
                        Text(f.name).foregroundStyle(theme.text).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: Int64(f.data.count), countStyle: .file))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(theme.textDim)
                    } else {
                        Text(loc("Dosya seç", "Choose file")).foregroundStyle(theme.text)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(theme.textDim)
                    }
                }
                .padding(14)
                .background(fieldColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            Text(loc("Telefonundaki ya da iCloud'daki .m3u, .m3u8 veya .txt dosyasını seç. Dosyanın bir kopyası uygulamada saklanır.",
                     "Choose an .m3u, .m3u8 or .txt file on your phone or in iCloud. The app keeps its own copy of the file."))
                .font(.caption)
                .foregroundStyle(theme.textDim)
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
            .background(fieldColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
            .background(fieldColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    @MainActor
    private func addFile() async {
        guard let f = file else { return }
        let base = (f.name as NSString).deletingPathExtension.trimmed
        let p = Playlist(name: name.trimmed.isEmpty ? (base.isEmpty ? "M3U" : base) : name.trimmed,
                         kind: .m3u, server: Playlist.fileScheme + f.name)
        do {
            let data = f.data
            let lib = try await Task.detached(priority: .userInitiated) { try AppStore.readList(data) }.value
            try Disk.saveData(data, to: p.fileCopyName)
            store.add(p, library: lib, account: nil)
            onDone()
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    private func connect() async {
        error = nil
        busy = true
        defer { busy = false }

        if kind == .file {
            await addFile()
            return
        }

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
        case .link, .file:
            var link = m3uURL.trimmed
            if !link.lowercased().hasPrefix("http://") && !link.lowercased().hasPrefix("https://") {
                link = "http://" + link
            }
            let host = URL(string: link)?.host ?? "M3U"
            p = Playlist(name: name.trimmed.isEmpty ? host : name.trimmed, kind: .m3u, server: link)
        }

        do {
            let r = try await AppStore.fetchNew(p)
            store.add(r.playlist, library: r.library, account: r.account)
            onDone()
        } catch {
            self.error = Errors.describe(error)
        }
    }
}
