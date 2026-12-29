import Foundation
import QuartzCore

enum Modus: String, CaseIterable, Identifiable {
    case anhoeren, ueben, vorspielen
    var id: String { rawValue }
    var name: String { self == .anhoeren ? "Anhören" : self == .ueben ? "Üben" : "Im Tempo" }
    var erklaerung: String {
        switch self {
        case .anhoeren: return "Die App spielt vor, du schaust und hörst zu."
        case .ueben: return "Die App wartet bei jeder Note auf dich."
        case .vorspielen: return "Du spielst im festen Tempo, die App wartet nicht. Hier gibt es Sterne."
        }
    }
}

enum NotenStand: UInt8 { case offen, richtig, mitHilfe, verpasst }

struct Ergebnis: Equatable {
    var modus: Modus
    var gesamt: Int
    var richtig: Int
    var falsch: Int
    var unzeitig = 0               // richtige Taste, aber deutlich zu früh oder zu spät
    var mitHilfe: Int
    var versatzMs: Double          // im Mittel, + = zu spät
    var abschnitte: [Double]       // Trefferquote je Übungsabschnitt (NaN = nicht gespielt)
    var pedalGesamt = 0
    var pedalRichtig = 0

    /// Eine falsche Taste statt der richtigen ist ein Fehler, nicht zwei.
    var fehler: Int { max(gesamt - richtig, falsch + unzeitig) + pedalGesamt - pedalRichtig }
    var quote: Double { gesamt > 0 ? max(0, 1 - Double(fehler) / Double(gesamt + pedalGesamt)) : 0 }
    var ueberschrift: String {
        if modus == .ueben { return falsch == 0 && mitHilfe == 0 && pedalRichtig == pedalGesamt ? "Fehlerfrei durchgespielt" : "Durchgespielt" }
        return ["Noch etwas üben", "Das sitzt noch nicht", "Du bist auf dem Weg", "Ausgezeichnet"][sterne]
    }
    /// Drei Sterne nur, wenn alles stimmt: jeder Ton getroffen, keine falsche Taste, jeder Pedalwechsel. Zwei bis 10 % Fehler, einer bis 30 %.
    var sterne: Int {
        guard modus == .vorspielen else { return 0 }
        let f = fehler * 10, n = gesamt + pedalGesamt
        return n == 0 ? 0 : f == 0 ? 3 : f <= n ? 2 : f <= 3 * n ? 1 : 0
    }
}

/// Was die Ansicht in jedem Bild braucht.
struct Momentbild {
    var pos: Double = 0
    var stand: [NotenStand] = []
    var gedrueckt: [Int: NotenStand] = [:] // Taste: richtig, zur falschen Zeit (wie mitHilfe) oder falsch (wie verpasst)
    var ziel: [Practice.Note] = []         // als Nächstes zu spielen
    var hilfe = false                      // Tasten für das Ziel anzeigen
    var wartet = false
    var vorzaehler: Int? = nil
    var fehler: [(t: Double, p: Int, h: Hand)] = []
    var laeuft = false
    var pedal = false                      // Pedal ist unten
    var pedalFehlt = false                 // die App wartet auf das Pedal
}

