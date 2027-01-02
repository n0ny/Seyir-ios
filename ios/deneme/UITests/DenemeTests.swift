import XCTest

final class DenemeTests: XCTestCase {
    let app = XCUIApplication()
    var env: [String: String] { ProcessInfo.processInfo.environment }

    override func setUp() { continueAfterFailure = true }

    func shot(_ n: String) {
        let d = XCUIScreen.main.screenshot().pngRepresentation
        if let dir = env["SHOTS"] { try? d.write(to: URL(fileURLWithPath: "\(dir)/\(n).png")) }
        print("ADIM \(n)")
    }

    func ok(_ c: Bool, _ m: String) { print("ADIM \(c ? "TAMAM" : "HATA") \(m)"); XCTAssertTrue(c, m) }
    func wait(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    func start(_ extra: [String], reset: Bool = false) {
        app.launchArguments = ["-uiDemo", "YES", "-uiXtream", "http://127.0.0.1:8001", "-language", "tr", "-AppleLanguages", "(tr)",
                               "-resume_on_launch", "NO", "-epg_enabled", "NO", "-uiTmdb", "http://127.0.0.1:8001/tmdb.php"] + extra
        app.launch()
        wait(6)
        dismissAlerts()
    }

    func dismissAlerts() {
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for t in ["İzin Verme", "Don’t Allow", "Don't Allow", "İzin Ver", "Allow"] {
            let b = sb.alerts.buttons[t]
            if b.exists { b.tap(); wait(1); print("ADIM uyarı kapatıldı \(t)") }
        }
        for t in ["Sonra", "Şimdi değil", "Daha sonra", "Not now", "Kapat"] where app.buttons[t].exists && app.buttons[t].isHittable {
            app.buttons[t].tap(); wait(1)
        }
    }

    func chip(_ n: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", n)).firstMatch }
    func tab(_ n: String) {
        if app.navigationBars["Ayarlar"].exists { app.navigationBars["Ayarlar"].buttons["Geri"].tap(); wait(0.8) }
        if n == "Ayarlar" { app.buttons["Ayarlar"].firstMatch.tap() } else { app.tabBars.buttons[n].tap() }
        wait(1.2)
    }

    func scrollTo(_ e: XCUIElement, max: Int = 14) -> Bool {
        for _ in 0..<max {
            if e.exists && e.isHittable && e.frame.maxY < app.frame.height - 110 { return true }
            app.swipeUp(velocity: 500); wait(0.5)
        }
        return e.exists && e.isHittable
    }

    /// Yeni kurulum: giriş ekranı, formla liste ekleme, ana sayfa
    func test0Giris() {
        app.launchArguments = ["-language", "tr", "-AppleLanguages", "(tr)", "-epg_enabled", "NO"]
        app.launch(); wait(4)
        shot("00-giris")
        app.segmentedControls.buttons["Dosya"].tap(); wait(0.6)
        shot("00-giris-dosya")
        app.segmentedControls.buttons["Xtream Codes"].tap(); wait(0.5)
        app.swipeUp(); wait(0.8)
        shot("00-giris-alt")
        app.swipeUp(); wait(0.8)
        shot("00-giris-son")
        app.swipeDown(); app.swipeDown(); wait(0.8)
        let f = app.textFields
        f.element(boundBy: 1).tap(); f.element(boundBy: 1).typeText("http://127.0.0.1:8001")
        f.element(boundBy: 2).tap(); f.element(boundBy: 2).typeText("u")
        shot("00-klavye")
        app.secureTextFields.firstMatch.tap(); app.secureTextFields.firstMatch.typeText("p\n"); wait(0.6)
        let b = app.buttons["Bağlan"]
        for _ in 0..<3 where !b.isHittable { app.swipeUp(velocity: 400); wait(0.5) }
        b.tap(); wait(5)
        shot("00-eklendi")
        dismissAlerts(); wait(1)
        shot("00-ana-sayfa")
        app.swipeUp(); wait(1)
        shot("00-ana-sayfa-2")
        app.terminate()
    }

    /// Yavaş makinede uzun basma bazen dokunma sayılıyor
    func basili(_ e: XCUIElement) {
        for _ in 0..<3 { e.press(forDuration: 1.6); wait(1); if app.buttons["Gizle"].exists { return } }
    }

    func test1Kategoriler() {
        start([]); tab("Canlı")
        shot("01-canli")
        let d = chip("Deneme")
        ok(d.exists, "Deneme çipi var")
        basili(d)
        shot("02-menu")
        app.buttons["Gizle"].tap(); wait(1.2)
        shot("03-gizlendi")
        ok(!chip("Deneme").exists, "Deneme gizlendi")
        ok(!app.staticTexts["Ses AC3"].exists, "gizlenen kategorinin kanalı Tümü'nde yok")
        app.buttons["Geri al"].tap(); wait(1.2)
        ok(chip("Deneme").exists, "geri geldi")
        basili(chip("Haber"))
        app.buttons["En başa al"].tap(); wait(1.2)
        ok(chip("Haber").frame.minX < chip("Ulusal").frame.minX, "Haber başa geçti")
        shot("04-basa")
        basili(chip("Ulusal"))
        app.buttons["Sırasını değiştir"].tap(); wait(1.8)
        shot("05-duzenle")
        let eyes = app.buttons.matching(NSPredicate(format: "label == 'Gizle'"))
        print("ADIM göz sayısı \(eyes.count)")
        eyes.element(boundBy: 2).tap(); wait(0.8)
        let handles = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'sırala' OR label CONTAINS[c] 'reorder'"))
        print("ADIM tutamaç sayısı \(handles.count)")
        if handles.count > 4 {
            handles.element(boundBy: 4).press(forDuration: 0.6, thenDragTo: handles.element(boundBy: 0)); wait(1)
        }
        if handles.count <= 4 {
            // Tutamaç erişilebilirlikte görünmüyorsa satırın sağ ucundan sürükle
            let rows = app.cells
            let a = rows.element(boundBy: 5).coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5))
            let b = rows.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.2))
            a.press(forDuration: 0.7, thenDragTo: b); wait(1)
            print("ADIM elle sürüklendi")
        }
        shot("06-duzenlendi")
        app.buttons["Bitti"].tap(); wait(1.2)
        shot("07-canli-son")
        app.terminate()
        start([]); tab("Canlı")
        shot("08-yeniden-acilis")
    }

    func test2FilmSiralama() {
        start([])
        tab("Filmler"); wait(2)
        shot("10-filmler")
        app.buttons["Sırala"].firstMatch.tap(); wait(1)
        shot("11-sirala-menu")
        app.buttons["A – Z"].tap(); wait(1.5)
        shot("12-az")
        app.buttons["Sırala"].firstMatch.tap(); wait(1)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Puan'")).firstMatch.tap(); wait(1.5)
        shot("13-puan")
        for _ in 0..<4 where !(chip("Dram").exists && chip("Dram").frame.maxX < app.frame.width - 50) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.215)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.215))); wait(0.8)
        }
        chip("Dram").press(forDuration: 1.2); wait(1)
        shot("14-film-kategori-menu")
        app.buttons["Gizle"].tap(); wait(1.2)
        shot("15-film-gizli")
        tab("Diziler"); wait(1)
        app.buttons["Sırala"].firstMatch.tap(); wait(1)
        shot("16-dizi-sirala")
        app.buttons["Son eklenen"].tap(); wait(1)
        shot("17-dizi-son")
        app.terminate()
        start([])
        tab("Filmler"); wait(1.5)
        shot("18-filmler-yeniden")
        ok(!chip("Dram").exists, "Dram gizli kaldı")
    }

    func test3Ayarlar() {
        start([])
        tab("Ayarlar")
        shot("20-ayarlar")
        let e = app.buttons["Kategorileri düzenle"]
        ok(scrollTo(e), "Kategorileri düzenle satırı")
        e.tap(); wait(1.2)
        shot("21-duzenle-sayfasi")
        app.segmentedControls.buttons["Diziler"].tap(); wait(1)
        shot("22-duzenle-dizi")
        app.navigationBars.buttons.firstMatch.tap(); wait(1)
        for v in ["medium", "small"] {
            app.terminate(); start(["-poster_size", v]); tab("Filmler"); wait(1.5); shot("24-afis-arg-\(v)")
        }
        app.terminate(); start([]); tab("Ayarlar")
        for x in app.descendants(matching: .any).allElementsBoundByIndex where x.label.contains("Afiş") { print("ADIM öğe \(x.elementType.rawValue) [\(x.label)] \(x.isHittable)") }
        for (i, v) in ["Orta", "Küçük"].enumerated() {
            let p = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Afiş boyutu'")).firstMatch
            if !p.exists { for _ in 0..<6 { app.swipeDown(velocity: 900) }; wait(0.5) }
            ok(scrollTo(p), "Afiş boyutu satırı")
            shot("23-gorunum-\(i)")
            p.tap(); wait(1)
            app.buttons[v].firstMatch.tap(); wait(1)
            tab("Filmler"); wait(1.5)
            shot("24-afis-\(v)")
            tab("Ayarlar")
        }
        let a = app.buttons["Altyazı görünümü"]
        ok(scrollTo(a), "Altyazı görünümü satırı")
        shot("25-oynatici-ayar")
        a.tap(); wait(1.2)
        shot("26-altyazi")
        app.buttons["Büyük"].firstMatch.tap(); wait(0.4)
        app.buttons["Sarı"].firstMatch.tap(); wait(0.4)
        app.buttons["Yarı saydam"].firstMatch.tap(); wait(0.6)
        shot("27-altyazi-secili")
        app.navigationBars.buttons.firstMatch.tap(); wait(1)
        let s = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Açılış sayfası'")).firstMatch
        ok(scrollTo(s), "Açılış sayfası satırı")
        shot("28-acilis")
        s.tap(); wait(1)
        app.buttons["Favoriler"].firstMatch.tap(); wait(0.8)
        for i in 0..<14 { app.swipeUp(velocity: 900); wait(0.3); if app.staticTexts["GELİŞTİREN"].exists && app.staticTexts["GELİŞTİREN"].frame.maxY < app.frame.height - 200 { print("ADIM hakkında \(i)"); break } }
        for i in 0..<8 { shot("29-hakkinda-\(i)"); wait(0.5) }
        app.swipeUp(); wait(1)
        shot("29-hakkinda-son")
        app.terminate()
        start(["-start_page", "favorites"])
        shot("30-acilis-favoriler")
        app.terminate()
        // Son kanalı aç + Favoriler
        app.launchArguments = app.launchArguments.map { $0 }
        if let i = app.launchArguments.firstIndex(of: "-resume_on_launch") { app.launchArguments[i + 1] = "YES" }
        app.launch(); wait(5)
        shot("31-son-kanal-yok")
    }

    func openFilm() {
        tab("Filmler"); wait(1.5)
        app.staticTexts["Kuzey Rüzgârı"].firstMatch.tap(); wait(2.5)
        shot("40-film")
        for t in ["İzle", "Oynat", "Baştan izle", "Devam et"] {
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t)).firstMatch
            if b.exists && b.isHittable { b.tap(); print("ADIM oynat \(t)"); break }
        }
        wait(7)
    }

    func captions() {
        let b = app.buttons["Ses ve altyazı"]
        if !b.exists || !b.isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap(); wait(0.8) }
        b.tap(); wait(1.2)
    }

    func test4Altyazi() {
        // Önce varsayılan görünüm
        start(["-sub_size", "medium", "-sub_color", "white", "-sub_background", "none"])
        openFilm()
        shot("41-oynuyor")
        captions()
        shot("42-izler")
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'eng' OR label CONTAINS[c] 'ingiliz' OR label CONTAINS[c] 'Track 2' OR label CONTAINS[c] 'İz 2'"))
        print("ADIM iz satırı \(rows.count)")
        if rows.count > 0 { rows.element(boundBy: rows.count - 1).tap(); wait(0.6) }
        shot("43-altyazi-secildi")
        app.buttons["Tamam"].tap(); wait(4)
        shot("44-altyazi-beyaz")
        app.terminate()
        // Kaydedilmiş görünümle (test3'te seçilen: büyük, sarı, yarı saydam)
        start([])
        openFilm()
        captions()
        if rows.count > 0 { rows.element(boundBy: rows.count - 1).tap(); wait(0.6) }
        app.buttons["Tamam"].tap(); wait(4)
        shot("45-altyazi-sari")
        XCUIDevice.shared.orientation = .landscapeLeft; wait(6)
        shot("45-yatay-saydam")
        XCUIDevice.shared.orientation = .portrait; wait(2)
        captions()
        let look = app.buttons["Altyazı görünümü"]
        if !look.isHittable { app.swipeUp(); wait(0.6) }
        look.tap(); wait(1.2)
        shot("46-oynatici-gorunum")
        app.buttons["Çok büyük"].firstMatch.tap(); wait(0.4)
        app.buttons["Yeşil"].firstMatch.tap(); wait(0.4)
        if !app.buttons["Siyah"].firstMatch.isHittable { app.swipeUp(); wait(0.5) }
        app.buttons["Siyah"].firstMatch.tap(); wait(0.5)
        shot("47-secildi")
        app.navigationBars.buttons.firstMatch.tap(); wait(1)
        app.buttons["Tamam"].tap(); wait(7)
        shot("48-yesil-siyah")
        XCUIDevice.shared.orientation = .landscapeLeft; wait(4)
        shot("48-yatay-siyah")
        XCUIDevice.shared.orientation = .portrait; wait(2)
        captions()
        shot("49-iz-korundu")
        app.buttons["Tamam"].tap(); wait(1)
        if !app.buttons["Kapat"].isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap(); wait(0.6) }
        app.buttons["Kapat"].tap(); wait(1.5)
        shot("49-film-sayfasi")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Devam et'")).firstMatch.tap(); wait(6)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap(); wait(0.5)
        shot("49-kaldigi-yerden")
    }

    func test5Dosya() {
        let dir = env["DENEME"] ?? ""
        start(["-uiFile", dir + "/kotu.m3u"])
        tab("Ayarlar")
        app.buttons["Liste ekle"].firstMatch.tap(); wait(1.2)
        app.buttons["Dosya"].tap(); wait(0.8)
        shot("50-dosya")
        app.buttons["Dosya seç"].tap(); wait(0.8)
        app.buttons["Listeyi ekle"].tap(); wait(1.2)
        shot("51-kotu-dosya")
        app.buttons["Vazgeç"].tap(); wait(1)
        app.terminate()

        start(["-uiFile", dir + "/eski.m3u"])
        tab("Ayarlar")
        app.buttons["Liste ekle"].firstMatch.tap(); wait(1.2)
        app.buttons["Dosya"].tap(); wait(0.8)
        app.buttons["Dosya seç"].tap(); wait(0.8)
        shot("52-dosya-secildi")
        app.buttons["Listeyi ekle"].tap(); wait(2)
        shot("53-dosya-eklendi")
        tab("Canlı"); wait(1)
        shot("54-dosya-kanallar")
        ok(app.staticTexts["Ülke Kanalı Şğ"].exists, "eski Türkçe kodlama doğru okundu")
        app.terminate()

        // Yanlış dosya eskisini bozmamalı, doğru dosya değiştirmeli
        for (i, f) in ["kotu", "iyi"].enumerated() {
            start(["-uiFile", dir + "/\(f).m3u"])
            tab("Ayarlar")
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'eski'")).firstMatch
            row.press(forDuration: 1.2); wait(1)
            shot("55-liste-menu-\(i)")
            app.buttons["Dosyayı yeniden seç"].tap(); wait(3)
            shot("56-degistir-\(i)")
            app.buttons["Tamam"].firstMatch.tap(); wait(1)
            tab("Canlı"); wait(1)
            shot("57-sonra-\(i)")
            ok(app.staticTexts[i == 0 ? "Ülke Kanalı Şğ" : "Dosya Kanalı 1"].exists, "dosya değişimi \(f)")
            app.terminate()
        }
        // Açılışta son kanal + Favoriler
        start([]); tab("Canlı")
        app.staticTexts["Dosya Kanalı 1"].tap(); wait(6)
        shot("58-dosya-oynuyor")
        app.terminate()
        app.launchArguments = ["-language", "tr", "-AppleLanguages", "(tr)", "-epg_enabled", "NO", "-start_page", "favorites"]
        app.launch(); wait(8)
        shot("59-son-kanal")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap(); wait(0.8)
        shot("60-kumanda")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap(); wait(0.5)
        if !app.buttons["Kapat"].exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap(); wait(0.5) }
        let k = app.buttons["Kapat"].exists ? app.buttons["Kapat"] : app.buttons["Geri"]
        if k.exists { k.tap() }
        wait(2)
        shot("61-favorilere-dondu")
    }

    /// Ana sayfa: yarım kalan film ve dizi, favoriler, temalar, neler yeni
    func test6AnaSayfa() {
        start(["-uiVlcLog", "YES"])
        tab("Ayarlar")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Deneme' OR label BEGINSWITH '127'")).firstMatch.tap(); wait(3)
        tab("Canlı")
        for i in 0..<3 { app.buttons.matching(NSPredicate(format: "label == 'Favorilere ekle'")).element(boundBy: i).tap(); wait(0.4) }
        tab("Filmler"); wait(1)
        app.staticTexts["Mavi Hat"].firstMatch.tap(); wait(2)
        app.buttons["Favorilere ekle"].firstMatch.tap(); wait(0.5)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'İzle'")).firstMatch.tap(); wait(14)
        closePlayer()
        tab("Diziler"); wait(1)
        app.staticTexts["Rota"].firstMatch.tap(); wait(3)
        app.buttons["Favorilere ekle"].firstMatch.tap(); wait(0.5)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'İzle'")).firstMatch.tap(); wait(16)
        closePlayer()
        tab("Ana sayfa"); wait(1)
        shot("70-ana")
        app.swipeUp(); wait(1)
        shot("71-ana-alt")
        app.swipeUp(); wait(1)
        shot("72-ana-son")
        app.swipeDown(); app.swipeDown(); app.swipeDown(); wait(1)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Devam et'")).firstMatch.tap(); wait(7)
        shot("73-devam-dizi")
        ok(!app.buttons["Tekrar dene"].exists, "ana sayfadan dizi devam")
        closePlayer()
        if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap(); wait(1) }
        for n in 1...2 {
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Devam et'")).firstMatch.tap(); wait(7)
            ok(!app.buttons["Tekrar dene"].exists, "ana sayfadan dizi devam tekrar \(n)")
            closePlayer()
            if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap(); wait(1) }
        }
        app.staticTexts["Mavi Hat"].firstMatch.tap(); wait(7)
        shot("73-devam-film")
        ok(!app.buttons["Tekrar dene"].exists, "ana sayfadan film devam")
        closePlayer()
        for t in app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tümü'")).allElementsBoundByIndex.prefix(1) { t.tap() }
        wait(1.5)
        shot("74-tumu-favoriler")
        app.terminate()
        for t in ["gece", "kis", "okyanus", "ametist", "zumrut", "gunisigi"] {
            start(["-theme", t])
            shot("75-tema-\(t)")
            tab("Canlı"); shot("76-canli-\(t)")
            app.terminate()
        }
        // Güncellemeden sonraki ilk açılış
        app.launchArguments = ["-language", "tr", "-AppleLanguages", "(tr)", "-resume_on_launch", "NO", "-epg_enabled", "NO", "-yenilik_gorulen", "0"]
        app.launch(); wait(4); dismissAlerts(); wait(1)
        shot("77-neler-yeni")
        app.terminate()
        start(["-language", "en"])
        shot("78-ingilizce")
    }

    /// Kategori çipi ekranda değilse şeridi kaydır
    func grup(_ n: String) {
        let c = chip(n)
        for _ in 0..<8 where c.frame.maxX > app.frame.width - 10 || c.frame.minX < 0 {
            let y = c.frame.midY / app.frame.height
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: y)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: y))); wait(0.8)
        }
        c.tap(); wait(1)
    }

    func kanal(_ n: String) {
        let t = app.staticTexts[n].firstMatch
        if !t.exists { for _ in 0..<3 { app.swipeDown(velocity: 1200) }; wait(0.8) }
        if !t.exists { grup("Deneme") }
        ok(scrollTo(t), "\(n) satırı"); t.tap()
    }

    /// Kopan, donan ve hiç açılmayan yayınlar
    func test7Yayin() {
        start(["-uiPlayerLog", "YES"])
        tab("Canlı"); grup("Deneme")
        for n in ["Kopan Kanal", "Donan Kanal"] {
            kanal(n); wait(8)
            shot("80-\(n)-once")
            var gordu = false
            for i in 0..<60 {
                if app.staticTexts["Yeniden bağlanılıyor…"].exists {
                    if !gordu { shot("81-\(n)-not"); print("ADIM \(n) not göründü \(i)") }
                    gordu = true
                } else if gordu { break }
                wait(0.3)
            }
            if n == "Donan Kanal" { ok(gordu, "donan kanal: yeniden bağlanma yazısı") }
            wait(7)
            shot("82-\(n)-sonra")
            ok(!app.buttons["Tekrar dene"].exists && !app.staticTexts["Yeniden bağlanılıyor…"].exists, "\(n) kendiliğinden döndü")
            closePlayer(); wait(1)
        }
        // Sorunsuz kanal 35 saniye: boşuna yeniden bağlanmamalı; arka plana gidip dönünce de
        kanal("Ses AC3"); wait(20)
        ok(!app.staticTexts["Yeniden bağlanılıyor…"].exists, "sorunsuz kanal")
        XCUIDevice.shared.press(.home); wait(10); app.activate(); wait(6)
        shot("83-arka-plandan-donus")
        closePlayer(); wait(1)
        kanal("Parçalı Kanal"); wait(40)
        shot("83-parcali")
        ok(!app.staticTexts["Yeniden bağlanılıyor…"].exists && !app.buttons["Tekrar dene"].exists, "parçalı yayın (HLS)")
        closePlayer(); wait(1)
        kanal("Ağır Kanal"); wait(5); shot("83-agir-bekliyor"); wait(14); shot("83-agir")
        ok(!app.staticTexts["Yeniden bağlanılıyor…"].exists && !app.buttons["Tekrar dene"].exists, "geç açılan yayın")
        closePlayer(); wait(1)
        for (i, n) in ["Yasak Kanal", "Kapalı Kanal", "Boş Kanal", "Arızalı Kanal", "Sağır Kanal"].enumerated() {
            kanal(n); wait(n == "Sağır Kanal" ? 38 : 9)
            shot("84-neden-\(i)")
            for e in app.staticTexts.allElementsBoundByIndex where e.label.count > 40 { print("ADIM neden \(n): \(e.label)") }
            ok(app.buttons["Tekrar dene"].exists, "\(n) hata yazısı")
            if i == 0 { XCUIDevice.shared.orientation = .landscapeLeft; wait(3); shot("85-neden-yatay"); XCUIDevice.shared.orientation = .portrait; wait(2) }
            closePlayer(); wait(1)
        }
    }

    /// İnternet yokken bekler, gelince kendiliğinden bağlanır
    func testACevrimdisi() {
        start(["-uiPlayerLog", "YES", "-uiOffline", "42"])
        tab("Canlı"); grup("Deneme"); kanal("Kopan İkinci")
        let n = app.staticTexts["İnternet bağlantısı yok. Gelince devam edecek."]
        ok(n.waitForExistence(timeout: 30), "çevrimdışı yazısı"); wait(1); shot("86-cevrimdisi")
        for _ in 0..<40 where n.exists { wait(1) }
        wait(8); shot("87-geldi")
        ok(!n.exists && !app.staticTexts["Yeniden bağlanılıyor…"].exists && !app.buttons["Tekrar dene"].exists, "internet gelince sürdü")
    }

    func film(_ n: String) {
        tab("Filmler"); wait(1)
        let t = app.staticTexts[n].firstMatch
        ok(scrollTo(t), "\(n) filmi"); t.tap(); wait(3)
    }
    func oynat() {
        for t in ["Devam et", "İzle"] {
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t)).firstMatch
            if b.exists && b.isHittable { b.tap(); return }
        }
    }
    func geri() { let b = app.navigationBars.buttons.firstMatch; if b.exists { b.tap(); wait(1) } }

    /// Yarıda kesilen film kaldığı yerden sürmeli; hiç düzelmezse yer kaybolmamalı
    func test8KesikFilm() {
        start(["-uiPlayerLog", "YES"])
        for n in ["Sessiz Liman", "Uzak Yıldız"] {
            film(n); oynat(); wait(15)
            shot("90-\(n)-oynuyor")
            var gordu = false
            for _ in 0..<70 {
                if app.staticTexts["Yeniden bağlanılıyor…"].exists { if !gordu { shot("91-\(n)-not") }; gordu = true }
                else if app.buttons["Tekrar dene"].exists { break }
                else if gordu && n == "Sessiz Liman" { break }
                wait(0.8)
            }
            ok(gordu, "\(n): yeniden bağlanma yazısı")
            wait(8)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap(); wait(0.6)
            shot("92-\(n)-sonra")
            ok(app.buttons["Tekrar dene"].exists == (n == "Uzak Yıldız"), "\(n) sonucu")
            if n == "Sessiz Liman" { wait(25); ok(!app.staticTexts["Yeniden bağlanılıyor…"].exists, "film boşuna yeniden bağlanmadı"); shot("92-\(n)-uzun") }
            closePlayer(); wait(1)
            shot("93-\(n)-sayfa")
            ok(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Devam et'")).firstMatch.exists, "\(n) yeri kayıtlı")
            geri()
        }
    }

    /// Veri gelmeyi kesen ama bağlantısı kapanmayan film
    func testBDonanFilm() {
        start(["-uiPlayerLog", "YES"])
        film("Kum Saati"); oynat()
        var gordu = false
        for _ in 0..<160 {
            if app.staticTexts["Yeniden bağlanılıyor…"].exists { if !gordu { shot("94-donan-film-not") }; gordu = true } else if gordu { break }
            wait(0.4)
        }
        ok(gordu, "donan film: yeniden bağlanma yazısı")
        wait(8); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap(); wait(0.5)
        shot("95-donan-film-sonra")
        ok(!app.buttons["Tekrar dene"].exists, "donan film sürdü")
        wait(40); ok(!app.staticTexts["Yeniden bağlanılıyor…"].exists, "donan film sonrası rahat"); shot("96-donan-film-uzun")
        closePlayer()
    }

    /// Zengin film sayfası, "bu bilgi yanlış", dizi sayfası, ana sayfadaki geniş görsel, ayar, alt menü rengi
    func test9Zengin() {
        start(["-uiPlayerLog", "YES"])
        film("Kuzey Rüzgârı"); wait(2)
        shot("a0-film")
        app.swipeUp(velocity: 400); wait(1)
        shot("a1-film-alt")
        app.swipeDown(); wait(0.5)
        ok(app.buttons["Fragmanı izle"].exists, "fragman düğmesi")
        app.buttons["Fragmanı izle"].tap(); wait(4)
        shot("a2-fragman")
        for t in ["Close", "Kapat", "Done", "Bitti"] where app.buttons[t].exists { app.buttons[t].tap(); break }
        wait(1.5)
        oynat(); wait(30); ok(!app.staticTexts["Yeniden bağlanılıyor…"].exists, "sesli film")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap(); wait(0.5); shot("a2-sesli-film")
        app.buttons["Duraklat"].tap(); wait(15)
        if !app.buttons["Oynat"].exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap(); wait(0.7) }
        app.buttons["Oynat"].firstMatch.tap(); wait(6)
        ok(!app.staticTexts["Yeniden bağlanılıyor…"].exists && !app.buttons["Tekrar dene"].exists, "duraklatıp devam")
        closePlayer(); wait(1)
        let w = app.buttons["Bu bilgi yanlış"]
        geri(); tab("Ana sayfa"); wait(2)
        shot("a3-ana-genis")
        film("Kuzey Rüzgârı"); wait(1)
        ok(scrollTo(w), "bu bilgi yanlış düğmesi"); w.tap(); wait(1)
        shot("a4-soru")
        app.buttons["Kaldır"].firstMatch.tap(); wait(1)
        app.swipeDown(); wait(0.6)
        shot("a5-kaldirildi")
        ok(!app.buttons["Fragmanı izle"].exists, "TMDB bilgisi kalktı")
        geri(); film("Son Fener"); shot("a6-eslesmeyen"); geri()
        tab("Diziler"); wait(1); app.staticTexts["Rota"].firstMatch.tap(); wait(4)
        shot("a7-dizi")
        app.swipeUp(velocity: 400); wait(1); shot("a8-dizi-alt")
        geri()
        for t in ["Canlı", "Filmler", "Diziler", "Favoriler"] { tab(t); wait(0.6); shot("b0-sekme-\(t)") }
        app.terminate()
        for t in ["gece", "okyanus", "gunisigi"] {
            start(["-theme", t]); shot("b1-tema-\(t)"); film("Yedi Tepe"); wait(1); shot("b2-film-\(t)"); app.terminate()
        }
        // Yanlış yazılan https: uygulama http'yi kendisi denemeli
        start([]); tab("Ayarlar")
        let a = app.buttons["Zengin film bilgisi (TMDB)"].exists ? app.buttons["Zengin film bilgisi (TMDB)"] : app.switches["Zengin film bilgisi (TMDB)"]
        app.buttons["Liste ekle"].firstMatch.tap(); wait(1.2)
        app.segmentedControls.buttons["Xtream Codes"].tap(); wait(0.5)
        let f = app.textFields
        for i in 0..<f.count { print("ADIM alan \(i) \(f.element(boundBy: i).placeholderValue ?? "")") }
        f.element(boundBy: 0).tap(); f.element(boundBy: 0).typeText("Https denemesi")
        f.element(boundBy: 1).tap(); f.element(boundBy: 1).typeText("https://127.0.0.1:8001")
        f.element(boundBy: 2).tap(); f.element(boundBy: 2).typeText("u")
        app.secureTextFields.firstMatch.tap(); app.secureTextFields.firstMatch.typeText("p\n"); wait(0.6)
        let b = app.buttons["Bağlan"]
        for _ in 0..<3 where !b.isHittable { app.swipeUp(velocity: 400); wait(0.5) }
        b.tap(); wait(8)
        shot("b3-https")
        ok(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Https denemesi'")).firstMatch.exists, "https yazılan liste http ile eklendi")
        ok(scrollTo(a), "zengin bilgi ayarı"); shot("b4-ayar")
    }

    func closePlayer() {
        for _ in 0..<4 {
            if app.buttons["Kapat"].exists && app.buttons["Kapat"].isHittable { app.buttons["Kapat"].tap(); wait(1.5); return }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap(); wait(0.7)
        }
        // Yavaş makinede düğmeler sorgu bitmeden gizlenebiliyor: yerine doğrudan dokun
        for _ in 0..<5 where !app.tabBars.firstMatch.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.095, dy: 0.096)).tap(); wait(0.8)
        }
        print("ADIM oynatıcı yedek yolla kapatıldı \(app.tabBars.firstMatch.exists)")
    }
}
