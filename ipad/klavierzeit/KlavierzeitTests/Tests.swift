import XCTest
import CoreMIDI
import AVFoundation
@testable import Klavierzeit

final class Tests: XCTestCase {
    static let mxl = Data(base64Encoded: "UEsDBBQAAAAIAGBaml1ZbzWxTQAAAGQAAAAWAAAATUVUQS1JTkYvY29udGFpbmVyLnhtbLOxr8jNUShLLSrOzM+zVTLUM1Cyt7NJzs8rSczMSy2ysynKzy9Jy8xJLUYwFdJKc3J0CxJLMmyVipPzi1L1KnJzlPTtbPSRFOsjzAAAUEsDBBQAAAAIAGBaml2/tf66PQMAAFQMAAAJAAAAc2NvcmUueG1szVZfj9s2DP8qnt8TXpLrcB0YFWvTKwa0XTBcgfVRsehYiy15En3pfbe+7YsN8p+L7VwuPbQH9MUmJVL68UeKEr76UuTRLTmvrVnGs+lFHJFJrNJmu4w/3VxPruJXAn9Z/fnm5vP6beQT62hSSsd77Slaf3r9/o83UTwB+IsS65R0BLC6WUUfKq+Tvz+8jxbTWbRu7QHefoyjOGMufwPY7/fTIph9KfKpdVtQrDx0a08Vq1jgaMN7pIvpLBa4t27XfCesOSdxQ549//c12SH0hhtFoFZkWKc6kaytEZg4kmxdxHclLePEFqX15GLxUVMhjUJoDQTC2DVAmuTacx9jpNUyXgdk9bSRBYm1lsYiHAYQDg6inWgWGi5RkPSVo8hUxYbcMg5jG+lybSjKbYNjGeeUcizQUUmSI6UdJc1Eat1eOhWDQGjdBEpmpzcVkxeo9K0OZHoxRzgouKM7galOOfNihtBKWFhFopD/WIdQywi1JesQ04Yke3GJ0Ai1Pgm0dmONgtCYe5a3VG/cSpjklA5C9XprxDuE+o81/DlCEwYE65HPvPO5HvhcjnxgSEFLV09sgRbEzhrbxTapjGbxbyUdk2sjqoewJDcptKmYxMsLhJ6K0FsExht4WxkVMRWlXcYvL+o89fBk0hXW3Al01nLznXimMlByUBpZ4E4b1SWnlhHuFzA2YCk1J1kgnkrxOtAevG0S2A8ctRJCa6cq1xR6qI1OxlurEwpF0QhYR3JPShsXyzQNNo0Qtq+9vUCmJDM6kXmoL7Mlp81WLEKJdQpCzwZ6rtBE0XyTzDoFw5hWo5hePGdMAzR9FL8/gdnZWRSktxlnTwbx7mcAcd2BkDmTCx6N8C2gLvugWFPbnz1Lx+GcPIgzk3l6BuVGJruq7G101d8IuunzjC4eAX91zOiLIdJ9ZnMaQp2PoULb/Y+vgflj1wCZcHP3+uiYusNVcLLBrE42GGULbaThb+kx35P/+an82/Jk+p9yYh15ht5+v549BP3iUjY4/+gSG/ev5y+x4yJy4ag/WkVNAo4fGyGu49fG6SJePKGI548U8fc1vwd4nJ3l8fm6yvznSfl8nPKHkgrtC3b4Rhf/A1BLAQIUAxQAAAAIAGBaml1ZbzWxTQAAAGQAAAAWAAAAAAAAAAAAAACAAQAAAABNRVRBLUlORi9jb250YWluZXIueG1sUEsBAhQDFAAAAAgAYFqaXb+1/ro9AwAAVAwAAAkAAAAAAAAAAAAAAIABgQAAAHNjb3JlLnhtbFBLBQYAAAAAAgACAHsAAADlAwAAAAA=")!
    static let mid = Data(base64Encoded: "TVRoZAAAAAYAAQADAGBNVHJrAAAAEwD/UQMHoSAA/1gEAwIYCAD/LwBNVHJrAAAAJAOQSFBagEgABJBKUC+QSgABkExQLYBMAAKQTVBfgE0AAP8vAE1UcmsAAAANAJEwRoIYgTAAAP8vAA==")!
    let bib = Bibliothek(speicher: UserDefaults(suiteName: "test")!)

    // MARK: Noten

    func testAlleSongsSindSpielbarUndSetzbar() {
        XCTAssertGreaterThan(bib.songs.count, 50)
        for s in bib.songs {
            for h in s.haende {
                let satz = Satz(score: s, wahl: h, hoehe: 600)
                XCTAssertGreaterThan(satz.teile.count, 10, s.id)
                XCTAssertGreaterThanOrEqual(satz.sp, 11, "\(s.id) wird zu klein gesetzt")
                let t = Tastatur(umfang: s.tonumfang(h))
                XCTAssertLessThanOrEqual(t.weisse.count, 40, s.id)
            }
        }
        for l in bib.alleLektionen { for sch in l.schritte where sch.song != nil { XCTAssertNotNil(bib.song(sch.song!)) } }
    }

    func testSchreibweise() {
        XCTAssertEqual(Ton.deutsch("B", 0), "H"); XCTAssertEqual(Ton.deutsch("B", -1), "B")
        XCTAssertEqual(Ton.deutsch("F", 1), "Fis"); XCTAssertEqual(Ton.deutsch("E", -1), "Es"); XCTAssertEqual(Ton.deutsch("A", -1), "As")
        XCTAssertEqual(Akkord(t: 0, d: 0, s: "Bb", r: 10, i: []).deutsch, "B"); XCTAssertEqual(Akkord(t: 0, d: 0, s: "F#m", r: 6, i: []).deutsch, "Fism")
    }

    // MARK: Übungskern

    /// Spielt ein Stück mit eigener Uhr. taktik gibt für jeden Schritt die zu drückenden Tasten zurück.
    private func spiele(_ s: Score, _ e: Practice.Einstellung, maxSek: Double = 420, _ taktik: (Momentbild, Double) -> [Int]) -> (Ergebnis?, Practice) {
        let p = Practice(score: s, klang: nil)
        var e = e; if e.bis == 0 { e.bis = s.ende }
        p.einstellen(e)
        var erg: Ergebnis?
        let ende = expectation(description: "ende"); ende.assertForOverFulfill = false
        p.beiEnde = { erg = $0; ende.fulfill() }
        p.testStart()
        var t = 100.0, fertig = false
        while t < 100 + maxSek && !fertig {
            p.schritt(0.004, jetzt: t)
            let b = p.bild(); fertig = !b.laeuft
            if !fertig { for k in taktik(b, t) { p.gedruecktVerarbeiten(k, jetzt: t) } }
            t += 0.004
        }
        XCTAssertTrue(fertig, "\(s.id) endet nicht")
        wait(for: [ende], timeout: 2)
        return (erg, p)
    }

    func testUebenWartetUndEndetBeiAllenSongs() {
        for s in bib.songs {
            var e = Practice.Einstellung(); e.modus = .ueben; e.hand = .beide
            let (erg, _) = spiele(s, e) { b, _ in b.wartet ? b.ziel.map(\.p) : [] }
            XCTAssertEqual(erg?.quote, 1, s.id); XCTAssertEqual(erg?.falsch, 0); XCTAssertEqual(erg?.mitHilfe, 0)
        }
    }

