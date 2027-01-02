import SwiftUI
#if VLC4
import VLCKit
#else
import MobileVLCKit
#endif

/// VLC görüntüsünün çizildiği yüzey.
struct VLCVideoSurface: UIViewRepresentable {
    let player: VLCMediaPlayer
    /// Verilirse (yalnız VLC 4) bu yüzeyde resim içinde resim açılabilir
    var pipModel: PlayerModel? = nil

    func makeUIView(context: Context) -> UIView {
#if VLC4
        let v: UIView
        if let m = pipModel {
            let p = VLCPiPView()
            p.controller = m.vlcPiPMedia
            p.onReady = { [weak m] c in m?.attachPiP(c) }
            v = p
        } else {
            v = VLCSurfaceView()
        }
#else
        let v = UIView()
#endif
        v.backgroundColor = .black
        v.clipsToBounds = true
        v.isUserInteractionEnabled = false // dokunuşlar SwiftUI denetimlerine gitsin
        player.drawable = v
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Oynatıcı ekranı.
/// Dikey + canlı: görüntü üstte, kanal listesi altta. Yatay: tam ekran, kanal listesi soldan açılan panelde.
@MainActor
struct PlayerScreen: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var lock: LockManager
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var epg: EPGStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    @StateObject private var model: PlayerModel
    @StateObject private var handoff = AVHandoff()
    @State private var showControls = true
    @State private var hideWork: DispatchWorkItem?
    @State private var showTracks = false
    @State private var showSleep = false
    @State private var showSidePanel = false
    @State private var pinRequest: PinRequest?
    @State private var showPaywall = false
    @State private var scrubbing = false
    @State private var scrubValue: Double = 0
    // Ekran (dokunmatik) kilidi
    @State private var screenLocked = false
    @State private var showLockHint = false
    @State private var unlockPressing = false
    @State private var lockHintWork: DispatchWorkItem?
    @State private var boostToast: Int?
    @State private var toastWork: DispatchWorkItem?
    @State private var scheduleFor: Channel?
    // Parmak hareketleri
    private enum DragMode { case none, brightness, volume, horizontal, down }
    @State private var dragMode: DragMode = .none
    @State private var dragStart: CGFloat = 0
    @State private var levelHUD: (icon: String, value: Double)?
    @State private var infoToast: (icon: String, text: String)?
    @State private var hudWork: DispatchWorkItem?
    @State private var originalBrightness: CGFloat?
    /// iPad dikeyde: listeyi gizleyip görüntüyü büyüt
    @State private var padFull = false
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    init(request: PlayRequest) {
        _model = StateObject(wrappedValue: PlayerModel(request: request))
    }

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let fullW = geo.size.width + insets.leading + insets.trailing
            let fullH = geo.size.height + insets.top + insets.bottom
            let landscape = fullW > fullH
            let split = !landscape && model.isLive && model.list.count > 1 && !(isPad && padFull)
            let videoH = split ? min(fullW * 9 / 16, fullH * 0.45) : fullH

            ZStack(alignment: .topLeading) {
                Color.black

                VStack(spacing: 0) {
                    if split {
                        Color.black.frame(height: insets.top)
                    }
                    playerArea(compact: split,
                               insets: split ? EdgeInsets() : EdgeInsets(top: insets.top, leading: insets.leading,
                                                                         bottom: insets.bottom, trailing: insets.trailing),
                               landscape: landscape,
                               size: CGSize(width: fullW, height: videoH))
                        .frame(width: fullW, height: videoH)
                        .clipped()
                    if split {
                        ChannelPickerList(list: model.list, current: model.index, theme: theme,
                                          nowTitle: { ch in epg.current(for: ch).map { clockText($0.start) + "  " + $0.title } },
                                          onPick: { i in pick(i) })
                            .padding(.bottom, insets.bottom)
                            .background(theme.bgTop)
                    }
                }

                // Yatayda soldan kanal paneli
                if showSidePanel && landscape && model.isLive {
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            HStack {
                                Text(loc("Kanallar", "Channels"))
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text(formatCount(model.list.count))
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.6))
                                Spacer()
                                Button {
                                    withAnimation(.easeInOut(duration: 0.25)) { showSidePanel = false }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 36, height: 36)
                                        .background(Color.white.opacity(0.15), in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 14)
                            .padding(.top, max(insets.top, 12))
                            .padding(.bottom, 6)
                            ChannelPickerList(list: model.list, current: model.index, theme: theme, dark: true,
                                              showHeader: false,
                                              nowTitle: { ch in epg.current(for: ch).map { clockText($0.start) + "  " + $0.title } },
                                              onPick: { i in pick(i) })
                        }
                        .padding(.leading, insets.leading)
                        .frame(width: min(380, fullW * 0.45) + insets.leading, height: fullH)
                        .background(.ultraThinMaterial)
                        .background(Color.black.opacity(0.55))
                        Spacer(minLength: 0)
                    }
                    .transition(.move(edge: .leading))
                }

                if screenLocked {
                    lockOverlay
                        .frame(width: fullW, height: fullH)
                }
            }
            .frame(width: fullW, height: fullH)
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .background(SystemVolumeHost().frame(width: 1, height: 1).opacity(0.01))
        .onAppear {
            Task { @MainActor in AnnouncementCenter.shared.playerOpen += 1 }
            originalBrightness = UIScreen.main.brightness
            UIApplication.shared.isIdleTimerDisabled = true
            handoff.model = model
            handoff.observeRoutes()
            model.start()
            if model.isLive, let ch = model.current { store.markWatched(ch) }
            rememberLastPlay()
            scheduleHide()
        }
        .onDisappear {
            Task { @MainActor in AnnouncementCenter.shared.playerOpen = max(0, AnnouncementCenter.shared.playerOpen - 1) }
            if let b = originalBrightness { UIScreen.main.brightness = b }
            handoff.stopAll()
            StatsStore.shared.save()
            UIApplication.shared.isIdleTimerDisabled = false
            hideWork?.cancel()
            saveProgress()
            model.stop()
        }
        .onChange(of: model.index) { _ in
            rememberLastPlay()
            if model.isLive {
                if let ch = model.current { store.markWatched(ch) }
            } else {
                saveProgress()
            }
        }
        .onChange(of: Int(model.position) / 5) { _ in
            saveProgress()
        }
        .onChange(of: handoff.message) { m in
            if let m {
                showInfo("info.circle", m)
                handoff.message = nil
            }
        }
        .onChange(of: model.sleepFired) { fired in
            if fired { close() }
        }
        .task(id: model.index) {
            // Xtream: bu kanalın akışı yoksa kısa akışı iste
            if model.isLive, let ch = model.current {
                await epg.loadShort(for: ch, playlist: store.active)
            }
        }
        .sheet(item: $scheduleFor, onDismiss: { scheduleHide() }) { ch in
            EPGScheduleSheet(channel: ch)
                .environmentObject(epg)
                .environmentObject(store)
                .environment(\.theme, theme)
        }
        .pinSheet($pinRequest, lock: lock, theme: theme)
        .paywall($showPaywall, pro: pro, theme: theme)
        .sheet(isPresented: $showTracks, onDismiss: { model.applySubtitleLook(); scheduleHide() }) {
            TracksSheet(model: model)
                .environment(\.theme, theme)
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog(loc("Uyku zamanlayıcısı", "Sleep timer"), isPresented: $showSleep, titleVisibility: .visible) {
            ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                Button(loc("\(m) dakika", "\(m) minutes")) {
                    model.setSleep(minutes: m)
                    scheduleHide()
                }
            }
            if !model.isLive {
                Button(model.seriesId != nil ? loc("Bu bölüm bitince", "When this episode ends")
                                             : loc("Film bitince", "When the movie ends")) {
                    model.setSleepAtEnd()
                    scheduleHide()
                }
            }
            if model.sleepActive {
                Button(loc("Zamanlayıcıyı kapat", "Turn off timer"), role: .destructive) {
                    model.setSleep(minutes: nil)
                    scheduleHide()
                }
            }
            Button(loc("Vazgeç", "Cancel"), role: .cancel) { scheduleHide() }
        } message: {
            Text(sleepMessage)
        }
    }

    // MARK: - Görüntü alanı

    private func playerArea(compact: Bool, insets: EdgeInsets, landscape: Bool, size: CGSize) -> some View {
        ZStack {
            Color.black
            AVLayerHost(handoff: handoff)
            VLCVideoSurface(player: model.player, pipModel: model)
                .opacity(handoff.mode == .none ? 1 : 0)

            if handoff.mode != .none {
                handoffOverlay
            }

            if model.buffering && model.errorText == nil {
                VStack(spacing: 14) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                    if let note = model.note {
                        Text(note)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.6), in: Capsule())
                    }
                }
                .allowsHitTesting(false)
            }

            if let err = model.errorText {
                errorView(err, compact: compact)
            }

            if model.finished && model.errorText == nil {
                finishedView
            }

            if showControls {
                controls(compact: compact, insets: insets, landscape: landscape)
                    .transition(.opacity)
            }

            if let left = model.sleepRemaining, left <= 60 {
                sleepWarning(left)
            }

            if let level = boostToast {
                boostToastView(level)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .allowsHitTesting(false)
            }

            if let hud = levelHUD {
                levelHUDView(hud.icon, hud.value)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            if let t = infoToast {
                infoToastView(t.icon, t.text)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .background(
            GeometryReader { g in
                Color.clear
                    .onAppear { model.setViewSize(g.size) }
                    .onChange(of: g.size) { model.setViewSize($0) }
            }
        )
        .onTapGesture(count: 2, coordinateSpace: .local) { point in
            doubleTap(at: point, width: size.width)
        }
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
            if showControls { scheduleHide() }
        }
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { v in dragChanged(v, size: size) }
                .onEnded { v in dragEnded(v) }
        )
        .simultaneousGesture(
            MagnificationGesture()
                .onEnded { scale in
                    // İki parmakla aç: ekranı doldur, kapat: sığdır
                    if scale > 1.15 && model.aspect != .fill {
                        model.setAspect(.fill)
                        showInfo(model.aspect.icon, model.aspect.label)
                    } else if scale < 0.87 && model.aspect != .fit {
                        model.setAspect(.fit)
                        showInfo(model.aspect.icon, model.aspect.label)
                    }
                }
        )
    }

    /// Resim içinde resim / AirPlay sırasında görüntü alanında bilgi
    private var handoffOverlay: some View {
        VStack(spacing: 12) {
            Image(systemName: handoff.mode == .pip ? "pip" : "airplayvideo")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(theme.accentGradient)
            Text(handoff.mode == .pip ? loc("Resim içinde resim açık", "Playing in Picture in Picture")
                                      : loc("AirPlay ile TV'de oynatılıyor", "Playing on TV via AirPlay"))
                .font(.headline)
                .foregroundStyle(.white)
            if handoff.mode == .pip {
                Button {
                    handoff.togglePiP()
                } label: {
                    Text(loc("Buraya geri al", "Bring it back here"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.onAccent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(theme.accentGradient, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Text(loc("Telefonda izlemek için AirPlay düğmesinden iPhone'u seç.", "To watch on the phone, pick iPhone in the AirPlay menu."))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
    }

    // MARK: - Parmak hareketleri

    /// Solda yukarı/aşağı: parlaklık, sağda: ses, ortada aşağı: kapat; yatay: kanal değiştir (canlı)
    private func dragChanged(_ v: DragGesture.Value, size: CGSize) {
        let w = v.translation.width
        let h = v.translation.height
        if dragMode == .none {
            if abs(h) > abs(w) {
                let x = v.startLocation.x
                if x < size.width * 0.33 {
                    dragMode = .brightness
                    dragStart = UIScreen.main.brightness
                } else if x > size.width * 0.67 {
                    dragMode = .volume
                    dragStart = CGFloat(SystemVolume.shared.current)
                } else {
                    dragMode = .down
                }
            } else {
                dragMode = .horizontal
            }
        }
        let span = max(size.height * 0.75, 200)
        switch dragMode {
        case .brightness:
            let value = min(max(dragStart - h / span, 0), 1)
            UIScreen.main.brightness = value
            showLevel("sun.max.fill", Double(value))
        case .volume:
            let value = min(max(dragStart - h / span, 0), 1)
            SystemVolume.shared.set(Float(value))
            showLevel(value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", Double(value))
        default:
            break
        }
    }

    private func dragEnded(_ v: DragGesture.Value) {
        let w = v.translation.width
        let h = v.translation.height
        switch dragMode {
        case .horizontal:
            if model.isLive && abs(w) > 80 {
                // Sola kaydır: sonraki kanal, sağa: önceki
                if w < 0 { model.next() } else { model.previous() }
                flashControls()
            }
        case .down:
            if h > 140 { close() }
        default:
            break
        }
        dragMode = .none
    }

    /// Film: solda −10 sn, sağda +10 sn. Canlı: sığdır ⇄ doldur.
    private func doubleTap(at point: CGPoint, width: CGFloat) {
        if model.isLive {
            model.setAspect(model.aspect == .fill ? .fit : .fill)
            showInfo(model.aspect.icon, model.aspect.label)
        } else if point.x < width / 2 {
            model.jump(-10)
            showInfo("gobackward.10", loc("10 sn geri", "Back 10 s"))
        } else {
            model.jump(10)
            showInfo("goforward.10", loc("10 sn ileri", "Forward 10 s"))
        }
    }

    private func showLevel(_ icon: String, _ value: Double) {
        hudWork?.cancel()
        levelHUD = (icon, value)
        let work = DispatchWorkItem { withAnimation(.easeOut(duration: 0.3)) { levelHUD = nil } }
        hudWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func showInfo(_ icon: String, _ text: String) {
        toastWork?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            boostToast = nil
            infoToast = (icon, text)
        }
        let work = DispatchWorkItem { withAnimation(.easeIn(duration: 0.25)) { infoToast = nil } }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func levelHUDView(_ icon: String, _ value: Double) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24)
            ThinProgress(value: value, tint: theme.accent, track: Color.white.opacity(0.25), height: 6)
                .frame(width: 140)
            Text("\(Int((value * 100).rounded()))")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.7), in: Capsule())
    }

    private func infoToastView(_ icon: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(theme.accentGradient)
            Text(text)
                .font(.headline)
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Denetimler

    private func controls(compact: Bool, insets: EdgeInsets, landscape: Bool) -> some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: compact ? 80 : 140)
                Spacer()
                LinearGradient(colors: [.clear, Color.black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                    .frame(height: compact ? 80 : 140)
            }
            .allowsHitTesting(false)

            VStack {
                topBar(compact: compact, narrow: !landscape && !isPad)
                Spacer()
                bottomBar(compact: compact, landscape: landscape)
            }
            .padding(.top, max(insets.top, compact ? 8 : 10))
            .padding(.bottom, max(insets.bottom, compact ? 8 : 10))
            .padding(.leading, max(insets.leading, compact ? 10 : 16))
            .padding(.trailing, max(insets.trailing, compact ? 10 : 16))

            centerButtons(compact: compact)
        }
    }

    /// narrow: dikey iPhone — yer dar, logo ve yazılı düğmeler gizlenir
    private func topBar(compact: Bool, narrow: Bool) -> some View {
        let size: CGFloat = compact ? 36 : 44
        return HStack(alignment: .center, spacing: compact ? 8 : 12) {
            roundButton("chevron.down", size: size, label: loc("Kapat", "Close")) { close() }

            if let ch = model.current {
                if !compact && !narrow {
                    ChannelLogo(channel: ch, size: 38)
                }
                Button {
                    if model.isLive {
                        hideWork?.cancel()
                        scheduleFor = ch
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.name)
                            .font(compact ? .subheadline.weight(.semibold) : .headline)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if model.isLive, let p = epg.current(for: ch) {
                            HStack(spacing: 4) {
                                Text("\(clockText(p.start))–\(clockText(p.end))")
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(theme.accent)
                                Text(p.title)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(1)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        } else {
                            Text(ch.groupTitle)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.7))
                                .lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                Spacer(minLength: 4)
                if model.isLive {
                    let fav = store.isFavorite(ch)
                    roundButton(fav ? "star.fill" : "star", size: size,
                                tint: fav ? .yellow : .white,
                                label: fav ? loc("Favorilerden çıkar", "Remove from favorites") : loc("Favorilere ekle", "Add to favorites")) {
                        store.toggleFavorite(ch)
                        scheduleHide()
                    }
                } else if model.hasNext {
                    if narrow || compact {
                        roundButton("forward.end.fill", size: size, label: loc("Sonraki bölüm", "Next episode")) {
                            model.next()
                            scheduleHide()
                        }
                    } else {
                        Button {
                            model.next()
                            scheduleHide()
                        } label: {
                            Label(loc("Sonraki bölüm", "Next episode"), systemImage: "forward.end.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 14)
                                .frame(height: size)
                                .background(Color.white.opacity(0.15), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if handoff.pipSupported {
                    roundButton(handoff.mode == .pip || model.nativePiPActive ? "pip.exit" : "pip.enter", size: size,
                                label: loc("Resim içinde resim", "Picture in Picture")) {
                        handoff.togglePiP()
                        scheduleHide()
                    }
                }
                RoutePicker(tint: .white, active: UIColor(theme.accent))
                    .frame(width: size, height: size)
                    .background(Color.white.opacity(0.15), in: Circle())
                    .accessibilityLabel("AirPlay")
                if pro.isPro || currentLockKey.map({ store.hasOwnLock($0) }) == true {
                    lockButton(size: size)
                }
            } else {
                Spacer()
            }
        }
    }

    private func centerButtons(compact: Bool) -> some View {
        let side: CGFloat = compact ? 44 : 54
        let main: CGFloat = compact ? 56 : 72
        return HStack(spacing: compact ? 36 : 44) {
            if model.isLive {
                if model.canSwitch {
                    roundButton("backward.end.fill", size: side, label: loc("Önceki kanal", "Previous channel")) {
                        model.previous()
                        scheduleHide()
                    }
                }
            } else {
                roundButton("gobackward.10", size: side, label: loc("10 saniye geri", "Back 10 seconds")) {
                    model.jump(-10)
                    scheduleHide()
                }
            }
            roundButton(model.paused ? "play.fill" : "pause.fill", size: main, label: model.paused ? loc("Oynat", "Play") : loc("Duraklat", "Pause")) {
                model.togglePause()
                scheduleHide()
            }
            .opacity(model.errorText == nil && !model.finished && model.note == nil ? 1 : 0)
            if model.isLive {
                if model.canSwitch {
                    roundButton("forward.end.fill", size: side, label: loc("Sonraki kanal", "Next channel")) {
                        model.next()
                        scheduleHide()
                    }
                }
            } else {
                roundButton("goforward.10", size: side, label: loc("10 saniye ileri", "Forward 10 seconds")) {
                    model.jump(10)
                    scheduleHide()
                }
            }
        }
    }

    private func bottomBar(compact: Bool, landscape: Bool) -> some View {
        let size: CGFloat = compact ? 36 : 44
        return VStack(spacing: 6) {
            if !model.isLive {
                seekBar
            }
            HStack(spacing: compact ? 6 : 8) {
                if landscape && model.isLive && model.canSwitch {
                    roundButton("list.bullet", size: size, label: loc("Kanal listesi", "Channel list")) {
                        hideWork?.cancel()
                        withAnimation(.easeInOut(duration: 0.25)) {
                            showSidePanel = true
                            showControls = false
                        }
                    }
                }
                if model.isLive && model.canSwitch && !compact {
                    Text("\(model.index + 1) / \(model.list.count)")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                } else if !model.isLive, model.list.count > 1, let ch = model.current, !compact, landscape || isPad {
                    Text(ch.group)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if model.isLive && model.previousIndex != nil {
                    roundButton("arrow.uturn.backward", size: size, label: loc("Önceki kanala dön", "Back to previous channel")) {
                        model.back()
                        flashControls()
                    }
                }
                roundButton(model.aspect.icon, size: size, label: loc("Görüntü oranı", "Aspect ratio")) {
                    model.cycleAspect()
                    showInfo(model.aspect.icon, model.aspect.label)
                    scheduleHide()
                }
                sleepButton(size: size)
                boostButton(size: size)
                roundButton("captions.bubble", size: size, label: loc("Ses ve altyazı", "Audio and subtitles")) {
                    hideWork?.cancel()
                    model.refreshTracks()
                    showTracks = true
                }
                roundButton("hand.raised.slash", size: size, label: loc("Ekranı kilitle", "Lock screen")) {
                    lockScreen()
                }
                if isPad {
                    // iPad: yalnız dikey + canlıda listeyi gizle/göster
                    if !landscape && model.isLive && model.list.count > 1 {
                        roundButton(padFull ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                    size: size, label: padFull ? loc("Listeyi göster", "Show list") : loc("Tam ekran", "Full screen")) {
                            withAnimation(.easeInOut(duration: 0.25)) { padFull.toggle() }
                            scheduleHide()
                        }
                    }
                } else {
                    roundButton(landscape ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                size: size, label: landscape ? loc("Dikey", "Portrait") : loc("Tam ekran", "Full screen")) {
                        rotate(toLandscape: !landscape)
                        scheduleHide()
                    }
                }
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

    // MARK: - Uyku zamanlayıcısı

    private func sleepButton(size: CGFloat) -> some View {
        let active = model.sleepActive
        return Button {
            hideWork?.cancel()
            showSleep = true
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "zzz")
                    .font(.system(size: size * 0.36, weight: .bold))
                if let left = model.sleepRemaining {
                    Text("\(Int(ceil(Double(left) / 60)))")
                        .font(.system(size: size * 0.34, weight: .heavy, design: .rounded))
                } else if model.sleepAtEnd {
                    Image(systemName: "flag.checkered")
                        .font(.system(size: size * 0.3, weight: .bold))
                }
            }
            .foregroundStyle(active ? theme.onAccent : Color.white)
            .frame(minWidth: size, minHeight: size)
            .padding(.horizontal, active ? 6 : 0)
            .background(
                Capsule().fill(active ? AnyShapeStyle(theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.15)))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("Uyku zamanlayıcısı", "Sleep timer"))
    }

    private var sleepMessage: String {
        if let left = model.sleepRemaining {
            return loc("Oynatıcı \(formatTime(Double(left))) sonra kapanacak.", "The player will close in \(formatTime(Double(left))).")
        }
        if model.sleepAtEnd {
            return loc("Oynatıcı bu içerik bitince kapanacak.", "The player will close when this ends.")
        }
        return loc("Süre dolunca oynatıcı kendiliğinden kapanır.", "The player closes automatically when time is up.")
    }

    /// Son dakika: ortada uyarı
    private func sleepWarning(_ left: Int) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "zzz")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(theme.accentGradient)
            Text(loc("Uyku zamanlayıcısı", "Sleep timer"))
                .font(.headline)
                .foregroundStyle(.white)
            Text(loc("\(left) saniye sonra kapanacak", "Closing in \(left) seconds"))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
            HStack(spacing: 10) {
                Button {
                    model.addSleep(minutes: 15)
                } label: {
                    Text(loc("+15 dk", "+15 min"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.onAccent)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(theme.accentGradient, in: Capsule())
                }
                Button {
                    model.setSleep(minutes: nil)
                } label: {
                    Text(loc("İptal", "Cancel"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.18), in: Capsule())
                }
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Ses güçlendirici bilgisi

    private func showBoostToast(_ level: Int) {
        toastWork?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            infoToast = nil
            boostToast = level
        }
        let work = DispatchWorkItem {
            withAnimation(.easeIn(duration: 0.25)) { boostToast = nil }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    private func boostToastView(_ level: Int) -> some View {
        VStack(spacing: 8) {
            Image(systemName: level == 0 ? "speaker.wave.1" : "speaker.wave.3.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(level == 0 ? AnyShapeStyle(Color.white) : AnyShapeStyle(theme.accentGradient))
            Text(level == 0 ? loc("Ses güçlendirici kapalı", "Volume boost off")
                            : loc("Ses güçlendirici · \(level)", "Volume boost · \(level)"))
                .font(.headline)
                .foregroundStyle(.white)
            if level > 0 {
                HStack(spacing: 4) {
                    ForEach(1...3, id: \.self) { i in
                        Capsule()
                            .fill(i <= level ? AnyShapeStyle(theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.25)))
                            .frame(width: 22, height: 5)
                    }
                }
                Text(loc("Kısık sesli yayınlarda sesi yükseltir", "Makes quiet streams louder"))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            } else {
                Text(loc("Normal ses düzeyi", "Normal volume"))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Ekran kilidi

    private func lockScreen() {
        hideWork?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            showControls = false
            showSidePanel = false
            screenLocked = true
        }
        flashLockHint()
    }

    private func flashLockHint() {
        lockHintWork?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) { showLockHint = true }
        let work = DispatchWorkItem {
            if !unlockPressing {
                withAnimation(.easeInOut(duration: 0.3)) { showLockHint = false }
            }
        }
        lockHintWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    /// Kilitliyken tüm dokunuşları yutar; kilidi açmak için simgeye basılı tutulur.
    private var lockOverlay: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture { flashLockHint() }
                .gesture(DragGesture(minimumDistance: 0).onEnded { _ in flashLockHint() })

            if showLockHint {
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(Color.black.opacity(0.6))
                        Circle()
                            .trim(from: 0, to: unlockPressing ? 1 : 0)
                            .stroke(theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(unlockPressing ? .linear(duration: 1.2) : .easeOut(duration: 0.2), value: unlockPressing)
                        Image(systemName: "lock.fill")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 70, height: 70)
                    .onLongPressGesture(minimumDuration: 1.2, maximumDistance: 40) {
                        unlockPressing = false
                        withAnimation(.easeInOut(duration: 0.2)) {
                            screenLocked = false
                            showLockHint = false
                        }
                        flashControls()
                    } onPressingChanged: { pressing in
                        unlockPressing = pressing
                        if pressing { lockHintWork?.cancel() } else { flashLockHint() }
                    }

                    Text(loc("Ekran kilitli · açmak için basılı tut", "Screen locked · press and hold to unlock"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.6), in: Capsule())
                }
                .padding(.bottom, 70)
                .transition(.opacity)
            }
        }
    }

    // MARK: - Düğmeler

    /// Kanal (canlı), film ya da dizinin kendi kilit anahtarı
    private var currentLockKey: String? {
        guard let ch = model.current else { return nil }
        if model.isLive { return "ch:" + ch.key }
        if let sid = model.seriesId { return "ser:" + sid }
        return "vod:" + ch.key
    }

    private func lockButton(size: CGFloat) -> some View {
        let key = currentLockKey
        let on = key.map { store.hasOwnLock($0) } ?? false
        return roundButton(on ? "lock.fill" : "lock.open", size: size, tint: on ? .orange : .white,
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

    private func boostButton(size: CGFloat) -> some View {
        Button {
            if pro.isPro {
                model.cycleBoost()
                showBoostToast(model.boost)
                scheduleHide()
            } else {
                hideWork?.cancel()
                showPaywall = true
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: model.boost == 0 ? "speaker.wave.2" : "speaker.wave.3.fill")
                    .font(.system(size: size * 0.36, weight: .semibold))
                if model.boost > 0 {
                    Text("\(model.boost)")
                        .font(.system(size: size * 0.34, weight: .heavy, design: .rounded))
                }
            }
            .foregroundStyle(model.boost == 0 ? Color.white : theme.onAccent)
            .frame(minWidth: size, minHeight: size)
            .padding(.horizontal, model.boost == 0 ? 0 : 6)
            .background(
                Capsule().fill(model.boost == 0 ? AnyShapeStyle(Color.white.opacity(0.15)) : AnyShapeStyle(theme.accentGradient))
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("Ses güçlendirici", "Volume boost"))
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

    // MARK: - Hata / bitti

    private func errorView(_ text: String, compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: compact ? 24 : 36))
                .foregroundStyle(Color.orange)
            Text(text)
                .font(compact ? .footnote : .callout)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: 320)
            Button {
                model.retry()
            } label: {
                Label(loc("Tekrar dene", "Try again"), systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 18)
                    .padding(.vertical, compact ? 7 : 10)
                    .background(theme.accentGradient, in: Capsule())
            }
        }
        .padding(compact ? 14 : 24)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .offset(y: showControls && !compact ? 90 : 0)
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
                        .foregroundStyle(theme.onAccent)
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

    // MARK: - Yardımcılar

    private func pick(_ i: Int) {
        model.play(at: i)
        flashControls()
    }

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

    /// Tam ekran düğmesi: telefonu yan çevirmeden yataya/dikeye geç.
    private func rotate(toLandscape: Bool) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
        else { return }
        scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: toLandscape ? .landscapeRight : .portrait)) { _ in }
    }

    private func close() {
        saveProgress()
        model.stop()
        dismiss()
    }

    /// Film/bölümde kaldığın yeri kaydet.
    /// Açılışta kaldığın yerden devam için: film/bölümü hatırla, canlı kanalda unut.
    private func rememberLastPlay() {
        guard let ch = model.current, !UserDefaults.standard.bool(forKey: "uiDemo") else { return }
        if model.isLive || ch.key.hasPrefix("cu:") {
            LastPlay.clear()
        } else {
            LastPlay.save(playlistId: store.activeId, list: model.list, index: model.index, seriesId: model.seriesId)
        }
    }

    private func saveProgress() {
        guard !model.isLive, let ch = model.current, model.duration > 0 else { return }
        store.saveProgress(ch, position: model.position, duration: model.duration, seriesId: model.seriesId)
    }
}

// MARK: - Oynatıcıdaki kanal listesi

struct ChannelPickerList: View {
    let list: [Channel]
    let current: Int
    let theme: AppTheme
    var dark = false
    var showHeader = true
    var nowTitle: (@MainActor (Channel) -> String?)? = nil
    let onPick: (Int) -> Void

    @State private var query = ""

    private var rows: [(index: Int, channel: Channel)] {
        let q = query.trimmed.searchKey
        let all = list.enumerated().map { (index: $0.offset, channel: $0.element) }
        return q.isEmpty ? all : all.filter { $0.channel.sk.contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if showHeader {
                HStack {
                    Text(loc("Kanallar", "Channels"))
                        .font(.headline)
                        .foregroundStyle(textColor)
                    Text(formatCount(list.count))
                        .font(.subheadline)
                        .foregroundStyle(dimColor)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(dimColor)
                TextField(loc("Kanal ara", "Search channels"), text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(textColor)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(dimColor)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(dark ? Color.white.opacity(0.1) : theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(rows, id: \.channel.id) { row in
                            Button {
                                onPick(row.index)
                            } label: {
                                rowView(row.channel, number: row.index + 1, playing: row.index == current)
                            }
                            .buttonStyle(.plain)
                            .id(row.index)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 12)
                }
                .scrollDismissesKeyboard(.immediately)
                .onAppear { proxy.scrollTo(current, anchor: .center) }
                .onChange(of: current) { c in
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(c, anchor: .center) }
                }
            }
        }
    }

    private var textColor: Color { dark ? .white : theme.text }
    private var dimColor: Color { dark ? .white.opacity(0.6) : theme.textDim }

    private func rowView(_ ch: Channel, number: Int, playing: Bool) -> some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(dimColor)
                .frame(minWidth: 28, alignment: .trailing)
            ChannelLogo(channel: ch, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(ch.name)
                    .font(.subheadline.weight(playing ? .bold : .semibold))
                    .foregroundStyle(playing ? theme.accent : textColor)
                    .lineLimit(1)
                if let now = nowTitle?(ch) {
                    Text(now)
                        .font(.caption2)
                        .foregroundStyle(playing ? theme.accent.opacity(0.9) : dimColor)
                        .lineLimit(1)
                } else {
                    Text(ch.groupTitle)
                        .font(.caption2)
                        .foregroundStyle(dimColor)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if playing {
                Image(systemName: "waveform")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(theme.accent)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(playing ? theme.accent.opacity(dark ? 0.25 : 0.15) : Color.clear)
        )
        .contentShape(Rectangle())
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
                    NavigationLink {
                        SubtitleLookView()
                    } label: {
                        Label(loc("Altyazı görünümü", "Subtitle appearance"), systemImage: "textformat.size")
                            .foregroundStyle(theme.text)
                    }
                    .listRowBackground(theme.surface)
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

/// Türkçe binlik ayraçlı sayı: 15230 → "15.230"
func formatCount(_ n: Int) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: Lang.current == "en" ? "en_US" : "tr_TR")
    return f.string(from: NSNumber(value: n)) ?? "\(n)"
}
