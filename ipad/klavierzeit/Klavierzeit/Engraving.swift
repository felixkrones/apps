import SwiftUI
import CoreText

/// Schriftzeichen als Pfade, einmal erzeugt und dann nur noch verschoben.
enum Schrift {
    private static var cache: [String: Path] = [:]
    private static let noten: CTFont = {
        if let u = Bundle.main.url(forResource: "Bravura", withExtension: "otf") { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) }
        return CTFontCreateWithName("Bravura" as CFString, 4, nil)     // 4 Punkt = 4 Linienabstände
    }()
    private static let text = CTFontCreateUIFontForLanguage(.system, 10, nil)!
    private static let fett = CTFontCreateUIFontForLanguage(.emphasizedSystem, 10, nil)!

    /// Notenzeichen (SMuFL) in Einheiten des Linienabstands, Ursprung auf der Grundlinie.
    static func zeichen(_ c: UInt32) -> Path {
        let k = "g\(c)"
        if let p = cache[k] { return p }
        var u = Array(String(UnicodeScalar(c)!).utf16), g = [CGGlyph](repeating: 0, count: u.count)
        CTFontGetGlyphsForCharacters(noten, &u, &g, u.count)
        var t = CGAffineTransform(scaleX: 1, y: -1)
        let p = CTFontCreatePathForGlyph(noten, g[0], &t).map { Path($0) } ?? Path()
        cache[k] = p
        return p
    }

    /// Normaler Text als Pfad, Höhe 1, waagerecht zentriert um 0, Grundlinie bei 0.
    static func wort(_ s: String, fett f: Bool = false) -> Path {
        let k = (f ? "b" : "t") + s
        if let p = cache[k] { return p }
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.init(kCTFontAttributeName as String): f ? fett : text]))
        let b = CTLineGetTypographicBounds(l, nil, nil, nil)
        let ziel = CGMutablePath()
        for r in CTLineGetGlyphRuns(l) as! [CTRun] {
            let n = CTRunGetGlyphCount(r)
            var g = [CGGlyph](repeating: 0, count: n), pos = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(r, CFRange(), &g); CTRunGetPositions(r, CFRange(), &pos)
            let font = (CTRunGetAttributes(r) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
            for i in 0..<n {
                var t = CGAffineTransform(a: 0.1, b: 0, c: 0, d: -0.1, tx: (pos[i].x - b / 2) * 0.1, ty: 0)
                if let p = CTFontCreatePathForGlyph(font, g[i], &t) { ziel.addPath(p) }
            }
        }
        cache[k] = Path(ziel)
        return cache[k]!
    }
}

/// Fertig gesetztes Stück als ein langes Band, das unter dem Spielstrich durchläuft.
final class Satz {
    enum Rolle { case note, tinte, leise, finger, akkord }
    /// vorTakt: Taktstrich oder Taktwechsel vor dem Takt, entfällt am Zeilenanfang.
    struct Teil { var x: CGFloat; var y: CGFloat; var pfad: Path; var ids: [Int]; var rolle: Rolle; var links: CGFloat; var rechts: CGFloat; var takt: Int; var vorTakt: Bool }
    /// Eine Notenzeile auf dem Notenblatt: Takte, Beginn und Ende in Ticks, linke Kante im Band, Breite des Zeilenkopfs, Punkte pro Viertel je Takt.
    struct Zeile { var takte: ClosedRange<Int>; var von: Int; var bis: Int; var x0: CGFloat; var kopf: CGFloat; var ppq: [CGFloat] }
    struct System { var hand: Hand; var violin: Bool; var unten: CGFloat }   // y der untersten Linie

    let score: Score
    let sp: CGFloat            // Linienabstand
    let ppq: CGFloat           // Punkte pro Viertel
    let hoehe: CGFloat
    private(set) var systeme: [System] = []
    private(set) var teile: [Teil] = []
    private var maxBreite: CGFloat = 0
    private var skaliert: [String: Path] = [:]
    let kopfBreite: CGFloat
    let zeilen: [Zeile]        // leer: ein einziges Band
    private let raster: [(x: CGFloat, ppq: CGFloat)]        // je Takt, nur auf dem Notenblatt
    private var aktTakt = 0, vorTakt = false
    private var zeilenTeile: [[Teil]] = []
    private var noteY: [Int: (CGFloat, Int)] = [:]

    struct Optionen: Equatable { var finger = true; var akkorde = true; var namen = false; var taktnummern = true; var pedal = true }

    /// Setzt das Stück und prüft danach, ob oben oder unten etwas aus dem Bild ragt (tiefe Balken mit Fingersatz). Wenn ja, neu mit mehr Rand.
    static func passend(score: Score, wahl: HandWahl, hoehe: CGFloat, optionen: Optionen = .init()) -> Satz {
        var oben: CGFloat = 0, unten: CGFloat = 0
        var satz = Satz(score: score, wahl: wahl, hoehe: hoehe, optionen: optionen)
        for _ in 0..<4 {
            let r = satz.rand
            guard r.oben < 0 || r.unten > hoehe else { break }
            oben += max(0, -r.oben) / satz.sp * 1.1; unten += max(0, r.unten - hoehe) / satz.sp * 1.1
            satz = Satz(score: score, wahl: wahl, hoehe: hoehe, optionen: optionen, zugabe: (oben, unten))
        }
        return satz
    }

    /// Oberste und unterste Kante aller Zeichen, oben mit Platz für die Akkordzeile.
    private(set) var rand: (oben: CGFloat, unten: CGFloat) = (.infinity, -.infinity)
    private(set) var pedalY: CGFloat?          // Höhe der Pedallinie

