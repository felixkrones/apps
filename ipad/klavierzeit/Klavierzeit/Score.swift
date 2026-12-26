import Foundation

/// Zeiteinheit überall: Ticks, 480 pro Viertel.
let Q = 480

enum Hand: String, Codable, CaseIterable {
    case rechts = "R", links = "L"
}

enum HandWahl: String, CaseIterable, Identifiable {
    case links = "L", beide = "B", rechts = "R"
    var id: String { rawValue }
    var name: String { self == .links ? "Links" : self == .rechts ? "Rechts" : "Beide" }
    func enthaelt(_ h: Hand) -> Bool { self == .beide || rawValue == h.rawValue }
}

struct Ton: Codable, Equatable {
    var p: Int            // MIDI-Nummer
    var s: String         // Stammton, englisch
    var a: Int            // Vorzeichen: -1 b, 1 Kreuz
    var o: Int            // Oktave
    var f: Int?           // Finger
    var x: Int?           // Bit 1: gebunden zum nächsten, Bit 2: gebunden vom vorigen

    var haelt: Bool { (x ?? 0) & 2 != 0 }
    var bindet: Bool { (x ?? 0) & 1 != 0 }
    var diaton: Int { o * 7 + Ton.stufen[s]! }

    static let stufen = ["C": 0, "D": 1, "E": 2, "F": 3, "G": 4, "A": 5, "B": 6]
    static let halbton = [0, 2, 4, 5, 7, 9, 11]
    static let namen = ["C", "D", "E", "F", "G", "A", "B"]

    /// Schreibweise aus der Tonart ableiten (für Import und Übungen).
    static func aus(midi: Int, quinten: Int) -> Ton {
        let pc = midi % 12, okt = midi / 12 - 1
        if let i = halbton.firstIndex(of: pc) { return Ton(p: midi, s: namen[i], a: 0, o: okt) }
        if quinten < 0 {
            let i = halbton.firstIndex(of: pc + 1)!
            return Ton(p: midi, s: namen[i], a: -1, o: okt)
        }
        let i = halbton.firstIndex(of: pc - 1)!
        return Ton(p: midi, s: namen[i], a: 1, o: okt)
    }

    var deutsch: String { Ton.deutsch(s, a) }

    static func deutsch(_ s: String, _ a: Int) -> String {
        if a == 0 { return s == "B" ? "H" : s }
        if a == 1 { return (s == "B" ? "H" : s) + "is" }
        if a == -1 { return s == "B" ? "B" : s == "E" ? "Es" : s == "A" ? "As" : s + "es" }
        return (s == "B" ? "H" : s) + (a > 0 ? "isis" : "eses")
    }

    static func tastenname(_ midi: Int) -> String {
        ["C", "Cis", "D", "Es", "E", "F", "Fis", "G", "As", "A", "B", "H"][midi % 12]
    }
}

struct Ereignis: Codable, Equatable {
    var h: Hand
    var t: Int
    var d: Int
    var b: Int            // 1, 2, 4, 8, 16, 32
    var o: Int?           // Punkte
    var y: Int?           // Triole
    var v: Int?           // Stimme (nur Import, ab 1)
    var full: Int?        // Pause über den ganzen Takt
    var n: [Ton]
    var ende: Int { t + d }
}

struct Akkord: Codable, Equatable {
    var t: Int
    var d: Int
    var s: String         // Symbol, englisch
    var r: Int            // Grundton 0...11
    var i: [Int]          // Intervalle

    /// Schreibweise der zwölf Grundtöne, passend zu den Vorzeichen.
    static func grundtoene(_ quinten: Int) -> [String] {
        quinten < 0 ? ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
            : quinten > 2 ? ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
            : ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    }

    var deutsch: String {
        guard let c = s.first else { return s }
        var rest = s.dropFirst()
        var a = 0
        if rest.first == "#" { a = 1; rest = rest.dropFirst() } else if rest.first == "b" { a = -1; rest = rest.dropFirst() }
        return Ton.deutsch(String(c), a) + rest
    }
}

