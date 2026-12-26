import Foundation
import Compression
import UniformTypeIdentifiers

enum ImportFehler: LocalizedError {
    case format, leer, beschaedigt, pdf
    var errorDescription: String? {
        switch self {
        case .format: return "Diese Datei kann die App nicht lesen. Möglich sind MusicXML (.musicxml, .mxl, .xml) und MIDI (.mid)."
        case .leer: return "In der Datei stehen keine Noten für Klavier."
        case .beschaedigt: return "Die Datei ist unvollständig oder beschädigt. Lade sie noch einmal herunter."
        case .pdf: return "Ein PDF ist nur ein Bild der Noten. Lade das Stück als MusicXML oder MIDI herunter."
        }
    }
}

enum NotenImport {
    static let typen: [UTType] = ["musicxml", "mxl", "xml", "mid", "midi"].compactMap { UTType(filenameExtension: $0) } + [.midi, .xml, .pdf]

    static func lade(_ d: Data, name: String) throws -> Score {
        guard d.count > 8 else { throw ImportFehler.beschaedigt }
        if d.starts(with: Array("%PDF".utf8)) { throw ImportFehler.pdf }
        if d.starts(with: Array("MThd".utf8)) { return try MIDIDatei.lade(d, name: name) }
        if d.starts(with: [0x50, 0x4B]) { return try MusicXML.lade(Zip.partitur(d), name: name) }
        if String(decoding: d.prefix(4000), as: UTF8.self).contains("score-partwise") || String(data: d.prefix(4000), encoding: .utf16)?.contains("score-partwise") == true {
            return try MusicXML.lade(d, name: name)
        }
        throw ImportFehler.format
    }
}

// MARK: - ZIP (für .mxl)

enum Zip {
    static func partitur(_ d: Data) throws -> Data {
        let b = [UInt8](d)
        func u16(_ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : 0 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        guard b.count > 22, let ende = stride(from: b.count - 22, through: max(0, b.count - 66000), by: -1).first(where: { u32($0) == 0x06054b50 })
        else { throw ImportFehler.beschaedigt }
        var i = u32(ende + 16)
        var dateien: [String: Data] = [:]
        for _ in 0..<u16(ende + 10) {
            guard i + 46 <= b.count, u32(i) == 0x02014b50 else { break }
            let art = u16(i + 10), klein = u32(i + 20), gross = u32(i + 24), nl = u16(i + 28), lokal = u32(i + 42)
            guard i + 46 + nl <= b.count else { break }
            let name = String(decoding: b[(i + 46)..<(i + 46 + nl)], as: UTF8.self)
            let start = lokal + 30 + u16(lokal + 26) + u16(lokal + 28)
            i += 46 + nl + u16(i + 30) + u16(i + 32)
            guard name.hasSuffix("xml"), start + klein <= b.count, gross < 100_000_000 else { continue }
            let roh = Array(b[start..<(start + klein)])
            if art == 0 { dateien[name] = Data(roh); continue }
            var aus = [UInt8](repeating: 0, count: max(gross, 1))
            let n = compression_decode_buffer(&aus, aus.count, roh, roh.count, nil, COMPRESSION_ZLIB)
            if n > 0 { dateien[name] = Data(aus[0..<n]) }
        }
        if let c = dateien["META-INF/container.xml"].map({ String(decoding: $0, as: UTF8.self) }),
           let r = c.range(of: "full-path=\"") {
            let pfad = String(c[r.upperBound...].prefix { $0 != "\"" })
            if let p = dateien[pfad] { return p }
        }
        if let p = dateien.first(where: { !$0.key.hasPrefix("META-INF") })?.value { return p }
        throw ImportFehler.beschaedigt
    }
}

// MARK: - MusicXML

/// Kleiner XML-Baum, reicht für MusicXML.
final class Knoten: NSObject, XMLParserDelegate {
    var name = "", attr: [String: String] = [:], text = "", kinder: [Knoten] = []
    private var stapel: [Knoten] = []