    init(score: Score, wahl: HandWahl, hoehe H: CGFloat, maxSp: CGFloat = 23, optionen: Optionen = .init(), kompakt: Bool = false,
         zugabe: (oben: CGFloat, unten: CGFloat) = (0, 0), zeilen: [Zeile] = []) {
        self.score = score; self.zeilen = zeilen
        raster = zeilen.flatMap { z in
            var x = z.x0
            return zip(z.takte, z.ppq).map { b, p in defer { x += CGFloat(score.bars[b][1]) / CGFloat(Q) * p }; return (x, p) }
        }
        let haende = [Hand.rechts, .links].filter { wahl.enthaelt($0) && score.hat($0) }
        func ds(_ h: Hand) -> [Int] { score.events.filter { $0.h == h }.flatMap { $0.n.map(\.diaton) } }
        // Platzbedarf in Linienabständen
        struct Mass { var hand: Hand; var violin: Bool; var oben: CGFloat; var unten: CGFloat }
        var masse: [Mass] = []
        for h in haende {
            let d = ds(h), schnitt = d.isEmpty ? 0 : Double(d.reduce(0, +)) / Double(d.count)
            let violin = h == .rechts ? schnitt > 23 : schnitt > 31
            let grund = violin ? 30 : 18
            let lo = CGFloat((d.min() ?? grund) - grund) / 2, hi = CGFloat((d.max() ?? grund + 8) - grund - 8) / 2
            // Fingersatz über (rechts) oder unter (links) den Noten, bei Akkorden gestapelt
            let stapel = optionen.finger ? CGFloat(score.events.filter { $0.h == h }.map { $0.n.filter { $0.f != nil }.count }.max() ?? 0) : 0
            let extra = max(0, stapel - 1) * 1.25
            masse.append(.init(hand: h, violin: violin, oben: max(0, hi) + 2.4 + (h == .rechts ? extra : 0), unten: max(0, -lo) + 2.4 + (h == .links ? extra : 0)))
        }
        if masse.isEmpty { masse = [.init(hand: .rechts, violin: true, oben: 2.4, unten: 2.4)] }
        if optionen.pedal && !kompakt && score.pedal != nil { masse[masse.count - 1].unten += 2.4 }
        masse[0].oben += zugabe.oben; masse[masse.count - 1].unten += zugabe.unten
        let akkordZeile: CGFloat = optionen.akkorde && !score.chords.isEmpty ? 2.4 : (kompakt ? 0.2 : 1.2)
        var gesamt = akkordZeile
        for (i, m) in masse.enumerated() { gesamt += 4 + m.unten + (i == 0 ? m.oben : max(0, m.oben - 1)) }
        let s = min(maxSp, H / gesamt)
        sp = s; hoehe = H
        var y = (H - gesamt * s) / 2 + akkordZeile * s
        for (i, m) in masse.enumerated() {
            y += (i == 0 ? m.oben : max(0, m.oben - 1)) * s + 4 * s
            systeme.append(.init(hand: m.hand, violin: m.violin, unten: y))
            y += m.unten * s
        }
        let kurz = score.events.filter { !$0.n.isEmpty && wahl.enthaelt($0.h) }.map(\.d).min() ?? Q
        // Versetzungszeichen im Lauf brauchen Platz vor dem Notenkopf
        let eng = score.events.contains { e in
            guard e.d <= Q / 2, wahl.enthaelt(e.h) else { return false }
            let vz = Satz.vorzeichen(score.quinten(score.takt(bei: e.t)))
            return e.n.contains { $0.a != (vz[$0.diaton % 7] ?? 0) }
        }
        ppq = max(4.6 * s, min(10.5 * s, (eng ? 3.4 : 2.7) * s * CGFloat(Q) / CGFloat(max(60, kurz)))) * (kompakt && kurz >= Q ? 0.8 : 1)
        let vz = max(abs(score.fifths), score.keys?.map { abs($0[1]) }.max() ?? 0)
        kopfBreite = s * (1.2 + 3.2 + CGFloat(vz) * 1.05 + 2.6)
        setzen(optionen, kompakt)
    }

    /// ende: der Punkt gehört noch zur Zeile davor (rechte Kante eines Taktes).
    func x(_ t: Double, ende: Bool = false) -> CGFloat {
        guard !zeilen.isEmpty else { return CGFloat(t) / CGFloat(Q) * ppq }
        let b = score.takt(bei: Int(t) - (ende ? 1 : 0))
        return raster[b].x + CGFloat(t - Double(score.bars[b][0])) / CGFloat(Q) * raster[b].ppq
    }

    func zeile(bei t: Int) -> Int { zeilen.lastIndex { $0.von <= t } ?? 0 }

    func y(_ diaton: Int, _ s: System) -> CGFloat { s.unten - CGFloat(diaton - (s.violin ? 30 : 18)) * sp / 2 }

    private func glyphe(_ c: UInt32, _ f: CGFloat = 1) -> Path {
        let k = "g\(c)-\(f)"
        if let p = skaliert[k] { return p }
        let p = Schrift.zeichen(c).applying(.init(scaleX: sp * f, y: sp * f)); skaliert[k] = p; return p
    }
    private func wort(_ s: String, _ gr: CGFloat, fett: Bool = false) -> Path {
        let k = "w\(s)-\(gr)-\(fett)"
        if let p = skaliert[k] { return p }
        let p = Schrift.wort(s, fett: fett).applying(.init(scaleX: gr * sp, y: gr * sp)); skaliert[k] = p; return p
    }

    private func dazu(_ x: CGFloat, _ y: CGFloat, _ p: Path, _ ids: [Int], _ r: Rolle) {
        guard !p.isEmpty else { return }
        let b = p.boundingRect
        teile.append(.init(x: x, y: y, pfad: p, ids: ids, rolle: r, links: x + b.minX, rechts: x + b.maxX, takt: aktTakt, vorTakt: vorTakt))
        maxBreite = max(maxBreite, b.width)
        rand = (min(rand.oben, y + b.minY), max(rand.unten, y + b.maxY))
    }
    private func rechteck(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ ids: [Int], _ r: Rolle) {
        dazu(x, y, Path(CGRect(x: 0, y: 0, width: w, height: h)), ids, r)
    }

    static let kreuze = [3, 0, 4, 1, 5, 2, 6], bes = [6, 2, 5, 1, 4, 0, 3]
    static func vorzeichen(_ quinten: Int) -> [Int: Int] {
        var d: [Int: Int] = [:]
        if quinten > 0 { for s in kreuze.prefix(quinten) { d[s] = 1 } } else { for s in bes.prefix(-quinten) { d[s] = -1 } }
        return d
    }