struct Score: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var composer: String
    var category: String
    var level: Int
    var num: Int
    var den: Int
    var tempo: Double     // Viertel pro Minute
    var fifths: Int
    var minor: Bool
    var pickup: Int
    var style: String
    var tip: String
    var klang: String?    // passender Klang am GEWA PP-3, nil = Klavier
    var bars: [[Int]]     // [Start, Länge]
    var events: [Ereignis]
    var chords: [Akkord]
    var sigs: [[Int]]?    // Taktwechsel: [Takt, Zähler, Nenner]
    var keys: [[Int]]?    // Tonartwechsel: [Takt, Quinten]
    var pedal: [[Int]]?   // Haltepedal: [treten, loslassen]

    var ende: Int { bars.last.map { $0[0] + $0[1] } ?? 0 }
    var taktLaenge: Int { num * 4 * Q / den }
    /// Länge eines Zählschlags: bei 6/8 die punktierte Viertel.
    var schlag: Int { den == 8 && num % 3 == 0 ? Q * 3 / 2 : 4 * Q / den }
    var istEigen: Bool { category == "Eigene" }
    /// Aus einer MIDI- oder MusicXML-Datei: hier lohnt sich die leichte Fassung.
    var istImport: Bool { istEigen || id.hasPrefix("kauf-") }

    /// Nur die ersten Takte, für Vorschaubilder.
    func anfang(_ n: Int) -> Score {
        guard bars.count > n else { return self }
        var s = self
        s.bars = Array(bars.prefix(n)); let e = s.ende
        s.events = events.filter { $0.t < e }; s.chords = []; s.pedal = nil
        return s
    }

    /// Ein Ausschnitt aus ganzen Takten, der wieder bei null beginnt.
    func takte(_ r: ClosedRange<Int>) -> Score {
        var s = self
        let a = bars[r.lowerBound][0], b = bars[r.upperBound][0] + bars[r.upperBound][1]
        s.bars = bars[r].map { [$0[0] - a, $0[1]] }
        s.events = events.filter { $0.t >= a && $0.t < b }.map { var e = $0; e.t -= a; return e }
        s.chords = chords.filter { $0.t >= a && $0.t < b }.map { var c = $0; c.t -= a; return c }
        s.pedal = nil; if r.lowerBound > 0 { s.pickup = 0 }
        return s
    }

    func hat(_ h: Hand) -> Bool { events.contains { $0.h == h && !$0.n.isEmpty } }
    var haende: [HandWahl] {
        switch (hat(.links), hat(.rechts)) {
        case (true, true): return [.links, .beide, .rechts]
        case (true, false): return [.links]
        default: return [.rechts]
        }
    }

    func takt(bei t: Int) -> Int {
        var lo = 0, hi = bars.count - 1
        while lo < hi {
            let m = (lo + hi + 1) / 2
            if bars[m][0] <= t { lo = m } else { hi = m - 1 }
        }
        return lo
    }

    func taktart(_ takt: Int) -> (Int, Int) {
        let s = sigs?.last { $0[0] <= takt }
        return s.map { ($0[1], $0[2]) } ?? (num, den)
    }

    func quinten(_ takt: Int) -> Int { keys?.last { $0[0] <= takt }?[1] ?? fifths }

    /// Taktnummer, wie sie gedruckt würde: der Auftakt zählt nicht.
    func nummer(_ takt: Int) -> Int { pickup > 0 ? max(takt, 1) : takt + 1 }

    func tonumfang(_ wahl: HandWahl, von: Int = 0, bis: Int = .max) -> ClosedRange<Int> {
        let ps = events.filter { wahl.enthaelt($0.h) && $0.t >= von && $0.t < bis }.flatMap { $0.n.map(\.p) }
        return (ps.min() ?? 60)...(ps.max() ?? 72)
    }
}

// MARK: - Kurs

struct Schritt: Codable, Equatable {
    var art: String           // info (mit Tasten oder Takten aus einem Stück), tasten, spiel
    var titel: String
    var text: String?
    var tasten: [Int]?
    var finger: [Int]?
    var hand: String
    var noten: [Int]?
    var anzahl: Int?
    var song: String?
    var modus: String?
    var pedal: Bool?
    var nurToene: Bool?       // erst einmal ohne Rhythmus
    var tipp: String?         // statt des Tipps vom Stück
    var tempo: Int?
    var von: Int?
    var bis: Int?
}

struct Lektion: Codable, Identifiable, Equatable {
    var id: String
    var titel: String
    var nummer: String
    var schritte: [Schritt]
    var name: String { "\(nummer) \(titel)" }
}

struct Kapitel: Codable, Identifiable, Equatable {
    var titel: String
    var text: String
    var lektionen: [Lektion]
    var id: String { titel }
}

// MARK: - Notentext aus rohen Tönen bauen (Import, Übungen, leichte Fassung)

struct RohTon { var t: Int; var d: Int; var p: Int; var h: Hand; var ton: Ton? = nil }

enum Notator {
    static let werte: [(ticks: Int, b: Int, punkt: Int)] = [
        (1920, 1, 0), (1440, 2, 1), (960, 2, 0), (720, 4, 1), (480, 4, 0), (360, 8, 1), (240, 8, 0), (180, 16, 1), (120, 16, 0), (60, 32, 0)
    ]