    static func lesen(_ d: Data) -> Knoten? {
        let w = Knoten(); w.stapel = [w]
        let p = XMLParser(data: d); p.delegate = w; p.shouldResolveExternalEntities = false
        return p.parse() ? w.kinder.first : nil
    }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        let k = Knoten(); k.name = e; k.attr = a
        stapel.last!.kinder.append(k); stapel.append(k)
    }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) { stapel.removeLast() }
    func parser(_ p: XMLParser, foundCharacters s: String) { stapel.last!.text += s }

    subscript(_ n: String) -> Knoten? { kinder.first { $0.name == n } }
    func alle(_ n: String) -> [Knoten] { kinder.filter { $0.name == n } }
    func zahl(_ n: String) -> Int? { self[n].flatMap { Int($0.wert) ?? Double($0.wert).map { Int($0) } } }
    var wert: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum MusicXML {
    static func lade(_ d: Data, name: String) throws -> Score {
        guard let w = Knoten.lesen(d) else { throw ImportFehler.beschaedigt }
        guard w.name == "score-partwise" else { throw ImportFehler.format }
        let teile = w.alle("part")
        func systeme(_ p: Knoten) -> Int { p.alle("measure").first?["attributes"]?.zahl("staves") ?? 1 }
        // Klavierteil: zwei Systeme. Sonst die ersten beiden Stimmen als rechte und linke Hand.
        let klavier = teile.last { systeme($0) >= 2 }
        let quellen: [Knoten] = klavier.map { [$0] } ?? Array(teile.prefix(2))
        guard let erster = quellen.first else { throw ImportFehler.leer }

        let folge = reihenfolge(erster)
        var bars: [[Int]] = [], ev: [Ereignis] = [], chords: [(Int, String, Int, [Int])] = []
        var sigs: [[Int]] = [], keys: [[Int]] = [], tempo: Double? = nil
        var quinten0 = 0, moll = false, start = 0

        for (qi, teil) in quellen.enumerated() {
            let takte = teil.alle("measure")
            var div = 1, zaehler = 4, nenner = 4, quinten = 0
            // Attribute vorab je Takt einsammeln, damit Wiederholungen stimmen
            struct Kopf { var div = 1; var z = 4; var n = 4; var q = 0 }
            var koepfe: [Kopf] = []
            for m in takte {
                for a in m.alle("attributes") {
                    div = a.zahl("divisions") ?? div
                    if let t = a["time"] {
                        zaehler = t["beats"]?.wert.split(separator: "+").compactMap { Int($0) }.reduce(0, +) ?? zaehler
                        nenner = t.zahl("beat-type") ?? nenner
                    }
                    if let k = a["key"] {
                        quinten = k.zahl("fifths") ?? quinten
                        if m === takte.first { moll = k["mode"]?.wert == "minor" }
                    }
                }
                koepfe.append(Kopf(div: max(1, div), z: max(1, zaehler), n: max(1, nenner), q: quinten))
            }
            start = 0
            for (bi, mi) in folge.enumerated() where mi < takte.count {
                let m = takte[mi]; let k = koepfe[mi]
                func ticks(_ x: Int) -> Int { Int((Double(x) * Double(Q) / Double(k.div)).rounded()) }
                var t = 0, weit = 0, letzter = 0
                var takt: [Ereignis] = []
                for x in m.kinder {
                    switch x.name {
                    case "backup": t = max(0, t - ticks(x.zahl("duration") ?? 0))
                    case "forward": t += ticks(x.zahl("duration") ?? 0); weit = max(weit, t)
                    case "direction", "sound":
                        let s = x.name == "sound" ? x : x["sound"]
                        if tempo == nil {
                            if let txt = s?.attr["tempo"], let v = Double(txt) { tempo = v }
                            else if let mm = x["direction-type"]?["metronome"], let pm = mm["per-minute"].flatMap({ Double($0.wert.filter { "0123456789.".contains($0) }) }) {
                                let laengen: [String: Double] = ["half": 2, "quarter": 1, "eighth": 0.5]
                                let f: Double = laengen[mm["beat-unit"]?.wert ?? "quarter"] ?? 1
                                tempo = pm * f * (mm["beat-unit-dot"] != nil ? 1.5 : 1)
                            }
                        }
                    case "harmony":
                        if qi == 0, let h = harmonie(x) { chords.append((start + t + ticks(x.zahl("offset") ?? 0), h.0, h.1, h.2)) }
                    case "note":
                        if x["grace"] != nil || x["cue"] != nil { continue }
                        let d = ticks(x.zahl("duration") ?? 0)
                        let akkord = x["chord"] != nil
                        let von = akkord ? letzter : t
                        if !akkord { letzter = t; t += d; weit = max(weit, t) }
                        let system = x.zahl("staff") ?? 1
                        let hand: Hand = klavier != nil ? (system == 1 ? .rechts : .links) : (qi == 0 ? .rechts : .links)
                        let stimme = Int(x["voice"]?.wert ?? "1") ?? 1
                        let typ = ["whole": 1, "half": 2, "quarter": 4, "eighth": 8, "16th": 16, "32nd": 32, "64th": 32, "breve": 1][x["type"]?.wert ?? ""]
                        let wert = typ ?? (Notator.werte.first { $0.ticks <= d }?.b ?? 16)
                        if x["rest"] != nil {
                            let ganz = x["rest"]?.attr["measure"] == "yes" || (typ == nil && d >= k.z * 4 * Q / k.n)
                            if x.attr["print-object"] == "no" { continue }
                            takt.append(Ereignis(h: hand, t: von, d: d, b: ganz ? 1 : wert, o: x.alle("dot").isEmpty ? nil : 1, v: stimme, full: ganz ? 1 : nil, n: []))
                            continue
                        }
                        guard let p = x["pitch"], let s = p["step"]?.wert, let okt = p.zahl("octave"), let st = Ton.stufen[s] else { continue }
                        let a = p.zahl("alter") ?? 0
                        let bogen = Set(x.alle("tie").compactMap { $0.attr["type"] })
                        let f = x.alle("notations").compactMap { $0["technical"]?["fingering"].flatMap { Int($0.wert) } }.first
                        let ton = Ton(p: 12 * (okt + 1) + Ton.halbton[st] + a, s: s, a: a, o: okt, f: f,
                                      x: (bogen.contains("start") ? 1 : 0) | (bogen.contains("stop") ? 2 : 0))
                        if akkord, let i = takt.lastIndex(where: { $0.h == hand && $0.t == von && $0.v == stimme && !$0.n.isEmpty }) {
                            if !takt[i].n.contains(where: { $0.p == ton.p }) { takt[i].n.append(ton); takt[i].n.sort { $0.p < $1.p } }
                        } else {
                            let tri = x["time-modification"].map { ($0.zahl("actual-notes") ?? 1) == 3 || ($0.zahl("actual-notes") ?? 1) == 6 } ?? false
                            takt.append(Ereignis(h: hand, t: von, d: d, b: wert, o: x.alle("dot").isEmpty ? nil : x.alle("dot").count, y: tri ? 1 : nil, v: stimme, n: [ton]))
                        }
                    default: break
                    }
                }
                let voll = k.z * 4 * Q / k.n
                let laenge = qi == 0 ? ((mi == 0 && weit > 0 && weit < voll) || weit > voll ? weit : (weit > 0 && weit < voll && m.attr["implicit"] == "yes" ? weit : voll)) : (bi < bars.count ? bars[bi][1] : voll)
                if qi == 0 {
                    bars.append([start, laenge])
                    if sigs.last.map({ $0[1] != k.z || $0[2] != k.n }) ?? true { sigs.append([bi, k.z, k.n]) }
                    if keys.last.map({ $0[1] != k.q }) ?? true { keys.append([bi, k.q]) }
                    if bi == 0 { quinten0 = k.q }
                }
                // Stimmen je System durchzählen: 1 = Hals hoch, 2 = Hals runter, sonst nil
                for h in Hand.allCases {
                    let st = Array(Set(takt.filter { $0.h == h && !$0.n.isEmpty }.compactMap(\.v))).sorted()
                    for i in takt.indices where takt[i].h == h {
                        let v = takt[i].v ?? 1
                        if st.count < 2 { if takt[i].n.isEmpty && !st.isEmpty && !st.contains(v) { takt[i].v = 99 } else { takt[i].v = nil } }
                        else { takt[i].v = (st.firstIndex(of: v) ?? 1) + 1; if takt[i].n.isEmpty && takt[i].v != 1 { takt[i].v = 99 } }
                    }
                    if !takt.contains(where: { $0.h == h }) && (klavier != nil || (h == .rechts) == (qi == 0)) {
                        takt.append(Ereignis(h: h, t: 0, d: laenge, b: 1, full: 1, n: []))
                    }
                }
                for var e in takt where e.v != 99 && e.t < laenge { e.t += start; ev.append(e) }
                start += laenge
            }
        }
        guard ev.contains(where: { !$0.n.isEmpty }) else { throw ImportFehler.leer }
        // Haltebögen ohne Ziel (z. B. am Wiederholungsende) bereinigen
        ev.sort { ($0.t, $0.h == .links ? 1 : 0) < ($1.t, $1.h == .links ? 1 : 0) }
        var klingt: [String: Int] = [:]
        for i in ev.indices { for j in ev[i].n.indices {
            let key = "\(ev[i].h.rawValue)\(ev[i].n[j].p)"
            if ev[i].n[j].haelt, (klingt[key] ?? -1) != ev[i].t { ev[i].n[j].x = (ev[i].n[j].x ?? 0) & 1 }
            klingt[key] = ev[i].n[j].bindet ? ev[i].ende : -1
        } }
        chords.sort { $0.0 < $1.0 }
        let ende = bars.last![0] + bars.last![1]
        let akk = chords.enumerated().compactMap { i, c -> Akkord? in
            let bis = i + 1 < chords.count ? chords[i + 1].0 : ende
            return bis > c.0 ? Akkord(t: c.0, d: bis - c.0, s: c.1, r: c.2, i: c.3) : nil
        }
        let titel = w["work"]?["work-title"]?.wert ?? w["movement-title"]?.wert ?? ""
        let komp = w["identification"]?.alle("creator").first { $0.attr["type"] == "composer" }?.wert ?? ""
        let s0 = sigs[0], voll = s0[1] * 4 * Q / s0[2]
        let tp = max(30, min(240, tempo ?? 100))
        return Score(id: "", title: titel.isEmpty ? name : titel, composer: komp, category: "Eigene", level: stufe(ev, tp), num: s0[1], den: s0[2],
                     tempo: tp, fifths: quinten0, minor: moll,
                     pickup: bars[0][1] < voll && bars.count > 1 ? bars[0][1] : 0, style: akk.isEmpty ? "keine" : (s0[1] == 3 ? "walzer" : "ballade"), tip: "",
                     bars: bars, events: ev, chords: akk, sigs: sigs.count > 1 ? sigs : nil, keys: keys.count > 1 ? keys : nil)
    }

    /// Wiederholungen und Klammern (1., 2.) ausschreiben.
    static func reihenfolge(_ p: Knoten) -> [Int] {
        let m = p.alle("measure")
        var klammer: [Int: Set<Int>] = [:], offen: Set<Int>? = nil
        var anfang = Set<Int>(), schluss: [Int: Int] = [:]
        for (i, t) in m.enumerated() {
            for b in t.alle("barline") {
                if let e = b["ending"], e.attr["type"] == "start" { offen = Set((e.attr["number"] ?? "1").split { !$0.isNumber }.compactMap { Int($0) }) }
                if let r = b["repeat"] {
                    if r.attr["direction"] == "forward" { anfang.insert(i) } else { schluss[i] = Int(r.attr["times"] ?? "2") ?? 2 }
                }
            }
            if let o = offen { klammer[i] = o }
            if t.alle("barline").contains(where: { ["stop", "discontinue"].contains($0["ending"]?.attr["type"] ?? "") }) { offen = nil }
        }
        var out: [Int] = [], i = 0, a = 0, runde = 1
        while i < m.count && out.count < 2000 {
            if anfang.contains(i) && i != a { a = i; runde = 1 }
            if let k = klammer[i], !k.contains(runde) { i += 1; continue }
            out.append(i)
            if let n = schluss[i], runde < n { runde += 1; i = a; continue }
            if schluss[i] != nil {
                // hinter der letzten Runde beginnt ein neuer Abschnitt
                if klammer[i + 1] == nil { runde = 1; a = i + 1 }
            }
            i += 1
        }
        return out
    }

    static func harmonie(_ x: Knoten) -> (String, Int, [Int])? {
        guard let r = x["root"], let s = r["root-step"]?.wert, let st = Ton.stufen[s] else { return nil }
        let a = r.zahl("root-alter") ?? 0, art = x["kind"]?.wert ?? "major"
        let (kurz, iv): (String, [Int]) = [
            "major": ("", [0, 4, 7]), "minor": ("m", [0, 3, 7]), "dominant": ("7", [0, 4, 7, 10]), "minor-seventh": ("m7", [0, 3, 7, 10]),
            "major-seventh": ("maj7", [0, 4, 7, 11]), "diminished": ("dim", [0, 3, 6]), "augmented": ("+", [0, 4, 8]),
            "suspended-fourth": ("sus4", [0, 5, 7]), "suspended-second": ("sus2", [0, 2, 7]), "major-sixth": ("6", [0, 4, 7, 9]),
            "minor-sixth": ("m6", [0, 3, 7, 9]), "half-diminished": ("m7b5", [0, 3, 6, 10]), "diminished-seventh": ("dim7", [0, 3, 6, 9]),
            "power": ("5", [0, 7]), "none": ("", [])
        ][art] ?? (art.hasPrefix("minor") ? ("m7", [0, 3, 7, 10]) : art.hasPrefix("dominant") ? ("7", [0, 4, 7, 10]) : ("", [0, 4, 7]))
        guard !iv.isEmpty else { return nil }
        return (s + (a > 0 ? "#" : a < 0 ? "b" : "") + kurz, (Ton.halbton[st] + a + 12) % 12, iv)
    }

    /// Grobe Einschätzung 1 bis 4 aus Notendichte und Griffgröße.
    static func stufe(_ ev: [Ereignis], _ tempo: Double) -> Int {
        let n = ev.reduce(0) { $0 + $1.n.count }
        guard let e = ev.map(\.ende).max(), e > 0 else { return 1 }
        let proSek = Double(n) / (Double(e) / Double(Q) / tempo * 60)
        return proSek < 1.8 ? 1 : proSek < 3.2 ? 2 : proSek < 5.5 ? 3 : 4
    }
}