/// Der Übungskern: Uhr, Bewertung und Begleitung. Läuft auf einer eigenen seriellen Queue.
final class Practice {
    struct Note { var id: Int; var t: Int; var d: Int; var p: Int; var h: Hand; var finger: Int? }
    /// Ein Einsatz: Töne, oder (nur beim Üben) ein Pedalwechsel mit seiner Nummer in score.pedal.
    struct Ziel { var t: Int; var noten: [Note]; var fehler = 0; var hilfe = false; var pedal: Int? = nil }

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
        var pedal = false              // Pedalwechsel verlangen und bewerten
    }

    let score: Score
    private(set) var e: Einstellung
    private let q = DispatchQueue(label: "practice", qos: .userInteractive)
    private let klang: Klang?
    private var timer: DispatchSourceTimer?

    private(set) var ziele: [Ziel] = []
    private var stand: [NotenStand] = []
    private var alle: [Note] = []          // alle angeschlagenen Noten beider Hände
    private let toene: Int                 // danach folgen in stand die Pedalwechsel
    private var pedale: [Int] = []         // zu bewertende Pedalwechsel
    private var pedalNr = 0                // der nächste davon im Tempo
    private var pedalUnten = false, pedalSeit = -1.0
    private var letzterWechsel: (k: Int, zeit: Double)?
    private var einsatz = 0.0              // wann der erste Ton des letzten Einsatzes kam
    private var schluss = 0.0              // hier ist der letzte Ton zu Ende
    private var autoPedal: [(t: Int, an: Bool)] = [], pi = 0
    private var versatz: [Double] = []
    private var akt = 0                    // aktuelles Ziel
    private var band: [BandTon] = [], bi = 0
    private var auto: [BandTon] = [], ai = 0
    private var pos = 0.0, letzte = 0.0, startPos = 0.0
    private var wartetSeit = 0.0, wartet = false
    private var anfang = 0                 // hier ging es zuletzt los: bis die Hände liegen, zählt Warten nicht als Hilfe
    private var gedrueckt: [Int: NotenStand] = [:]
    private var fehlerListe: [(t: Double, p: Int, h: Hand)] = []
    private var falsch = 0, geholfen = 0
    private var unzeitig: Set<Int> = []    // Noten, deren Taste deutlich zu früh oder zu spät kam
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
        toene = nr.reduce(0) { $0 + $1.count }
        for (i, ev) in score.events.enumerated() {
            for (j, n) in ev.n.enumerated() where !n.haelt {
                alle.append(Note(id: nr[i][j], t: ev.t, d: ev.d, p: n.p, h: ev.h, finger: n.f))
            }
        }
        stand = Array(repeating: .offen, count: toene + (score.pedal?.count ?? 0))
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
            laeuft = true; anfang = akt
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

    func pedal(_ unten: Bool) { q.async { self.pedalVerarbeiten(unten, jetzt: CACurrentMediaTime()) } }

    func bild() -> Momentbild {
        q.sync {
            var m = Momentbild()
            m.pos = pos; m.stand = stand; m.gedrueckt = gedrueckt; m.laeuft = laeuft; m.wartet = wartet
            m.fehler = fehlerListe
            m.pedal = e.modus == .anhoeren ? score.pedal?.contains { Double($0[0]) <= pos && pos < Double($0[1]) } ?? false : pedalUnten
            m.pedalFehlt = wartet && akt < ziele.count && ziele[akt].pedal != nil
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
        fertig = false; falsch = 0; geholfen = 0; unzeitig = []; versatz = []; fehlerListe = []; gedrueckt = [:]; letzterWechsel = nil
        for i in stand.indices { stand[i] = .offen }
        var gruppen: [Int: [Note]] = [:]
        for n in alle where e.hand.enthaelt(n.h) && n.t >= e.von && n.t < e.bis { gruppen[n.t, default: []].append(n) }
        ziele = gruppen.keys.sorted().map { Ziel(t: $0, noten: gruppen[$0]!, hilfe: e.hilfeNach == 0) }
        akt = 0
        schluss = Double(min(e.bis, score.angeschlagen(e.hand).filter { $0.t >= e.von && $0.t < e.bis }.map { $0.t + $0.d }.max() ?? e.bis))
        pedalNr = 0
        pedale = (score.pedal ?? []).indices.filter { k in e.pedal && gruppen[score.pedal![k][0]] != nil }
        if e.modus == .ueben {
            for k in pedale {
                let t = score.pedal![k][0], n = ziele.first { $0.t > t }?.t ?? score.pedal![k][1]
                ziele.append(Ziel(t: t + max(1, min(Q / 2, (n - t) / 2)), noten: [], pedal: k))
            }
            ziele.sort { $0.t < $1.t }
        }
        let start = Double(e.von)
        if e.modus == .ueben {
            pos = Double(ziele.first?.t ?? e.von) - Double(Q) / 2
        } else {
            // Vorzähler: ein Takt, bei Auftakt so, dass er richtig einsetzt
            let ti = score.takt(bei: e.von), (z, n) = score.taktart(ti)
            let schlag = n == 8 && z % 3 == 0 ? Q * 3 / 2 : 4 * Q / n, voll = z * 4 * Q / n
            let auftakt = ti == 0 && score.pickup > 0, eins = auftakt ? score.pickup - voll : score.bars[ti][0]      // gedachte Eins des Taktes
            var vor = auftakt ? e.von - eins : voll
            if vor < 3 * schlag && voll >= 2 * schlag { vor += voll }
            pos = start - Double(vor)
            klicks = []
            var t = e.von - vor
            t += ((eins - t) % schlag + schlag) % schlag          // auf den nächsten Schlag, wenn mitten im Takt begonnen wird
            while t < e.von { klicks.append((t, (t - eins) % voll == 0)); t += schlag }
        }
        startPos = pos
        for (i, b) in score.bars.enumerated() where b[0] + b[1] > e.von && b[0] < e.bis {
            let (z, n) = score.taktart(i), schlag = n == 8 && z % 3 == 0 ? Q * 3 / 2 : 4 * Q / n
            let versatzT = i == 0 && score.pickup > 0 ? (score.taktLaenge - score.pickup) % schlag : 0
            var t = b[0] + (versatzT == 0 ? 0 : schlag - versatzT)
            while t < b[0] + b[1] { if t >= e.von { klicks.append((t, t == b[0] && !(i == 0 && score.pickup > 0))) }; t += schlag }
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
        autoPedal = e.modus == .anhoeren ? (score.pedal ?? []).filter { $0[1] > e.von && $0[0] < e.bis }.flatMap { [(max($0[0], e.von) + Q / 6, true), ($0[1], false)] } : []
        autoPedal.sort { ($0.t, $0.an ? 1 : 0) < ($1.t, $1.an ? 1 : 0) }
        pi = 0
    }

    private var ticksProSekunde: Double { score.tempo / 60 * Double(Q) * e.tempo }

    /// Ein Zeitschritt. Ohne Timer aufrufbar, damit Tests die Uhr selbst stellen können.
    func schritt(_ dt: Double, jetzt: Double) {
        guard laeuft, !fertig else { return }
        let v = ticksProSekunde
        if e.modus == .ueben {
            let grenze = akt < ziele.count ? Double(ziele[akt].t) : .infinity
            let hinten = akt > 0 ? Double(ziele[akt - 1].t) : -.infinity
            pos = min(grenze, pos + dt * v * (pos < hinten ? 5 : 1))
            if akt < ziele.count && pos >= grenze {
                if !wartet { wartet = true; wartetSeit = jetzt }
                if let k = ziele[akt].pedal, akt == ziele.count - 1, jetzt - wartetSeit > 3 { stand[toene + k] = .verpasst; akt += 1; return }      // am Ende nicht hängen bleiben
                if let h = e.hilfeNach, h > 0, !ziele[akt].hilfe, jetzt - wartetSeit > h { ziele[akt].hilfe = true }
            } else { wartet = false }
            klingen(bis: pos, sperre: akt < ziele.count ? grenze : .infinity)
            // den letzten Ton ausklingen lassen, aber nicht noch den ganzen Resttakt abwarten
            if akt >= ziele.count && pos >= schluss + 0.35 * v { beenden() }
        } else {
            pos += dt * v
            klingen(bis: pos + verzug * v, sperre: .infinity)
            while pedalNr < pedale.count, case let k = pedale[pedalNr], stand[toene + k] != .offen || pos > pedalFrist(k, v) {
                if stand[toene + k] == .offen { stand[toene + k] = .verpasst }
                pedalNr += 1
            }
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
            if b.an { if e.modus == .anhoeren { klang?.an(.klavier, b.p, b.v); gedrueckt[b.p] = .richtig } else { klang?.andereHand(b.p) } }
            else { klang?.aus(.klavier, b.p); if e.modus == .anhoeren { gedrueckt[b.p] = nil } }
        }
        while pi < autoPedal.count, Double(autoPedal[pi].t) <= p { klang?.pedal(autoPedal[pi].an); pi += 1 }
        while naechsterKlick < klicks.count, Double(klicks[naechsterKlick].t) <= p {
            let k = klicks[naechsterKlick]; naechsterKlick += 1
            if e.metronom || k.t < e.von { klang?.klick(betont: k.betont) }
        }
    }

    /// Bewertet einen Tastendruck.
    func gedruecktVerarbeiten(_ p: Int, jetzt: Double, alter: Double = 0) {
        guard laeuft, !fertig, e.modus != .anhoeren else { gedrueckt[p] = .richtig; return }
        if letzterTreffer.p == p && jetzt - letzterTreffer.zeit < 0.06 { return }     // Prellen
        if e.modus == .ueben {
            guard akt < ziele.count else { gedrueckt[p] = .richtig; return }
            if let k = ziele[akt].pedal {
                if akt + 1 < ziele.count, ziele[akt + 1].noten.contains(where: { $0.p == p }) { stand[toene + k] = .verpasst; akt += 1 }      // ohne Pedal weitergespielt
                else { if akt > 0, ziele[akt - 1].noten.contains(where: { $0.p == p }) { gedrueckt[p] = .richtig } else { falschGedrueckt(p) }; return }
            }
            if let n = ziele[akt].noten.first(where: { $0.p == p && stand[$0.id] == .offen }) {
                let half = ziele[akt].hilfe && e.hilfeNach != 0 && (akt != anfang || ziele[akt].fehler >= 2)
                if ziele[akt].noten.allSatisfy({ stand[$0.id] == .offen }) { einsatz = jetzt }
                stand[n.id] = half ? .mitHilfe : .richtig
                if half { geholfen += 1 }
                gedrueckt[p] = .richtig; letzterTreffer = (p, jetzt)
                if ziele[akt].noten.allSatisfy({ stand[$0.id] != .offen }) {
                    akt += 1; wartet = false
                    if akt < ziele.count, let k = ziele[akt].pedal { letzterWechsel = (k, einsatz); if pedalUnten { pedalGetreten() } }
                }
            } else if ziele[akt].noten.contains(where: { $0.p == p }) {
                gedrueckt[p] = .richtig      // im selben Akkord doppelt gedrückt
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
                gedrueckt[p] = .richtig; letzterTreffer = (p, jetzt)
            } else if pos < Double(e.von) - fenster { gedrueckt[p] = .richtig
            } else if zurFalschenZeit(p, pos, v, fenster) { gedrueckt[p] = .mitHilfe
            } else { falschGedrueckt(p) }
        }
    }

    /// Das Pedal zählt, wenn der Fuß beim neuen Akkord oder kurz danach neu nach unten geht. Liegen lassen zählt nicht.
    func pedalVerarbeiten(_ unten: Bool, jetzt: Double) {
        pedalUnten = unten
        guard unten else { return }
        pedalSeit = jetzt
        guard laeuft, !fertig else { return }
        if e.modus == .ueben { pedalGetreten() }
        else {
            let v = ticksProSekunde
            if let k = pedale.first(where: { stand[toene + $0] == .offen && pos >= Double(score.pedal![$0][0]) - 0.2 * v }) { stand[toene + k] = .richtig }
        }
    }

    private func pedalGetreten() {
        guard let w = letzterWechsel, pedalSeit >= w.zeit - 0.15 else { return }
        if akt < ziele.count, ziele[akt].pedal == w.k { akt += 1; wartet = false } else if pedalSeit > w.zeit + 1.2 { return }      // etwas zu spät, aber noch gut
        stand[toene + w.k] = .richtig; letzterWechsel = nil
    }

    /// Bis hier muss das Pedal beim Vorspielen unten sein.
    private func pedalFrist(_ k: Int, _ v: Double) -> Double {
        let a = Double(score.pedal![k][0]), b = Double(score.pedal![k][1])
        return a + min(0.7 * v, 0.6 * (b - a))
    }

    /// Die richtige Taste, aber bis zu einer Sekunde zu spät, oder zu früh, solange gerade kein anderer Ton dran ist.
    private func zurFalschenZeit(_ p: Int, _ pos: Double, _ v: Double, _ fenster: Double) -> Bool {
        func passt(_ z: Ziel, _ s: NotenStand) -> Note? { abs(Double(z.t) - pos) <= v ? z.noten.first { $0.p == p && stand[$0.id] == s && !unzeitig.contains($0.id) } : nil }
        var n = ziele[..<akt].suffix(12).lazy.compactMap { passt($0, .verpasst) }.first
        if n == nil, !ziele[akt...].prefix(4).contains(where: { abs(Double($0.t) - pos) <= fenster && $0.noten.contains { stand[$0.id] == .offen } }) {
            n = ziele[akt...].prefix(12).lazy.compactMap { passt($0, .offen) }.first
        }
        guard let n else { return false }
        unzeitig.insert(n.id); return true
    }

    private func falschGedrueckt(_ p: Int) {
        gedrueckt[p] = .verpasst; falsch += 1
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
            let z = ziele.filter { $0.t >= a && $0.t < b && $0.pedal == nil }
            guard !z.isEmpty else { return .nan }
            let gute = z.filter { z in z.fehler == 0 && z.noten.allSatisfy { stand[$0.id] == .richtig } }.count
            return Double(gute) / Double(z.count)
        }
        let erg = Ergebnis(modus: e.modus, gesamt: noten.count, richtig: gut, falsch: falsch, unzeitig: unzeitig.count, mitHilfe: geholfen,
                           versatzMs: versatz.isEmpty ? 0 : versatz.reduce(0, +) / Double(versatz.count), abschnitte: quoten,
                           pedalGesamt: pedale.count, pedalRichtig: pedale.filter { stand[toene + $0] == .richtig }.count)
        halt()
        DispatchQueue.main.async { self.beiEnde?(erg) }
    }

    /// Nur für Tests: startet ohne Timer.
    func testStart() { q.sync { if fertig { aufbauen() }; laeuft = true; anfang = akt } }
}
