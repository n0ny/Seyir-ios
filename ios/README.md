# Seyir IPTV – iOS

SwiftUI + VLCKit (MobileVLCKit). Android kodundan bağımsızdır; Android derlemesini etkilemez.

## Derleme
- GitHub Actions: `.github/workflows/ios.yml` — yalnızca `ios/**` değişince çalışır (macOS sunucusu).
- Adımlar: XcodeGen (`project.yml`'dan Xcode projesi) → `pod install` (MobileVLCKit) → imzasız Release derlemesi → `Seyir-iOS-0.1.N.ipa`.
- IPA, Actions sayfasında "Artifacts" altında ve Releases'ta `ios-0.1.N` etiketiyle çıkar.
- Kurulum: Sideloadly ile kendi Apple hesabınla imzala (ücretsiz hesapta 7 günde bir yeniden imza).
- Commit mesajına `[skip ci]` yazılırsa derleme atlanır. macOS dakikası 10 kat sayılır: değişiklikleri toplu gönder.

## Klasörler
- `Seyir/App` – giriş noktası, sekmeler
- `Seyir/Data` – modeller, M3U ayrıştırıcı, Xtream API, depolama (AppStore), ayarlar
- `Seyir/Player` – VLC oynatıcı ve ekranı
- `Seyir/Views` – karşılama, liste ekle, canlı kanallar, ayarlar, Hakkında
- `Seyir/Theme` – 6 tema
- `Seyir/Resources` – imza yazı tipi (Caveat, OFL; yalnız "Barış Güreşçi" harfleri var)
- `Seyir/Util` – `loc("Türkçe", "English")`, Türkçe karakter duyarsız arama

## Gizlilik
Liste adresi, kullanıcı adı ve şifre yalnızca cihazda (Application Support) saklanır, hiçbir yere gönderilmez.
