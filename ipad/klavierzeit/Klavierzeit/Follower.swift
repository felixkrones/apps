import Foundation

/// Hört beim freien Spielen mit und findet die Stelle in den Noten. Falsche, ausgelassene und doppelte Töne stören nicht,
/// auch ein Sprung zurück an den Anfang wird nach ein paar Tönen erkannt.
///
/// Für jeden Einsatz im Stück steht, wie schlecht die bisher gehörten Töne dazu passen. Der beste gewinnt.
final class Mitleser {
    struct Einsatz { var t: Int; var takt: Int; var toene: Set<Int> }

    let einsaetze: [Einsatz]
    private(set) var stelle: Int?                  // zuletzt gespielter Einsatz, nil = noch nichts gehört
    private var kosten: [Double]
    private var benutzt: [Set<Int>]
    private var start = 0

    private static let falsch = 1.0, ausgelassen = 0.6, unvollstaendig = 0.5, sprung = 3.5

    init(_ s: Score, _ hand: HandWahl) {
        let g = Dictionary(grouping: s.angeschlagen(hand), by: \.t)
        einsaetze = g.keys.sorted().map { t in Einsatz(t: t, takt: s.takt(bei: t), toene: Set(g[t]!.map(\.p))) }
        kosten = Array(repeating: 0, count: einsaetze.count)
        benutzt = Array(repeating: [], count: einsaetze.count)
        beginnen(takt: 0)
    }

    /// Als Nächstes wird ab diesem Takt gespielt.
    func beginnen(takt: Int) {
        start = einsaetze.firstIndex { $0.takt >= takt } ?? 0
        zuruecksetzen()
    }

    private func zuruecksetzen() {
        stelle = nil
        for i in kosten.indices { kosten[i] = Self.sprung; benutzt[i] = [] }
    }

    var takt: Int? { stelle.map { einsaetze[$0].takt } }

    /// Was wohl als Nächstes kommt, das macht die Erkennung über das Mikrofon sicherer.
    var erwartung: (offen: [Int], gesamt: Int) {
        guard !einsaetze.isEmpty else { return ([], 0) }
        if let i = stelle {
            let rest = einsaetze[i].toene.subtracting(benutzt[i])
            if !rest.isEmpty && rest.count < einsaetze[i].toene.count && einsaetze[i].toene.count > 1 && i + 1 >= einsaetze.count { return (Array(rest), einsaetze[i].toene.count) }
        }
        let e = einsaetze[min(einsaetze.count - 1, stelle.map { $0 + 1 } ?? start)]
        return (Array(e.toene), e.toene.count)
    }

    func hoeren(_ p: Int) {
        guard !einsaetze.isEmpty else { return }
        let alt = kosten, n = einsaetze.count
        let bester = alt.min()!
        // davor: günstigster Weg von einem früheren Einsatz hierher, je ausgelassenem Einsatz etwas teurer
        var davor = stelle == nil ? 0 : Double.infinity
        for j in 0..<n {
            if stelle == nil { davor = abs(Double(j - start)) * (j < start ? 2 : 1) * Self.ausgelassen }
            var neu = alt[j] + Self.falsch
            let offen = Self.unvollstaendig * (1 - Double(benutzt[j].count) / Double(einsaetze[j].toene.count))
            if einsaetze[j].toene.contains(p) {
                let weiter = min(davor, bester + Self.sprung)
                if !benutzt[j].isEmpty && !benutzt[j].contains(p) && alt[j] <= weiter { neu = alt[j]; benutzt[j].insert(p) }      // selber Akkord
                else if weiter < neu { neu = weiter; benutzt[j] = [p] }
            }
            kosten[j] = neu
            if stelle != nil { davor = min(davor + Self.ausgelassen, alt[j] + offen) }
        }
        let min = kosten.min()!
        for j in 0..<n { kosten[j] = Swift.min(kosten[j] - min, 2 * Self.sprung) }
        // Bei Gleichstand (Wiederholungen) die Stelle, die am nächsten an der bisherigen liegt, nach einem Sprung die am nächsten am Anfang
        let gleich = (0..<n).filter { kosten[$0] < 0.001 }
        func naechste(_ i: Int) -> Int { gleich.min { abs($0 - i) < abs($1 - i) }! }
        if let i = stelle {
            let k = naechste(i)
            stelle = abs(k - i) > 8 ? naechste(start) : k
        } else if einsaetze[naechste(start)].toene.contains(p) {
            stelle = naechste(start)
        } else { zuruecksetzen() }                 // falscher erster Ton: weiter am Anfang warten
    }
}

/// Verteilt die Zeilen auf Seiten. Beim automatischen Umblättern zeigen die oberen Zeilen schon die nächste Seite,
/// sobald die letzte Zeile gespielt wird. So ist immer zu sehen, was gerade kommt.
enum Seiten {
    static func anzahl(_ zeilen: Int, jeSeite n: Int) -> Int { max(1, (zeilen + n - 1) / n) }

    /// Welche Zeile an welchem Platz steht, nil = leer.
    static func plaetze(seite: Int, zeilen: Int, jeSeite n: Int, vorschau: Bool) -> [Int?] {
        (0..<n).map { k in
            let hier = seite * n + k, dort = hier + n
            if vorschau && n > 1 && k < n - 1 && (seite + 1) * n < zeilen { return dort < zeilen ? dort : nil }
            return hier < zeilen ? hier : nil
        }
    }
}