// MARK: - MIDI-Datei

enum MIDIDatei {
    struct Spur { var name: String; var programm: Int; var kanal: Int; var toene: [(t: Int, d: Int, p: Int, v: Int)]
        var mittel: Double { Double(toene.reduce(0) { $0 + $1.p }) / Double(max(1, toene.count)) }
        /// Anteil der Töne, die allein beginnen und den vorigen kaum überlappen.
        var einstimmig: Double {
            let s = toene.sorted { $0.t < $1.t }
            guard s.count > 1 else { return 1 }
            let gut = zip(s, s.dropFirst()).filter { $1.t > $0.t && $0.t + $0.d <= $1.t + $0.d / 3 }.count
            return Double(gut) / Double(s.count - 1)
        }
        var titel: String {
            let gruppen = ["Klavier", "Glocken", "Orgel", "Gitarre", "Bass", "Streicher", "Ensemble", "Blechbläser", "Holzbläser", "Flöte", "Solo-Synthesizer", "Synthesizer", "Effekt", "Zupfinstrument", "Schlagwerk", "Geräusch"]
            let g = gruppen[max(0, min(15, programm / 8))]
            return name.isEmpty ? g : "\(name) (\(g))"
        }
    }
    struct Inhalt { var tpq: Int; var tempi: [(t: Int, bpm: Double)] = []; var takt: (Int, Int)?; var quinten: Int?; var moll: Bool; var spuren: [Spur]; var pedal: [(t: Int, kanal: Int, an: Bool)] = [] }

