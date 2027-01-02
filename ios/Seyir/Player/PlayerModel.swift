import Foundation
import UIKit
import AVFoundation
import MediaPlayer
#if VLC4
import VLCKit
#else
import MobileVLCKit
#endif

/// Görüntü oranı
enum AspectMode: String, CaseIterable {
    case fit, fill, stretch, r169, r43

    var label: String {
        switch self {
        case .fit: return loc("Sığdır", "Fit")
        case .fill: return loc("Ekranı doldur", "Fill screen")
        case .stretch: return loc("Uzat", "Stretch")
        case .r169: return "16:9"
        case .r43: return "4:3"
        }
    }

    var icon: String {
        switch self {
        case .fit: return "rectangle.arrowtriangle.2.inward"
        case .fill: return "rectangle.arrowtriangle.2.outward"
        case .stretch: return "arrow.left.and.right.square"
        case .r169: return "rectangle.ratio.16.to.9"
        case .r43: return "rectangle.ratio.4.to.3"
        }
    }
}

struct TrackOption: Identifiable, Hashable {
    let id: Int32
    let name: String
}

/// Oynatılacak öğe listesi. Canlı kanallarda liste kanallar, dizide sezonun bölümleri, filmde tek öğe.
struct PlayRequest: Identifiable {
    let id = UUID()
    let list: [Channel]
    let index: Int
    var isLive: Bool = true
    /// Film/bölüm için başlangıç saniyesi (kaldığın yer)
    var startAt: Double = 0
    /// Dizi bölümlerinde "son izlenen bölüm" kaydı için
    var seriesId: String?
}

/// VLC motoruyla oynatıcı. Ana iş parçacığında kullanılır.
final class PlayerModel: ObservableObject {
    private(set) var player: VLCMediaPlayer
    /// Oynatıcı hangi altyazı görünümüyle kuruldu
    private var appliedLook = SubtitleLook.saved
    /// Oynatıcı yeniden kurulunca geri seçilecek ses ve altyazı izi
    private var pendingTracks: (audio: Int32, subtitle: Int32, until: Date)?
    let isLive: Bool
    let seriesId: String?

    @Published private(set) var list: [Channel]
    @Published private(set) var index: Int
    @Published private(set) var buffering = true
    @Published private(set) var errorText: String?
    @Published private(set) var paused = false
    @Published private(set) var finished = false
    @Published private(set) var audioTracks: [TrackOption] = []
    @Published private(set) var subtitleTracks: [TrackOption] = []
    @Published private(set) var currentAudio: Int32 = -1
    @Published private(set) var currentSubtitle: Int32 = -1
    /// Ses güçlendirici: 0 kapalı, 1-2-3 seviye (cihazda saklanır)
    @Published private(set) var boost: Int = min(max((UserDefaults.standard.object(forKey: "boost_default") as? Int) ?? 1, 0), 3)
    /// Görüntü oranı (cihazda saklanır)
    @Published private(set) var aspect: AspectMode = AspectMode(rawValue: UserDefaults.standard.string(forKey: "aspect_mode") ?? "") ?? .fit
    /// Canlıda bir önceki kanal (geri dön düğmesi)
    @Published private(set) var previousIndex: Int?
    /// Film/bölüm: saniye
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    /// Uyku zamanlayıcısı: kalan saniye (kapalıysa nil)
    @Published private(set) var sleepRemaining: Int?
    /// "Bu bölüm / film bitince" seçili mi
    @Published private(set) var sleepAtEnd = false
    /// Süre doldu: ekran oynatıcıyı kapatır
    @Published private(set) var sleepFired = false
    /// VLC'nin kendi küçük penceresi açık mı (yalnız VLC 4)
    var nativePiPActive: Bool {
#if VLC4
        return vlcPiPActive
#else
        return false
#endif
    }

#if VLC4
    /// VLC 4'ün kendi resim içinde resmi (her dosya türünde çalışır)
    weak var vlcPiP: VLCPictureInPictureWindowControlling?
    @Published private(set) var vlcPiPActive = false
    private(set) lazy var vlcPiPMedia = VLCPiPMediaController(model: self)

    func attachPiP(_ c: VLCPictureInPictureWindowControlling) {
        vlcPiP = c
        c.stateChangeEventHandler = { [weak self] on in
            DispatchQueue.main.async { self?.vlcPiPActive = on }
        }
    }
#endif

