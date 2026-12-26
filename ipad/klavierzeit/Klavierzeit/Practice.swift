import Foundation
import QuartzCore

enum Modus: String, CaseIterable, Identifiable {
    case anhoeren, ueben, vorspielen
    var id: String { rawValue }
    var name: String { self == .anhoeren ? "Anhören" : self == .ueben ? "Üben" : "Vorspielen" }
    var erklaerung: String {
        switch self {
        case .anhoeren: return "Die App spielt vor, du schaust und hörst zu."
        case .ueben: return "Die App wartet bei jeder Note auf dich."
        case .vorspielen: return "Mit Begleitung im Tempo. Hier gibt es Sterne."
        }
    }
}

enum NotenStand: UInt8 { case offen, richtig, mitHilfe, verpasst }

struct Ergebnis: Equatable {
    var modus: Modus
    var gesamt: Int
    var richtig: Int
    var falsch: Int
    var mitHilfe: Int
    var versatzMs: Double          // im Mittel, + = zu spät
    var abschnitte: [Double]       // Trefferquote je Übungsabschnitt (NaN = nicht gespielt)

    var quote: Double {
        guard gesamt > 0 else { return 0 }
        return max(0, min(1, (Double(richtig) - 0.25 * Double(falsch)) / Double(gesamt)))
    }
    var sterne: Int {
        guard modus == .vorspielen else { return 0 }
        return quote >= 0.95 ? 3 : quote >= 0.8 ? 2 : quote >= 0.6 ? 1 : 0
    }
}

/// Was die Ansicht in jedem Bild braucht.
struct Momentbild {
    var pos: Double = 0
    var stand: [NotenStand] = []
    var gedrueckt: [Int: Bool] = [:]       // Taste: war richtig?
    var ziel: [Practice.Note] = []         // als Nächstes zu spielen
    var hilfe = false                      // Tasten für das Ziel anzeigen
    var wartet = false
    var vorzaehler: Int? = nil
    var fehler: [(t: Double, p: Int, h: Hand)] = []
    var laeuft = false
}

/// Der Übungskern: Uhr, Bewertung und Begleitung. Läuft auf einer eigenen seriellen Queue.
final class Practice {
    struct Note { var id: Int; var t: Int; var d: Int; var p: Int; var h: Hand; var finger: Int? }
    struct Ziel { var t: Int; var noten: [Note]; var fehler = 0; var hilfe = false }

    struct Einstellung {
        var modus: Modus = .ueben
        var hand: HandWahl = .beide
        var tempo: Double = 1
        var von = 0                    // Ticks
        var bis = 0
        var hilfeNach: Double? = 3     // Sekunden, nil = nie, 0 = immer
        var metronom = false
        var begleitung = true
        var andereHand = false
        var echo = false               // eigene Tasten über die App hörbar machen
    }

    let score: Score
    private(set) var e: Einstellung
    private let q = DispatchQueue(label: "practice", qos: .userInteractive)
    private let klang: Klang?
    private var timer: DispatchSourceTimer?

    private(set) var ziele: [Ziel] = []
    private var stand: [NotenStand] = []
    private var alle: [Note] = []          // alle angeschlagenen Noten beider Hände
    private var versatz: [Double] = []
    private var akt = 0                    // aktuelles Ziel
    private var band: [BandTon] = [], bi = 0
    private var auto: [BandTon] = [], ai = 0
    private var pos = 0.0, letzte = 0.0, startPos = 0.0
    private var wartetSeit = 0.0, wartet = false
    private var gedrueckt: [Int: Bool] = [:]
    private var fehlerListe: [(t: Double, p: Int, h: Hand)] = []
    private var falsch = 0, geholfen = 0
    private var laeuft = false, fertig = false
    private var naechsterKlick = 0
    private var klicks: [(t: Int, betont: Bool)] = []
    private var verzug = 0.0
    private var letzterTreffer: (p: Int, zeit: Double) = (-1, 0)
    let abschnitte: [ClosedRange<Int>]     // Takte
    var beiEnde: ((Ergebnis) -> Void)?

    /// Notennummern wie im Notensatz: fortlaufend über events und Töne.
    static func nummern(_ s: Score) -> [[Int]] {
        var k = 0
        return s.events.map { $0.n.map { _ in defer { k += 1 }; return k } }
    }

    static func abschnitte(_ s: Score) -> [ClosedRange<Int>] {
        let n = s.bars.count, schritt = n > 64 ? 8 : 4
        var out: [ClosedRange<Int>] = []
        var a = 0
        while a < n {
            var b = min(n - 1, a + schritt - 1 + (a == 0 && s.pickup > 0 ? 1 : 0))
            if n - 1 - b < schritt / 2 { b = n - 1 }
            out.append(a...b); a = b + 1
        }
        return out
    }

