import UIKit

#if VLC4
import VLCKit

/// VLC 4 resim içinde resim: görüntü yüzeyi. Bu protokole uyan yüzey verilince
/// VLC her biçimde (mkv, ts, mp4…) küçük pencere açabiliyor.
/// VLC 4 görüntüyü yüzeye alt görünüm olarak ekler; döndürmede boyutu takip etsin.
class VLCSurfaceView: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        for v in subviews where v.frame != bounds { v.frame = bounds }
    }
}

final class VLCPiPView: VLCSurfaceView, VLCPictureInPictureDrawable {
    var controller: VLCPictureInPictureMediaControlling?
    var onReady: ((VLCPictureInPictureWindowControlling) -> Void)?

    func mediaController() -> VLCPictureInPictureMediaControlling! {
        controller
    }

    func pictureInPictureReady() -> ((VLCPictureInPictureWindowControlling?) -> Void)! {
        return { [weak self] ctrl in
            guard let ctrl else { return }
            DispatchQueue.main.async { self?.onReady?(ctrl) }
        }
    }
}

/// Küçük penceredeki oynat/duraklat/ileri-geri düğmeleri buraya gelir.
final class VLCPiPMediaController: NSObject, VLCPictureInPictureMediaControlling {
    private weak var model: PlayerModel?

    init(model: PlayerModel) {
        self.model = model
    }

    func play() {
        DispatchQueue.main.async { [weak self] in
            guard let m = self?.model, !m.player.isPlaying else { return }
            m.togglePause()
        }
    }

    func pause() {
        DispatchQueue.main.async { [weak self] in
            guard let m = self?.model, m.player.isPlaying else { return }
            m.togglePause()
        }
    }

    func seek(by offset: Int64, completion: (() -> Void)!) {
        guard let p = model?.player else { completion?(); return }
        p.jump(withOffset: Int32(offset), completion: completion)
    }

    func mediaLength() -> Int64 {
        guard let m = model, !m.isLive else { return 0 }
        return model?.player.media?.length.value?.int64Value ?? 0
    }

    func mediaTime() -> Int64 {
        model?.player.time.value?.int64Value ?? 0
    }

    func isMediaSeekable() -> Bool {
        guard let m = model, !m.isLive else { return false }
        return m.player.isSeekable
    }

    func isMediaPlaying() -> Bool {
        model?.player.isPlaying ?? false
    }
}
#endif