    private var timer: Timer?
    private var startedAt = Date()
    private var everPlayed = false
    private var reconnects = 0
    private var ticks = 0
    /// Oynarken geçen yarım saniyeler (10 sn dolunca istatistiğe yazılır)
    private var watchHalfSeconds = 0
    private var lastPlayingReported = false
    private var boostApplied = false
    private var pendingStart: Double
    /// VLC 4: kaldığın yere, yayın başlayınca gidilir (saniye; gidilince nil)
    private var startTarget: Double?
    private var startTries = 0
    /// Kaldığın yerden açılamayan yayın bir kez de baştan açılıp sonra ilerletilir
    private var seekLater = false
    // Kopan ya da donan yayına kendiliğinden yeniden bağlanma
    /// Ekrandaki kısa bilgi ("Yeniden bağlanılıyor…")
    @Published private(set) var note: String?
    /// Sıradaki denemenin zamanı; internet yoksa gelmesi beklenir
    private var retryAt: Date?
    private var offlineTicks = 0
    /// Son açılıştan beri hiç oynadı mı
    private var playedSinceOpen = false
    private var healthyTicks = 0
    private var idleTicks = 0
    private var stallTicks = 0
    private var quietTicks = 0
    private var lastWork: Int64 = 0
    private var lastRead: Int64 = 0
    private var lastTime: Int32 = 0
    /// Açılıştan beri kaç kez ilerleme görüldü
    private var moves = 0
    private var frozen = false
    /// Filmde ilerlemenin en son görüldüğü yer (VLC'nin süresi donmuş yayında da ilerliyor)
    private var workPosition = 0.0
    /// Filmin en son kesildiği yer (aynı yerde ikinci kez biterse dosya gerçekten orada bitiyordur)
    private var cutAt = -100.0
    private var resumeAt = 0.0
    private var knownDuration = 0.0
    private var keptTracks: (audio: Int32, subtitle: Int32)?
    private static let waits: [Double] = [0, 2, 4, 6, 8]
    private var sleepEnd: Date?
    private var viewSize: CGSize = .zero
    // Arka plan
    private var observers: [NSObjectProtocol] = []
    private var remoteTargets: [(MPRemoteCommand, Any)] = []
    private var savedVideoTrack: Int32?
    private var pausedByBackground = false
    private var wasActiveBeforeBackground = false
    private var inBackground = false
    /// Resim içinde resim / AirPlay sırasında VLC beklemede
    private(set) var handoffActive = false

    init(request: PlayRequest) {
#if DEBUG && VLC4
        if UserDefaults.standard.bool(forKey: "uiVlcLog") {
            let l = VLCConsoleLogger()
            l.level = VLCLogLevel(rawValue: 3) ?? l.level
            VLCLibrary.shared().loggers = [l]
        }
#endif
        self.player = PlayerModel.makePlayer(SubtitleLook.saved)
        self.list = request.list
        self.index = request.list.indices.contains(request.index) ? request.index : 0
        self.isLive = request.isLive
        self.seriesId = request.seriesId
        self.pendingStart = request.startAt
    }

    var current: Channel? { list.indices.contains(index) ? list[index] : nil }
    var canSwitch: Bool { list.count > 1 }
    var hasNext: Bool { isLive ? canSwitch : index + 1 < list.count }
    var hasPrevious: Bool { isLive ? canSwitch : index > 0 }

    func start() {
        _ = NetWatch.shared
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        play(at: index)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        observeLifecycle()
        setupRemoteCommands()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if lastPlayingReported {
            lastPlayingReported = false
            Task { @MainActor in Telemetry.shared.setPlaying(false) }
        }
        player.stop()
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        for (cmd, token) in remoteTargets { cmd.removeTarget(token) }
        remoteTargets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        UIApplication.shared.endReceivingRemoteControlEvents()
    }

    // MARK: - Arka plan, kesinti, kilit ekranı