    private struct Kopf { var i: Int; var e: Ereignis; var ids: [Int]; var x: CGFloat; var hoch: Bool; var oben: CGFloat; var unten: CGFloat; var halsX: CGFloat; var halsEnde: CGFloat }

    private func setzen(_ o: Optionen, _ kompakt: Bool) {
        let nr = Practice.nummern(score)
        for s in systeme {
            var bogen: [Int: (CGFloat, CGFloat, Int, Int)] = [:]
            let meine = score.events.enumerated().filter { $0.element.h == s.hand }
            var zeiger = 0
            var triolen = 0
            for (ti, bar) in score.bars.enumerated() {
                aktTakt = ti
                let q = score.quinten(ti), grund = Satz.vorzeichen(q)
                var gilt: [Int: Int] = [:]
                var koepfe: [Kopf] = []
                let barEnde = bar[0] + bar[1]
                var imTakt: [(offset: Int, element: Ereignis)] = []
                while zeiger < meine.count, meine[zeiger].element.t < barEnde { imTakt.append(meine[zeiger]); zeiger += 1 }

                for (i, e) in imTakt {
                    let cx = x(Double(e.t))
                    if e.n.isEmpty { pause(e, s, cx); continue }
                    let mitte = s.violin ? 34 : 22
                    let hi = e.n.map(\.diaton).max()!, lo = e.n.map(\.diaton).min()!
                    let hoch = e.v.map { $0 % 2 == 1 } ?? (hi - mitte + lo - mitte < 0)
                    let w: CGFloat = e.b == 1 ? 1.688 : 1.18
                    let kopf: UInt32 = e.b == 1 ? 0xE0A2 : e.b == 2 ? 0xE0A3 : 0xE0A4
                    // Sekunden im Akkord versetzen
                    var versetzt = Array(repeating: false, count: e.n.count)
                    let folge = hoch ? Array(e.n.indices) : Array(e.n.indices.reversed())
                    for k in folge.indices.dropFirst() where abs(e.n[folge[k]].diaton - e.n[folge[k - 1]].diaton) == 1 && !versetzt[folge[k - 1]] { versetzt[folge[k]] = true }
                    var spalte = 0, vorigesVz: Int? = nil
                    for (j, n) in e.n.enumerated().reversed() {
                        let ny = y(n.diaton, s), id = nr[i][j]
                        let nx = cx - w * sp / 2 + (versetzt[j] ? (hoch ? 1 : -1) * 1.12 * sp : 0)
                        noteY[id] = (ny, n.p)
                        dazu(nx, ny, glyphe(kopf), [id], .note)
                        hilfslinien(n.diaton, s, nx, w, id)
                        let st = n.diaton % 7, alt = gilt[n.diaton] ?? grund[st] ?? 0
                        if alt != n.a && !n.haelt {
                            gilt[n.diaton] = n.a
                            spalte = vorigesVz.map { $0 - n.diaton < 6 } ?? false ? spalte + 1 : 0
                            vorigesVz = n.diaton
                            let z: UInt32 = [1: 0xE262, -1: 0xE260, 0: 0xE261, 2: 0xE263, -2: 0xE264][n.a] ?? 0xE261
                            dazu(cx - (w / 2 + 1.25 + CGFloat(spalte) * 1.05) * sp - (versetzt.contains(true) && !hoch ? 1.1 * sp : 0), ny, glyphe(z), [id], .note)
                        }
                        for p in 0..<(e.o ?? 0) {
                            let linie = (n.diaton - (s.violin ? 30 : 18)) % 2 == 0
                            dazu(cx + (w / 2 + 0.45 + CGFloat(p) * 0.6 + (versetzt.contains(true) && hoch ? 1.1 : 0)) * sp, ny - (linie ? sp / 2 : 0), glyphe(0xE1E7), [id], .note)
                        }
                        if o.namen {
                            let nm = n.deutsch, gr: CGFloat = nm.count == 1 ? 0.92 : 0.6
                            namen.append((cx + (versetzt[j] ? (hoch ? 1 : -1) * 1.12 * sp : 0), ny + gr * sp * 0.36, wort(nm, gr, fett: true), id, e.b >= 4, ti))
                        }
                        // Haltebögen
                        let key = n.p
                        if n.haelt, let b = bogen.removeValue(forKey: key) {
                            if !zeilen.isEmpty, zeile(bei: score.bars[b.3][0]) != zeile(bei: bar[0]) {      // Zeilenwechsel: Bogen teilen
                                haltebogen(nx - 1.15 * sp, nx - 0.1 * sp, ny, !hoch, [id])
                                aktTakt = b.3; haltebogen(b.0, b.0 + 1.9 * sp, b.1, !hoch, [b.2]); aktTakt = ti
                            } else { haltebogen(b.0, nx - 0.1 * sp, b.1, !hoch, [b.2, id]) }
                        }
                        if n.bindet { bogen[key] = (nx + (w + 0.1) * sp, ny, id, ti) }
                    }
                    let oben = y(hi, s), unten = y(lo, s)
                    let halsX = hoch ? cx + (0.59 - 0.06) * sp : cx - (0.59 - 0.06) * sp
                    let mitteY = s.unten - 2 * sp
                    let halsEnde = hoch ? min(oben - 3.5 * sp, mitteY) : max(unten + 3.5 * sp, mitteY)
                    koepfe.append(.init(i: i, e: e, ids: nr[i], x: cx, hoch: hoch, oben: oben, unten: unten, halsX: halsX, halsEnde: halsEnde))
                }
                balken(&koepfe, ti, bar, s)
                // Hälse, Fähnchen, Fingersatz
                var trio: [Kopf] = []
                for k in koepfe {
                    if k.e.b >= 2 {
                        let von = k.hoch ? k.unten - 0.17 * sp : k.oben + 0.17 * sp
                        rechteck(k.halsX - 0.06 * sp, min(von, k.halsEnde), 0.12 * sp, abs(von - k.halsEnde), k.ids, .note)
                    }
                    if o.finger { fingersatz(k, s) }
                    if k.e.y != nil { trio.append(k) }
                    if trio.count == 3 || (k.e.y == nil && !trio.isEmpty) {
                        if trio.count == 3 && triolen < 4 {
                            let hochT = trio[0].hoch
                            // steht der Fingersatz auf derselben Seite, rückt die Drei darüber
                            let frei: CGFloat = o.finger && hochT == (s.hand == .rechts) && trio.contains { $0.e.n.contains { $0.f != nil } } ? 1.75 * sp : 0
                            let yy = hochT ? trio.map(\.halsEnde).min()! - 0.7 * sp - frei : trio.map(\.halsEnde).max()! + 1.7 * sp + frei
                            dazu(trio[1].x + (hochT ? 0.1 : -0.8) * sp, yy, glyphe(0xE883), trio.flatMap(\.ids), .tinte)
                            triolen += 1
                        }
                        trio = []
                    }
                }
            }
        }
        // Taktstriche, Taktnummern, Akkordsymbole, Taktwechsel
        guard let ob = systeme.first, let un = systeme.last else { return }
        let y0 = ob.unten - 4 * sp, y1 = un.unten
        var vorn = Array(repeating: CGFloat(0), count: score.bars.count)     // Vorzeichen in zwei Spalten: Taktstrich weiter nach links
        for t in teile where !t.ids.isEmpty {
            let d = x(Double(score.bars[t.takt][0])) - t.links
            if d < 3.4 * sp { vorn[t.takt] = max(vorn[t.takt], d + 0.35 * sp) }
        }
        vorTakt = true
        for (ti, bar) in score.bars.enumerated() where ti > 0 {
            aktTakt = ti
            let vz = score.events.contains { $0.t == bar[0] && $0.n.contains { n in n.a != (Satz.vorzeichen(score.quinten(ti))[n.diaton % 7] ?? 0) } }
            let bx = x(Double(bar[0])) - max((vz ? 2.5 : 1.5) * sp, vorn[ti])
            rechteck(bx, y0, 0.14 * sp, y1 - y0, [], .leise)
            if !kompakt && o.taktnummern { dazu(bx, y0 - 0.55 * sp, wort("\(score.nummer(ti))", 0.72), [], .leise) }
            if let sg = score.sigs?.first(where: { $0[0] == ti }) {
                for s in systeme { taktZahl(sg[1], sg[2], bx - 2 * sp, s) { self.dazu($0, $1, $2, [], .leise) } }
            }
        }
        aktTakt = score.bars.count - 1; vorTakt = false
        let ex = x(Double(score.ende), ende: true) - 0.3 * sp
        rechteck(ex, y0, 0.14 * sp, y1 - y0, [], .tinte); rechteck(ex + 0.45 * sp, y0, 0.5 * sp, y1 - y0, [], .tinte)
        if o.akkorde && !kompakt {
            var voriger = ""
            // eine gemeinsame Zeile über allem, was über dem oberen System steht
            let hoechstes = teile.filter { $0.rolle != .leise }.map { $0.y + $0.pfad.boundingRect.minY }.min() ?? y0
            let ya = min(y0 - 2.7 * sp, hoechstes - 0.55 * sp)
            if !score.chords.isEmpty { rand.oben = min(rand.oben, ya - 1.25 * sp) }
            for a in score.chords {
                if a.s != voriger { aktTakt = score.takt(bei: a.t); dazu(x(Double(a.t)), max(1.3 * sp, ya), wort(a.deutsch, 1.45, fett: true), [], .akkord) }
                voriger = a.s
            }
        }
        if o.pedal && !kompakt { pedal(unten: y1, erste: nr.reduce(0) { $0 + $1.count }) }
        teile.sort { $0.links < $1.links }
        maxBreite += 4
    }

