import SwiftUI
import MobileVLCKit

/// VLC görüntüsünün çizildiği yüzey.
struct VLCVideoSurface: UIViewRepresentable {
    let player: VLCMediaPlayer

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        v.clipsToBounds = true
        v.isUserInteractionEnabled = false // dokunuşlar SwiftUI denetimlerine gitsin
        player.drawable = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

@MainActor
struct PlayerScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @EnvironmentObject private var pro: ProStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    @StateObject private var model: PlayerModel
    @State private var showControls = true
    @State private var hideWork: DispatchWorkItem?
    @State private var showTracks = false
    @State private var pinRequest: PinRequest?
    @State private var showPaywall = false
    @State private var scrubbing = false
    @State private var scrubValue: Double = 0

    init(request: PlayRequest) {
        _model = StateObject(wrappedValue: PlayerModel(request: request))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VLCVideoSurface(player: model.player)
                .ignoresSafeArea()

            if model.buffering && model.errorText == nil {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }

            if let err = model.errorText {
                errorView(err)
            }

            if model.finished && model.errorText == nil {
                finishedView
            }

            if showControls {
                controls
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
            if showControls { scheduleHide() }
        }
        .gesture(
            DragGesture(minimumDistance: 40)
                .onEnded { v in
                    let w = v.translation.width
                    let h = v.translation.height
                    if model.isLive && abs(w) > abs(h) * 1.5 && abs(w) > 80 {
                        // Sola kaydır: sonraki kanal, sağa: önceki
                        if w < 0 { model.next() } else { model.previous() }
                        flashControls()
                    } else if h > 140 && abs(h) > abs(w) * 1.5 {
                        close()
                    }
                }
        )
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            model.start()
            if model.isLive, let ch = model.current { store.markWatched(ch) }
            scheduleHide()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            hideWork?.cancel()
            saveProgress()
            model.stop()
        }
        .onChange(of: model.index) { _ in
            if model.isLive {
                if let ch = model.current { store.markWatched(ch) }
            } else {
                saveProgress()
            }
        }
        .onChange(of: Int(model.position) / 5) { _ in
            saveProgress()
        }
        .pinSheet($pinRequest, lock: lock, theme: theme)
        .paywall($showPaywall, pro: pro, theme: theme)
        .sheet(isPresented: $showTracks, onDismiss: { scheduleHide() }) {
            TracksSheet(model: model)
                .environment(\.theme, theme)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Denetimler

    private var controls: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 140)
                Spacer()
                LinearGradient(colors: [.clear, Color.black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 140)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack {
                topBar
                Spacer()
                bottomBar
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            centerButtons
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 12) {
            roundButton("chevron.down", label: loc("Kapat", "Close")) { close() }

            if let ch = model.current {
                ChannelLogo(channel: ch, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ch.name)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(ch.groupTitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                Spacer()
                if model.isLive {
                    let fav = store.isFavorite(ch)
                    roundButton(fav ? "star.fill" : "star",
                                tint: fav ? .yellow : .white,
                                label: fav ? loc("Favorilerden çıkar", "Remove from favorites") : loc("Favorilere ekle", "Add to favorites")) {
                        store.toggleFavorite(ch)
                        scheduleHide()
                    }
                } else if model.hasNext {
                    Button {
                        model.next()
                        scheduleHide()
                    } label: {
                        Label(loc("Sonraki bölüm", "Next episode"), systemImage: "forward.end.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Spacer()
            }
        }
    }

    private var centerButtons: some View {
        HStack(spacing: 44) {
            if model.isLive {
                if model.canSwitch {
                    roundButton("backward.end.fill", size: 54, label: loc("Önceki kanal", "Previous channel")) {
                        model.previous()
                        scheduleHide()
                    }
                }
            } else {
                roundButton("gobackward.10", size: 54, label: loc("10 saniye geri", "Back 10 seconds")) {
                    model.jump(-10)
                    scheduleHide()
                }
            }
            roundButton(model.paused ? "play.fill" : "pause.fill", size: 72, label: model.paused ? loc("Oynat", "Play") : loc("Duraklat", "Pause")) {
                model.togglePause()
                scheduleHide()
            }
            .opacity(model.errorText == nil && !model.finished ? 1 : 0)
            if model.isLive {
                if model.canSwitch {
                    roundButton("forward.end.fill", size: 54, label: loc("Sonraki kanal", "Next channel")) {
                        model.next()
                        scheduleHide()
                    }
                }
            } else {
                roundButton("goforward.10", size: 54, label: loc("10 saniye ileri", "Forward 10 seconds")) {
                    model.jump(10)
                    scheduleHide()
                }
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            if !model.isLive {
                seekBar
            }
            HStack {
                if model.isLive && model.canSwitch {
                    Text("\(model.index + 1) / \(model.list.count)")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                } else if !model.isLive, model.list.count > 1, let ch = model.current {
                    Text(ch.group)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                Spacer()
                if pro.isPro || currentLockKey.map({ store.hasOwnLock($0) }) == true {
                    lockButton
                }
                boostButton
                tracksButton
            }
        }
    }

    private var seekBar: some View {
        let shown = scrubbing ? scrubValue : model.position
        return VStack(spacing: 2) {
            Slider(
                value: Binding(get: { scrubbing ? scrubValue : model.position },
                               set: { scrubValue = $0 }),
                in: 0...max(model.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        hideWork?.cancel()
                        scrubValue = model.position
                        scrubbing = true
                    } else {
                        model.seek(to: scrubValue)
                        scrubbing = false
                        scheduleHide()
                    }
                }
            )
            .tint(theme.accent)
            .disabled(model.duration <= 0)
            HStack {
                Text(formatTime(shown))
                Spacer()
                Text(model.duration > 0 ? "-" + formatTime(max(model.duration - shown, 0)) : "--:--")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.85))
        }
    }

    private var finishedView: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(theme.accent)
            Text(loc("Bitti", "Finished"))
                .font(.headline)
                .foregroundStyle(.white)
            HStack(spacing: 12) {
                Button {
                    model.togglePause()
                } label: {
                    Label(loc("Yeniden izle", "Watch again"), systemImage: "arrow.counterclockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.18), in: Capsule())
                }
                Button {
                    close()
                } label: {
                    Text(loc("Kapat", "Close"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(theme.accentGradient, in: Capsule())
                }
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// Kanal (canlı), film ya da dizinin kendi kilit anahtarı
    private var currentLockKey: String? {
        guard let ch = model.current else { return nil }
        if model.isLive { return "ch:" + ch.key }
        if let sid = model.seriesId { return "ser:" + sid }
        return "vod:" + ch.key
    }

    private var lockButton: some View {
        let key = currentLockKey
        let on = key.map { store.hasOwnLock($0) } ?? false
        return roundButton(on ? "lock.fill" : "lock.open", tint: on ? .orange : .white,
                           label: on ? loc("Kilidi kaldır", "Remove lock") : loc("Kilitle", "Lock")) {
            guard let key else { return }
            hideWork?.cancel()
            if on {
                if lock.isUnlocked {
                    store.setLock(key, false)
                } else {
                    pinRequest = PinRequest(title: loc("Kilidi kaldırmak için şifre", "PIN to remove the lock")) {
                        store.setLock(key, false)
                    }
                }
            } else if !lock.hasPin {
                pinRequest = PinRequest(title: "") { store.setLock(key, true) }
            } else {
                store.setLock(key, true)
            }
            scheduleHide()
        }
    }

    private var boostButton: some View {
        Button {
            if pro.isPro {
                model.cycleBoost()
                scheduleHide()
            } else {
                hideWork?.cancel()
                showPaywall = true
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: model.boost == 0 ? "speaker.wave.2" : "speaker.wave.3.fill")
                    .font(.system(size: 16, weight: .semibold))
                if model.boost > 0 {
                    Text("\(model.boost)")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                }
            }
            .foregroundStyle(model.boost == 0 ? Color.white : Color.black)
            .frame(minWidth: 44, minHeight: 44)
            .padding(.horizontal, model.boost == 0 ? 0 : 6)
            .background(
                Capsule().fill(model.boost == 0 ? AnyShapeStyle(Color.white.opacity(0.15)) : AnyShapeStyle(theme.accentGradient))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("Ses güçlendirici", "Volume boost"))
    }

    private var tracksButton: some View {
        roundButton("captions.bubble", label: loc("Ses ve altyazı", "Audio and subtitles")) {
            hideWork?.cancel()
            model.refreshTracks()
            showTracks = true
        }
    }

    private func errorView(_ text: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 36))
                .foregroundStyle(Color.orange)
            Text(text)
                .font(.callout)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Button {
                model.retry()
            } label: {
                Label(loc("Tekrar dene", "Try again"), systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(theme.accentGradient, in: Capsule())
            }
        }
        .padding(24)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .offset(y: showControls ? 90 : 0)
    }

    private func roundButton(_ icon: String, size: CGFloat = 44, tint: Color = .white, label: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.15), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Yardımcılar

    private func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem {
            withAnimation(.easeInOut(duration: 0.3)) { showControls = false }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func flashControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls = true }
        scheduleHide()
    }

    private func close() {
        saveProgress()
        model.stop()
        dismiss()
    }

    /// Film/bölümde kaldığın yeri kaydet.
    private func saveProgress() {
        guard !model.isLive, let ch = model.current, model.duration > 0 else { return }
        store.saveProgress(key: ch.key, position: model.position, duration: model.duration, seriesId: model.seriesId)
    }
}

/// Ses ve altyazı seçimi.
struct TracksSheet: View {
    @ObservedObject var model: PlayerModel
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section(loc("Ses", "Audio")) {
                    if model.audioTracks.isEmpty {
                        Text(loc("Ses izi bulunamadı", "No audio tracks"))
                            .foregroundStyle(theme.textDim)
                    }
                    ForEach(model.audioTracks) { t in
                        row(t.name, selected: t.id == model.currentAudio) { model.setAudio(t.id) }
                    }
                }
                Section(loc("Altyazı", "Subtitles")) {
                    if model.subtitleTracks.isEmpty {
                        Text(loc("Altyazı yok", "No subtitles"))
                            .foregroundStyle(theme.textDim)
                    }
                    ForEach(model.subtitleTracks) { t in
                        row(t.name, selected: t.id == model.currentSubtitle) { model.setSubtitle(t.id) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle(loc("Ses ve altyazı", "Audio and subtitles"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(loc("Tamam", "Done")) { dismiss() }
                }
            }
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
    }

    private func row(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(theme.text)
                Spacer()
                if selected {
                    Image(systemName: "checkmark").foregroundStyle(theme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .listRowBackground(theme.surface)
    }
}