    func testUebenLaeuftOhneSpielerNichtWeiter() {
        let p = Practice(score: bib.song("ode")!, klang: nil)
        var e = Practice.Einstellung(); e.hand = .rechts; e.bis = p.score.ende; p.einstellen(e); p.testStart()
        for i in 0..<2500 { p.schritt(0.004, jetzt: Double(i) * 0.004) }
        let b = p.bild()
        XCTAssertTrue(b.wartet); XCTAssertEqual(b.pos, 0); XCTAssertTrue(b.hilfe, "nach 3 Sekunden soll Hilfe kommen")
        p.gedruecktVerarbeiten(b.ziel[0].p, jetzt: 11)
        XCTAssertEqual(p.bild().stand[0], .richtig, "vor dem ersten Ton darf man sich Zeit lassen")
        for i in 0..<2500 { p.schritt(0.004, jetzt: 11 + Double(i) * 0.004) }
        XCTAssertTrue(p.bild().hilfe)
        let zweiter = p.bild().ziel[0]
        p.gedruecktVerarbeiten(zweiter.p, jetzt: 22)
        XCTAssertEqual(p.bild().stand[zweiter.id], .mitHilfe)
    }

    func testFalscheTasteWirdGemeldet() {
        let p = Practice(score: bib.song("ode")!, klang: nil)
        var e = Practice.Einstellung(); e.hand = .rechts; e.bis = p.score.ende; p.einstellen(e); p.testStart()
        for i in 0..<300 { p.schritt(0.004, jetzt: Double(i) * 0.004) }
        p.gedruecktVerarbeiten(65, jetzt: 1.3)
        XCTAssertEqual(p.bild().gedrueckt[65], .verpasst); XCTAssertEqual(p.bild().fehler.count, 1); XCTAssertEqual(p.bild().stand[0], .offen)
    }

    func testSchnellerSpielerWirdNichtGebremst() {
        // Drückt sofort alles, ohne auf den Strich zu warten.
        var e = Practice.Einstellung(); e.modus = .ueben; e.hand = .rechts
        let (erg, _) = spiele(bib.song("ode-kurz")!, e) { b, t in Int(t * 250) % 25 == 0 ? b.ziel.map(\.p) : [] }
        XCTAssertEqual(erg?.richtig, erg?.gesamt); XCTAssertEqual(erg?.falsch, 0)
    }

    func testVorspielenPerfektVerspaetetUndStumm() {
        for id in ["ode", "elise", "kanon", "morgenstimmung", "entertainer", "vier-akkorde"] {
            let s = bib.song(id)!
            var e = Practice.Einstellung(); e.modus = .vorspielen
            func faellig(_ versatz: Double) -> (Momentbild, Double) -> [Int] {
                var offen = s.angeschlagen().sorted { $0.t < $1.t }[...]
                let v = s.tempo / 60 * Double(Q)
                return { b, _ in
                    var r: [Int] = []
                    while let n = offen.first, Double(n.t) + versatz * v <= b.pos { r.append(n.p); offen.removeFirst() }
                    return r
                }
            }
            let (gut, _) = spiele(s, e, faellig(0))
            XCTAssertEqual(gut?.sterne, 3, id); XCTAssertEqual(gut?.richtig, gut?.gesamt, id)
            let (spaet, _) = spiele(s, e, faellig(0.12))
            XCTAssertEqual(spaet!.versatzMs, 120, accuracy: 12, id); XCTAssertGreaterThanOrEqual(spaet!.sterne, 2, id)
            var erste = true
            let f = faellig(0)
            let (fast, _) = spiele(s, e) { b, t in let k = f(b, t); if erste, !k.isEmpty { erste = false; return Array(k.dropFirst()) }; return k }
            XCTAssertEqual(fast?.sterne, 2, "\(id): ein Ton fehlt, also keine drei Sterne")
            let (stumm, _) = spiele(s, e) { _, _ in [] }
            XCTAssertEqual(stumm?.richtig, 0); XCTAssertEqual(stumm?.sterne, 0)
        }
    }

    // MARK: Pedal, Springen, Schluss

    /// Spielt mit Pedal: `fuss` sagt für jeden Einsatz, ob und wie viele Sekunden nach dem Akkord der Fuß wechselt.
    private func mitPedal(_ id: String, _ modus: Modus, _ fuss: @escaping (Int) -> Double?) -> Ergebnis? {
        let s = bib.song(id)!, p = Practice(score: s, klang: nil)
        var e = Practice.Einstellung(); e.modus = modus; e.pedal = true; e.bis = s.ende; p.einstellen(e)
        var erg: Ergebnis?
        let ende = expectation(description: "ende")
        p.beiEnde = { erg = $0; ende.fulfill() }
        p.testStart()
        var offen = s.angeschlagen().sorted { $0.t < $1.t }[...], tritte: [(Double, Bool)] = [], naechster = 0, warte = 0.0
        var t = 100.0
        func akkord(_ tick: Int) {
            guard let k = s.pedal!.firstIndex(where: { $0[0] == tick }), k >= naechster else { return }
            naechster = k + 1
            if let d = fuss(k) { tritte += [(t + 0.01, false), (t + d, true)] }
        }
        while t < 500, p.bild().laeuft {
            p.schritt(0.004, jetzt: t)
            let b = p.bild()
            if modus == .ueben {
                if b.pedalFehlt { warte += 0.004; if warte > 1.5, let n = offen.first { let g = offen.prefix { $0.t == n.t }; g.forEach { p.gedruecktVerarbeiten($0.p, jetzt: t) }; offen.removeFirst(g.count); warte = 0; akkord(n.t) } }
                else if b.wartet, let n = offen.first { warte = 0; let g = offen.prefix { $0.t == n.t }; g.forEach { p.gedruecktVerarbeiten($0.p, jetzt: t) }; offen.removeFirst(g.count); akkord(n.t) }
            } else { while let n = offen.first, Double(n.t) <= b.pos { p.gedruecktVerarbeiten(n.p, jetzt: t); offen.removeFirst(); akkord(n.t) } }
            for x in tritte where x.0 <= t { p.pedalVerarbeiten(x.1, jetzt: t) }
            tritte.removeAll { $0.0 <= t }
            t += 0.004
        }
        wait(for: [ende], timeout: 2)
        return erg
    }

    func testPedal() {
        for id in ["pedal-eins", "pedal-wechsel", "nachtzug", "kanon", "praeludium"] {
            for m in [Modus.ueben, .vorspielen] {
                let n = bib.song(id)!.pedal!.count, was = "\(id) \(m)"
                let gut = mitPedal(id, m) { _ in 0.15 }
                XCTAssertEqual(gut?.pedalGesamt, n, was); XCTAssertEqual(gut?.pedalRichtig, n, was); XCTAssertEqual(gut?.quote, 1, was)
                let liegen = mitPedal(id, m) { $0 == 0 ? 0.15 : nil }          // nie gehoben: zählt nur einmal
                XCTAssertEqual(liegen?.pedalRichtig, 1, was); XCTAssertEqual(liegen?.richtig, liegen?.gesamt, was); XCTAssertEqual(liegen?.falsch, 0, was)
                if m == .vorspielen { XCTAssertLessThan(liegen!.sterne, 3, was) }
            }
        }
        for s in bib.songs { for (a, b) in zip(s.pedal ?? [], (s.pedal ?? []).dropFirst()) { XCTAssertLessThan(a[0], a[1], s.id); XCTAssertLessThanOrEqual(a[1], b[0], s.id) } }
    }