    /// Pedallinie unter den Noten: "Ped." am Anfang, eine Zacke bei jedem Wechsel, ein Haken beim Loslassen.
    private func pedal(unten: CGFloat, erste: Int) {
        guard let ps = score.pedal, !ps.isEmpty else { return }
        let yp = max(unten + 0.6 * sp, teile.map { $0.y + $0.pfad.boundingRect.maxY }.max() ?? 0) + 1.7 * sp, h = 1.0 * sp
        pedalY = yp
        for (k, p) in ps.enumerated() {
            let vorn = k > 0 && ps[k - 1][1] == p[0], hinten = k + 1 < ps.count && ps[k + 1][0] == p[1]
            let stuecke = zeilen.isEmpty ? [(p[0], p[1])] : zeilen.filter { $0.bis > p[0] && $0.von < p[1] }.map { (max(p[0], $0.von), min(p[1], $0.bis)) }
            for (a, e) in stuecke {
                aktTakt = score.takt(bei: a)
                var x0 = x(Double(a)), x1 = x(Double(e), ende: true)
                var linie = Path()
                if a > p[0] { x0 -= 0.5 * sp; linie.move(to: .init(x: 0, y: 0)) }
                else if vorn { linie.move(to: .init(x: 0, y: -h)); linie.addLine(to: .init(x: 0.6 * sp, y: 0)) }
                else {
                    let g = glyphe(0xE650, 0.8); x0 -= 0.6 * sp
                    dazu(x0, yp, g, [erste + k], .tinte)
                    linie.move(to: .init(x: g.boundingRect.maxX + 0.3 * sp, y: 0))
                }
                if e < p[1] { linie.addLine(to: .init(x: x1 - x0 - 0.3 * sp, y: 0)) }
                else if hinten { linie.addLine(to: .init(x: x1 - x0 - 0.6 * sp, y: 0)); linie.addLine(to: .init(x: x1 - x0, y: -h)) }
                else { x1 -= 0.9 * sp; linie.addLine(to: .init(x: x1 - x0, y: 0)); linie.addLine(to: .init(x: x1 - x0, y: -h)) }
                dazu(x0, yp, linie.strokedPath(.init(lineWidth: 0.17 * sp, lineJoin: .round)), [erste + k], .tinte)
            }
        }
    }

    private var namen: [(CGFloat, CGFloat, Path, Int, Bool, Int)] = []