    /// Einstimmig pro Hand: gleiche Einsätze werden Akkorde, Lücken werden Pausen, Bögen über den Taktstrich.
    static func ereignisse(_ roh: [RohTon], bars: [[Int]], hand: Hand, quinten: (Int) -> Int) -> [Ereignis] {
        var gruppen: [Int: [RohTon]] = [:]
        for r in roh where r.h == hand { gruppen[r.t, default: []].append(r) }
        let starts = gruppen.keys.sorted()
        var out: [Ereignis] = []
        guard let last = bars.last else { return [] }
        let ende = last[0] + last[1]

        func fuelle(von a: Int, bis b: Int, toene: [Ton]) {
            var t = a, erster = true
            while t < b {
                guard let ti = bars.lastIndex(where: { $0[0] <= t }) else { return }
                let bar = bars[ti], barEnde = bar[0] + bar[1]
                if toene.isEmpty && t == bar[0] && b >= barEnde {
                    out.append(Ereignis(h: hand, t: t, d: bar[1], b: 1, full: 1, n: [])); t = barEnde; continue
                }
                let rest = min(b, barEnde) - t
                let imSchlag = (t - bar[0]) % Q
                var stueck: (Int, Int, Int, Int?)
                if rest % 60 != 0 || imSchlag % 60 != 0 {     // Triolenraster
                    let d = rest >= 320 && imSchlag % 480 <= 160 ? 320 : min(rest, 160)
                    stueck = (d, d == 320 ? 4 : 8, 0, 1)
                } else {
                    // Auf unbetonten Zeiten nicht über den Schlag hinaus schreiben, außer bei einfachen Synkopen.
                    var maxd = rest
                    if imSchlag != 0 { maxd = min(rest, imSchlag == 240 && rest >= 480 && rest < 960 ? 480 : Q - imSchlag) }
                    let w = werte.first { $0.ticks <= maxd } ?? (60, 32, 0)
                    stueck = (w.0, w.1, w.2, nil)
                }
                let n = toene.map { ton -> Ton in
                    var k = ton; k.x = (erster ? 0 : 2) | (t + stueck.0 < b ? 1 : 0); return k
                }
                out.append(Ereignis(h: hand, t: t, d: stueck.0, b: stueck.1, o: stueck.2 > 0 ? stueck.2 : nil, y: stueck.3, n: n))
                t += stueck.0; erster = false
            }
        }

        var pos = 0
        for (i, s) in starts.enumerated() {
            let naechster = i + 1 < starts.count ? starts[i + 1] : ende
            if s > pos { fuelle(von: pos, bis: s, toene: []) }
            let g = gruppen[s]!
            var e = min(naechster, s + max(60, g.map(\.d).max()!))
            if naechster - e <= 60 { e = naechster }
            let q = quinten(bars.lastIndex { $0[0] <= s } ?? 0)
            var gesehen = Set<Int>()
            let toene = g.sorted { $0.p < $1.p }.filter { gesehen.insert($0.p).inserted }
                .map { r in r.ton.map { var t = $0; t.x = nil; return t } ?? Ton.aus(midi: r.p, quinten: q) }
            fuelle(von: s, bis: e, toene: toene)
            pos = e
        }
        if pos < ende { fuelle(von: pos, bis: ende, toene: []) }
        return out
    }
}

extension Score {
    /// Alle angeschlagenen Töne mit ihrer vollen Klangdauer (Haltebögen zusammengefasst).
    func angeschlagen(_ wahl: HandWahl = .beide) -> [RohTon] {
        var out: [RohTon] = []
        var offen: [String: Int] = [:]
        for e in events.sorted(by: { $0.t < $1.t }) where wahl.enthaelt(e.h) {
            for n in e.n {
                let k = "\(e.h.rawValue)\(n.p)"
                if n.haelt, let i = offen[k] { out[i].d = e.ende - out[i].t }
                else { out.append(RohTon(t: e.t, d: e.d, p: n.p, h: e.h, ton: n)); offen[k] = out.count - 1 }
                if !n.bindet { offen[k] = nil }
            }
        }
        return out
    }

    /// Um Halbtöne versetzt, in eine Tonart mit den angegebenen Vorzeichen.
    func versetzt(um k: Int, quinten: Int) -> Score {
        var s = self
        s.fifths = quinten; s.keys = nil
        for i in s.events.indices { for j in s.events[i].n.indices {
            let alt = s.events[i].n[j]
            var neu = Ton.aus(midi: alt.p + k, quinten: quinten); neu.x = alt.x
            s.events[i].n[j] = neu
        } }
        let namen = Akkord.grundtoene(quinten)
        for i in s.chords.indices {
            let r = ((s.chords[i].r + k) % 12 + 12) % 12
            let endung = s.chords[i].s.dropFirst().drop { $0 == "#" || $0 == "b" }
            s.chords[i].r = r; s.chords[i].s = namen[r] + endung
        }
        return s
    }