    func testPedalAusMIDI() {
        let roh = stride(from: 0, to: 8 * Q, by: Q / 2).map { RohTon(t: $0, d: Q / 2, p: 60, h: .rechts) }
        let h = 2 * Q
        var ev: [(t: Int, an: Bool)] = []
        for i in 0..<4 { ev.append((t: i * h + 90, an: true)); ev.append((t: (i + 1) * h + 10, an: false)) }
        let soll: [[Int]] = [[0, h], [h, 2 * h], [2 * h, 3 * h], [3 * h, 4 * h]]
        XCTAssertEqual(MIDIDatei.pedalSpannen(ev, roh, ende: 8 * Q), soll)
        XCTAssertNil(MIDIDatei.pedalSpannen([], roh, ende: 8 * Q))
    }

    /// Ab einer Note mitten im Takt: Gewertet wird nur ab dort, der Vorzähler liegt weiter auf den Schlägen.
    func testAbEinerNoteSpielen() {
        for (id, h) in [("ode", HandWahl.beide), ("elise", .rechts), ("auld-lang-syne", .rechts), ("morgenstimmung", .rechts)] {
            let s = bib.song(id)!, einsaetze = Set(s.angeschlagen(h).map(\.t)).sorted()
            for von in [einsaetze[1], einsaetze[einsaetze.count / 2 + 1]] {
                let gesamt = s.angeschlagen(h).filter { $0.t >= von }.count
                var e = Practice.Einstellung(); e.hand = h; e.von = von; e.modus = .ueben
                let (erg, _) = spiele(s, e) { b, _ in b.wartet ? b.ziel.map(\.p) : [] }
                XCTAssertEqual(erg?.gesamt, gesamt, id); XCTAssertEqual(erg?.quote, 1, id)
                e.modus = .vorspielen
                var offen = s.angeschlagen(h).filter { $0.t >= von }.sorted { $0.t < $1.t }[...], zaehler: [Int] = []
                let (tempo, _) = spiele(s, e) { b, _ in
                    if let v = b.vorzaehler, zaehler.last != v { zaehler.append(v) }
                    var r: [Int] = []
                    while let n = offen.first, Double(n.t) <= b.pos { r.append(n.p); offen.removeFirst() }
                    return r
                }
                XCTAssertEqual(tempo?.sterne, 3, id); XCTAssertGreaterThanOrEqual(zaehler.last ?? 0, 3, "\(id): Vorzähler \(zaehler)")
            }
        }
    }

    /// Das Ergebnis kommt erst, wenn der letzte Ton seine volle Länge hatte.
    func testLetzterTonKlingtAus() {
        for m in [Modus.ueben, .vorspielen] {
            let s = bib.song("drei-toene")!              // endet mit einer Ganzen
            var e = Practice.Einstellung(); e.hand = .rechts; e.modus = m
            var offen = s.angeschlagen(.rechts)[...], zuletzt = 0.0, bis = 0.0
            _ = spiele(s, e) { b, t in
                bis = t
                if m == .ueben { if b.wartet { zuletzt = t; return b.ziel.map(\.p) }; return [] }
                var r: [Int] = []
                while let n = offen.first, Double(n.t) <= b.pos { r.append(n.p); offen.removeFirst(); zuletzt = t }
                return r
            }
            XCTAssertGreaterThan(bis - zuletzt, 4 * 60 / s.tempo, "\(m)")
        }
    }

    func testNurToene() {
        for l in bib.alleLektionen { for s in l.schritte where s.nurToene == true {
            let o = bib.song(s.song!)!, h: Hand = s.hand == "L" ? .links : .rechts, a = o.takte((s.von ?? 0)...(s.bis ?? o.bars.count - 1)), v = a.nurToene(h)
            XCTAssertEqual(v.angeschlagen().map(\.p), a.angeschlagen().filter { $0.h == h }.map(\.p), l.id)
            XCTAssertTrue(v.events.filter { !$0.n.isEmpty }.allSatisfy { $0.b == 4 && $0.d == Q }, l.id)
            XCTAssertEqual(v.events.reduce(0) { $0 + $1.d }, v.ende)
            var e = Practice.Einstellung(); e.modus = .ueben
            XCTAssertEqual(spiele(v, e) { b, _ in b.wartet ? b.ziel.map(\.p) : [] }.0?.quote, 1, l.id)
        } }
    }

    /// Die Notenbeispiele der Erklärungen passen in eine Zeile und in ihren Rahmen.
    func testErklaerungen() {
        var bilder = 0
        for l in bib.alleLektionen { for s in l.schritte where s.art == "info" {
            XCTAssertLessThan(s.text!.count, 330, "\(l.id) \(s.titel)")
            guard let id = s.song else { continue }
            let hand = HandWahl(rawValue: s.hand)!, a = bib.song(id)!.takte(s.von!...s.bis!)
            XCTAssertTrue(hand != .beide || a.haende.count == 3, "\(l.id): eine Hand fehlt im Bild")
            for breite in [1238, 896] as [CGFloat] {
                let b = NotenBild.satz(a, hand, breite: breite)
                XCTAssertEqual(b.zeilen.count, 1, l.id); XCTAssertLessThan(b.zeilenHoehe, 260, l.id)
            }
            bilder += 1
        } }
        XCTAssertGreaterThan(bilder, 6)
    }

    // MARK: Vorlesen und Sprachsteuerung

    func testKnoepfePerSprache() {
        let info = [Sprachknopf.haupt("Verstanden") {}, .init(worte: ["zurück"]) {}]
        XCTAssertEqual(Sprachknopf.finde("Verstanden", info), 0); XCTAssertEqual(Sprachknopf.finde("ja gut weiter.", info), 0)
        XCTAssertEqual(Sprachknopf.finde("Zurück", info), 1); XCTAssertNil(Sprachknopf.finde("das habe ich nicht", info)); XCTAssertNil(Sprachknopf.finde("", info))
        let ergebnis = [Sprachknopf.haupt("Lektion abschließen") {}, .init(worte: ["nochmal", "noch einmal"]) {}]
        XCTAssertEqual(Sprachknopf.finde("noch einmal bitte", ergebnis), 1); XCTAssertEqual(Sprachknopf.finde("Lektion abschließen", ergebnis), 0)
        XCTAssertEqual(Sprachknopf.finde("nochmal ach nein weiter", ergebnis), 0, "das letzte Wort zählt")
    }

    func testAnhoerenUndAbschnitt() {
        var e = Practice.Einstellung(); e.modus = .anhoeren
        XCTAssertNotNil(spiele(bib.song("largo")!, e) { _, _ in [] }.0)
        let s = bib.song("kanon")!
        e.modus = .ueben; e.von = s.bars[4][0]; e.bis = s.bars[8][0]
        let (erg, _) = spiele(s, e) { b, _ in b.wartet ? b.ziel.map(\.p) : [] }
        XCTAssertEqual(erg?.abschnitte.filter { !$0.isNaN }.count, 1)
    }

