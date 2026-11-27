import Foundation
import MobileVLCKit

struct TrackOption: Identifiable, Hashable {
    let id: Int32
    let name: String
}

/// VLC motoruyla oynatıcı. Ana iş parçacığında kullanılır.
final class PlayerModel: ObservableObject {
    let player = VLCMediaPlayer()

    @Published private(set) var list: [Channel]
    @Published private(set) var index: Int
    @Published private(set) var buffering = true
    @Published private(set) var errorText: String?
    @Published private(set) var paused = false
    @Published private(set) var audioTracks: [TrackOption] = []
    @Published private(set) var subtitleTracks: [TrackOption] = []
    @Published private(set) var currentAudio: Int32 = -1
    @Published private(set) var currentSubtitle: Int32 = -1
    /// Ses güçlendirici: 0 kapalı, 1-2-3 seviye (cihazda saklanır)
    @Published private(set) var boost: Int = min(max(UserDefaults.standard.integer(forKey: "boost"), 0), 3)

    private var timer: Timer?
    private var startedAt = Date()
    private var everPlayed = false
    private var reconnects = 0
    private var ticks = 0
    private var boostApplied = false

    init(list: [Channel], index: Int) {
        self.list = list
        self.index = list.indices.contains(index) ? index : 0
    }

    var current: Channel? { list.indices.contains(index) ? list[index] : nil }
    var canSwitch: Bool { list.count > 1 }

    func start() {
        play(at: index)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player.stop()
    }

    func play(at i: Int) {
        guard list.indices.contains(i) else { return }
        index = i
        reconnects = 0
        open(list[i])
    }

    func next() {
        guard canSwitch else { return }
        play(at: (index + 1) % list.count)
    }

    func previous() {
        guard canSwitch else { return }
        play(at: (index - 1 + list.count) % list.count)
    }

    func retry() {
        reconnects = 0
        if let ch = current { open(ch) }
    }

    func togglePause() {
        if player.isPlaying {
            player.pause()
            paused = true
        } else {
            player.play()
            paused = false
        }
    }

    func setAudio(_ id: Int32) {
        player.currentAudioTrackIndex = id
        currentAudio = id
    }

    func cycleBoost() {
        boost = (boost + 1) % 4
        UserDefaults.standard.set(boost, forKey: "boost")
        applyBoost()
    }

    /// VLC sesi 100'ün üstünde yükseltir (en çok 200).
    private func applyBoost() {
        let levels: [Int32] = [100, 140, 170, 200]
        if let audio = player.audio as VLCAudio? {
            audio.volume = numericCast(levels[boost])
        }
    }

    func setSubtitle(_ id: Int32) {
        player.currentVideoSubTitleIndex = id
        currentSubtitle = id
    }

    // MARK: - İç işler

    private func open(_ ch: Channel) {
        errorText = nil
        buffering = true
        paused = false
        everPlayed = false
        startedAt = Date()
        audioTracks = []
        subtitleTracks = []
        currentAudio = -1
        currentSubtitle = -1
        boostApplied = false

        guard let url = URL(string: ch.url) else {
            buffering = false
            errorText = loc("Yayın adresi geçersiz.", "The stream address is invalid.")
            return
        }
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=1500")
        media.addOption(":live-caching=1500")
        player.media = media
        player.play()
    }

    private func tick() {
        ticks += 1
        if player.isPlaying {
            everPlayed = true
            reconnects = 0
            if buffering { buffering = false }
            if errorText != nil { errorText = nil }
            if !boostApplied {
                applyBoost()
                boostApplied = true
            }
            // Ses/altyazı izleri yayın başladıktan sonra gelir; ara ara tazele
            if audioTracks.isEmpty || ticks % 8 == 0 { refreshTracks() }
            return
        }
        if errorText != nil {
            if buffering { buffering = false }
            return
        }
        switch player.state {
        case .error:
            fail(loc("Yayın açılamadı. Kanal şu an yayında olmayabilir.",
                     "Could not open the stream. The channel may be offline right now."))
        case .ended, .stopped:
            if everPlayed && reconnects < 3, let ch = current {
                // Canlı yayın koptu: kendiliğinden yeniden bağlan
                reconnects += 1
                let saved = reconnects
                open(ch)
                reconnects = saved
                everPlayed = true
            } else if everPlayed {
                fail(loc("Yayın kesildi.", "The stream stopped."))
            } else if Date().timeIntervalSince(startedAt) > 3 {
                fail(loc("Yayın açılamadı. Kanal şu an yayında olmayabilir.",
                         "Could not open the stream. The channel may be offline right now."))
            }
        case .paused:
            if buffering { buffering = false }
        default:
            if !paused && !buffering { buffering = true }
            if (!everPlayed || reconnects > 0) && Date().timeIntervalSince(startedAt) > 25 {
                player.stop()
                fail(loc("Yayın zaman aşımına uğradı. Bağlantını ya da kanalı kontrol et.",
                         "The stream timed out. Check your connection or the channel."))
            }
        }
    }

    private func fail(_ text: String) {
        buffering = false
        errorText = text
    }

    func refreshTracks() {
        audioTracks = PlayerModel.tracks(names: player.audioTrackNames, ids: player.audioTrackIndexes)
        subtitleTracks = PlayerModel.tracks(names: player.videoSubTitlesNames, ids: player.videoSubTitlesIndexes)
        currentAudio = player.currentAudioTrackIndex
        currentSubtitle = player.currentVideoSubTitleIndex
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