    private func hilfslinien(_ d: Int, _ s: System, _ nx: CGFloat, _ w: CGFloat, _ id: Int) {
        let u = s.violin ? 30 : 18
        var k = u - 2
        while k >= d { rechteck(nx - 0.35 * sp, y(k, s) - 0.07 * sp, (w + 0.7) * sp, 0.14 * sp, [], .leise); k -= 2 }
        k = u + 10
        while k <= d { rechteck(nx - 0.35 * sp, y(k, s) - 0.07 * sp, (w + 0.7) * sp, 0.14 * sp, [], .leise); k += 2 }
    }

    private func pause(_ e: Ereignis, _ s: System, _ cx: CGFloat) {
        let ganz = e.full != nil
        let z: UInt32 = ganz ? 0xE4E3 : [1: 0xE4E3, 2: 0xE4E4, 4: 0xE4E5, 8: 0xE4E6, 16: 0xE4E7, 32: 0xE4E8][e.b] ?? 0xE4E5
        let yy = s.unten - (z == 0xE4E3 ? 3 : 2) * sp
        let p = glyphe(z), b = p.boundingRect
        let px = ganz ? (cx + x(Double(e.t + e.d), ende: true)) / 2 - 0.75 * sp - b.width / 2 : cx - b.width / 2
        dazu(px, yy, p, [], .tinte)
        if (e.o ?? 0) > 0 && !ganz { dazu(cx + b.width / 2 + 0.3 * sp, s.unten - 2.5 * sp, glyphe(0xE1E7), [], .tinte) }
    }

    private func haltebogen(_ a: CGFloat, _ b: CGFloat, _ yy: CGFloat, _ oben: Bool, _ ids: [Int]) {
        let r: CGFloat = oben ? -1 : 1, w = b - a, h = min(1.1 * sp, 0.35 * sp + w * 0.06)
        var p = Path()
        let y0 = r * 0.55 * sp
        p.move(to: .init(x: 0, y: y0))
        p.addCurve(to: .init(x: w, y: y0), control1: .init(x: w * 0.25, y: y0 + r * h * 1.35), control2: .init(x: w * 0.75, y: y0 + r * h * 1.35))
        p.addCurve(to: .init(x: 0, y: y0), control1: .init(x: w * 0.75, y: y0 + r * (h * 1.35 - 0.24 * sp)), control2: .init(x: w * 0.25, y: y0 + r * (h * 1.35 - 0.24 * sp)))
        dazu(a, yy, p, ids, .tinte)
    }

    private func fingersatz(_ k: Kopf, _ s: System) {
        let f = k.e.n.compactMap(\.f)
        guard !f.isEmpty else { return }
        let oberkante = min(k.oben - 0.5 * sp, k.hoch && k.e.b >= 2 ? k.halsEnde : .infinity, s.unten - 4 * sp)
        let unterkante = max(k.unten + 0.5 * sp, !k.hoch && k.e.b >= 2 ? k.halsEnde : -.infinity, s.unten)
        for (j, n) in f.enumerated() {
            if s.hand == .rechts { dazu(k.x, oberkante - (0.55 + CGFloat(j) * 1.25) * sp, wort("\(n)", 1.25), k.ids, .finger) }
            else { dazu(k.x, unterkante + (1.45 + CGFloat(f.count - 1 - j) * 1.25) * sp, wort("\(n)", 1.25), k.ids, .finger) }
        }
    }

    private func balken(_ ks: inout [Kopf], _ ti: Int, _ bar: [Int], _ s: System) {
        let (z, n) = score.taktart(ti)
        let voll = z * 4 * Q / n, fehlt = ti == 0 && score.pickup > 0 ? voll - score.pickup : 0
        let klein = n == 8 && z % 3 == 0 ? Q * 3 / 2 : Q
        let gross = n == 8 && z % 3 == 0 ? Q * 3 / 2 : (n == 4 && z == 4) ? 2 * Q : (n == 4 && z == 3) ? 3 * Q : (n == 4 && z == 2) ? 2 * Q : Q
        func gruppen(_ einheit: Int, _ ix: [Int]) -> [[Int]] {
            var out: [[Int]] = [], akt: [Int] = [], g = -1
            for i in ix {
                let k = ks[i], nummer = (k.e.t - bar[0] + fehlt) / einheit
                let luecke = akt.last.map { ks[$0].e.ende != k.e.t } ?? false
                if k.e.b < 8 || nummer != g || luecke { if !akt.isEmpty { out.append(akt) }; akt = [] }
                g = nummer
                if k.e.b >= 8 { akt.append(i) }
            }
            if !akt.isEmpty { out.append(akt) }
            return out
        }
        let stimmen = Dictionary(grouping: ks.indices) { ks[$0].e.v ?? 0 }
        for (_, ix) in stimmen {
            for g in gruppen(gross, ix.sorted()) {
                let rein = g.allSatisfy { ks[$0].e.b == 8 && ks[$0].e.y == nil && (ks[$0].e.o ?? 0) == 0 }
                for gg in rein ? [g] : gruppen(klein, g) {
                    if gg.count < 2 { faehnchen(ks[gg[0]]) } else { verbinden(&ks, gg, s) }
                }
            }
        }
    }

    private func faehnchen(_ k: Kopf) {
        let z: UInt32 = (k.e.b == 8 ? 0xE240 : k.e.b == 16 ? 0xE242 : 0xE244) + (k.hoch ? 0 : 1)
        dazu(k.halsX - 0.06 * sp, k.halsEnde, glyphe(z), k.ids, .note)
    }

