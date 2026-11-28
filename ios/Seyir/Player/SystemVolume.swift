import SwiftUI
import MediaPlayer
import AVFoundation

/// Sistem ses düzeyi: parmakla kaydırarak ayarlamak için gizli MPVolumeView kullanılır
/// (görünüm ekrandayken iOS'un ses kutusu da çıkmaz).
final class SystemVolume {
    static let shared = SystemVolume()
    let view: MPVolumeView = {
        let v = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        v.alpha = 0.01
        v.isUserInteractionEnabled = false
        return v
    }()

    private var slider: UISlider? { view.subviews.compactMap { $0 as? UISlider }.first }

    var current: Float { AVAudioSession.sharedInstance().outputVolume }

    func set(_ value: Float) {
        slider?.setValue(min(max(value, 0), 1), animated: false)
    }
}

struct SystemVolumeHost: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView { SystemVolume.shared.view }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}