    init(score: Score, klang: Klang? = .shared) {
        self.score = score; self.klang = klang; self.e = Einstellung()
        abschnitte = Self.abschnitte(score)
        let nr = Self.nummern(score)
        for (i, ev) in score.events.enumerated() {
            for (j, n) in ev.n.enumerated() where !n.haelt {
                alle.append(Note(id: nr[i][j], t: ev.t, d: ev.d, p: n.p, h: ev.h, finger: n.f))
            }
        }
        stand = Array(repeating: .offen, count: nr.reduce(0) { $0 + $1.count })
        e.bis = score.ende
        aufbauen()
    }

    deinit { timer?.cancel() }

    // MARK: Steuerung (von außen, threadsicher)

    func einstellen(_ neu: Einstellung) { q.sync { halt(); e = neu; aufbauen() } }
    func tempo(_ t: Double) { q.async { self.e.tempo = t } }
    func metronom(_ an: Bool) { q.async { self.e.metronom = an } }
    func begleitung(_ an: Bool) { q.async { self.e.begleitung = an; if !an { self.klang?.stille() } } }

    func start() {
        q.async { [self] in
            guard !laeuft else { return }
            if fertig { aufbauen() }
            laeuft = true
            verzug = klang?.verzoegerung ?? 0
            letzte = CACurrentMediaTime(); wartetSeit = letzte
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: q)
            t.schedule(deadline: .now(), repeating: .milliseconds(4), leeway: .milliseconds(1))
            t.setEventHandler { [weak self] in
                guard let self else { return }
                let jetzt = CACurrentMediaTime()
                self.schritt(min(0.1, jetzt - self.letzte), jetzt: jetzt); self.letzte = jetzt
            }
            timer = t; t.resume()
        }
    }

    func pause() { q.async { self.halt() } }

    /// Offene Töne des nächsten Einsatzes und seine Gesamtzahl, für das Mikrofon.
    func erwartung() -> (offen: [Int], gesamt: Int) {
        q.sync {
            guard e.modus != .anhoeren, akt < ziele.count else { return ([], 0) }
            return (ziele[akt].noten.filter { stand[$0.id] == .offen }.map(\.p), ziele[akt].noten.count)
        }
    }

    /// alter: wie lange der Anschlag schon her ist (Mikrofon meldet etwas später als MIDI).
    func taste(_ p: Int, _ v: Int, echo: Bool = false, alter: Double = 0) {
        q.async { [self] in
            if v > 0 { gedruecktVerarbeiten(p, jetzt: CACurrentMediaTime(), alter: alter); if echo { klang?.an(.klavier, p, v) } }
            else { gedrueckt[p] = nil; if echo { klang?.aus(.klavier, p) } }
        }
    }

    func bild() -> Momentbild {
        q.sync {
            var m = Momentbild()
            m.pos = pos; m.stand = stand; m.gedrueckt = gedrueckt; m.laeuft = laeuft; m.wartet = wartet
            m.fehler = fehlerListe
            if e.modus != .anhoeren, akt < ziele.count {
                m.ziel = ziele[akt].noten.filter { stand[$0.id] == .offen }
                m.hilfe = ziele[akt].hilfe
            }
            if e.modus != .ueben, pos < Double(e.von) {
                m.vorzaehler = klicks.filter { $0.t < e.von && Double($0.t) <= pos }.count
            }
            return m
        }
    }

    // MARK: Innenleben

    private func halt() {
        timer?.cancel(); timer = nil; laeuft = false
        klang?.stille()
    }

    private func aufbauen() {
        fertig = false; falsch = 0; geholfen = 0; versatz = []; fehlerListe = []; gedrueckt = [:]
        for i in stand.indices { stand[i] = .offen }
        var gruppen: [Int: [Note]] = [:]
        for n in alle where e.hand.enthaelt(n.h) && n.t >= e.von && n.t < e.bis { gruppen[n.t, default: []].append(n) }
        ziele = gruppen.keys.sorted().map { Ziel(t: $0, noten: gruppen[$0]!, hilfe: e.hilfeNach == 0) }
        akt = 0
        let start = Double(e.von)
        if e.modus == .ueben {
            pos = Double(ziele.first?.t ?? e.von) - Double(Q) / 2
        } else {
            // Vorzähler: ein Takt, bei Auftakt so, dass er richtig einsetzt
            let ti = score.takt(bei: e.von), (z, n) = score.taktart(ti)
            let schlag = n == 8 && z % 3 == 0 ? Q * 3 / 2 : 4 * Q / n, voll = z * 4 * Q / n
            let fehlt = ti == 0 && score.pickup > 0 ? voll - score.pickup : 0
            var vor = fehlt > 0 ? fehlt : voll
            if vor < 3 * schlag && voll >= 2 * schlag { vor += voll }
            pos = start - Double(vor)
            klicks = []
            var t = e.von - vor
            let ersterVoll = ti == 0 && score.pickup > 0 ? e.von - (voll - score.pickup) : e.von
            while t < e.von { klicks.append((t, (t - ersterVoll) % voll == 0)); t += schlag }
        }
        startPos = pos
        for (i, b) in score.bars.enumerated() where b[0] + b[1] > e.von && b[0] < e.bis {
            let (z, n) = score.taktart(i), schlag = n == 8 && z % 3 == 0 ? Q * 3 / 2 : 4 * Q / n
            let versatzT = i == 0 && score.pickup > 0 ? (score.taktLaenge - score.pickup) % schlag : 0
            var t = b[0] + (versatzT == 0 ? 0 : schlag - versatzT)
            while t < b[0] + b[1] { klicks.append((t, t == b[0] && !(i == 0 && score.pickup > 0))); t += schlag }
        }
        if e.modus == .ueben { klicks = [] }
        naechsterKlick = 0
        band = Band.toene(score, ruhig: e.modus == .ueben).filter { $0.t < e.bis || !$0.an }
        bi = band.firstIndex { $0.t >= Int(pos) } ?? band.count
        // Automatisch gespielte Töne: alles beim Anhören, sonst auf Wunsch die andere Hand
        auto = []
        let roh = score.angeschlagen().filter { r in
            r.t >= e.von && r.t < e.bis && (e.modus == .anhoeren ? e.hand.enthaelt(r.h) : e.andereHand && !e.hand.enthaelt(r.h))
        }
        for r in roh {
            auto.append(.init(t: r.t, kanal: .klavier, p: r.p, v: r.h == .rechts ? 84 : 66, an: true))
            auto.append(.init(t: r.t + max(40, r.d - 20), kanal: .klavier, p: r.p, v: 0, an: false))
        }
        auto.sort { ($0.t, $0.an ? 1 : 0) < ($1.t, $1.an ? 1 : 0) }
        ai = 0; wartet = false
    }

    private var ticksProSekunde: Double { score.tempo / 60 * Double(Q) * e.tempo }

    /// Ein Zeitschritt. Ohne Timer aufrufbar, damit Tests die Uhr selbst stellen können.
    func schritt(_ dt: Double, jetzt: Double) {
        guard laeuft, !fertig else { return }
        let v = ticksProSekunde
        if e.modus == .ueben {
            let grenze = akt < ziele.count ? Double(ziele[akt].t) : Double(e.bis)
            let hinten = akt > 0 ? Double(ziele[akt - 1].t) : -.infinity
            pos = min(grenze, pos + dt * v * (pos < hinten ? 5 : 1))
            if akt < ziele.count && pos >= grenze {
                if !wartet { wartet = true; wartetSeit = jetzt }
                if let h = e.hilfeNach, h > 0, !ziele[akt].hilfe, jetzt - wartetSeit > h { ziele[akt].hilfe = true }
            } else { wartet = false }
            klingen(bis: pos, sperre: akt < ziele.count ? grenze : .infinity)
            // nach dem letzten Ton nicht noch den ganzen Resttakt abwarten
            if akt >= ziele.count && pos >= min(Double(e.bis), hinten + Double(Q)) { beenden() }
        } else {
            pos += dt * v
            klingen(bis: pos + verzug * v, sperre: .infinity)
            if e.modus == .vorspielen {
                let fenster = 0.3 * v
                while akt < ziele.count, Double(ziele[akt].t) + fenster < pos || ziele[akt].noten.allSatisfy({ stand[$0.id] != .offen }) {
                    var verpasst = false
                    for n in ziele[akt].noten where stand[n.id] == .offen { stand[n.id] = .verpasst; verpasst = true }
                    akt += 1
                    if verpasst, let h = e.hilfeNach, h > 0, akt < ziele.count { ziele[akt].hilfe = true }
                }
            } else {
                while akt < ziele.count, Double(ziele[akt].t) <= pos {
                    for n in ziele[akt].noten { stand[n.id] = .richtig }
                    akt += 1
                }
            }
            if pos >= Double(e.bis) + 0.35 * v { beenden() }
        }
    }

    private func klingen(bis p: Double, sperre: Double) {
        while bi < band.count, Double(band[bi].t) <= p, !band[bi].an || Double(band[bi].t) < sperre {
            let b = band[bi]; bi += 1
            if b.an { if e.begleitung { klang?.an(b.kanal, b.p, b.v) } } else { klang?.aus(b.kanal, b.p) }
        }
        while ai < auto.count, Double(auto[ai].t) <= p, !auto[ai].an || Double(auto[ai].t) < sperre {
            let b = auto[ai]; ai += 1
            if b.an { klang?.an(.klavier, b.p, b.v); if e.modus == .anhoeren { gedrueckt[b.p] = true } }
            else { klang?.aus(.klavier, b.p); if e.modus == .anhoeren { gedrueckt[b.p] = nil } }
        }
        while naechsterKlick < klicks.count, Double(klicks[naechsterKlick].t) <= p {
            let k = klicks[naechsterKlick]; naechsterKlick += 1
            if e.metronom || k.t < e.von { klang?.klick(betont: k.betont) }
        }
    }

    /// Bewertet einen Tastendruck.
    func gedruecktVerarbeiten(_ p: Int, jetzt: Double, alter: Double = 0) {
        guard laeuft, !fertig, e.modus != .anhoeren else { gedrueckt[p] = true; return }
        if letzterTreffer.p == p && jetzt - letzterTreffer.zeit < 0.06 { return }     // Prellen
        if e.modus == .ueben {
            guard akt < ziele.count else { gedrueckt[p] = true; return }
            if let n = ziele[akt].noten.first(where: { $0.p == p && stand[$0.id] == .offen }) {
                let half = ziele[akt].hilfe && e.hilfeNach != 0
                stand[n.id] = half ? .mitHilfe : .richtig
                if half { geholfen += 1 }
                gedrueckt[p] = true; letzterTreffer = (p, jetzt)
                if ziele[akt].noten.allSatisfy({ stand[$0.id] != .offen }) { akt += 1; wartet = false }
            } else if ziele[akt].noten.contains(where: { $0.p == p }) {
                gedrueckt[p] = true      // im selben Akkord doppelt gedrückt
            } else {
                falschGedrueckt(p); ziele[akt].fehler += 1
                if ziele[akt].fehler >= 2 && e.hilfeNach != nil { ziele[akt].hilfe = true }
            }
        } else {
            let v = ticksProSekunde, fenster = 0.3 * v, pos = self.pos - alter * v
            var beste: (i: Int, n: Note, d: Double)? = nil
            var i = akt
            while i < ziele.count, Double(ziele[i].t) - fenster <= pos {
                for n in ziele[i].noten where n.p == p && stand[n.id] == .offen {
                    let d = pos - Double(n.t)
                    if abs(d) <= fenster, beste == nil || abs(d) < abs(beste!.d) { beste = (i, n, d) }
                }
                i += 1
            }
            if let b = beste {
                stand[b.n.id] = .richtig; versatz.append(b.d / v * 1000)
                gedrueckt[p] = true; letzterTreffer = (p, jetzt)
            } else if pos >= Double(e.von) - fenster { falschGedrueckt(p) } else { gedrueckt[p] = true }
        }
    }

    private func falschGedrueckt(_ p: Int) {
        gedrueckt[p] = false; falsch += 1
        let h: Hand = e.hand == .rechts ? .rechts : e.hand == .links ? .links : (p >= 60 ? .rechts : .links)
        fehlerListe.append((pos, p, h))
        if fehlerListe.count > 40 { fehlerListe.removeFirst() }
    }

    private func beenden() {
        fertig = true
        let noten = ziele.flatMap(\.noten)
        let gut = noten.filter { stand[$0.id] == .richtig || stand[$0.id] == .mitHilfe }.count
        let quoten = abschnitte.map { r -> Double in
            let a = score.bars[r.lowerBound][0], b = score.bars[r.upperBound][0] + score.bars[r.upperBound][1]
            let z = ziele.filter { $0.t >= a && $0.t < b }
            guard !z.isEmpty else { return .nan }
            let gute = z.filter { z in z.fehler == 0 && z.noten.allSatisfy { stand[$0.id] == .richtig } }.count
            return Double(gute) / Double(z.count)
        }
        let erg = Ergebnis(modus: e.modus, gesamt: noten.count, richtig: gut, falsch: falsch, mitHilfe: geholfen,
                           versatzMs: versatz.isEmpty ? 0 : versatz.reduce(0, +) / Double(versatz.count), abschnitte: quoten)
        halt()
        DispatchQueue.main.async { self.beiEnde?(erg) }
    }

    /// Nur für Tests: startet ohne Timer.
    func testStart() { q.sync { if fertig { aufbauen() }; laeuft = true } }
}
