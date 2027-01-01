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
                               "-resume_on_launch", "NO", "-epg_enabled", "NO"] + extra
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
        for t in ["Şimdi değil", "Daha sonra", "Not now", "Kapat"] where app.buttons[t].exists && app.buttons[t].isHittable {
            app.buttons[t].tap(); wait(1)
        }
    }

    func chip(_ n: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", n)).firstMatch }
    func tab(_ n: String) { app.tabBars.buttons[n].tap(); wait(1.2) }

    func scrollTo(_ e: XCUIElement, max: Int = 14) -> Bool {
        for _ in 0..<max {
            if e.exists && e.isHittable && e.frame.maxY < app.frame.height - 110 { return true }
            app.swipeUp(velocity: 500); wait(0.5)
        }
        return e.exists && e.isHittable
    }

    func test1Kategoriler() {
        start([])
        shot("01-canli")
        let d = chip("Deneme")
        ok(d.exists, "Deneme çipi var")
        d.press(forDuration: 1.2); wait(1)
        shot("02-menu")
        app.buttons["Gizle"].tap(); wait(1.2)
        shot("03-gizlendi")
        ok(!chip("Deneme").exists, "Deneme gizlendi")
        ok(!app.staticTexts["Ses AC3"].exists, "gizlenen kategorinin kanalı Tümü'nde yok")
        app.buttons["Geri al"].tap(); wait(1.2)
        ok(chip("Deneme").exists, "geri geldi")
        chip("Haber").press(forDuration: 1.2); wait(1)
        app.buttons["En başa al"].tap(); wait(1.2)
        ok(chip("Haber").frame.minX < chip("Ulusal").frame.minX, "Haber başa geçti")
        shot("04-basa")
        chip("Ulusal").press(forDuration: 1.2); wait(1)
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
        start([])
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
        start([])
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
        start([])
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

    func kapat() {
        for _ in 0..<4 {
            if app.buttons["Kapat"].exists && app.buttons["Kapat"].isHittable { app.buttons["Kapat"].tap(); wait(1.5); return }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap(); wait(0.7)
        }
    }

    /// Kaldığın yerden devam: mp4 film ve dizi, iki yöntemle
    func test7Devam() {
        for erken in ["YES", "NO"] {
            start(["-uiErken", erken, "-uiVlcLog", "YES"])
            for (sekme, ad) in [("Filmler", "Mavi Hat"), ("Filmler", "Son Fener"), ("Diziler", "Rota")] {
                tab(sekme); wait(1)
                app.staticTexts[ad].firstMatch.tap(); wait(2.5)
                let izle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'İzle' OR label BEGINSWITH 'Devam et'")).firstMatch
                print("ADIM \(erken) \(ad) düğme \(izle.label)")
                izle.tap(); wait(13)
                kapat()
                for n in 1...2 {
                    print("ADIM \(erken) \(ad) devam \(n): \(izle.label)")
                    izle.tap(); wait(7)
                    let hata = app.buttons["Tekrar dene"].exists
                    ok(!hata, "\(erken) \(ad) devam \(n)")
                    shot("80-\(erken)-\(ad.prefix(3))-\(n)")
                    kapat()
                }
                app.navigationBars.buttons.firstMatch.tap(); wait(1)
            }
            app.terminate()
        }
    }
}