    static func lesen(_ d: Data) throws -> Inhalt {
        let b = [UInt8](d)
        func u16(_ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) << 8 | Int(b[i + 1]) : 0 }
        func u32(_ i: Int) -> Int { u16(i) << 16 | u16(i + 2) }
        guard b.count > 14 else { throw ImportFehler.beschaedigt }
        var r = Inhalt(tpq: u16(12), takt: nil, quinten: nil, moll: false, spuren: [])
        guard r.tpq > 0, r.tpq & 0x8000 == 0 else { throw ImportFehler.format }
        var i = 8 + u32(4)
        while i + 8 <= b.count {
            let len = u32(i + 4), istSpur = Array(b[i..<(i + 4)]) == Array("MTrk".utf8)
            var k = i + 8; let ende = min(b.count, k + len); i = k + len
            guard istSpur else { continue }
            var t = 0, status = 0, name = "", programm: [Int: Int] = [:], offen: [Int: (Int, Int)] = [:], toene: [Int: [(t: Int, d: Int, p: Int, v: Int)]] = [:]
            func vlq() -> Int { var v = 0; while k < ende { let x = Int(b[k]); k += 1; v = v << 7 | x & 0x7F; if x & 0x80 == 0 { break } }; return v }
            while k < ende {
                t += vlq(); guard k < ende else { break }
                if b[k] & 0x80 != 0 { status = Int(b[k]); k += 1 }
                if status == 0xFF {
                    guard k < ende else { break }
                    let typ = b[k]; k += 1; let n = vlq(); guard k + n <= b.count else { break }
                    if typ == 0x51, n == 3 { r.tempi.append((t, 60_000_000 / Double(max(1, Int(b[k]) << 16 | Int(b[k + 1]) << 8 | Int(b[k + 2]))))) }
                    if typ == 0x58, n >= 2, r.takt == nil { r.takt = (max(1, Int(b[k])), 1 << Int(min(5, b[k + 1]))) }
                    if typ == 0x59, n >= 2, r.quinten == nil { r.quinten = max(-7, min(7, Int(Int8(bitPattern: b[k])))); r.moll = b[k + 1] == 1 }
                    if typ == 0x03 { name = String(decoding: b[k..<(k + n)], as: UTF8.self).trimmingCharacters(in: .controlCharacters.union(.whitespaces)) }
                    k += n
                } else if status == 0xF0 || status == 0xF7 { let n = vlq(); k += n }
                else {
                    let art = status >> 4, kan = status & 15
                    guard k < ende else { break }
                    let p = Int(b[k]); k += 1
                    var v = 0
                    if art != 0xC && art != 0xD { guard k < ende else { break }; v = Int(b[k]); k += 1 }
                    if kan == 9 { continue }                                   // Schlagzeug
                    if art == 0xC, programm[kan] == nil { programm[kan] = p }
                    if art == 0xB { if p == 64 { r.pedal.append((t, kan, v >= 64)) }; continue }
                    let key = kan << 8 | p
                    if art == 9 || art == 8, let a = offen.removeValue(forKey: key), a.1 > 5 { toene[kan, default: []].append((a.0, t - a.0, p, a.1)) }   // Anschlag 1 heißt stumm
                    if art == 9 && v > 0 { offen[key] = (t, v) }
                }
            }
            // Spuren für Gesangsgeräte sind stumm gedacht und doppeln den Chor
            if name.uppercased().hasPrefix("VH") { continue }
            for kan in toene.keys.sorted() { r.spuren.append(Spur(name: toene.count == 1 ? name : "", programm: programm[kan] ?? 0, kanal: kan, toene: toene[kan]!)) }
        }
        guard !r.spuren.isEmpty else { throw ImportFehler.leer }
        r.tempi.sort { $0.t < $1.t }
        return r
    }

    /// Mittleres Tempo, nach Dauer gewichtet. Viele Dateien atmen mit hunderten Tempowechseln, der erste sagt dann wenig.
    static func tempo(_ x: Inhalt) -> Double {
        let ende = x.spuren.flatMap(\.toene).map { $0.t + $0.d }.max() ?? 0
        let stuecke = x.tempi.enumerated().map { i, a in (bpm: a.bpm, d: max(0, (i + 1 < x.tempi.count ? x.tempi[i + 1].t : ende) - a.t)) }.sorted { $0.bpm < $1.bpm }
        var rest = stuecke.reduce(0) { $0 + $1.d } / 2
        for s in stuecke { rest -= s.d; if rest <= 0 { return s.bpm.rounded() } }
        return x.tempi.first?.bpm ?? 100
    }

    /// Eine Datei mit mehreren verschiedenen Instrumenten ist ein Bandarrangement, kein Klaviersatz.
    static func istBand(_ x: Inhalt) -> Bool { x.spuren.count > 2 && x.spuren.contains { $0.programm > 7 } && klavierspuren(x) == nil }

    /// Klavierstück mit Beiwerk (z. B. Klavier und leise Fläche): Trägt das Klavier das Stück allein, zählen nur seine Spuren.
    static func klavierspuren(_ x: Inhalt) -> [Spur]? {
        let k = x.spuren.filter { $0.programm <= 7 }, rest = x.spuren.filter { $0.programm > 7 }
        guard !k.isEmpty, k.count <= 2 else { return nil }
        if rest.isEmpty { return k }
        let nk = k.reduce(0) { $0 + $1.toene.count }, nr = rest.reduce(0) { $0 + $1.toene.count }
        let tief = k.flatMap(\.toene).contains { $0.p < 53 }, hoch = k.flatMap(\.toene).contains { $0.p > 64 }
        let bassOderSolo = rest.contains { ((32...39).contains($0.programm) || $0.einstimmig > 0.8 && $0.mittel > 57) && $0.toene.count > nk / 12 }
        return tief && hoch && nk > nr * 2 && !bassOderSolo ? k : nil
    }

    /// Teilt eine Klavierspur auf zwei Hände. Je Schlag wird eine Trennstelle gesucht, die beide Hände greifbar hält,
    /// möglichst in einer Lücke liegt, leise Begleitung von lauter Melodie trennt und nicht ständig springt.
    static func haendeTeilen(_ t: [RohTon], laut: [Int] = []) -> [RohTon] {
        guard let ende = t.map({ $0.t }).max() else { return t }
        let n = ende / Q + 1, stellen = Array(45...76)
        var fach = [[Int]](repeating: [], count: n)
        for i in t.indices { fach[t[i].t / Q].append(i) }
        var kosten = stellen.map { abs(Double($0) - 60) * 0.15 }, weg: [[Int]] = []
        for b in 0..<n {
            let ix = fach[b].sorted { t[$0].p < t[$1].p }, p = ix.map { t[$0].p }, v = laut.isEmpty ? [] : ix.map { laut[$0] }
            let spanne = (p.last ?? 0) - (p.first ?? 0)
            var neu = [Double](repeating: 0, count: stellen.count), von = [Int](repeating: 0, count: stellen.count)
            for (j, s) in stellen.enumerated() {
                var beste = Double.infinity
                for (k, s0) in stellen.enumerated() {
                    let c = kosten[k] + min(6, Double(abs(s - s0)) * 0.45)
                    if c < beste { beste = c; von[j] = k }
                }
                let m = p.firstIndex { $0 >= s } ?? p.count, l = p[..<m], r = p[m...]
                var c = abs(Double(s) - 60) * 0.04
                for h in [l, r] where h.count > 1 { c += max(0, Double(h.last! - h.first!) - 13) * 0.9 }
                if let a = l.last, let e = r.first {
                    if spanne > 12 { c -= min(7, Double(e - a)) * 0.3 } else { c += 0.25 }       // Lücke zwischen den Händen, sonst lieber eine Hand
                    if !v.isEmpty, let lautR = v[m...].max() {
                        c += Double(v[m...].filter { $0 < lautR - 25 }.count) * 0.4                // leise Töne gehören eher zur Begleitung
                        c += Double(v[..<m].filter { $0 > lautR - 8 && $0 > 80 }.count) * 0.2
                    }
                }
                if let a = l.last { c += max(0, 3 - Double(s - a)) * 0.15 }
                if let e = r.first { c += max(0, 2 - Double(e - s)) * 0.1 }
                neu[j] = beste + c
            }
            kosten = neu; weg.append(von)
        }
        var j = kosten.indices.min { kosten[$0] < kosten[$1] }!
        var out = t
        for b in stride(from: n - 1, through: 0, by: -1) {
            for i in fach[b] { out[i].h = t[i].p >= stellen[j] ? .rechts : .links }
            j = weg[b][j]
        }
        return out
    }

    /// Wo die Melodie mindestens zwei Takte schweigt (Vorspiel, Zwischenspiel), übernimmt die rechte Hand das Instrument, das dort führt.
    static func zwischenspiele(_ melodie: [RohTon], _ x: Inhalt, ohne: Int, bars: [[Int]], _ skaliert: ((t: Int, d: Int, p: Int, v: Int)) -> RohTon) -> [RohTon] {
        var still = bars.map { _ in true }
        guard let takt = bars.first?[1] else { return [] }
        for m in melodie { for b in (m.t + 60) / takt...max((m.t + 60) / takt, (m.t + m.d - 61) / takt) where still.indices.contains(b) { still[b] = false } }
        let spuren: [(Spur, [RohTon])] = x.spuren.enumerated().compactMap { i, s in
            guard i != ohne, !(32...39).contains(s.programm), s.programm < 96 else { return nil }
            return (s, s.toene.map(skaliert))
        }
        var out: [RohTon] = [], b = 0, vorige: Int?
        while b < bars.count {
            guard still[b] else { b += 1; continue }
            var e = b; while e < bars.count, still[e] { e += 1 }
            defer { b = e }
            guard e - b >= 2 else { continue }
            let von = b * takt, bis = e * takt
            var beste: (Double, [RohTon], Int)?
            for (s, alle) in spuren {
                let t = alle.filter { $0.t >= von - 60 && $0.t < bis - 60 }
                guard t.count >= 3 else { continue }
                let gruppen = Dictionary(grouping: t) { ($0.t + 60) / 120 }
                let spitzen = gruppen.values.map { $0.map(\.p).max()! }
                let hoch = spitzen.max()!
                let okt = hoch < 64 ? 12 : hoch > 86 ? -12 : 0
                let mitte = spitzen.reduce(0, +) / spitzen.count + okt, weite = s.einstimmig > 0.7 ? 19 : 9
                var zeile: [RohTon] = []
                for g in gruppen.values {
                    let o = g.map(\.p).max()!
                    guard o + okt >= 60, o >= hoch - weite else { continue }        // tiefe Zwischentöne sind Begleitung
                    let griff = g.filter { $0.p >= o - 9 }.sorted { $0.p > $1.p }.prefix(3)
                    for n in griff { zeile.append(RohTon(t: n.t, d: n.d, p: n.p + okt, h: .rechts)) }
                }
                let einsaetze = Set(zeile.map { ($0.t + 60) / 120 })
                guard !einsaetze.isEmpty else { continue }
                let belegt = Double(Set(einsaetze.map { $0 * 120 / takt }).count) / Double(e - b), dicht = Double(einsaetze.count) / Double(e - b)
                let name = s.name.lowercased()
                let p = belegt * 3 + (name.contains("vocal") ? 1.5 : 0) + (s.programm < 8 ? 1.2 : 0) + ((40...55).contains(s.programm) ? 0.4 : 0)
                    + (dicht >= 2 && dicht <= 9 ? 1 : 0) - max(0, dicht - 9) * 0.3 + (mitte >= 66 && mitte <= 81 ? 0.8 : 0) + (vorige == s.kanal ? 0.8 : 0)
                if beste == nil || p > beste!.0 { beste = (p, zeile, s.kanal) }
            }
            if let z = beste { out += z.1; vorige = z.2 }
        }
        return out
    }

    /// Kurze Vorschläge direkt vor dem Hauptton weglassen, dicht gespielte Folgen im Raster auseinanderziehen.
    static func aufraeumen(_ t: [RohTon], laut: [Int]) -> ([RohTon], [Int]) {
        let ord = t.indices.sorted { (t[$0].t, t[$0].p) < (t[$1].t, t[$1].p) }
        var weg = Set<Int>(), neu = t
        for (k, i) in ord.enumerated() {
            for j in ord[(k + 1)...].prefix(6) {
                let ab = t[j].t - t[i].t
                if ab > 75 { break }
                if t[i].d < 75, abs(t[i].p - t[j].p) <= 2, t[i].p != t[j].p, t[j].d > t[i].d { weg.insert(i); break }
                if ab >= 38, t[i].p > 62, abs(t[i].p - t[j].p) <= 7, (t[i].t + 60) / 120 == (t[j].t + 60) / 120 { neu[i].t -= 60; break }
            }
        }
        let bleibt = t.indices.filter { !weg.contains($0) }
        return (bleibt.map { neu[$0] }, bleibt.map { laut[$0] })
    }

    /// Notenlängen lesbar machen: kurz angespielte Töne reichen bis zum nächsten Einsatz oder bis zur nächsten Achtel.
    /// bindend (Klaviermusik mit Pedal): bis zum nächsten Einsatz oder Taktende klingen lassen.
    static func laengen(_ roh: inout [RohTon], takt: Int, bindend: Bool) {
        for h in Hand.allCases {
            let ix = roh.indices.filter { roh[$0].h == h }, starts = Set(ix.map { roh[$0].t }).sorted()
            var folgt: [Int: Int] = [:]
            for (a, b) in zip(starts, starts.dropFirst()) { folgt[a] = b }
            for i in ix {
                let t = roh[i].t, d = roh[i].d
                if bindend, case let e = min(folgt[t] ?? .max, (t / takt + 1) * takt), e - t <= 3 * Q { roh[i].d = max(e - t, folgt[t] == nil || folgt[t]! > e ? d : 0); continue }
                if let n = folgt[t], n - t <= Q || Double(d) >= Double(n - t) * 0.55 { roh[i].d = n - t }
                else if t % 240 == 0 { roh[i].d = max(240, (d + 200) / 240 * 240) }
            }
        }
    }

    /// Welche Spur ist wohl die Melodie?
    static func melodie(_ x: Inhalt) -> Int {
        let laenge = Double(x.spuren.flatMap(\.toene).map { $0.t + $0.d }.max() ?? 1)
        func punkte(_ s: Spur) -> Double {
            let n = s.name.lowercased()
            if ["melod", "vocal", "lead voc", "gesang", "stimme", "voice"].contains(where: n.contains) { return 10 }
            if (32...39).contains(s.programm) || s.mittel < 53 { return -5 }
            let gebiete = Set(s.toene.map { Int(Double($0.t) / laenge * 24) }).count
            return s.einstimmig * 3 + Double(gebiete) / 24 * 2 + (s.mittel > 57 && s.mittel < 80 ? 1 : 0) + (s.kanal == 3 ? 0.8 : 0)
                + ((52...54).contains(s.programm) || (64...87).contains(s.programm) ? 0.7 : 0) - (s.toene.count < 24 ? 2 : 0)
        }
        return x.spuren.indices.max { punkte(x.spuren[$0]) < punkte(x.spuren[$1]) } ?? 0
    }

    static func lade(_ d: Data, name: String, melodie: Int? = nil) throws -> Score {
        let x = try lesen(d)
        let f = Double(Q) / Double(x.tpq)
        let (z, n) = x.takt ?? (4, 4), takt = z * 4 * Q / n
        // Leere Takte am Anfang (Einzähler) fallen weg.
        let los = (Int(Double(x.spuren.flatMap(\.toene).map(\.t).min() ?? 0) * f) + 60) / takt * takt
        func skaliert(_ n: (t: Int, d: Int, p: Int, v: Int), _ h: Hand, _ okt: Int = 0) -> RohTon {
            RohTon(t: max(0, Int(Double(n.t) * f) - los), d: Int(Double(n.d) * f), p: n.p + okt, h: h)
        }
        let tp = max(30, min(240, tempo(x)))
        var roh: [RohTon] = [], chords: [Akkord] = [], stil = "keine"
        let alle = x.spuren.filter { $0.programm < 112 }.flatMap(\.toene).map { skaliert($0, .rechts) }
        guard !alle.isEmpty else { throw ImportFehler.leer }
        let band = istBand(x), klavier = klavierspuren(x) ?? x.spuren
        let ende = (band ? alle : klavier.flatMap(\.toene).map { skaliert($0, .rechts) }).map { $0.t + $0.d }.max()!
        let bars = stride(from: 0, to: max(takt, ende - 120), by: takt).map { [$0, takt] }
        let quinten = x.quinten.flatMap { $0 == 0 ? nil : $0 } ?? tonart(alle)

        if band {
            let mi = melodie ?? self.melodie(x), m = x.spuren[mi]
            let okt = m.mittel < 62 ? 12 : m.mittel > 81 ? -12 : 0
            // Oberstimme der Melodiespur
            for (_, g) in Dictionary(grouping: m.toene, by: \.t) { roh.append(skaliert(g.max { $0.p < $1.p }!, .rechts, okt)) }
            roh.sort { $0.t < $1.t }
            roh += zwischenspiele(roh, x, ohne: mi, bars: bars) { skaliert($0, .rechts) }
            let bass = x.spuren.filter { (32...39).contains($0.programm) }.flatMap(\.toene).map { skaliert($0, .links) }
            chords = akkorde(alle, bass: bass, bars: bars, quinten: quinten)
            // Links: der Basston je Akkord, bequem im großen F bis kleinen E
            let tief = alle.filter { $0.p < 52 }
            for a in chords {
                let r = basston(a, bass) ?? basston(a, tief) ?? a.r
                let p = r < 5 ? 48 + r : 36 + r
                if let l = roh.last, l.h == .links, l.p == p, l.t + l.d == a.t, a.t % takt != 0 { roh[roh.count - 1].d += a.d }
                else { roh.append(RohTon(t: a.t, d: a.d, p: p, h: .links)) }
            }
            stil = z == 3 ? "walzer" : tp < 100 ? "ballade" : "pop"
        } else {
            // Klaviersatz. Zwei deutlich verschiedene Spuren sind die beiden Hände, eine einzelne wird aufgeteilt.
            let k = klavier
            if k.count == 2, abs(k[0].mittel - k[1].mittel) > 5 {
                for (si, s) in k.enumerated() { for t in s.toene { roh.append(skaliert(t, s.mittel >= k[1 - si].mittel ? .rechts : .links)) } }
            } else {
                let toene = k.flatMap(\.toene)
                let (sauber, laut) = aufraeumen(toene.map { skaliert($0, .rechts) }, laut: toene.map(\.v))
                var gerastert = sauber
                raster(&gerastert)
                roh = haendeTeilen(gerastert, laut: Set(laut).count > 8 ? laut : [])
            }
        }
        raster(&roh)
        let kanaele = Set(klavier.map(\.kanal))
        let pedal = band ? nil : pedalSpannen(x.pedal.filter { kanaele.contains($0.kanal) }.map { (Int(Double($0.t) * f) - los, $0.an) }, roh, ende: bars.last![0] + takt)
        laengen(&roh, takt: takt, bindend: !band)
        let ev = (Notator.ereignisse(roh, bars: bars, hand: .rechts) { _ in quinten } + Notator.ereignisse(roh, bars: bars, hand: .links) { _ in quinten })
            .sorted { ($0.t, $0.h == .links ? 1 : 0) < ($1.t, $1.h == .links ? 1 : 0) }
        return Score(id: "", title: name, composer: "", category: "Eigene", level: MusicXML.stufe(ev, tp), num: z, den: n, tempo: tp, fifths: quinten, minor: x.moll,
                     pickup: 0, style: stil, tip: "", bars: bars, events: ev, chords: chords, pedal: pedal)
    }

    /// Pedal aus der Datei: Getreten wird kurz nach dem Akkord, notiert wird es am Akkord selbst.
    static func pedalSpannen(_ ev: [(t: Int, an: Bool)], _ roh: [RohTon], ende: Int) -> [[Int]]? {
        let starts = Set(roh.map(\.t)).sorted()
        var out: [[Int]] = [], seit: Int?
        for e in ev.sorted(by: { ($0.t, $0.an ? 1 : 0) < ($1.t, $1.an ? 1 : 0) }) {
            if e.an, seit == nil, let a = starts.last(where: { $0 <= e.t + Q / 8 }) { seit = a }
            else if !e.an, let a = seit {
                let b = min(ende, (e.t + Q / 8) / (Q / 4) * (Q / 4))
                if b - a >= Q / 2 { out.append([a, b]) }
                seit = nil
            }
        }
        for i in out.indices.dropLast() where out[i + 1][0] - out[i][1] <= Q { out[i][1] = out[i + 1][0] }      // kurz gehoben heißt gewechselt
        out = out.filter { $0[1] > $0[0] }
        return out.count > 3 ? out : nil
    }

    /// Rastern: pro Schlag Sechzehntel oder Triolen, je nachdem was besser passt.
    private static func raster(_ roh: inout [RohTon]) {
        for (_, ix) in Dictionary(grouping: roh.indices, by: { roh[$0].t / Q }) {
            func fehler(_ r: Int) -> Int { ix.reduce(0) { let m = roh[$1].t % r; return $0 + min(m, r - m) } }
            let r = ix.count >= 3 && fehler(160) * 3 < fehler(120) ? 160 : 120
            for j in ix {
                roh[j].t = (roh[j].t + r / 2) / r * r
                roh[j].d = max(r, (roh[j].d + r / 2) / r * r)
            }
        }
    }

    /// Tonart mit den meisten leitereigenen Tönen, bei Gleichstand die mit weniger Vorzeichen.
    static func tonart(_ t: [RohTon]) -> Int {
        var w = [Double](repeating: 0, count: 12)
        for n in t { w[(n.p % 12 + 12) % 12] += Double(min(n.d, 2 * Q)) }
        func gut(_ q: Int) -> Double { [0, 2, 4, 5, 7, 9, 11].reduce(0) { $0 + w[(($1 + q * 7) % 12 + 12) % 12] } - Double(abs(q)) * 0.001 }
        return (-5...6).max { gut($0) < gut($1) } ?? 0
    }

    /// Tonklasse, die unter einem Akkord am längsten im Bass liegt, wenn sie klar überwiegt.
    private static func basston(_ a: Akkord, _ tief: [RohTon]) -> Int? {
        var w = [Int](repeating: 0, count: 12)
        for n in tief where n.t < a.t + a.d && n.t + n.d > a.t { w[n.p % 12] += min(a.t + a.d, n.t + n.d) - max(a.t, n.t) }
        guard let m = w.indices.max(by: { w[$0] < w[$1] }), w[m] * 2 > w.reduce(0, +) else { return nil }
        return m
    }

    /// Harmonie je halbem Takt aus allen Stimmen schätzen.
    static func akkorde(_ t: [RohTon], bass: [RohTon], bars: [[Int]], quinten: Int) -> [Akkord] {
        let formen: [(String, [Int], Double)] = [("", [0, 4, 7], 0), ("m", [0, 3, 7], 0), ("7", [0, 4, 7, 10], 0.08), ("m7", [0, 3, 7, 10], 0.08), ("maj7", [0, 4, 7, 11], 0.1), ("sus4", [0, 5, 7], 0.1)]
        let namen = Akkord.grundtoene(quinten)
        let schnitt = bars.first.map { $0[1] >= 4 * Q ? $0[1] / 2 : $0[1] } ?? 2 * Q
        var fach: [Int: [RohTon]] = [:]
        for n in t { for k in (n.t / schnitt)...max(n.t / schnitt, (n.t + max(1, n.d) - 1) / schnitt) { fach[k, default: []].append(n) } }
        var out: [Akkord] = []
        for bar in bars {
            for a in stride(from: bar[0], to: bar[0] + bar[1], by: schnitt) {
                let e = min(a + schnitt, bar[0] + bar[1])
                var w = [Double](repeating: 0, count: 12), summe = 0.0
                for n in fach[a / schnitt] ?? [] {
                    let v = Double(max(0, min(e, n.t + n.d) - max(a, n.t))); w[n.p % 12] += v; summe += v
                }
                guard summe > Double(schnitt) / 4 else { continue }
                let grund = bass.filter { $0.t < a + schnitt / 2 && $0.t + $0.d > a }.min { abs($0.t - a) < abs($1.t - a) }.map { $0.p % 12 }
                var beste: (Double, Akkord)?
                for r in 0..<12 { for (kurz, iv, preis) in formen {
                    let drin = iv.reduce(0) { $0 + w[(r + $1) % 12] } / summe
                    let leer = Double(iv.prefix(3).filter { w[(r + $0) % 12] < summe * 0.03 }.count) * 0.12
                    let p = drin - preis - leer + (grund == r ? 0.25 : 0)
                    if beste == nil || p > beste!.0 { beste = (p, Akkord(t: a, d: e - a, s: namen[r] + kurz, r: r, i: iv)) }
                } }
                if let b = beste?.1 {
                    if let l = out.last, l.s == b.s, l.t + l.d == a, a != bar[0] { out[out.count - 1].d += b.d } else { out.append(b) }
                }
            }
        }
        return out
    }
}