    private func verbinden(_ ks: inout [Kopf], _ g: [Int], _ s: System) {
        let mitteY = s.unten - 2 * sp
        let hoch: Bool = ks[g[0]].e.v.map { $0 % 2 == 1 } ?? {
            let a = g.map { ks[$0].oben }.min()!, b = g.map { ks[$0].unten }.max()!
            return (mitteY - a) < (b - mitteY)
        }()
        for i in g { ks[i].hoch = hoch; ks[i].halsX = ks[i].x + (hoch ? 1 : -1) * 0.53 * sp }
        let r: CGFloat = hoch ? -1 : 1
        func rand(_ k: Kopf) -> CGFloat { hoch ? k.oben : k.unten }
        let a = ks[g.first!], b = ks[g.last!]
        let w = max(1, b.halsX - a.halsX)
        let steig = max(-1.0 * sp, min(1.0 * sp, (rand(b) - rand(a)) * 0.45)) / w
        let tiefe = ks[g[0]].e.b >= 16 || g.contains { ks[$0].e.b >= 16 } ? 3.6 : 3.2
        // so weit weg wie nötig, damit jeder Hals lang genug ist
        var y0 = hoch ? CGFloat.infinity : -CGFloat.infinity
        for i in g {
            let v = rand(ks[i]) + r * tiefe * sp - steig * (ks[i].halsX - a.halsX)
            y0 = hoch ? min(y0, v) : max(y0, v)
        }
        let ids = g.flatMap { ks[$0].ids }
        func balkenStueck(_ x0: CGFloat, _ x1: CGFloat, _ ebene: Int) {
            let d = -r * CGFloat(ebene) * 0.75 * sp, dick = -r * 0.5 * sp
            var p = Path()
            let ya = y0 + steig * (x0 - a.halsX) + d, yb = y0 + steig * (x1 - a.halsX) + d
            p.move(to: .zero); p.addLine(to: .init(x: x1 - x0, y: yb - ya))
            p.addLine(to: .init(x: x1 - x0, y: yb - ya + dick)); p.addLine(to: .init(x: 0, y: dick)); p.closeSubpath()
            dazu(x0, ya, p, ids, .tinte)
        }
        for i in g { ks[i].halsEnde = y0 + steig * (ks[i].halsX - a.halsX) }
        balkenStueck(a.halsX - 0.06 * sp, b.halsX + 0.06 * sp, 0)
        for (ebene, wert) in [(1, 16), (2, 32)] {
            var j = 0
            while j < g.count {
                guard ks[g[j]].e.b >= wert else { j += 1; continue }
                var k = j
                while k + 1 < g.count, ks[g[k + 1]].e.b >= wert { k += 1 }
                if k > j { balkenStueck(ks[g[j]].halsX, ks[g[k]].halsX, ebene) }
                else if j > 0 { balkenStueck(ks[g[j]].halsX - 1.1 * sp, ks[g[j]].halsX, ebene) }
                else { balkenStueck(ks[g[j]].halsX, ks[g[j]].halsX + 1.1 * sp, ebene) }
                j = k + 1
            }
        }
    }

    private func taktZahl(_ z: Int, _ n: Int, _ x: CGFloat, _ s: System, _ f: (CGFloat, CGFloat, Path) -> Void) {
        for (v, yy) in [(z, 3.0), (n, 1.0)] {
            let zi = String(v).compactMap(\.wholeNumberValue).map { UInt32(0xE080 + $0) }
            let breite = CGFloat(zi.count) * 1.75
            for (k, c) in zi.enumerated() { f(x + (CGFloat(k) * 1.75 - breite / 2) * sp, s.unten - yy * sp, glyphe(c)) }
        }
    }

    // MARK: Zeichnen

    private func farbe(_ t: Teil, _ st: [NotenStand]) -> Color {
        switch t.rolle {
        case .leise: return Farbe.linie
        case .akkord: return Farbe.tinteLeise
        default:
            var gemeinsam: NotenStand? = nil
            for i in t.ids where i < st.count { if gemeinsam == nil { gemeinsam = st[i] } else if gemeinsam != st[i] { gemeinsam = .offen; break } }
            switch gemeinsam ?? .offen {
            case .offen: return t.rolle == .finger ? Farbe.tinteLeise : Farbe.tinte
            case .richtig: return Farbe.richtig
            case .mitHilfe: return Farbe.hilfe
            case .verpasst: return Farbe.verpasst
            }
        }
    }

    func zeichnen(_ ctx: GraphicsContext, breite: CGFloat, strichX: CGFloat, pos: Double, stand: [NotenStand], fehler: [(t: Double, p: Int, h: Hand)] = [],
                  bereich: ClosedRange<Int>? = nil, kopf: Bool = true, inline: Bool = false) {
        func linien(_ x0: CGFloat, _ x1: CGFloat) {
            var p = Path()
            for s in systeme { for i in 0..<5 {
                p.addRect(.init(x: x0, y: s.unten - CGFloat(i) * sp - 0.055 * sp, width: x1 - x0, height: 0.11 * sp))
            } }
            ctx.fill(p, with: .color(Farbe.linie))
        }
        let dx = strichX - x(pos)
        linien(0, breite)
        // falsche Tasten als blasse Köpfe knapp vor der richtigen Note
        for f in fehler {
            guard let s = systeme.first(where: { $0.hand == f.h }) ?? systeme.first else { continue }
            let fx = x(f.t) + dx
            guard fx > kopfBreite + sp, fx < breite else { continue }
            var c = ctx
            let d = Ton.aus(midi: f.p, quinten: score.fifths).diaton
            c.translateBy(x: fx - 1.9 * sp, y: max(sp, min(hoehe - sp, y(d, s))))
            c.fill(glyphe(0xE0A4), with: .color(Farbe.falsch.opacity(0.75)))
        }
        // sichtbarer Ausschnitt per binärer Suche (Teile sind nach linker Kante sortiert)
        let sichtbar = (inline ? 0 : kopfBreite * 0.6) - dx, vonX = sichtbar - maxBreite, bisX = breite - dx
        var lo = 0, hi = teile.count
        while lo < hi { let m = (lo + hi) / 2; if teile[m].links < vonX { lo = m + 1 } else { hi = m } }
        var i = lo
        while i < teile.count, teile[i].links < bisX {
            let t = teile[i]; i += 1
            if t.rechts < sichtbar || inline && t.links < x(pos) - 1.9 * sp { continue }
            var c = ctx
            c.translateBy(x: t.x + dx, y: t.y)
            c.fill(t.pfad, with: .color(farbe(t, stand)))
        }
        for n in namen where n.0 + dx > 0 && n.0 + dx < breite {
            var c = ctx
            c.translateBy(x: n.0 + dx, y: n.1)
            c.fill(n.2, with: .color(n.4 ? .white : Farbe.tinte))
        }
        if let b = bereich {
            let a = x(Double(b.lowerBound)) + dx - 1.5 * sp, e = x(Double(b.upperBound)) + dx - 1.5 * sp
            if a > kopfBreite { ctx.fill(Path(CGRect(x: kopfBreite, y: 0, width: a - kopfBreite, height: hoehe)), with: .color(.white.opacity(0.72))) }
            if e < breite { ctx.fill(Path(CGRect(x: e, y: 0, width: breite - e, height: hoehe)), with: .color(.white.opacity(0.72))) }
        }
        guard kopf, let ob = systeme.first, let un = systeme.last else { return }
        // feststehender Kopf mit Schlüssel, Vorzeichen und Taktart
        if !inline {
            ctx.fill(Path(CGRect(x: 0, y: 0, width: kopfBreite, height: hoehe)), with: .color(Farbe.papier))
            ctx.fill(Path(CGRect(x: kopfBreite, y: 0, width: 2.2 * sp, height: hoehe)),
                     with: .linearGradient(.init(colors: [.white, .white.opacity(0)]), startPoint: .init(x: kopfBreite, y: 0), endPoint: .init(x: kopfBreite + 2.2 * sp, y: 0)))
            linien(0, kopfBreite + 2.2 * sp)
        }
        kopfZeichnen(ctx, score.takt(bei: max(0, Int(pos))), taktart: true)
        if systeme.count > 1 { ctx.fill(Path(CGRect(x: 0, y: ob.unten - 4 * sp, width: 0.2 * sp, height: un.unten - ob.unten + 4 * sp)), with: .color(Farbe.tinte)) }
    }

