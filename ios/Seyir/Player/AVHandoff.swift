import SwiftUI
import AVKit
import AVFoundation
#if VLC4
import VLCKit
#endif

/// Resim içinde resim ve AirPlay için yayını geçici olarak Apple oynatıcısına (AVPlayer) devreder.
/// VLC bu ikisini desteklemiyor; HLS (m3u8) kanallar ve mp4 filmler AVPlayer ile açılabilir.
/// Bitince VLC kaldığı yerden devam eder.
final class AVHandoff: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    enum Mode { case none, pip, airplay }

    @Published private(set) var mode: Mode = .none
    @Published var message: String?

    let player = AVPlayer()
    weak var model: PlayerModel?

    private var pip: AVPictureInPictureController?
    private var possibleObs: NSKeyValueObservation?
    private var routeObs: NSObjectProtocol?
    private var pendingPiP = false
    private var restoring = false

    var pipSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    func attach(layer: AVPlayerLayer) {
        layer.player = player
        guard pip == nil, pipSupported, let c = AVPictureInPictureController(playerLayer: layer) else { return }
        c.delegate = self
        pip = c
        possibleObs = c.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] ctrl, _ in
            DispatchQueue.main.async {
                guard let self, self.pendingPiP, ctrl.isPictureInPicturePossible else { return }
                self.pendingPiP = false
                ctrl.startPictureInPicture()
            }
        }
    }

    // MARK: - Resim içinde resim

    func togglePiP() {
#if VLC4
        // VLC 4: küçük pencereyi VLC kendisi açar, her dosya türünde çalışır
        if mode == .none, let m = model, let c = m.vlcPiP {
            if m.vlcPiPActive { c.stopPictureInPicture() } else { c.startPictureInPicture() }
            return
        }
#endif
        if mode == .pip {
            pip?.stopPictureInPicture()
            return
        }
        guard let model, let url = model.avURL() else {
            message = model?.avUnsupportedReason() ?? ""
            return
        }
        begin(url: url, mode: .pip)
        pendingPiP = true
        if pip?.isPictureInPicturePossible == true {
            pendingPiP = false
            pip?.startPictureInPicture()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.pendingPiP else { return }
            self.pendingPiP = false
            self.end(resume: true)
            self.message = loc("Resim içinde resim başlatılamadı; bu yayın Apple oynatıcısında açılmadı.",
                               "Couldn't start Picture in Picture; this stream didn't open in Apple's player.")
        }
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        restoring = true
        completionHandler(true)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        guard mode == .pip else { return }
        if restoring || UIApplication.shared.applicationState == .active {
            end(resume: true)
        } else {
            // Küçük pencere kapatıldı: oynatma durur
            end(resume: false)
            model?.handoffStoppedByUser()
        }
        restoring = false
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        pendingPiP = false
        end(resume: true)
        message = error.localizedDescription
    }

    // MARK: - AirPlay

    /// Ses çıkışı AirPlay'e (Apple TV, akıllı TV) geçince görüntü de gitsin diye Apple oynatıcısına geçilir.
    func observeRoutes() {
        guard routeObs == nil else { return }
        routeObs = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.routeChanged()
        }
        routeChanged()
    }

    private func routeChanged() {
        let airplay = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
        if airplay && mode == .none {
            guard let url = model?.avURL() else {
                message = loc("AirPlay: bu yayın biçiminde yalnız ses gönderilebilir. Görüntü için Denetim Merkezi > Ekran Yansıtma'yı kullanın.",
                              "AirPlay: only audio can be sent for this stream format. For video use Control Center > Screen Mirroring.")
                return
            }
            begin(url: url, mode: .airplay)
        } else if !airplay && mode == .airplay {
            end(resume: true)
        }
    }

    // MARK: - Ortak

    private func begin(url: URL, mode newMode: Mode) {
        guard let model else { return }
        let start: Double? = model.isLive ? nil : model.position
        model.suspendForHandoff()
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        if let s = start, s > 1 {
            player.seek(to: CMTime(seconds: s, preferredTimescale: 600))
        }
        player.play()
        mode = newMode
    }

    func end(resume: Bool) {
        let t = player.currentTime().seconds
        player.pause()
        player.replaceCurrentItem(with: nil)
        let was = mode
        mode = .none
        if resume && was != .none {
            model?.resumeAfterHandoff(at: t.isFinite ? t : nil)
        }
    }

    func stopAll() {
        pendingPiP = false
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        possibleObs = nil
        if let o = routeObs { NotificationCenter.default.removeObserver(o) }
        routeObs = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        mode = .none
    }
}

/// AVPlayer görüntü katmanı (resim içinde resim için ekranda bulunmalı)
final class AVLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct AVLayerHost: UIViewRepresentable {
    let handoff: AVHandoff

    func makeUIView(context: Context) -> AVLayerView {
        let v = AVLayerView()
        v.backgroundColor = .black
        v.isUserInteractionEnabled = false
        v.playerLayer.videoGravity = .resizeAspect
        handoff.attach(layer: v.playerLayer)
        return v
    }

    func updateUIView(_ uiView: AVLayerView, context: Context) {}
}

/// AirPlay cihaz seçici
struct RoutePicker: UIViewRepresentable {
    var tint: UIColor = .white
    var active: UIColor = .systemBlue

    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = tint
        v.activeTintColor = active
        v.prioritizesVideoDevices = true
        v.backgroundColor = .clear
        return v
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tint
        uiView.activeTintColor = active
    }
}