    private func observeLifecycle() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.enterBackground()
        })
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.enterForeground()
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            self?.handleInterruption(note)
        })
    }

    /// Ayarlar > Oynatıcı > "Arka planda sesi sürdür" açıksa ses devam eder (görüntü izi geçici kapatılır),
    /// kapalıysa duraklatılır. Dönünce kaldığı yerden devam eder.
    private func enterBackground() {
        inBackground = true
        wasActiveBeforeBackground = (player.isPlaying || buffering) && !paused && errorText == nil && !finished
        guard wasActiveBeforeBackground else { return }
#if VLC4
        // Küçük pencere açıkken asla duraklatma
        if vlcPiPActive { return }
#endif
        if AppSettings.flag("bg_audio", default: true) {
#if !VLC4
            // VLC 3: arka planda görüntü çizilemez, görüntü izi geçici kapatılır.
            // VLC 4 görüntüyü arka planda kendisi idare ediyor; dönüşte bekleme olmaz.
            let v = player.currentVideoTrackIndex
            if v >= 0 {
                savedVideoTrack = v
                player.currentVideoTrackIndex = -1
            }
#endif
        } else {
            player.pause()
            pausedByBackground = true
        }
    }

    private func enterForeground() {
        inBackground = false
        var videoWasOff = false
#if !VLC4
        if let v = savedVideoTrack {
            savedVideoTrack = nil
            videoWasOff = true
            // Canlı yayında görüntü izini geri açmak çoğu zaman siyah ekran bırakıyor;
            // beklemeden hemen yeniden bağlan (en hızlı yol).
            if isLive && wasActiveBeforeBackground && !handoffActive {
                wasActiveBeforeBackground = false
                pausedByBackground = false
                retry()
                return
            }
            player.currentVideoTrackIndex = v
            // Görüntü yüzeyini yeniden bağla
            if let d = player.drawable { player.drawable = d }
        }
#endif
        if pausedByBackground {
            pausedByBackground = false
            player.play()
        }
        guard wasActiveBeforeBackground else { return }
        wasActiveBeforeBackground = false
        // Arka planda yayın koptuysa, hata verdiyse ya da görüntü geri gelmediyse
        // sessizce yeniden bağlan (film/dizide kaldığı saniyeden devam eder).
        DispatchQueue.main.asyncAfter(deadline: .now() + (videoWasOff ? 0.7 : 1.2)) { [weak self] in
            guard let self, !self.inBackground, !self.handoffActive else { return }
            if self.paused || self.finished { return }
            if !self.player.isPlaying || (videoWasOff && !self.player.hasVideoOut) {
                self.retry()
            }
        }
    }

    /// Telefon araması vb. kesinti bitince devam et
    private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .ended {
            let optsRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if AVAudioSession.InterruptionOptions(rawValue: optsRaw).contains(.shouldResume) && !paused {
                try? AVAudioSession.sharedInstance().setActive(true)
                if !player.isPlaying { player.play() }
            }
        }
    }

    private func setupRemoteCommands() {
        guard remoteTargets.isEmpty else { return }
        UIApplication.shared.beginReceivingRemoteControlEvents()
        let c = MPRemoteCommandCenter.shared()
        func add(_ cmd: MPRemoteCommand, _ handler: @escaping (PlayerModel) -> Void) {
            cmd.isEnabled = true
            let token = cmd.addTarget { [weak self] _ in
                guard let self else { return .commandFailed }
                handler(self)
                return .success
            }
            remoteTargets.append((cmd, token))
        }
        add(c.playCommand) { m in if m.paused || !m.player.isPlaying { m.togglePause() } }
        add(c.pauseCommand) { m in if m.player.isPlaying { m.togglePause() } }
        add(c.togglePlayPauseCommand) { m in m.togglePause() }
        add(c.nextTrackCommand) { m in m.next() }
        add(c.previousTrackCommand) { m in m.previous() }
        if !isLive {
            add(c.skipForwardCommand) { m in m.jump(10) }
            add(c.skipBackwardCommand) { m in m.jump(-10) }
            c.skipForwardCommand.preferredIntervals = [10]
            c.skipBackwardCommand.preferredIntervals = [10]
        }
    }

    /// Kilit ekranı / Denetim Merkezi bilgisi
    private func updateNowPlaying() {
        guard let ch = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: ch.name,
            MPMediaItemPropertyArtist: ch.groupTitle,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? 1.0 : 0.0,
        ]
        if !isLive && duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func play(at i: Int) {
        guard list.indices.contains(i) else { return }
        seekLater = false
        if isLive && i != index && list.indices.contains(index) { previousIndex = index }
        index = i
        reconnects = 0
        cutAt = -100
        knownDuration = 0
        keptTracks = nil
        open(list[i])
    }

    func next() {
        if isLive {
            guard canSwitch else { return }
            play(at: (index + 1) % list.count)
        } else if hasNext {
            pendingStart = 0
            play(at: index + 1)
        }
    }

    func previous() {
        if isLive {
            guard canSwitch else { return }
            play(at: (index - 1 + list.count) % list.count)
        } else if hasPrevious {
            pendingStart = 0
            play(at: index - 1)
        }
    }

    /// Bir önceki kanala dön (iki kanal arasında gidip gelmek için)
    func back() {
        guard let p = previousIndex, list.indices.contains(p) else { return }
        play(at: p)
    }

    func retry() {
        reconnects = 0
        cutAt = -100
        if !isLive && position > 5 { pendingStart = position }
        if let ch = current { open(ch) }
    }

    func togglePause() {
        if retryAt != nil {
            // Yeniden bağlanma sırasını bekliyor: hemen dene
            retryAt = Date()
            return
        }
        if player.isPlaying {
            player.pause()
            paused = true
        } else {
            if finished, let ch = current {
                pendingStart = 0
                open(ch)
                return
            }
            player.play()
            paused = false
        }
        updateNowPlaying()
#if VLC4
        vlcPiP?.invalidatePlaybackState()
#endif
    }

    /// Film/bölümde ileri-geri (saniye)
    func jump(_ seconds: Int) {
        guard !isLive, duration > 0 else { return }
        let target = min(max(position + Double(seconds), 0), duration - 1)
        seek(to: target)
    }

    /// Film/bölümde belirli saniyeye git
    func seek(to seconds: Double) {
        guard !isLive, duration > 0 else { return }
        startTarget = nil
        workPosition = seconds
        stallTicks = 0
        let f = min(max(seconds / duration, 0), 0.999)
#if VLC4
        player.position = f
#else
        player.position = Float(f)
#endif
        position = seconds
    }

    func setAudio(_ id: Int32) {
#if VLC4
        let t = player.audioTracks
        if id < 0 {
            player.deselectAllAudioTracks()
        } else if t.indices.contains(Int(id)) {
            t[Int(id)].isSelectedExclusively = true
        }
#else
        player.currentAudioTrackIndex = id
#endif
        currentAudio = id
    }

    func setSubtitle(_ id: Int32) {
#if VLC4
        let t = player.textTracks
        if id < 0 {
            player.deselectAllTextTracks()
        } else if t.indices.contains(Int(id)) {
            t[Int(id)].isSelectedExclusively = true
        }
#else
        player.currentVideoSubTitleIndex = id
#endif
        currentSubtitle = id
    }

    // MARK: - Altyazı görünümü

    private static func makePlayer(_ look: SubtitleLook?) -> VLCMediaPlayer {
        let options = look?.vlcOptions ?? []
        // Hiç dokunulmadıysa oynatıcı eskisi gibi kurulur
        let custom: VLCMediaPlayer? = options.isEmpty ? nil : VLCMediaPlayer(options: options)
        let p = custom ?? VLCMediaPlayer()
#if VLC4
        if let s = look?.size.scale, s != 1 { p.currentSubTitleFontScale = s }
#endif
        return p
    }

    /// Görünüm penceresi kapanınca: boyut hemen değişir; renk ve arka plan için oynatıcı
    /// yeniden kurulup yayın kaldığı yerden açılır (seçili ses ve altyazı korunur).
    func applySubtitleLook() {
        let look = SubtitleLook.saved
        guard look != appliedLook else { return }
        let rebuild = (look?.vlcOptions ?? []) != (appliedLook?.vlcOptions ?? [])
        appliedLook = look
        guard rebuild else {
#if VLC4
            player.currentSubTitleFontScale = look?.size.scale ?? 1
#endif
            return
        }
        refreshTracks()
        let tracks = (audio: currentAudio, subtitle: currentSubtitle, until: Date().addingTimeInterval(20))
        let hadTracks = !audioTracks.isEmpty || !subtitleTracks.isEmpty
        if !isLive && position > 5 { pendingStart = position }
        let surface = player.drawable
        player.stop()
        player = PlayerModel.makePlayer(look)
        player.drawable = surface
        if let ch = current { open(ch) }
        pendingTracks = hadTracks ? tracks : nil
    }

    private func restoreTracks() {
        guard let t = pendingTracks else { return }
        if Date() > t.until { pendingTracks = nil; return }
        let audioReady = t.audio < 0 || audioTracks.contains { $0.id == t.audio }
        let subtitleReady = t.subtitle < 0 ? !audioTracks.isEmpty : subtitleTracks.contains { $0.id == t.subtitle }
        guard audioReady && subtitleReady else { return }
        pendingTracks = nil
        if t.audio >= 0 && t.audio != currentAudio { setAudio(t.audio) }
        if t.subtitle != currentSubtitle && !subtitleTracks.isEmpty { setSubtitle(t.subtitle) }
    }

    // MARK: - Apple oynatıcısına devir (resim içinde resim, AirPlay)

    /// AVPlayer'ın açabileceği adres: Xtream canlıda .ts → .m3u8 (HLS); mkv/avi gibi biçimler desteklenmez.
    func avURL() -> URL? {
        guard let ch = current else { return nil }
        var s = ch.url
        let lower = s.lowercased()
        if isLive {
            if lower.contains("/live/") && lower.hasSuffix(".ts") {
                s = String(s.dropLast(3)) + ".m3u8"
            } else if lower.hasSuffix(".ts") {
                return nil
            }
        } else {
            let path = (URL(string: s)?.path ?? lower).lowercased()
            let ext = (path as NSString).pathExtension
            if ["mkv", "avi", "wmv", "flv", "webm", "mpg", "mpeg", "ts"].contains(ext) {
                // Xtream film/dizi adresleri genelde mp4'e de cevap vermez; bunlar desteklenmez
                return nil
            }
        }
        return URL(string: s)
    }

    /// Resim içinde resim / AirPlay neden açılamıyor (kullanıcıya gösterilecek metin)
    func avUnsupportedReason() -> String {
        guard let ch = current else { return "" }
        let path = (URL(string: ch.url)?.path ?? ch.url).lowercased()
        let ext = (path as NSString).pathExtension.uppercased()
        if isLive {
            return loc("Bu kanalın yayın biçimi (\(ext.isEmpty ? "TS" : ext)) Apple'ın oynatıcısında açılmıyor; resim içinde resim bu kanalda kullanılamaz.",
                       "This channel's stream format (\(ext.isEmpty ? "TS" : ext)) can't be opened by Apple's player, so Picture in Picture isn't available for it.")
        }
        return loc("Bu dosya \(ext.isEmpty ? "bu" : ext) biçiminde. Apple'ın oynatıcısı bu biçimi açamadığı için resim içinde resim yalnız MP4 film ve bölümlerde çalışır.",
                   "This file is \(ext.isEmpty ? "in an unsupported" : ext) format. Apple's player can't open it, so Picture in Picture only works for MP4 movies and episodes.")
    }

    func suspendForHandoff() {
        handoffActive = true
        if isLive { player.stop() } else { player.pause() }
        buffering = false
        errorText = nil
    }

    func resumeAfterHandoff(at seconds: Double?) {
        handoffActive = false
        if !isLive, let t = seconds, t > 1 { pendingStart = t }
        if let ch = current { open(ch) }
    }

    /// Küçük pencere kullanıcı tarafından kapatıldı: duraklatılmış say
    func handoffStoppedByUser() {
        handoffActive = false
        paused = true
        buffering = false
    }

    // MARK: - Görüntü oranı

    func cycleAspect() {
        let all = AspectMode.allCases
        let i = all.firstIndex(of: aspect) ?? 0
        setAspect(all[(i + 1) % all.count])
    }

    func setAspect(_ m: AspectMode) {
        aspect = m
        UserDefaults.standard.set(m.rawValue, forKey: "aspect_mode")
        applyAspect()
    }

    /// Görüntü alanının boyutu (doldur/uzat için ekran oranı)
    func setViewSize(_ s: CGSize) {
        guard s.width > 1, s.height > 1, s != viewSize else { return }
        viewSize = s
        if aspect == .fill || aspect == .stretch { applyAspect() }
    }

    private func applyAspect() {
        let screen = viewSize.width > 1 ? "\(Int(viewSize.width.rounded())):\(Int(viewSize.height.rounded()))" : "16:9"
        var crop = ""
        var ratio = ""
        switch aspect {
        case .fit: break
        case .fill: crop = screen
        case .stretch: ratio = screen
        case .r169: ratio = "16:9"
        case .r43: ratio = "4:3"
        }
#if VLC4
        // VLC 4: doldurmak için kırpma yerine "büyük kenara sığdır" kipi
        player.videoAspectRatio = ratio.isEmpty ? nil : ratio
        player.videoFitMode = aspect == .fill ? .larger : .smaller
        _ = crop
#else
        // VLC değeri kopyalar; boş metin = varsayılan
        let c = strdup(crop)!
        player.videoCropGeometry = c
        free(c)
        let r = strdup(ratio)!
        player.videoAspectRatio = r
        free(r)
#endif
    }

    // MARK: - Uyku zamanlayıcısı

    func setSleep(minutes: Int?) {
        sleepAtEnd = false
        if let m = minutes, m > 0 {
            sleepEnd = Date().addingTimeInterval(Double(m) * 60)
            sleepRemaining = m * 60
        } else {
            sleepEnd = nil
            sleepRemaining = nil
        }
    }

    func setSleepAtEnd() {
        sleepEnd = nil
        sleepRemaining = nil
        sleepAtEnd = true
    }

    func addSleep(minutes: Int) {
        guard let end = sleepEnd else { return }
        sleepEnd = end.addingTimeInterval(Double(minutes) * 60)
        sleepRemaining = Int(ceil(sleepEnd!.timeIntervalSinceNow))
    }

    var sleepActive: Bool { sleepEnd != nil || sleepAtEnd }

    private func fireSleep() {
        sleepEnd = nil
        sleepRemaining = nil
        sleepAtEnd = false
        player.stop()
        sleepFired = true
    }

    /// Bu oturumda kademeyi değiştirir (açılış kademesi Ayarlar'dan).
    func cycleBoost() {
        boost = (boost + 1) % 4
        applyBoost()
    }

    /// VLC sesi 100'ün üstünde yükseltir (en çok 200).
    private func applyBoost() {
        let levels: [Int32] = [100, 140, 170, 200]
        if let audio = player.audio as VLCAudio? {
            audio.volume = numericCast(levels[boost])
        }
    }

    // MARK: - İç işler

    private func open(_ ch: Channel) {
        errorText = nil
        buffering = true
        paused = false
        finished = false
        everPlayed = false
        startedAt = Date()
        note = nil
        retryAt = nil
        offlineTicks = 0
        playedSinceOpen = false
        healthyTicks = 0
        idleTicks = 0
        stallTicks = 0
        quietTicks = 0
        lastWork = 0
        lastRead = 0
        lastTime = 0
        moves = 0
        frozen = false
        audioTracks = []
        subtitleTracks = []
        currentAudio = -1
        currentSubtitle = -1
        boostApplied = false
        position = pendingStart
        workPosition = pendingStart
        duration = 0

        pendingTracks = nil
        guard let url = URL(string: ch.url) else {
            buffering = false
            errorText = loc("Yayın adresi geçersiz.", "The stream address is invalid.")
            return
        }
        let made: VLCMedia? = VLCMedia(url: url)
        guard let media = made else {
            buffering = false
            errorText = loc("Yayın adresi geçersiz.", "The stream address is invalid.")
            return
        }
        let d = UserDefaults.standard
        let buffer = (d.object(forKey: "buffer_ms") as? Int) ?? 1500
        media.addOption(":network-caching=\(buffer)")
        if let lang = d.string(forKey: "audio_lang"), !lang.isEmpty {
            media.addOption(lang == "tr" ? ":audio-language=tur,tr" : ":audio-language=eng,en")
        }
        if isLive {
            media.addOption(":live-caching=\(buffer)")
        }
        startTarget = nil
        startTries = 0
        if !isLive && pendingStart > 5 {
            // Kaldığın yerden başla
#if VLC4
            // VLC 4'te ":start-time" verilince süre ve konum o andan itibaren sayılıyor: kaydedilen yer
            // her seferinde geriye kayıyor, başa da sarılamıyordu. Bu yüzden film açılınca o ana gidilir.
            startTarget = pendingStart
#else
            media.addOption(":start-time=\(Int(pendingStart))")
#endif
        }
        pendingStart = 0
        player.media = media
        player.play()
        if !seekLater { goToStart() }
        if aspect != .fit { applyAspect() }
        updateNowPlaying()
    }

    /// İzleme süresi: uygulama içinde, küçük pencerede ve arka planda (ses) oynarken sayılır.
    /// İstatistik cihazda kalır; panele yalnız süre gider (Telemetry).
    private func countWatch() {
        let playingNow = handoffActive || player.isPlaying
        if playingNow != lastPlayingReported {
            lastPlayingReported = playingNow
            Task { @MainActor in Telemetry.shared.setPlaying(playingNow) }
        }
        guard playingNow, let ch = current else { return }
        watchHalfSeconds += 1
        guard watchHalfSeconds >= 20 else { return }
        watchHalfSeconds = 0
        let kind: WatchKind
        var title = ch.name
        if isLive {
            kind = .live
        } else if ch.key.hasPrefix("cu:") {
            // Tekrar izle: kanal adına say
            kind = .live
            title = ch.group.components(separatedBy: " · ").first ?? ch.group
        } else if seriesId != nil {
            kind = .ser
        } else {
            kind = .vod
        }
        Task { @MainActor in StatsStore.shared.add(kind, title: title, seconds: 10) }
    }

    private func tick() {
        ticks += 1
        if let end = sleepEnd {
            let left = Int(ceil(end.timeIntervalSinceNow))
            if left <= 0 {
                fireSleep()
                return
            }
            if left != sleepRemaining { sleepRemaining = left }
        }
        if sleepFired { return }
        countWatch()
#if VLC4
        if vlcPiPActive && ticks % 4 == 0 { vlcPiP?.invalidatePlaybackState() }
#endif
        if handoffActive {
            if buffering { buffering = false }
            return
        }
        if let at = retryAt {
            waitForRetry(at)
            return
        }
#if DEBUG
        logState()
#endif
        if player.isPlaying {
            idleTicks = 0
            if checkStall() { return }
            if !playedSinceOpen {
                // VLC daha bağlanırken de "oynuyor" der; görüntü ya da ses ilerlemeye başlayınca gerçekten oynuyordur
                guard moves >= 2 else {
                    if !buffering { buffering = true }
                    let passed = Date().timeIntervalSince(startedAt)
                    if passed > 40 || (passed > (everPlayed ? 15 : 25) && quietTicks >= 10) { timedOut() }
                    return
                }
                everPlayed = true
                playedSinceOpen = true
            }
            if !frozen {
                healthyTicks += 1
                // Dört saniye sorunsuz oynadıysa yeniden bağlanma tamamdır
                if healthyTicks == 8 { reconnects = 0; keptTracks = nil }
                if buffering { buffering = false }
                if note != nil { note = nil }
            }
            if errorText != nil { errorText = nil }
            if !boostApplied {
                applyBoost()
                boostApplied = true
            }
            if !isLive && !frozen { updateTime() }
            // Ses/altyazı izleri yayın başladıktan sonra gelir; ara ara tazele (arka planda görüntü izi kapalıyken dokunma)
            if !inBackground && (audioTracks.isEmpty || pendingTracks != nil || ticks % 8 == 0) { refreshTracks() }
            if pendingTracks != nil { restoreTracks() }
            if ticks % 10 == 0 { updateNowPlaying() }
            return
        }
        if errorText != nil || finished {
            if buffering { buffering = false }
            return
        }
        let st = player.state
#if VLC4
        // VLC 4'te "bitti" durumu yok: film sonunda durum "durdu" olur
        let ended = st == .stopped
#else
        let ended = st == .ended || st == .stopped
#endif
        if let target = startTarget, !seekLater, !everPlayed,
           st == .error || (ended && Date().timeIntervalSince(startedAt) > 3) {
            // İleri sararak açmak bu sunucuda olmadı: önce başlat, oynamaya başlayınca o ana git
            pendingStart = target
            seekLater = true
            if let ch = current { open(ch) }
            return
        }
        if st == .error {
            if recover() { return }
            failOpen()
        } else if ended {
            // Yeni açılan yayında oynatıcı ilk anda "durdu" görünebilir
            if everPlayed && !playedSinceOpen && Date().timeIntervalSince(startedAt) <= 3 { return }
            if !isLive && everPlayed && cutShort {
                // Film bitmeden kesildi: kaldığı yerden yeniden bağlan
                cutAt = position
                if recover() { return }
                fail(loc("Bağlantı koptu. Kaldığın yer kaydedildi.", "The connection was lost. Your place is saved."), check: true)
            } else if !isLive && everPlayed {
                // Film/bölüm bitti
                buffering = false
                if duration > 0 { position = duration }
                let autoNext = AppSettings.flag("auto_next", default: true)
                if sleepAtEnd {
                    fireSleep()
                } else if hasNext && autoNext {
                    next()
                } else {
                    finished = true
                    paused = true
                }
            } else if recover() {
                // Canlı yayın koptu: kendiliğinden yeniden bağlanıyor
                return
            } else if everPlayed {
                fail(loc("Yayın kesildi.", "The stream stopped."), check: true)
            } else if Date().timeIntervalSince(startedAt) > 3 {
                failOpen()
            }
        } else if st == .paused {
            if buffering { buffering = false }
            if !isLive { updateTime() }
        } else {
            if !paused && !buffering { buffering = true }
            idleTicks += 1
            let late = Date().timeIntervalSince(startedAt) > (everPlayed ? 15 : 25)
            // Oynarken takılıp 30 saniye dönmeyen yayın da yeniden açılır
            if !playedSinceOpen ? late : (!paused && idleTicks > 60) { timedOut() }
        }
    }

    private func timedOut() {
        player.stop()
        if recover() { return }
        fail(loc("Yayın zaman aşımına uğradı. Bağlantını ya da kanalı kontrol et.",
                 "The stream timed out. Check your connection or the channel."), check: true)
    }

    // MARK: - Kendiliğinden yeniden bağlanma

    /// Film sonuna gelmeden mi durdu (kaldığın yer kuralıyla aynı: %95 ya da son bir dakika bitmiş sayılır)
    private var cutShort: Bool {
        let total = max(duration, knownDuration)
        guard total > 0, position / total < 0.95, total - position > 60 else { return false }
        return !(playedSinceOpen && abs(position - cutAt) < 5)
    }

    /// Oynarken kopan yayını yeniden açmak üzere sıraya koyar. Deneme hakkı bittiyse false.
    private func recover() -> Bool {
        guard everPlayed, reconnects < PlayerModel.waits.count, current != nil else { return false }
        if !isLive {
            resumeAt = startTarget ?? position
            if duration > 0 { knownDuration = duration }
        }
        if playedSinceOpen && (currentAudio >= 0 || currentSubtitle >= 0) { keptTracks = (currentAudio, currentSubtitle) }
        let wait = PlayerModel.waits[reconnects]
        reconnects += 1
        offlineTicks = 0
        buffering = true
        note = reconnectNote
        retryAt = Date().addingTimeInterval(wait)
        // Beklerken bağlantı açık kalmasın (sağlayıcının aynı anda izleme sınırı). Küçük pencere açıkken
        // durdurma: pencere kapanabilir.
#if VLC4
        let small = vlcPiPActive
#else
        let small = false
#endif
        if !small && (wait > 0 || player.isPlaying) { player.stop() }
        return true
    }

    private var reconnectNote: String {
        NetWatch.shared.online ? loc("Yeniden bağlanılıyor…", "Reconnecting…")
                               : loc("İnternet bağlantısı yok. Gelince devam edecek.", "No internet connection. Playback will continue when it's back.")
    }

    private func waitForRetry(_ at: Date) {
        if !buffering { buffering = true }
        let n = reconnectNote
        if note != n { note = n }
        guard NetWatch.shared.online else {
            offlineTicks += 1
            // Beş dakika internet gelmediyse bırak
            if offlineTicks > 600 {
                retryAt = nil
                fail(loc("İnternet bağlantın yok. Bağlantı gelince tekrar dene.", "You're offline. Try again when your connection is back."))
            }
            return
        }
        guard Date() >= at, let ch = current else { return }
        let n0 = reconnects, kept = keptTracks, total = knownDuration, at0 = resumeAt
        pendingStart = isLive ? 0 : at0
        // Denemelerin yarısında önce başlatılıp sonra ilerletilir (bazı sunucular ileriden açmaya izin vermiyor)
        seekLater = n0 % 2 == 0
        open(ch)
        // open() sayaçları sıfırlar; bu bir devam denemesi
        reconnects = n0
        everPlayed = true
        note = n
        if !isLive { duration = total; position = at0 }
        if let k = kept { pendingTracks = (audio: k.audio, subtitle: k.subtitle, until: Date().addingTimeInterval(20)) }
    }

    /// VLC donan yayında da "oynuyor" der. Görüntü de ses de ilerlemiyor ve veri gelmiyorsa yayın donmuştur.
    private func checkStall() -> Bool {
#if !VLC4
        moves = 99
        return false
#else
        let c = counters()
        if c.read != lastRead { lastRead = c.read; quietTicks = 0 } else { quietTicks += 1 }
        let worked = c.work != lastWork
        // Süre yalnız oynamanın başladığını anlamaya yarar (ileri sarmada bir anda atlar, o sayılmaz);
        // donmuş yayında da ilerlediği için donma sayaçlardan anlaşılır
        let t = player.time.intValue
        if worked || (1..<3000).contains(t - lastTime) { moves += 1 }
        lastTime = t
        if worked {
            lastWork = c.work
            workPosition = startTarget ?? position
            stallTicks = 0
            frozen = false
            return false
        }
        // Daha hiç oynamadıysa süre sınırına tick bakar; sayaç hiç gelmiyorsa donma anlaşılamaz
        guard playedSinceOpen, lastWork > 0 else { return false }
        stallTicks += 1
        // Filmde VLC sayaçları 15 saniyeye kadar geç güncelleyebiliyor; düzgün oynayan filme dokunmamak için daha uzun beklenir
        if !frozen && stallTicks >= (isLive ? 4 : 40) {
            frozen = true
            healthyTicks = 0
            buffering = true
            if !isLive { position = workPosition }
        }
        // Veri hâlâ geliyorsa bağlantı yavaştır, arabelleğin dolmasını bekle
        let limit = isLive ? 16 : 56
        guard (stallTicks >= limit && quietTicks >= 12) || (stallTicks >= 80 && !inBackground) else { return false }
        if !isLive { position = workPosition }
        return recover()
#endif
    }