    /// Schlüssel, Vorzeichen und auf Wunsch die Taktart, wie sie in diesem Takt gelten.
    private func kopfZeichnen(_ ctx: GraphicsContext, _ ti: Int, taktart: Bool) {
        let (z, n) = score.taktart(ti), q = score.quinten(ti)
        func male(_ x: CGFloat, _ y: CGFloat, _ p: Path) { var c = ctx; c.translateBy(x: x, y: y); c.fill(p, with: .color(Farbe.tinte)) }
        for s in systeme {
            var kx = 1.0 * sp
            male(kx, s.unten - (s.violin ? 1 : 3) * sp, glyphe(s.violin ? 0xE050 : 0xE062)); kx += 3.3 * sp
            let lagenK = [38, 35, 39, 36, 33, 37, 34], lagenB = [34, 37, 33, 36, 32, 35, 31]
            for k in 0..<min(7, abs(q)) {
                male(kx, y((q > 0 ? lagenK[k] : lagenB[k]) - (s.violin ? 0 : 14), s), glyphe(q > 0 ? 0xE262 : 0xE260)); kx += 1.05 * sp
            }
            if taktart { taktZahl(z, n, kx + 1.2 * sp, s) { male($0, $1, $2) } }
        }
    }

    // MARK: Notenblatt mit Zeilen

    private static func mitTaktart(_ s: Score, _ takt: Int) -> Bool { takt == 0 || s.sigs?.contains { $0[0] == takt } == true }

    /// Rechte Kante von Schlüssel, Vorzeichen und Taktart, wenn eine Zeile mit diesem Takt beginnt. Die Taktart steht nur, wo sie neu ist.
    func kopfEnde(_ takt: Int) -> CGFloat { kopfBreite - (Satz.mitTaktart(score, takt) ? 0.6 : 2.9) * sp }

    /// Setzt das Stück in Zeilen, die genau `breite` füllen.
    static func blatt(score: Score, wahl: HandWahl, breite: CGFloat, sp: CGFloat, optionen: Optionen) -> Satz {
        var o = optionen; o.taktnummern = false
        let probe = Satz(score: score, wahl: wahl, hoehe: 100 * sp, maxSp: sp, optionen: o)
        // Jeder Takt bekommt Platz nach seinen kürzesten Noten, etwas dichter als im laufenden Band
        let dichte: [CGFloat] = score.bars.indices.map { ti in
            let bar = score.bars[ti], vz = Satz.vorzeichen(score.quinten(ti))
            let im = score.events.filter { $0.t >= bar[0] && $0.t < bar[0] + bar[1] && !$0.n.isEmpty && wahl.enthaelt($0.h) }
            let eng = im.contains { e in e.d <= Q / 2 && e.n.contains { $0.a != (vz[$0.diaton % 7] ?? 0) } }
            return 0.86 * sp * max(4.6, min(10.5, (eng ? 3.4 : 2.7) * CGFloat(Q) / CGFloat(max(60, im.map(\.d).min() ?? Q))))
        }
        func breiteVon(_ b: Int) -> CGFloat { CGFloat(score.bars[b][1]) / CGFloat(Q) * dichte[b] }
        // Wie weit Zeichen links vom ersten Schlag eines Taktes stehen: Vorzeichen, breite Akkorde
        var ueberhang = Array(repeating: 0.7 * sp, count: score.bars.count)
        for t in probe.teile where !t.vorTakt {
            let d = probe.x(Double(score.bars[t.takt][0])) - t.links
            if d < 6 * sp { ueberhang[t.takt] = max(ueberhang[t.takt], d) }
        }
        func kopf(_ a: Int) -> CGFloat { probe.kopfEnde(a) + 1.1 * sp + ueberhang[a] }
        func umbruch(_ luft: CGFloat) -> [ClosedRange<Int>] {
            var out: [ClosedRange<Int>] = [], a = 0
            while a < score.bars.count {
                var b = a, w = breiteVon(a)
                let platz = breite - kopf(a) - 0.75 * sp
                while b + 1 < score.bars.count, (w + breiteVon(b + 1)) * luft <= platz { b += 1; w += breiteVon(b) }
                out.append(a...b); a = b + 1
            }
            return out
        }
        // Gleich viele Zeilen, aber gleichmäßig gefüllt, damit am Ende kein einzelner Takt übrig bleibt
        var gruppen = umbruch(1), luft: CGFloat = 1
        while luft < 1.8 { luft += 0.04; let g = umbruch(luft); if g.count > gruppen.count { break }; gruppen = g }
        var zeilen: [Zeile] = [], x0: CGFloat = 0, dehnung: CGFloat = 1
        for g in gruppen {
            let k = kopf(g.lowerBound), voll = (breite - k - 0.75 * sp) / g.map(breiteVon).reduce(0, +)
            // eine kurze letzte Zeile nicht über die ganze Breite ziehen
            dehnung = g.upperBound == score.bars.count - 1 && zeilen.count > 0 ? min(voll, dehnung * 1.25) : voll
            zeilen.append(.init(takte: g, von: score.bars[g.lowerBound][0], bis: score.bars[g.upperBound][0] + score.bars[g.upperBound][1], x0: x0, kopf: k, ppq: g.map { dichte[$0] * dehnung }))
            x0 += breite
        }
        return Satz(score: score, wahl: wahl, hoehe: 100 * sp, maxSp: sp, optionen: o, zeilen: zeilen)
    }

