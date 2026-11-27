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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    @StateObject private var model: PlayerModel
    @State private var showControls = true
    @State private var hideWork: DispatchWorkItem?
    @State private var showTracks = false

    init(request: PlayRequest) {
        _model = StateObject(wrappedValue: PlayerModel(list: request.list, index: request.index))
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
                    if abs(w) > abs(h) * 1.5 && abs(w) > 80 {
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
            if let ch = model.current { store.markWatched(ch) }
            scheduleHide()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            hideWork?.cancel()
            model.stop()
        }
        .onChange(of: model.index) { _ in
            if let ch = model.current { store.markWatched(ch) }
        }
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
                let fav = store.isFavorite(ch)
                roundButton(fav ? "star.fill" : "star",
                            tint: fav ? .yellow : .white,
                            label: fav ? loc("Favorilerden çıkar", "Remove from favorites") : loc("Favorilere ekle", "Add to favorites")) {
                    store.toggleFavorite(ch)
                    scheduleHide()
                }
            } else {
                Spacer()
            }
        }
    }

    private var centerButtons: some View {
        HStack(spacing: 44) {
            if model.canSwitch {
                roundButton("backward.end.fill", size: 54, label: loc("Önceki kanal", "Previous channel")) {
                    model.previous()
                    scheduleHide()
                }
            }
            roundButton(model.paused ? "play.fill" : "pause.fill", size: 72, label: model.paused ? loc("Oynat", "Play") : loc("Duraklat", "Pause")) {
                model.togglePause()
                scheduleHide()
            }
            .opacity(model.errorText == nil ? 1 : 0)
            if model.canSwitch {
                roundButton("forward.end.fill", size: 54, label: loc("Sonraki kanal", "Next channel")) {
                    model.next()
                    scheduleHide()
                }
            }
        }
    }

    private var bottomBar: some View {
        HStack {
            if model.canSwitch {
                Text("\(model.index + 1) / \(model.list.count)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
            }
            Spacer()
            boostButton
            tracksButton
        }
    }

    private var boostButton: some View {
        Button {
            model.cycleBoost()
            scheduleHide()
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
        model.stop()
        dismiss()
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
