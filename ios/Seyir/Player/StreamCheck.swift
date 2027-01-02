import Foundation
import Network

/// İnternet var mı (yayın koptuğunda bağlantının gelmesi beklensin diye)
final class NetWatch {
    static let shared = NetWatch()
    private var reachable = true
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] p in
            let on = p.status != .unsatisfied
            DispatchQueue.main.async { self?.reachable = on }
        }
        monitor.start(queue: DispatchQueue(label: "seyir.ag"))
    }

    var online: Bool {
#if DEBUG
        // Deneme: -uiOffline 60 → ilk oynatmadan sonra 60 saniye internet yokmuş gibi
        let fake = UserDefaults.standard.double(forKey: "uiOffline")
        if fake > 0 && Date().timeIntervalSince(born) < fake { return false }
#endif
        return reachable
    }
#if DEBUG
    private let born = Date()
#endif
}

/// VLC yayının neden açılmadığını söylemez. Açılmayan adrese bir kez de buradan sorulur ve sebep kullanıcıya yazılır.
enum StreamCheck {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        c.timeoutIntervalForResource = 12
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// Sebep anlaşılamazsa nil
    static func reason(_ address: String, live: Bool) async -> String? {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        var request = URLRequest(url: url)
        // Oynatıcıyla aynı kimlik: bazı sunucular tanımadığı uygulamayı geri çeviriyor
        request.setValue("VLC/4.0.0-dev LibVLC/4.0.0-dev", forHTTPHeaderField: "User-Agent")
        do {
            let (bytes, response) = try await session.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else { return nil }
            if !(200..<300).contains(http.statusCode) { return describe(code: http.statusCode, live: live) }
            var head: [UInt8] = []
            for try await b in bytes {
                head.append(b)
                if head.count >= 256 { break }
            }
            // Sunucu "tamam" deyip yayın yerine boş ya da bir web sayfası gönderiyorsa yayın kapalıdır
            let text = String(decoding: head, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if head.isEmpty || (text.hasPrefix("<") && !text.contains("MPD")) { return closed }
            return nil
        } catch let e as URLError {
            switch e.code {
            case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
                return loc("İnternet bağlantın yok. Bağlantı gelince tekrar dene.", "You're offline. Try again when your connection is back.")
            case .cancelled:
                return nil
            case .badServerResponse, .cannotParseResponse, .zeroByteResource:
                return closed
            default:
                return noAnswer
            }
        } catch {
            return nil
        }
    }

    private static var closed: String {
        loc("Sağlayıcı bu yayını göndermiyor. Yayın kapalı olabilir; biraz sonra tekrar dene.",
            "Your provider isn't sending this stream. It may be offline; try again a little later.")
    }

    private static var noAnswer: String {
        loc("Yayın sunucusu yanıt vermiyor. Sorun uygulamadan değil, sağlayıcıdan kaynaklanıyor.",
            "The streaming server isn't responding. The problem is with your provider, not the app.")
    }

    private static func describe(code: Int, live: Bool) -> String {
        switch code {
        case 401, 403:
            return live
                ? loc("Sağlayıcı bu kanala izin vermiyor (hata \(code)). Aboneliğin bu kanalı kapsamıyor ya da aynı anda izleme sınırın dolmuş olabilir.",
                      "Your provider denied access to this channel (error \(code)). Your subscription may not include it, or you may have reached your limit of simultaneous streams.")
                : loc("Sağlayıcı bu içeriğe izin vermiyor (hata \(code)). Aboneliğin kapsamıyor ya da aynı anda izleme sınırın dolmuş olabilir.",
                      "Your provider denied access to this title (error \(code)). Your subscription may not include it, or you may have reached your limit of simultaneous streams.")
        case 404, 410:
            return live
                ? loc("Kanal sağlayıcının sunucusunda bulunamadı (hata \(code)). Kapatılmış ya da adresi değişmiş olabilir. Listeyi yenilemeyi dene.",
                      "The channel wasn't found on your provider's server (error \(code)). It may have been removed or its address may have changed. Try refreshing the list.")
                : loc("Bu içerik sağlayıcının sunucusunda bulunamadı (hata \(code)). Listeyi yenilemeyi dene.",
                      "This title wasn't found on your provider's server (error \(code)). Try refreshing the list.")
        default:
            return Errors.describe(code: code)
        }
    }
}