    /// Höhe einer Zeile ohne Abstand zur nächsten.
    var zeilenHoehe: CGFloat { max(rand.unten, (systeme.last?.unten ?? 0) + sp) - oberkante }
    private var oberkante: CGFloat { min(rand.oben, (systeme.first?.unten ?? 0) - 6.2 * sp) }

    /// Zeichnet eine Zeile ab der Oberkante des Bildes. markiert: der Takt, der gerade gespielt wird.
    func zeichnen(zeile i: Int, _ ctx: GraphicsContext, markiert: Int?) {
        guard zeilen.indices.contains(i), let ob = systeme.first, let un = systeme.last else { return }
        if zeilenTeile.isEmpty {
            zeilenTeile = Array(repeating: [], count: zeilen.count)
            var zu = Array(repeating: 0, count: score.bars.count)
            for (k, z) in zeilen.enumerated() { for b in z.takte { zu[b] = k } }
            for t in teile { zeilenTeile[zu[t.takt]].append(t) }
        }
        let z = zeilen[i], erster = z.takte.lowerBound
        var ctx = ctx
        ctx.translateBy(x: 0, y: -oberkante)
        let dx = z.kopf - z.x0, rechts = x(Double(z.bis), ende: true) + dx + 0.65 * sp
        let y0 = ob.unten - 4 * sp, h = un.unten - y0
        if let m = markiert, z.takte.contains(m) {
            let a = x(Double(score.bars[m][0])) + dx - 1.5 * sp, e = x(Double(score.bars[m][0] + score.bars[m][1]), ende: true) + dx - 1.5 * sp
            ctx.fill(Path(roundedRect: CGRect(x: a, y: y0 - 1.2 * sp, width: e - a, height: h + 2.4 * sp), cornerRadius: 0.5 * sp), with: .color(Farbe.rechts.opacity(0.09)))
        }
        var linien = Path()
        for s in systeme { for k in 0..<5 { linien.addRect(.init(x: 0, y: s.unten - CGFloat(k) * sp - 0.055 * sp, width: rechts, height: 0.11 * sp)) } }
        ctx.fill(linien, with: .color(Farbe.linie))
        for t in zeilenTeile[i] where !(t.vorTakt && t.takt == erster) {
            var c = ctx
            c.translateBy(x: t.x + dx, y: t.y)
            c.fill(t.pfad, with: .color(farbe(t, [])))
        }
        for n in namen where z.takte.contains(n.5) {
            var c = ctx
            c.translateBy(x: n.0 + dx, y: n.1)
            c.fill(n.2, with: .color(n.4 ? .white : Farbe.tinte))
        }
        kopfZeichnen(ctx, erster, taktart: Satz.mitTaktart(score, erster))
        var striche = Path()
        striche.addRect(.init(x: 0, y: y0, width: 0.14 * sp, height: h))
        if i < zeilen.count - 1 { striche.addRect(.init(x: rechts - 0.14 * sp, y: y0, width: 0.14 * sp, height: h)) }
        ctx.fill(striche, with: .color(Farbe.linie))
        if i > 0 {
            var c = ctx; c.translateBy(x: 0.7 * sp, y: y0 - 0.8 * sp)
            c.fill(wort("\(score.nummer(erster))", 1.0), with: .color(Farbe.tinteLeise))
        }
    }
}

/// Ein paar Takte als Bild zu einer Erklärung, eine Zeile über die ganze Breite.
struct NotenBild: View {
    let score: Score
    let hand: HandWahl
    var body: some View {
        GeometryReader { g in
            let satz = Self.satz(score, hand, breite: g.size.width - 128)
            Canvas { ctx, size in
                var c = ctx; c.translateBy(x: 64, y: max(0, (size.height - satz.zeilenHoehe) / 2))
                satz.zeichnen(zeile: 0, c, markiert: nil)
            }
        }
        .background(Farbe.papier).accessibilityHidden(true)
    }

    /// So groß wie möglich, aber in einer Zeile.
    static func satz(_ s: Score, _ h: HandWahl, breite: CGFloat) -> Satz {
        var sp: CGFloat = h == .beide ? 11.5 : 17, satz = Satz.blatt(score: s, wahl: h, breite: breite, sp: sp, optionen: .init())
        while satz.zeilen.count > 1, sp > 8 { sp -= 1; satz = Satz.blatt(score: s, wahl: h, breite: breite, sp: sp, optionen: .init()) }
        return satz
    }
}

/// Notenanfang als Titelbild eines Stücks.
struct Incipit: View {
    let score: Score
    var hand: HandWahl? = nil
    @State private var satz: Satz?
    var body: some View {
        let fertig = satz       // außerhalb des Canvas lesen, sonst zeichnet SwiftUI nach dem Setzen nicht neu
        return GeometryReader { g in
            Canvas { ctx, size in
                guard let s = fertig else { return }
                let erster = score.events.first { !$0.n.isEmpty && (hand ?? wahl).enthaelt($0.h) }?.t ?? 0
                s.zeichnen(ctx, breite: size.width, strichX: s.kopfBreite + 0.9 * s.sp, pos: Double(erster), stand: [], inline: true)
            }
            .onChange(of: score.id, initial: true) { satz = Satz(score: score.anfang(8), wahl: hand ?? wahl, hoehe: g.size.height, maxSp: 11, optionen: .init(finger: false, akkorde: false), kompakt: true) }
        }
        .accessibilityHidden(true)
    }
    private var wahl: HandWahl { score.hat(.rechts) ? .rechts : .links }
}
