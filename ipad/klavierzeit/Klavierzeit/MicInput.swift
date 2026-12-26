import AVFoundation
import Accelerate

/// Hört ohne Kabel und Bluetooth über das Mikrofon mit.
final class MikrofonEingang {
    var beiTaste: ((Int, Int) -> Void)?
    private var ohr: Ohr?
    private let q = DispatchQueue(label: "mikrofon", qos: .userInteractive)
    private var laeuft = false, rate = 0.0

    static func erlaubnis(_ f: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { ok in DispatchQueue.main.async { f(ok) } }
    }

    /// Verzögerung vom Anschlag bis zur Meldung in Sekunden.
    static let verzug = 0.05

    /// Welche Töne gerade offen sind und wie viele der Einsatz insgesamt hat. Das macht Akkorde zuverlässig erkennbar.
    var erwartung: (() -> (offen: [Int], gesamt: Int))?

    func start() {
        guard !laeuft else { return }
        laeuft = true
        Klang.shared.mithoeren("tasten") { [weak self] buf in
            guard let self, let d = buf.floatChannelData?[0], buf.frameLength > 0 else { return }
            let x = Array(UnsafeBufferPointer(start: d, count: Int(buf.frameLength))), rate = buf.format.sampleRate
            self.q.async {
                if self.ohr == nil || self.rate != rate {          // auch nach dem Wechsel des Audiogeräts
                    self.rate = rate; self.ohr = Ohr(rate: rate)
                    self.ohr?.erwartung = { [weak self] in self?.erwartung?() ?? ([], 0) }
                }
                self.ohr?.hoeren(x) { p, v in self.beiTaste?(p, v) }
            }
        }
    }

    func stop() {
        guard laeuft else { return }
        laeuft = false; Klang.shared.mithoeren("tasten", nil); q.async { self.ohr = nil }
    }
}

/// Tonhöhenerkennung. Betrachtet nur die Energie, die seit dem vorigen Bild neu dazugekommen ist,
/// denn ausklingende Töne verwirren sonst. Für jede Taste wird die Summe ihrer Obertöne gebildet.
/// Schwellen und Ablauf sind mit gerendertem Klavierklang abgestimmt, siehe Tests.
final class Ohr {
    var erwartung: () -> (offen: [Int], gesamt: Int) = { ([], 0) }

    private let n = 4096, sprung = 1024
    private let fenster: [Float]
    private let fft: vDSP.FFT<DSPSplitComplex>
    private var puffer: [Float] = []
    private var spektren: [[Float]] = []         // die letzten Bilder
    private var klingt: [Int: Int] = [:]         // Taste: Bilder seit dem Anschlag
    private var offeneFrage: (bild: Int, vorher: [Float])?
    private var bildNr = 0, letzterTreffer = -99
    private var pegel512: [Float] = [], vorigerWert: Float = 0      // Pegel der Höhen in kurzen Blöcken, für den Hammeranschlag
    private static let tief = 33, hoch = 96
    private static let gewicht: [Float] = [1, 0.9, 0.7, 0.5, 0.35, 0.25, 0.2, 0.15]
    private let raster: [[ClosedRange<Int>]]

    init(rate: Double) {
        fenster = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
        fft = vDSP.FFT(log2n: 12, radix: .radix2, ofType: DSPSplitComplex.self)!
        let df = rate / Double(n)
        raster = (Self.tief...Self.hoch).map { p in
            let f0 = 440 * pow(2, Double(p - 69) / 12)
            return (1...8).compactMap { h in
                let f = f0 * Double(h) * sqrt(1 + 0.0004 * Double(h * h))     // Saiten klingen leicht gestreckt
                guard f < rate / 2 - 200 else { return nil }
                let b = Int((f / df).rounded()), w = max(1, Int(f * 0.012 / df))
                return max(1, b - w)...min(2047, b + w)
            }
        }
    }

    func hoeren(_ x: [Float], _ melde: (Int, Int) -> Void) {
        puffer += x
        while puffer.count >= n { bild(Array(puffer[0..<n]), melde); puffer.removeFirst(sprung) }
    }