    func testBegleitungIstVollstaendig() {
        for s in bib.songs where s.style != "keine" {
            let b = Band.toene(s, ruhig: false)
            XCTAssertFalse(b.isEmpty, s.id)
            XCTAssertEqual(b.filter(\.an).count, b.filter { !$0.an }.count, s.id)
            XCTAssertTrue(b.allSatisfy { (24...100).contains($0.p) }, s.id)
        }
    }

    /// Rendert jede Stimme der Begleitung offline: Alle Instrumente müssen klingen und zueinander passen.
    func testBegleitbandKlingt() throws {
        for id in ["nachtzug", "erste-lichter", "weite", "ode", "kanon", "amazing-grace", "rising-sun", "gymnopedie", "greensleeves", "jupiter"] {
            let s = bib.song(id)!, b = Band.besetzung(s.style), toene = Band.toene(s, ruhig: false)
            XCTAssertEqual(Band.instrument(s.klang) == 0, s.klang == nil, id)
            var zeile = "BAND \(id) (\(s.style)):"
            for (k, prog) in [(Kanal.klavier, Band.instrument(s.klang)), (.flaeche, b.flaeche), (.bass, b.bass), (.zupf, b.zupf), (.schlagzeug, b.kit)] {
                var ev = (k == .klavier ? s.angeschlagen().flatMap { [BandTon(t: $0.t, kanal: k, p: $0.p, v: 84, an: true), BandTon(t: $0.t + $0.d - 20, kanal: k, p: $0.p, v: 0, an: false)] }.sorted { $0.t < $1.t } : toene.filter { $0.kanal == k })[...]
                if ev.isEmpty { continue }
                let eng = AVAudioEngine(), sam = AVAudioUnitSampler(), f = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
                eng.attach(sam); eng.connect(sam, to: eng.mainMixerNode, format: nil)
                try eng.enableManualRenderingMode(.offline, format: f, maximumFrameCount: 512); try eng.start()
                try sam.loadSoundBankInstrument(at: Bundle.main.url(forResource: "GeneralUser-GS", withExtension: "sf2")!, program: UInt8(prog), bankMSB: k == .schlagzeug ? 0x78 : 0x79, bankLSB: 0)
                let buf = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 512)!
                var summe: Float = 0, spitze: Float = 0, n = 0
                while n < 44100 * 8 {
                    let t = Double(n) / 44100 * s.tempo / 60 * Double(Q)
                    while let e = ev.first, Double(e.t) <= t { if e.an { sam.startNote(UInt8(e.p), withVelocity: UInt8(e.v), onChannel: 0) } else { sam.stopNote(UInt8(e.p), onChannel: 0) }; ev.removeFirst() }
                    _ = try eng.renderOffline(512, to: buf)
                    for i in 0..<Int(buf.frameLength) { let v = buf.floatChannelData![0][i]; summe += v * v; spitze = max(spitze, abs(v)) }
                    n += 512
                }
                let rms = 10 * log10(max(1e-9, summe / Float(n)))
                zeile += " \(k) \(Int(rms)) dB (Spitze \(Int(20 * log10(max(1e-5, spitze)))))"
                XCTAssertGreaterThan(rms, -55, "\(id) \(k) ist stumm")
            }
            print(zeile)
        }
    }

    // MARK: Import

    func testMusicXMLMitWiederholungUndHaltebogen() throws {
        let s = try NotenImport.lade(Self.mxl, name: "x")
        XCTAssertEqual(s.title, "Teststück"); XCTAssertEqual(s.tempo, 90); XCTAssertEqual(s.fifths, 1)
        XCTAssertEqual(s.bars.count, 4, "Takt 1, 2, 1, 3")
        let r = s.angeschlagen(.rechts)
        XCTAssertEqual(r.map(\.p), [71, 74, 69, 67, 66, 71, 74, 69, 67, 66, 67])
        XCTAssertEqual(r[4].d, 3 * Q, "Haltebogen über den Takt")
        XCTAssertEqual(s.angeschlagen(.links).map(\.p), [55, 50, 55, 43])
        XCTAssertEqual(s.chords.map(\.s), ["G", "D7", "G"])
        XCTAssertEqual(s.events.first { !$0.n.isEmpty && $0.h == .rechts }?.n.first?.f, 3)
        let l = s.leicht()
        XCTAssertEqual(l.angeschlagen(.rechts).map(\.p), [74, 69, 67, 66, 74, 69, 67, 66, 67])
        XCTAssertGreaterThan(Satz(score: s, wahl: .beide, hoehe: 500).teile.count, 20)
    }

    /// Echte MusicXML-Dateien aus dem Ordner build/echt, falls vorhanden (z. B. aus dem music21-Korpus).
    func testEchteMusicXMLDateien() throws {
        let ordner = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/echt")
        let dateien = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
        try XCTSkipIf(dateien.isEmpty, "keine Dateien in build/echt")
        for u in dateien.sorted(by: { $0.path < $1.path }) {
            let name = u.lastPathComponent
            do {
                let s = try NotenImport.lade(Data(contentsOf: u), name: name)
                for f in [s, s.leicht()] {
                    for h in f.haende { XCTAssertGreaterThan(Satz(score: f, wahl: h, hoehe: 520).teile.count, 5, name) }
                    var e = Practice.Einstellung(); e.modus = .ueben; e.tempo = 4
                    let (erg, _) = spiele(f, e, maxSek: 2000) { b, _ in b.wartet ? b.ziel.map(\.p) : [] }
                    XCTAssertEqual(erg?.quote, 1, name)
                }
                let krumm = s.events.filter { $0.d <= 0 }.count
                XCTAssertEqual(krumm, 0, name)
                print("ECHT \(name): '\(s.title)' \(s.bars.count) Takte, \(s.num)/\(s.den), Tempo \(Int(s.tempo)), Quinten \(s.fifths), rechts \(s.angeschlagen(.rechts).count), links \(s.angeschlagen(.links).count), Akkorde \(s.chords.count), leicht \(s.leicht().angeschlagen().count)")
            } catch { XCTFail("\(name): \(error)") }
        }
    }

    func testMIDIDatei() throws {
        let s = try NotenImport.lade(Self.mid, name: "Lied")
        XCTAssertEqual(s.num, 3); XCTAssertEqual(s.tempo, 120)
        XCTAssertEqual(s.angeschlagen(.rechts).map(\.p), [72, 74, 76, 77]); XCTAssertEqual(s.angeschlagen(.rechts).map(\.t), [0, 480, 720, 960])
        XCTAssertEqual(s.angeschlagen(.links).map(\.p), [48]); XCTAssertEqual(s.angeschlagen(.links)[0].d, 1440)
    }

    /// Baut aus einem bekannten Stück eine Band-MIDI-Datei und prüft, ob Melodie, Akkorde und Tonart wieder herauskommen.
    private func bandDatei(_ s: Score, um k: Int) -> Data {
        func vlq(_ n: Int) -> [UInt8] { var o = [UInt8(n & 127)], n = n >> 7; while n > 0 { o.insert(UInt8(n & 127 | 128), at: 0); n >>= 7 }; return o }
        func be(_ n: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(n >> $0 & 255) } }
        func spur(_ kan: Int, _ prog: Int, _ ev: [(Int, Bool, Int)]) -> [UInt8] {
            var b = vlq(0) + [UInt8(0xC0 | kan), UInt8(prog)], t = 0
            for e in ev.sorted(by: { ($0.0, $0.1 ? 1 : 0) < ($1.0, $1.1 ? 1 : 0) }) { b += vlq(e.0 - t) + [UInt8((e.1 ? 0x90 : 0x80) | kan), UInt8(e.2), 80]; t = e.0 }
            b += [0, 0xFF, 0x2F, 0]
            return Array("MTrk".utf8) + be(b.count) + b
        }
        let mel = s.angeschlagen(.rechts).flatMap { [($0.t, true, $0.p + k), ($0.t + $0.d - 10, false, $0.p + k)] }
        let b = Band.toene(s, ruhig: false)
        func stimme(_ x: Kanal) -> [(Int, Bool, Int)] { b.filter { $0.kanal == x }.map { ($0.t, $0.an, $0.p + (x == .schlagzeug ? 0 : k)) } }
        let teile = [spur(3, 65, mel), spur(1, 33, stimme(.bass)), spur(2, 25, stimme(.zupf)), spur(4, 49, stimme(.flaeche)), spur(9, 0, stimme(.schlagzeug))]
        return Data(Array("MThd".utf8) + be(6) + [0, 1, 0, UInt8(teile.count), 1, 0xE0] + teile.flatMap { $0 })
    }

    /// Kein Zeichen darf oben oder unten aus dem Notenfeld ragen, auch nicht der Fingersatz unter tiefen Balken.
    func testNotenbildBleibtImFeld() {
        for s in bib.songs {
            for h in s.haende {
                let satz = Satz.passend(score: s, wahl: h, hoehe: 520)
                XCTAssertGreaterThanOrEqual(satz.rand.oben, -1, s.id); XCTAssertLessThanOrEqual(satz.rand.unten, 521, s.id)
                XCTAssertGreaterThan(satz.sp, 11, s.id)
            }
        }
    }

    // MARK: Notenblatt

    /// Jeder Takt steht in genau einer Zeile, und nichts ragt seitlich aus der Seite.
    func testNotenblattZeilen() {
        for s in bib.songs { for h in s.haende {
            let b = Satz.blatt(score: s, wahl: h, breite: 1300, sp: 11, optionen: .init())
            XCTAssertEqual(b.zeilen.flatMap { Array($0.takte) }, Array(s.bars.indices), s.id)
            for t in b.teile where !t.vorTakt {
                let z = b.zeilen[b.zeile(bei: s.bars[t.takt][0])]
                XCTAssertGreaterThan(t.links - z.x0 + z.kopf, b.kopfEnde(z.takte.lowerBound) - 0.3 * b.sp, "\(s.id) Takt \(t.takt) am Schlüssel")
                XCTAssertLessThan(t.rechts - z.x0 + z.kopf, 1300 + b.sp, "\(s.id) Takt \(t.takt) am Rand")
            }
        } }
    }

    /// Beim Durchspielen ist die Zeile mit dem aktuellen Takt immer zu sehen, auch mit falschen und fehlenden Tönen.
    @MainActor func testUmblaettern() {
        var zufall = Wuerfel()
        for s in bib.songs { for (fehler, format) in [(0, CGSize(width: 1300, height: 850)), (8, CGSize(width: 1300, height: 850)), (0, CGSize(width: 952, height: 1140))] {
            let b = BlattModell()
            b.setzen(s, .beide, format, .init())
            XCTAssertGreaterThan(b.jeSeite, format.height > format.width ? 2 : 1, s.id)
            var daneben = 0, toene = 0
            for n in s.angeschlagen() {
                if Int.random(in: 0..<100, using: &zufall) < fehler { continue }
                if Int.random(in: 0..<100, using: &zufall) < fehler { b.taste(n.p + 1) }
                b.taste(n.p); toene += 1
                let z = b.satz!.zeile(bei: n.t)
                if !b.plaetze.contains(z) { daneben += 1 }
            }
            XCTAssertLessThanOrEqual(Double(daneben), Double(toene) * (fehler == 0 ? 0 : 0.05), "\(s.id): \(daneben) von \(toene) nicht zu sehen")
            if fehler == 0 { XCTAssertEqual(b.seite, b.seiten - 1, s.id) }
            // noch einmal von vorn: nach spätestens sechs Takten steht wieder die erste Zeile da
            for n in s.angeschlagen() where s.takt(bei: n.t) < 6 { b.taste(n.p) }
            if fehler == 0 { XCTAssertTrue(b.plaetze.contains(b.satz!.zeile(bei: s.bars[min(5, s.bars.count - 1)][0])), "\(s.id): Neustart nicht erkannt") }
        } }
    }

    /// Läuft das Stück im Notenblatt mit, ist jeder Takt zu sehen.
    @MainActor func testBlattGehtMit() {
        for s in bib.songs {
            let b = BlattModell()
            b.setzen(s, .beide, CGSize(width: 1300, height: 850), .init())
            for t in s.bars.indices {
                b.mitgehen(takt: t)
                XCTAssertEqual(b.takt, t); XCTAssertTrue(b.plaetze.contains(b.satz!.zeile(bei: s.bars[t][0])), "\(s.id) Takt \(t)")
            }
            XCTAssertEqual(b.seite, b.seiten - 1, s.id)
        }
    }

    @MainActor func testBlaetternVonHand() {
        let b = BlattModell()
        b.setzen(bib.song("elise")!, .beide, CGSize(width: 1300, height: 850), .init())
        XCTAssertGreaterThan(b.seiten, 1)
        b.blaettern(-1); XCTAssertEqual(b.seite, 0)
        b.blaettern(1); XCTAssertEqual(b.seite, 1); XCTAssertEqual(b.plaetze.first, b.jeSeite)
        for _ in 0..<20 { b.blaettern(1) }
        XCTAssertEqual(b.seite, b.seiten - 1)
        XCTAssertGreaterThan(b.anfang!, 0)
        b.vonVorn(); XCTAssertEqual(b.seite, 0); XCTAssertNil(b.anfang)
        XCTAssertEqual(Seiten.plaetze(seite: 0, zeilen: 5, jeSeite: 3, vorschau: true), [3, 4, 2])
        XCTAssertEqual(Seiten.plaetze(seite: 1, zeilen: 5, jeSeite: 3, vorschau: true), [3, 4, nil], "letzte Seite: keine Vorschau")
    }

    /// Die gekauften Stücke: Melodie, Bass und beide Hände sind da, Einzähler fehlen, "Leicht" hat höchstens ein Vorzeichen.
    func testGekaufteStuecke() throws {
        let k = bib.songs.filter { $0.id.hasPrefix("kauf-") }
        try XCTSkipIf(k.isEmpty, "gekaufte Stücke sind nicht in git")
        for s in k {
            XCTAssertTrue(s.hat(.rechts) && s.hat(.links), s.id)
            XCTAssertTrue(s.events.contains { $0.t < s.bars[0][1] && !$0.n.isEmpty }, "\(s.id) beginnt mit Leertakten")
            XCTAssertLessThanOrEqual(abs(s.leicht().fifths), 1, s.id)
            for h in Hand.allCases {
                let weit = Dictionary(grouping: s.angeschlagen().filter { $0.h == h }, by: \.t).values.filter { g in g.map(\.p).max()! - g.map(\.p).min()! > 14 }.count
                XCTAssertLessThan(weit, 8, "\(s.id): zu weite Griffe")
            }
        }
    }

    /// Die richtige Taste zur falschen Zeit ist keine falsche Taste.
    func testZeitUndTasteGetrennt() {
        let s = bib.song("ode")!, v = s.tempo / 60 * Double(Q)
        var e = Practice.Einstellung(); e.modus = .vorspielen; e.hand = .rechts
        let noten = s.angeschlagen(.rechts).sorted { $0.t < $1.t }
        let k = (2..<(noten.count - 2)).first { i in [-2, -1, 1, 2].allSatisfy { noten[i + $0].p != noten[i].p } }!
        func ergebnis(_ versatz: Double, taste: Int = 0) -> Ergebnis {
            var plan = noten.enumerated().map { (t: Double($1.t) + ($0 == k ? versatz * v : 0), p: $1.p + ($0 == k ? taste : 0)) }.sorted { $0.t < $1.t }[...]
            return spiele(s, e) { b, _ in var r: [Int] = []; while let n = plan.first, n.t <= b.pos { r.append(n.p); plan.removeFirst() }; return r }.0!
        }
        for versatz in [-0.45, 0.45] {
            let r = ergebnis(versatz)
            XCTAssertEqual([r.falsch, r.unzeitig, r.gesamt - r.richtig, r.fehler, r.sterne], [0, 1, 1, 1, 2], "\(versatz) s")
        }
        let r = ergebnis(0, taste: 13)
        XCTAssertEqual([r.falsch, r.unzeitig, r.gesamt - r.richtig, r.fehler, r.sterne], [1, 0, 1, 1, 2])
    }

    /// Sterne hängen davon ab, wie viele Fehler es im Verhältnis zu den Tönen sind.
    func testSterne() {
        func sterne(_ gesamt: Int, verpasst: Int, falsch: Int) -> Int {
            Ergebnis(modus: .vorspielen, gesamt: gesamt, richtig: gesamt - verpasst, falsch: falsch, mitHilfe: 0, versatzMs: 0, abschnitte: []).sterne
        }
        XCTAssertEqual([0, 1, 3, 4, 5, 9, 10].map { sterne(31, verpasst: 0, falsch: $0) }, [3, 2, 2, 1, 1, 1, 0])
        XCTAssertEqual(sterne(31, verpasst: 3, falsch: 3), 2, "falsche statt richtiger Taste zählt einmal")
        XCTAssertEqual(sterne(181, verpasst: 0, falsch: 18), 2); XCTAssertEqual(sterne(181, verpasst: 0, falsch: 19), 1); XCTAssertEqual(sterne(20, verpasst: 20, falsch: 0), 0)
    }

    /// Jeder Schritt einer Lektion ist in der Liste eindeutig zu erkennen.
    func testSchritteHeissenEindeutig() {
        for l in bib.alleLektionen {
            let namen = l.schritte.indices.map { l.schritte[$0].titel + "|" + l.aufgabe($0, l.schritte[$0].song.flatMap(bib.song)) }
            XCTAssertEqual(Set(namen).count, namen.count, "\(l.name): \(namen)")
        }
        let l = bib.alleLektionen.first { $0.id == "l23" }!, ode = bib.song("ode")
        XCTAssertEqual(l.aufgabe(3, ode), "Üben, beide Hände, Takte 9 bis 16"); XCTAssertEqual(l.aufgabe(4, ode), "Im Tempo (70 %, dann 100 %), beide Hände, ganzes Stück")
        XCTAssertEqual(l.ueberschrift(1, ode), "Linke Hand, Takte 1 bis 8"); XCTAssertEqual(l.ueberschrift(4, ode, 2), "Durchgang 2 von 2"); XCTAssertEqual(l.durchgaenge(3), 1)
        XCTAssertEqual(bib.alleLektionen[3].ueberschrift(5, bib.song("jingle-bells")), "Jingle Bells: Rechte Hand")
    }

    /// Schritte lassen sich in jeder Reihenfolge machen. Fertig ist die Lektion erst, wenn alle erledigt sind.
    func testSchritteWaehlen() {
        let u = UserDefaults(suiteName: "schritte")!; u.removePersistentDomain(forName: "schritte")
        let b = Bibliothek(speicher: u), l = b.alleLektionen[3], n = l.schritte.count
        XCTAssertEqual(b.startText(l), "Lektion starten")
        b.schrittFertig(l, n - 1); XCTAssertFalse(b.stand.fertig.contains(l.id)); XCTAssertEqual(b.naechsterSchritt(l), 0)
        b.schrittFertig(l, 0); XCTAssertEqual(b.startText(l), "Weiter mit Schritt 2 von \(n)")
        XCTAssertEqual(Bibliothek(speicher: u).erledigt(l), [0, n - 1], "bleibt gespeichert")
        for k in 1..<(n - 1) { b.schrittFertig(l, k) }
        XCTAssertTrue(b.stand.fertig.contains(l.id)); XCTAssertEqual(b.naechsterSchritt(l), 0)
        let alt = b.alleLektionen[4]; b.stand.lektionen[alt.id] = 2          // Stand aus einer älteren Version
        XCTAssertEqual(b.erledigt(alt), [0, 1]); b.schrittFertig(alt, 2); XCTAssertEqual(b.erledigt(alt), [0, 1, 2])
    }

    func testUebersicht() {
        let b = Bibliothek(speicher: { let u = UserDefaults(suiteName: "uebersicht")!; u.removePersistentDomain(forName: "uebersicht"); return u }())
        XCTAssertEqual(b.weiterueben(4).liste.count, 4); XCTAssertFalse(b.weiterueben(4).begonnen)
        XCTAssertEqual(b.woche.count, 7); XCTAssertEqual(b.woche.filter(\.heute).count, 1)
        b.geuebt(180); XCTAssertEqual(b.woche.first { $0.heute }!.minuten, 3)
        XCTAssertEqual(b.verlauf(28).count, 28); XCTAssertEqual(b.verlauf(28).last!.minuten, 3); XCTAssertEqual(b.minutenInsgesamt, 3); XCTAssertTrue(b.meistgespielt(5).isEmpty)
        XCTAssertEqual([0, 1, 59, 60, 135].map(StatistikSeite.dauer), ["0 Minuten", "1 Minute", "59 Minuten", "1 Std.", "2 Std. 15 Min."])
        b.stand.songs["kanon"] = .init(sterne: 2, beste: 0.8, gespielt: 1, zuletzt: Date())
        XCTAssertEqual(b.meistgespielt(5).map(\.id), ["kanon"])
        XCTAssertEqual(b.weiterueben(4).liste.first?.id, "kanon"); XCTAssertTrue(b.weiterueben(4).begonnen)
        b.stand.songs["kanon"]!.sterne = 3
        XCTAssertFalse(b.weiterueben(4).liste.contains { $0.id == "kanon" })
    }

    func testProfile() {
        let u = UserDefaults(suiteName: "profile")!; u.removePersistentDomain(forName: "profile")
        var alt = Bibliothek.Fortschritt(); alt.fertig = ["l11"]
        u.set(try! JSONEncoder().encode(alt), forKey: "fortschritt")
        let b = Bibliothek(speicher: u), felix = b.aktiv
        XCTAssertEqual(b.profil.name, "Felix"); XCTAssertEqual(b.stand.fertig, ["l11"], "alter Stand wird übernommen")
        b.profilLoeschen(felix); XCTAssertEqual(b.profile.count, 1, "das letzte Profil bleibt")
        b.profilHinzufuegen("Mama"); let mama = b.aktiv
        XCTAssertNotEqual(mama, felix); XCTAssertTrue(b.stand.fertig.isEmpty)
        b.stand.songs["ode"] = .init(sterne: 2); b.geuebt(120)
        b.wechseln(zu: felix); XCTAssertEqual(b.stand.fertig, ["l11"]); XCTAssertNil(b.stand.songs["ode"])
        let neu = Bibliothek(speicher: u)                                   // Neustart der App
        XCTAssertEqual(neu.profile.map(\.name), ["Felix", "Mama"]); XCTAssertEqual(neu.aktiv, felix)
        XCTAssertEqual(neu.fortschritt(von: mama).songs["ode"]?.sterne, 2)
        neu.profilZuruecksetzen(mama); XCTAssertTrue(neu.fortschritt(von: mama).songs.isEmpty); XCTAssertEqual(neu.stand.fertig, ["l11"])
        neu.profilUmbenennen(mama, "Eva"); neu.wechseln(zu: mama); neu.profilLoeschen(mama)
        XCTAssertEqual(neu.profile.map(\.name), ["Felix"]); XCTAssertEqual(neu.aktiv, felix); XCTAssertEqual(neu.stand.fertig, ["l11"])
        neu.profilZuruecksetzen(felix); XCTAssertTrue(neu.stand.fertig.isEmpty)
        XCTAssertEqual(neu.songs.count, b.songs.count)
        // Einstufung: beginnt beim passenden Kapitel, danach kommt auch das Ausgelassene noch dran
        XCTAssertEqual(Einstufung.stufen.count, neu.kurs.count)
        for (i, k) in neu.kurs.enumerated() { neu.einstufen(i); XCTAssertEqual(neu.naechste?.id, k.lektionen[0].id) }
        for l in neu.kurs.last!.lektionen { neu.stand.fertig.insert(l.id) }
        XCTAssertEqual(neu.naechste?.id, "l11")
        XCTAssertEqual(Bibliothek(speicher: u).stand.start, neu.kurs.last!.lektionen[0].id, "bleibt gespeichert")
        neu.profilZuruecksetzen(neu.aktiv); XCTAssertNil(neu.stand.start)
    }

    func testStartzeit() { measure { _ = Bibliothek(speicher: UserDefaults(suiteName: "test")!) } }

    /// Klavier auf einer einzigen Spur, dazu eine leise Fläche: Beide Hände müssen wieder auseinanderfinden.
    func testKlavierspurWirdAufHaendeVerteilt() throws {
        func be(_ n: Int) -> [UInt8] { [24, 16, 8, 0].map { UInt8(n >> $0 & 255) } }
        func vlq(_ n: Int) -> [UInt8] { var o = [UInt8(n & 127)], n = n >> 7; while n > 0 { o.insert(UInt8(n & 127 | 128), at: 0); n >>= 7 }; return o }
        func spur(_ kan: Int, _ prog: Int, _ toene: [(Int, Int, Int)]) -> [UInt8] {
            let ev = toene.flatMap { [($0.0, 1, $0.2), ($0.0 + $0.1 - 10, 0, $0.2)] }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
            var b = vlq(0) + [UInt8(0xC0 | kan), UInt8(prog)], t = 0
            for e in ev { b += vlq(e.0 - t) + [UInt8((e.1 == 1 ? 0x90 : 0x80) | kan), UInt8(e.2), 80]; t = e.0 }
            b += [0, 0xFF, 0x2F, 0]
            return Array("MTrk".utf8) + be(b.count) + b
        }
        for id in ["regen-am-fenster", "winterhimmel", "stille-strassen", "papierschiffe", "ode", "kanon", "chopin-prelude", "menuett"] {
            let s = bib.song(id)!, alle = s.angeschlagen()
            for mitFlaeche in [false, true] {
                var teile = [spur(3, 0, alle.map { ($0.t, $0.d, $0.p) })]
                if mitFlaeche { teile.append(spur(1, 89, stride(from: 0, to: s.ende, by: 4 * Q).map { ($0, 4 * Q, 57) })) }
                let d = Data(Array("MThd".utf8) + be(6) + [0, 1, 0, UInt8(teile.count), 1, 0xE0] + teile.flatMap { $0 })
                let n = try NotenImport.lade(d, name: id)
                let soll = Set(alle.map { "\($0.t)-\($0.p)-\($0.h.rawValue)" }), ist = n.angeschlagen().map { "\($0.t)-\($0.p)-\($0.h.rawValue)" }
                let gut = Double(ist.filter(soll.contains).count) / Double(alle.count)
                print("HAENDE \(id)\(mitFlaeche ? " mit Fläche" : ""): \(Int(gut * 100)) % richtig, \(ist.count) von \(alle.count) Tönen")
                XCTAssertGreaterThan(gut, 0.85, id); XCTAssertFalse(MIDIDatei.istBand(try MIDIDatei.lesen(d)))
            }
        }
    }

    func testBandMIDIWirdMelodieBassUndAkkorde() throws {
        for (id, k, quinten) in [("weite", -4, -4), ("erste-lichter", 0, 0), ("ode", 2, 2), ("jingle-bells", 5, -1)] {
            let s = bib.song(id)!, d = bandDatei(s, um: k)
            let x = try MIDIDatei.lesen(d)
            XCTAssertTrue(MIDIDatei.istBand(x)); XCTAssertEqual(x.spuren[MIDIDatei.melodie(x)].kanal, 3, id)
            let n = try NotenImport.lade(d, name: id)
            XCTAssertEqual(n.fifths, quinten, id)
            XCTAssertEqual(n.angeschlagen(.rechts).map(\.p), s.angeschlagen(.rechts).map { $0.p + k }, id)
            let soll = s.chords.map { ($0.r + k + 12) % 12 }, ist = soll.indices.map { i in n.chords.last { $0.t <= s.chords[i].t }?.r }
            let gut = zip(soll, ist).filter { $0 == $1 }.count
            XCTAssertGreaterThanOrEqual(Double(gut) / Double(soll.count), 0.9, "\(id): \(n.chords.prefix(8).map(\.s))")
            let l = n.leicht()
            XCTAssertLessThanOrEqual(abs(l.fifths), 1)
            if abs(quinten) > 1 { XCTAssertEqual(l.angeschlagen(.rechts).map { $0.p % 12 }, s.angeschlagen(.rechts).map { $0.p % 12 }, id) }
            XCTAssertFalse(l.chords.isEmpty); XCTAssertGreaterThan(Satz(score: l, wahl: .beide, hoehe: 520).teile.count, 50)
        }
    }

    func testFalscheDateienWerdenErklaert() {
        XCTAssertThrowsError(try NotenImport.lade(Data("%PDF-1.7 xxxxx".utf8), name: "x")) { XCTAssertEqual($0 as? ImportFehler, .pdf) }
        XCTAssertThrowsError(try NotenImport.lade(Data("irgendein Text".utf8), name: "x"))
        XCTAssertThrowsError(try NotenImport.lade(Self.mxl.prefix(200), name: "x"))
    }

    func testLeichteFassungAllerSongs() {
        for s in bib.songs {
            let l = s.leicht()
            for h in [Hand.rechts, .links] where s.hat(h) {
                var t = 0
                for e in l.events where e.h == h { XCTAssertEqual(e.t, t, "\(s.id) \(h)"); t = e.ende }
                XCTAssertEqual(t, l.ende, "\(s.id) \(h)")
            }
        }
    }

    // MARK: MIDI-Eingang

    func testKlavierUeberCoreMIDI() {
        let ein = MIDIEingang()
        var bekommen: [[Int]] = []
        ein.beiTaste = { p, v in bekommen.append([p, v]) }
        var pedal: [Bool] = []
        ein.beiPedal = { pedal.append($0) }
        var l = MIDIEventList()
        var p = MIDIEventListInit(&l, ._1_0)
        // an, an, aus, an mit Stärke 0 (= aus), dazwischen Pedal und Taktsignal
        for w0: UInt32 in [0x2090_3C50, 0x2090_4046, 0x20B0_407F, 0x10F8_0000, 0x2080_3C00, 0x2090_4000] {
            var w = w0; p = MIDIEventListAdd(&l, 1024, p, 0, 1, &w)
        }
        ein.lesen(&l)
        XCTAssertEqual(bekommen, [[60, 80], [64, 70], [60, 0], [64, 0]]); XCTAssertEqual(pedal, [true])
    }

    // MARK: Mikrofon-Erkennung mit dem echten Klavierklang des Soundfonts

    /// Rendert ein Stück offline als Klavierklang.
    private func klavierklang(_ s: Score, _ h: HandWahl, tempo: Double) throws -> (x: [Float], einsaetze: [(t: Double, p: Int)]) {
        let eng = AVAudioEngine(), sam = AVAudioUnitSampler(), f = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        eng.attach(sam); eng.connect(sam, to: eng.mainMixerNode, format: nil)
        try eng.enableManualRenderingMode(.offline, format: f, maximumFrameCount: 512)
        try eng.start()
        try sam.loadSoundBankInstrument(at: Bundle.main.url(forResource: "GeneralUser-GS", withExtension: "sf2")!, program: 0, bankMSB: 0x79, bankLSB: 0)
        let v = tempo / 60 * Double(Q)
        let toene = s.angeschlagen(h).map { (an: 0.5 + Double($0.t) / v, aus: 0.5 + Double($0.t + $0.d) / v - 0.04, p: $0.p) }
        var ev = toene.flatMap { [($0.an, true, $0.p), ($0.aus, false, $0.p)] }.sorted { $0.0 < $1.0 }[...]
        var x: [Float] = []
        let buf = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 512)!
        let ende = (toene.map(\.aus).max() ?? 0) + 0.5
        while Double(x.count) / 48000 < ende {
            let t = Double(x.count) / 48000
            while let e = ev.first, e.0 <= t { if e.1 { sam.startNote(UInt8(e.2), withVelocity: 80, onChannel: 0) } else { sam.stopNote(UInt8(e.2), onChannel: 0) }; ev.removeFirst() }
            _ = try eng.renderOffline(512, to: buf)
            x += UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength))
        }
        // etwas Raumrauschen
        for i in x.indices { x[i] = x[i] * 0.4 + Float.random(in: -0.0008...0.0008) }
        return (x, toene.map { ($0.an, $0.p) })
    }

    func testMikrofonErkenntKlaviertoene() throws {
        for (id, hand, mindest) in [("ode-kurz", HandWahl.rechts, 0.9), ("bass-links", .links, 0.9), ("vier-akkorde", .beide, 0.85), ("nachtzug", .beide, 0.95), ("weite", .rechts, 0.9)] {
            let s = bib.song(id)!
            let (x, soll) = try klavierklang(s, hand, tempo: min(s.tempo, 90))
            let ohr = Ohr(rate: 48000)
            var gehoert: [(Double, Int)] = [], i = 0
            // wie im Spieler: erwartet wird, was vom nächsten Einsatz noch offen ist
            var offen = Dictionary(grouping: soll, by: { ($0.t * 1000).rounded() }).sorted { $0.key < $1.key }
                .map { (t: $0.key / 1000, p: Set($0.value.map(\.p)), n: Set($0.value.map(\.p)).count) }
            ohr.erwartung = { offen.first.map { (Array($0.p), $0.n) } ?? ([], 0) }
            while i + 512 <= x.count {
                let t = Double(i) / 48000
                while let o = offen.first, o.p.isEmpty || o.t + 0.3 < t { offen.removeFirst() }
                ohr.hoeren(Array(x[i..<(i + 512)])) { p, v in
                    guard v > 0 else { return }
                    gehoert.append((t, p)); if !offen.isEmpty { offen[0].p.remove(p) }
                }
                i += 512
            }
            var rest = gehoert, treffer = 0, verzug = 0.0
            for n in soll { if let k = rest.firstIndex(where: { $0.1 == n.p && $0.0 - n.t > -0.05 && $0.0 - n.t < 0.3 }) { verzug += rest[k].0 - n.t; rest.remove(at: k); treffer += 1 } }
            let quote = Double(treffer) / Double(soll.count)
            print("MIKRO \(id): \(treffer)/\(soll.count) erkannt, \(rest.count) falsch, im Schnitt \(Int(verzug / Double(max(1, treffer)) * 1000)) ms: \(rest.prefix(12).map { "\($0.1)@\(String(format: "%.2f", $0.0))" })")
            XCTAssertGreaterThanOrEqual(quote, mindest, id)
            XCTAssertLessThanOrEqual(Double(rest.count) / Double(soll.count), 0.08, id)
        }
    }

    /// Falsche Tasten: Die App erwartet etwas anderes, soll den gespielten Ton aber trotzdem benennen.
    func testMikrofonBenenntFalscheToene() throws {
        let s = bib.song("ode-kurz")!
        let (x, soll) = try klavierklang(s, .rechts, tempo: 80)
        let ohr = Ohr(rate: 48000); ohr.erwartung = { ([94], 1) }
        var gehoert: [(Double, Int)] = [], i = 0
        while i + 512 <= x.count { ohr.hoeren(Array(x[i..<(i + 512)])) { p, v in if v > 0 { gehoert.append((Double(i) / 48000, p)) } }; i += 512 }
        let treffer = soll.filter { n in gehoert.contains { $0.1 == n.p && abs($0.0 - n.t - 0.1) < 0.2 } }.count
        print("MIKRO unerwartet: \(treffer)/\(soll.count), gemeldet \(gehoert.count)")
        XCTAssertGreaterThan(Double(treffer) / Double(soll.count), 0.6)
    }
}

/// Zufall mit festem Startwert, damit Tests immer gleich laufen.
struct Wuerfel: RandomNumberGenerator {
    var s: UInt64 = 42
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
}
