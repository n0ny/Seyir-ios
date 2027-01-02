import SwiftUI
import ImageIO

/// Afiş ve logolar: inen görsel gösterileceği boyuta küçültülür ve bellekte tutulur; hızlı kaydırınca yarıda
/// kalan indirme sayfa yeniden görününce baştan denenir. (AsyncImage yarıda kalınca boş kutu bırakıyordu.)
final class ImageStore {
    static let shared = ImageStore()
    private let memory = NSCache<NSString, UIImage>()

    private init() { memory.totalCostLimit = 96 * 1024 * 1024 }

    private static func key(_ url: URL, _ pixels: Int) -> NSString { "\(pixels)|\(url.absoluteString)" as NSString }

    func cached(_ url: URL, pixels: Int) -> UIImage? { memory.object(forKey: ImageStore.key(url, pixels)) }

    func load(_ url: URL, pixels: Int) async -> UIImage? {
        if let i = cached(url, pixels: pixels) { return i }
        guard let (data, _) = try? await URLSession.shared.data(from: url), !Task.isCancelled else { return nil }
        guard let image = await Task.detached(priority: .userInitiated, operation: { ImageStore.decode(data, pixels) }).value else { return nil }
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale) * 4
        memory.setObject(image, forKey: ImageStore.key(url, pixels), cost: cost)
        return image
    }

    private static func decode(_ data: Data, _ pixels: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return UIImage(data: data) }
        return UIImage(cgImage: cg)
    }
}

/// Görsel gelene kadar (ya da hiç gelmezse) [placeholder] görünür
struct RemoteImage<Shown: View, Empty: View>: View {
    let url: URL?
    /// Uzun kenarın en fazla piksel sayısı
    let pixels: Int
    let content: (Image) -> Shown
    let placeholder: () -> Empty

    init(url: URL?, pixels: Int, @ViewBuilder content: @escaping (Image) -> Shown, @ViewBuilder placeholder: @escaping () -> Empty) {
        self.url = url
        self.pixels = pixels
        self.content = content
        self.placeholder = placeholder
    }

    @State private var loaded: (url: URL, image: UIImage)?

    private var image: UIImage? {
        guard let url else { return nil }
        if let l = loaded, l.url == url { return l.image }
        return ImageStore.shared.cached(url, pixels: pixels)
    }

    var body: some View {
        ZStack {
            if let i = image { content(Image(uiImage: i)) } else { placeholder() }
        }
        .task(id: url) {
            guard let url, image == nil else { return }
            for wait in [0, 2, 6] {
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000_000) }
                if Task.isCancelled { return }
                if let i = await ImageStore.shared.load(url, pixels: pixels) {
                    loaded = (url, i)
                    return
                }
            }
        }
    }
}