    /// Leichte Fassung: C-Dur oder a-Moll, rechts nur die Oberstimme in Achteln, links nur der tiefste Ton je halbem Takt.
    func leicht() -> Score {
        if abs(fifths) > 1 {
            let k = (((-fifths * 7) % 12) + 12) % 12
            return versetzt(um: k > 6 ? k - 12 : k, quinten: 0).leicht()
        }
        var alle = angeschlagen()
        for i in alle.indices where alle[i].h == .rechts && alle[i].t % 160 != 0 { alle[i].t = (alle[i].t + Q / 4) / (Q / 2) * (Q / 2) }
        var roh: [RohTon] = []
        let r = Dictionary(grouping: alle.filter { $0.h == .rechts }, by: \.t)
        var letzter = -Q
        for t in r.keys.sorted() {
            guard var top = r[t]!.max(by: { $0.p < $1.p }) else { continue }
            if t - letzter < Q / 4 { continue }           // Verzierungen auslassen
            // Begleittöne unter einem noch klingenden höheren Ton überspringen
            if let v = roh.last, v.t + v.d > t + Q / 4, v.p > top.p + 4 { continue }
            if let v = roh.last, v.t + v.d > t { roh[roh.count - 1].d = t - v.t }
            top.ton?.f = nil
            roh.append(top); letzter = t
        }
        for bar in bars {
            let halb = bar[1] >= 4 * Q ? bar[1] / 2 : bar[1]
            var t = bar[0], vorige: Int? = nil
            while t < bar[0] + bar[1] {
                let im = alle.filter { $0.h == .links && $0.t < t + halb && $0.t + $0.d > t }
                if var tief = im.min(by: { $0.p < $1.p }) {
                    if vorige == tief.p, var v = roh.last, v.h == .links { v.d += halb; roh[roh.count - 1] = v }
                    else { tief.t = t; tief.d = halb; tief.ton?.f = nil; roh.append(tief) }
                    vorige = tief.p
                } else { vorige = nil }
                t += halb
            }
        }
        var s = self
        s.events = Notator.ereignisse(roh, bars: bars, hand: .rechts, quinten: quinten)
            + (hat(.links) ? Notator.ereignisse(roh, bars: bars, hand: .links, quinten: quinten) : [])
        s.events.sort { ($0.t, $0.h == .links ? 1 : 0) < ($1.t, $1.h == .links ? 1 : 0) }
        return s
    }

    static let ohneRhythmus = "Hier zählt nur, dass die Finger sitzen. Der Rhythmus kommt im nächsten Schritt."

    /// Alle Einsätze einer Hand der Reihe nach als gleichmäßige Viertel: erst die Finger, dann der Rhythmus.
    func nurToene(_ h: Hand) -> Score {
        let gruppen = Dictionary(grouping: angeschlagen().filter { $0.h == h }, by: \.t).sorted { $0.key < $1.key }.map(\.value)
        let roh = gruppen.enumerated().flatMap { i, g in g.map { var n = $0; n.t = i * Q; n.d = Q; return n } }
        var s = self
        s.id = "uebung"; s.num = 4; s.den = 4; s.pickup = 0; s.sigs = nil; s.pedal = nil; s.chords = []; s.style = "keine"
        s.tip = Self.ohneRhythmus
        s.bars = stride(from: 0, to: gruppen.count, by: 4).map { [$0 * Q, 4 * Q] }
        s.events = Notator.ereignisse(roh, bars: s.bars, hand: h) { s.quinten($0) }
        return s
    }

    /// Zufällige Töne für "Finde die Taste" und das Blattspiel-Training.
    static func uebung(titel: String, noten: [Int], hand: Hand, anzahl: Int, quinten: Int = 0) -> Score {
        var wahl: [Int] = []
        var sack: [Int] = []
        while wahl.count < anzahl {
            if sack.isEmpty { sack = noten.shuffled() }
            let k = sack.removeLast()
            if k == wahl.last && noten.count > 1 { sack.insert(k, at: 0); if sack.count == 1 { sack.append(contentsOf: noten.shuffled()) }; continue }
            wahl.append(k)
        }
        if anzahl % 2 == 1 { wahl.append(noten[0]) }
        let bars = stride(from: 0, to: wahl.count, by: 2).map { [$0 / 2 * 4 * Q, 4 * Q] }
        let ev = wahl.enumerated().map { i, p in
            Ereignis(h: hand, t: i * 2 * Q, d: 2 * Q, b: 2, n: [Ton.aus(midi: p, quinten: quinten)])
        }
        return Score(id: "uebung", title: titel, composer: "", category: "Übung", level: 1, num: 4, den: 4, tempo: 120,
                     fifths: quinten, minor: false, pickup: 0, style: "keine", tip: "", bars: bars, events: ev, chords: [])
    }
}
