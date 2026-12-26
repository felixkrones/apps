import Foundation

enum Kanal: Int, CaseIterable { case klavier, flaeche, bass, schlagzeug, zupf }

struct BandTon { var t: Int; var kanal: Kanal; var p: Int; var v: Int; var an: Bool }

/// Baut aus Akkordsymbolen eine kleine Begleitband.
enum Band {
    struct Besetzung { var flaeche: Int; var bass: Int; var zupf: Int; var kit: Int = 0 }

    static func besetzung(_ stil: String) -> Besetzung {
        switch stil {
        case "pop": return .init(flaeche: 89, bass: 33, zupf: 25)
        case "ballade": return .init(flaeche: 49, bass: 33, zupf: 4)
        case "hymne": return .init(flaeche: 50, bass: 33, zupf: 25, kit: 16)
        case "orchester": return .init(flaeche: 48, bass: 45, zupf: 46)
        case "streicher": return .init(flaeche: 49, bass: 45, zupf: 46)
        case "walzer": return .init(flaeche: 49, bass: 32, zupf: 24)
        case "folk": return .init(flaeche: 49, bass: 32, zupf: 25)
        default: return .init(flaeche: 89, bass: 32, zupf: 46)
        }
    }

    /// Womit die App das Stück selbst spielt: derselbe Klang, der am Klavier empfohlen wird.
    static func instrument(_ klang: String?) -> Int {
        let programme = ["E-Piano": 4, "Harpsi": 6, "Vibra": 11, "Organ": 16, "Guitar": 24, "Strings": 48]
        return klang.flatMap { k in programme.first { k.hasPrefix($0.key) }?.value } ?? 0
    }

    static func lage(_ a: Akkord) -> [Int] {
        // enge Lage zwischen f und e'
        Set(a.i.map { (a.r + $0) % 12 }).map { pc in let p = 48 + pc; return p < 53 ? p + 12 : p }.sorted()
    }

    static func bassTon(_ a: Akkord) -> Int { 36 + a.r }

    /// ruhig: nur Flächen, für den Üben-Modus ohne festes Tempo.
    static func toene(_ s: Score, ruhig: Bool) -> [BandTon] {
        guard !s.chords.isEmpty, s.style != "keine" else { return [] }
        var out: [BandTon] = []
        func ton(_ t: Int, _ d: Int, _ k: Kanal, _ p: Int, _ v: Int) {
            out.append(.init(t: t, kanal: k, p: p, v: v, an: true))
            out.append(.init(t: t + max(30, d) - 10, kanal: k, p: p, v: 0, an: false))
        }
        // Die Warm-Pads (pop, ruhig) sind im Soundfont deutlich lauter als die Streicher.
        let flaeche = s.style == "pop" ? 40 : !["ballade", "hymne", "orchester", "streicher", "walzer", "folk"].contains(s.style) ? 34 : 52
        for a in s.chords {
            let l = lage(a), b = bassTon(a)
            for p in l { ton(a.t, a.d, .flaeche, p, ruhig ? flaeche - 6 : flaeche) }
            if ruhig { ton(a.t, a.d, .bass, b, 58); continue }
            let bar = s.bars[s.takt(bei: a.t)], ende = a.t + a.d
            let schlag = s.schlag
            func jede(_ schritt: Int, _ f: (Int, Int) -> Void) {
                var t = a.t, i = (a.t - bar[0]) / schritt
                while t < ende { f(t, i); t += schritt; i += 1 }
            }
            switch s.style {
            case "pop":
                jede(Q) { t, i in if i % 2 == 0 { ton(t, Q * 5 / 4, .bass, b, 88) } else { ton(t + Q / 2, Q / 2, .bass, b, 74) } }
                jede(Q / 2) { t, i in ton(t, Q / 2, .zupf, l[[0, 2, 1, 2][i % 4] % l.count] + 12, 44) }
            case "ballade":
                jede(2 * Q) { t, _ in ton(t, min(2 * Q, ende - t), .bass, b, 82) }
                jede(Q / 2) { t, i in ton(t, Q, .zupf, l[[0, 1, 2, 1][i % 4] % l.count] + 12, i % 4 == 0 ? 46 : 36) }
            case "hymne":
                jede(Q / 2) { t, i in ton(t, Q / 2, .bass, b, i % 2 == 0 ? 84 : 70) }
                jede(Q / 2) { t, i in ton(t, Q / 2, .zupf, l[(i * 2) % l.count] + 12, 42) }
            case "orchester", "streicher":
                jede(schlag == Q ? 2 * Q : schlag) { t, _ in ton(t, Q, .bass, b + 12, 78); ton(t, Q, .bass, b, 60) }
                if s.style == "orchester" { jede(schlag) { t, i in ton(t, schlag, .zupf, l[i % l.count] + 12, 40) } }
            case "walzer":
                jede(Q) { t, i in
                    if i % 3 == 0 { ton(t, 2 * Q, .bass, b, 80) } else { for p in l { ton(t, Q * 3 / 4, .zupf, p, 44) } }
                }
            case "folk":
                jede(Q / 2) { t, i in
                    if i % 6 == 0 { ton(t, 3 * Q, .bass, b, 74) }
                    let m = [l[0] - 12, l[0], l[1 % l.count], l[2 % l.count], l[1 % l.count], l[0]]
                    ton(t, Q, .zupf, m[i % 6], i % 3 == 0 ? 62 : 48)
                }
            default: // ruhig: Akkord auf der Zwei
                ton(a.t, a.d, .bass, b, 60)
                if a.d > schlag { for p in l { ton(a.t + schlag, a.d - schlag, .zupf, p, 52) } }
            }
        }
        if !ruhig && ["pop", "ballade", "hymne"].contains(s.style) && s.den == 4 {
            let von = s.chords[0].t
            for (n, bar) in s.bars.enumerated() where bar[0] + bar[1] > von {
                for i in 0..<(bar[1] / (Q / 2)) {
                    let t = bar[0] + i * Q / 2
                    if t < von { continue }
                    let halbe = (i + (bar[1] < s.taktLaenge && n == 0 ? (s.taktLaenge - bar[1]) / (Q / 2) : 0)) % (2 * s.num)
                    func trommel(_ p: Int, _ v: Int) { ton(t, Q / 4, .schlagzeug, p, v) }
                    switch s.style {
                    case "pop":
                        if halbe == 0 || halbe == 4 || halbe == 5 && n % 2 == 1 { trommel(36, 88) }
                        if halbe == 2 || halbe == 6 { trommel(38, 70) }
                        trommel(42, halbe % 2 == 0 ? 52 : 34)
                    case "ballade":
                        if halbe == 0 || halbe == 5 { trommel(36, 76) }
                        if halbe == 4 { trommel(37, 72) }
                        trommel(42, halbe % 2 == 0 ? 38 : 26)
                    default:
                        if halbe % 2 == 0 { trommel(36, halbe == 0 ? 92 : 80) }
                        if halbe == 2 || halbe == 6 { trommel(38, 66) }
                        if halbe % 2 == 1 { trommel(42, 44) }
                        if halbe == 0 && n % 8 == 0 { trommel(49, 60) }
                    }
                }
            }
        }
        // bei Gleichstand erst "aus", dann "an"
        return out.sorted { ($0.t, $0.an ? 1 : 0) < ($1.t, $1.an ? 1 : 0) }
    }
}