#if VLC4
    /// Yayının ilerlediğini gösteren sayaçlar: ağdan okunan veri; çözülen ve gösterilen görüntü + ses
    private func counters() -> (read: Int64, work: Int64) {
        guard let s = player.media?.statistics else { return (0, 0) }
        return (Int64(s.readBytes), Int64(s.displayedPictures) + Int64(s.decodedVideo) + Int64(s.decodedAudio) + Int64(s.playedAudioBuffers))
    }
#endif

#if DEBUG
    /// Deneme: -uiPlayerLog YES
    private func logState() {
        guard ticks % 2 == 0, UserDefaults.standard.bool(forKey: "uiPlayerLog") else { return }
#if VLC4
        let c = counters()
        NSLog("OYNATICI durum=%d oynuyor=%d zaman=%d okunan=%lld is=%lld konum=%.0f sure=%.0f deneme=%d takili=%d sessiz=%d",
              player.state.rawValue, player.isPlaying ? 1 : 0, player.time.intValue, c.read, c.work,
              position, duration, reconnects, stallTicks, quietTicks)
#endif
    }
#endif

    private func failOpen() {
        fail(isLive ? loc("Yayın açılamadı. Kanal şu an yayında olmayabilir.",
                          "Could not open the stream. The channel may be offline right now.")
                    : loc("Açılamadı. Sağlayıcı bu içeriği şu an göndermiyor olabilir.",
                          "Could not open this title. Your provider may not be sending it right now."), check: true)
    }

    private func goToStart() {
#if VLC4
        guard let target = startTarget else { return }
        player.time = VLCTime(int: Int32(target * 1000))
#endif
    }

    private func updateTime() {
        let t = Double(player.time.intValue) / 1000
        if let target = startTarget {
            // Kaldığın yere varana kadar ekrandaki konum değişmez (yanlış yer kaydedilmesin)
            if abs(t - target) < 10 {
                startTarget = nil
            } else if startTries < 12 {
                startTries += 1
                if startTries % 3 == 0 { goToStart() }
                return
            } else {
                // Sunucu ileri sarmaya izin vermiyor: baştan oynar
                startTarget = nil
            }
        }
        if t >= 0 { position = t }
        if let m = player.media as VLCMedia? {
            let len = Double(m.length.intValue) / 1000
            if len > 0 { duration = len }
        }
    }

    /// [check] açıksa sebep arkadan araştırılır, anlaşılırsa yazı onunla değişir
    private func fail(_ text: String, check: Bool = false) {
        buffering = false
        note = nil
        retryAt = nil
        errorText = text
        if !isLive && duration == 0 { duration = knownDuration }
        guard check, let address = current?.url else { return }
        let live = isLive
        Task { @MainActor [weak self] in
            // Oynatıcının bağlantısı kapansın (sağlayıcının aynı anda izleme sınırı)
            try? await Task.sleep(nanoseconds: 700_000_000)
            let reason = await StreamCheck.reason(address, live: live)
            guard let self, let reason, self.errorText == text, self.current?.url == address else { return }
            self.errorText = reason
        }
    }

    func refreshTracks() {
#if VLC4
        func opts(_ t: [VLCMediaPlayer.Track]) -> [TrackOption] {
            var out = [TrackOption(id: -1, name: loc("Kapalı", "Off"))]
            for (i, tr) in t.enumerated() {
                let n = tr.trackName
                out.append(TrackOption(id: Int32(i), name: n.isEmpty ? loc("İz \(i + 1)", "Track \(i + 1)") : n))
            }
            return out
        }
        let a = player.audioTracks, s = player.textTracks
        audioTracks = a.isEmpty ? [] : opts(a)
        subtitleTracks = s.isEmpty ? [] : opts(s)
        currentAudio = Int32(a.firstIndex(where: { $0.isSelected }) ?? -1)
        currentSubtitle = Int32(s.firstIndex(where: { $0.isSelected }) ?? -1)
#else
        audioTracks = PlayerModel.tracks(names: player.audioTrackNames, ids: player.audioTrackIndexes)
        subtitleTracks = PlayerModel.tracks(names: player.videoSubTitlesNames, ids: player.videoSubTitlesIndexes)
        currentAudio = player.currentAudioTrackIndex
        currentSubtitle = player.currentVideoSubTitleIndex
#endif
    }

    private static func tracks(names: [Any], ids: [Any]) -> [TrackOption] {
        var out: [TrackOption] = []
        for (i, idAny) in ids.enumerated() {
            guard let n = idAny as? NSNumber else { continue }
            let id = n.int32Value
            var name = i < names.count ? ((names[i] as? String) ?? "") : ""
            if id < 0 {
                name = loc("Kapalı", "Off")
            } else if name.isEmpty {
                name = loc("İz \(i)", "Track \(i)")
            }
            out.append(TrackOption(id: id, name: name))
        }
        return out
    }
}

/// "1:05:09" ya da "12:34"
func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let s = Int(seconds)
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    return h > 0 ? "\(h):\(two(m)):\(two(sec))" : "\(m):\(two(sec))"
}
