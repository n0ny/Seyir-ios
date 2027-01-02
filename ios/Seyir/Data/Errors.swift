import Foundation

/// Hataları kullanıcının anlayacağı dile çevirir. Sorun sağlayıcıdaysa bunu açıkça söyler.
enum Errors {
    static func describe(_ error: Error) -> String {
        if let e = error as? AppError {
            if case .http(let code) = e { return describe(code: code) }
            return e.localizedDescription
        }
        guard let e = error as? URLError else { return error.localizedDescription }
        switch e.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return loc("İnternet bağlantın yok.", "You're offline.")
        case .cannotFindHost, .dnsLookupFailed:
            return loc("Sunucu adresi bulunamadı. Adresi kontrol et ya da internet bağlantını dene.",
                       "Server address not found. Check the address or your internet connection.")
        case .timedOut, .cannotConnectToHost:
            return loc("Sağlayıcının sunucusu yanıt vermiyor. Sorun uygulamadan değil, sunucudan kaynaklanıyor. Biraz sonra tekrar dene.",
                       "Your provider's server isn't responding. The problem is with the server, not the app. Try again a little later.")
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .clientCertificateRejected, .clientCertificateRequired:
            return loc("Güvenli bağlantı kurulamadı. Adresi kontrol et.", "A secure connection couldn't be made. Check the address.")
        case .networkConnectionLost:
            return loc("Bağlantı kesildi. İnternet bağlantını kontrol edip tekrar dene.",
                       "The connection was lost. Check your internet connection and try again.")
        default:
            return e.localizedDescription
        }
    }

    static func describe(code: Int) -> String {
        switch code {
        case 401, 403:
            return loc("Kullanıcı adı ya da şifre hatalı, ya da aboneliğinin süresi dolmuş. Sağlayıcınla görüş.",
                       "Wrong username or password, or your subscription has expired. Contact your provider.")
        case 404:
            return loc("Liste bu adreste bulunamadı. Adresi kontrol et.", "No list was found at this address. Check the address.")
        case 429:
            return loc("Sağlayıcı çok fazla istek aldığı için bağlantıyı geçici olarak engelledi. Birkaç dakika sonra dene.",
                       "Your provider is temporarily blocking connections because of too many requests. Try again in a few minutes.")
        case 500..<600:
            return loc("Sağlayıcının sunucusunda bir sorun var (hata \(code)). Sorun uygulamadan kaynaklanmıyor.",
                       "Your provider's server has a problem (error \(code)). The problem isn't caused by the app.")
        default:
            return loc("Sunucu beklenmeyen bir yanıt verdi (hata \(code)).", "The server sent an unexpected response (error \(code)).")
        }
    }

    /// Adres http/https farkından açılmamış olabilir mi? Şifre ve abonelik hatalarında öteki hâli denenmez.
    static func maybeWrongScheme(_ error: Error) -> Bool {
        if let e = error as? AppError {
            switch e {
            case .http(let code): return code == 400 || code == 404 || code == 426 || (500..<600).contains(code)
            case .format, .empty: return true
            default: return false
            }
        }
        if let e = error as? URLError {
            switch e.code {
            case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .cannotFindHost, .dnsLookupFailed, .cancelled: return false
            default: return true
            }
        }
        return false
    }

    /// İki hâli de açılmadıysa: ilki hiç yanıt alamadıysa ama ikincisinde sunucu konuştuysa ikincisi yol gösterir
    static func moreHelpful(_ first: Error, _ second: Error) -> Error {
        first is URLError && second is AppError ? second : first
    }
}