    private func spektrum(_ x: [Float]) -> [Float] {
        let w = vDSP.multiply(x, fenster)
        var re = [Float](repeating: 0, count: n / 2), im = re, mag = re
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var s = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            w.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, vDSP_Length(n / 2)) }
            fft.forward(input: s, output: &s)
            vDSP.absolute(s, result: &mag)
        } }
        mag[0] = 0
        return vDSP.multiply(0.5 / Float(n), mag)
    }

    /// Stärke jedes Obertons je Taste.
    private func obertoene(_ m: [Float]) -> [[Float]] { raster.map { $0.map { b in m[b].max() ?? 0 } } }

    /// Der Grundton (im Bass auch die Oktave) muss selbst da sein, sonst zählt die Summe nicht.
    private func kern(_ a: [Float], _ i: Int) -> Float { max(a[0], a.count > 1 ? a[1] * (i + Self.tief < 48 ? 0.7 : 0.25) : 0) }

    private func summen(_ a: [[Float]]) -> [Float] {
        a.enumerated().map { i, r in
            let k = kern(r, i) * 3
            var s: Float = 0
            for (h, v) in r.enumerated() { s += min(v, k) * Self.gewicht[h] }
            return s
        }
    }

    /// Anteil der tragenden Obertöne, die gemeinsam neu ansteigen. Bei einer Schwebung steigen nur einzelne, beim Anschlag fast alle.
    private func gleichzeitig(_ neu: [Float], _ jetzt: [Float], _ i: Int) -> Float {
        let k = kern(jetzt, i) * 3
        var gut: Float = 0, alle: Float = 1e-9
        for (h, v) in jetzt.enumerated() { let w = Self.gewicht[h] * min(v, k); alle += w; if neu[h] > 0.4 * v { gut += w } }
        return gut / alle
    }

    /// Wie sprunghaft die Höhen in den letzten rund 100 ms lauter wurden.
    private func sprunghoehe(_ x: [Float]) -> Float {
        for b in 0..<2 {
            var e: Float = 0
            for v in x[(n - sprung + b * 512)..<(n - sprung + (b + 1) * 512)] { let d = v - 0.9 * vorigerWert; vorigerWert = v; e += d * d }
            pegel512.append((e / 512).squareRoot())
        }
        if pegel512.count > 10 { pegel512.removeFirst(pegel512.count - 10) }
        guard pegel512.count > 3 else { return 0 }
        return (3..<pegel512.count).map { pegel512[$0] / max(pegel512[($0 - 3)..<$0].min()!, 3e-4) }.max()!
    }

    private func bild(_ x: [Float], _ melde: (Int, Int) -> Void) {
        bildNr += 1
        let hammer = sprunghoehe(x)
        let m = spektrum(x)
        spektren.append(m); if spektren.count > 6 { spektren.removeFirst() }
        guard spektren.count == 6 else { return }
        for p in klingt.keys { klingt[p]! += 1 }
        defer { for (p, alter) in klingt where alter > 33 { klingt[p] = nil; melde(p, 0) } }

        let vorher = vDSP.maximum(spektren[2], spektren[1])
        func zuwachs(_ alt: [Float]) -> [[Float]] { obertoene(vDSP.threshold(vDSP.subtract(m, alt), to: 0, with: .clampToThreshold)) }
        let aNeu = zuwachs(vorher), aJetzt = obertoene(m)
        let s = summen(aNeu), s0 = summen(aJetzt)
        let top = s.max() ?? 0, laut0 = s0.max() ?? 0
        let pegel = vDSP.rootMeanSquare(Array(x[(n - 2048)...]))
        let e = erwartung()

        var treffer: [Int] = []
        if top > 0.17 * laut0, pegel > 0.0012, laut0 > 1e-4, hammer > 1.26 {
            let einzeln = e.gesamt <= 1, unberuehrt = e.offen.count == e.gesamt
            if !(bildNr - letzterTreffer < 5 && unberuehrt) {          // der vorige Anschlag schwingt noch ein
                for p in Set(e.offen) where p >= Self.tief && p <= Self.hoch && klingt[p] ?? 99 > 6 {
                    let j = p - Self.tief
                    let nachbar = [j - 2, j - 1, j + 1, j + 2].filter(s.indices.contains).map { s[$0] }.max() ?? 0
                    var anteil: Float = einzeln ? 0.7 : 0.21, gemeinsam: Float = einzeln ? 0.7 : 0.31
                    if klingt[p] != nil {
                        if hammer < 1.38 { continue }
                        anteil = max(anteil, 0.52); gemeinsam = 0.3
                    }
                    if s[j] > anteil * top, s[j] > 0.6 * nachbar, s[j] > 0.26 * s0[j], gleichzeitig(aNeu[j], aJetzt[j], j) > gemeinsam { treffer.append(p) }
                }
            }
            if !treffer.isEmpty { offeneFrage = nil; letzterTreffer = bildNr }
            else if offeneFrage == nil, bildNr - letzterTreffer > 7, top > 0.43 * laut0, let j = s.firstIndex(of: top),
                    gleichzeitig(aNeu[j], aJetzt[j], j) > 0.7 { offeneFrage = (bildNr, vorher) }
        }
        // Nichts Erwartetes: drei Bilder warten, bis der Ton klar steht, dann die falsche Taste benennen.
        if let f = offeneFrage, bildNr - f.bild >= 3 {
            let d = summen(zuwachs(f.vorher))
            if let j = d.indices.max(by: { d[$0] < d[$1] }), d[j] > 0.4 * s0[j], d[j] > 0.6 * laut0 {
                let p = j + Self.tief
                let bekannt = Set(e.offen).union(klingt.filter { $0.value < 15 }.map(\.key))
                if !bekannt.contains(where: { [0, 12, 19, 24, 28, 31, -12, -19, -24].contains(p - $0) }) { treffer.append(p) }
            }
            offeneFrage = nil; letzterTreffer = bildNr
        }
        for p in treffer { if klingt[p] != nil { melde(p, 0) }; klingt[p] = 0; melde(p, 80) }
    }
}
