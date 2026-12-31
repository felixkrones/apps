import SwiftUI

/// Seiten des Notenblatts und die Stelle, an der gerade gespielt wird.
@MainActor
final class BlattModell: ObservableObject {
    @Published private(set) var satz: Satz?
    @Published private(set) var jeSeite = 1
    @Published private(set) var seite = 0
    @Published private(set) var vorschau = false          // oben steht schon die nächste Seite
    @Published private(set) var takt: Int?                // gerade gespielter Takt
    private(set) var leser: Mitleser?
    /// Kommt vom Mikrofon auf einer anderen Queue.
    nonisolated func erwartung() -> (offen: [Int], gesamt: Int) { schloss.withLock { erwartet } }
    private nonisolated(unsafe) var erwartet: (offen: [Int], gesamt: Int) = ([], 0)
    private let schloss = NSLock()
    private func erwartungMerken() { let e = leser?.erwartung ?? ([], 0); schloss.withLock { erwartet = e } }
    private(set) var gespielt = 0.0                       // Sekunden, in denen wirklich gespielt wurde
    private var zeile = 0, letzteTaste: Date?

    var seiten: Int { Seiten.anzahl(satz?.zeilen.count ?? 0, jeSeite: jeSeite) }
    var plaetze: [Int?] { Seiten.plaetze(seite: seite, zeilen: satz?.zeilen.count ?? 0, jeSeite: jeSeite, vorschau: vorschau) }

    /// So viele Zeilen, wie gut lesbar auf eine Seite passen, möglichst zwei oder mehr.
    func setzen(_ s: Score, _ hand: HandWahl, _ platz: CGSize, _ o: Satz.Optionen) {
        guard platz.width > 200, platz.height > 100 else { return }
        let merke = takt ?? satz.map { $0.zeilen[min(seite * jeSeite, $0.zeilen.count - 1)].takte.lowerBound } ?? 0
        let normal: CGFloat = 10.5, luft: CGFloat = 1.12
        let probe = Satz.blatt(score: s, wahl: hand, breite: platz.width, sp: normal, optionen: o), h = probe.zeilenHoehe * luft
        var n = max(1, Int(platz.height / h * normal / 9.4))       // 9,4 Punkte Linienabstand: etwas größer als gedruckt
        if n == 1, platz.height / (2 * h) * normal > 8 { n = 2 }
        let sp = min(13.5, normal * platz.height / (CGFloat(n) * h))
        satz = Satz.blatt(score: s, wahl: hand, breite: platz.width, sp: sp, optionen: o)
        jeSeite = n
        leser = Mitleser(s, hand)
        springen(zu: merke)
    }

    private func springen(zu t: Int) {
        guard let s = satz else { return }
        let t = min(t, s.score.bars.count - 1)
        zeile = s.zeile(bei: s.score.bars[t][0]); seite = zeile / jeSeite; vorschau = false; takt = nil
        leser?.beginnen(takt: t); erwartungMerken()
    }

    func blaettern(_ d: Int) {
        guard let s = satz else { return }
        let ziel = vorschau && d < 0 ? seite : min(max(0, seite + d), seiten - 1)
        guard ziel != seite || vorschau else { return }
        springen(zu: s.zeilen[ziel * jeSeite].takte.lowerBound)
    }

    /// Erster Takt der aufgeschlagenen Seite in Ticks, nil = Anfang des Stücks.
    var anfang: Int? {
        guard seite > 0, let s = satz else { return nil }
        return s.score.bars[s.zeilen[seite * jeSeite].takte.lowerBound][0]
    }

    /// Das laufende Stück gibt den Takt vor.
    func mitgehen(takt t: Int) {
        guard let s = satz, takt != t else { return }
        takt = t; leser?.beginnen(takt: t); erwartungMerken()
        aufschlagen(s.zeile(bei: s.score.bars[t][0]))
    }

    /// Eine gespielte Taste: Übungszeit zählen und, wenn gewünscht, die Stelle suchen und umblättern.
    func taste(_ p: Int, folgen: Bool = true) {
        let jetzt = Date()
        if let v = letzteTaste, jetzt.timeIntervalSince(v) < 8 { gespielt += jetzt.timeIntervalSince(v) }
        letzteTaste = jetzt
        guard folgen, let s = satz, let l = leser else { return }
        l.hoeren(p); erwartungMerken()
        guard let t = l.takt else { return }
        let z = s.zeile(bei: s.score.bars[t][0])
        if z == zeile - 1, t == s.zeilen[z].takte.upperBound { return }       // Wackeln am Zeilenwechsel nicht mitmachen
        if takt != t { takt = t }
        aufschlagen(z)
    }

    /// Zeigt die Seite mit dieser Zeile, in der letzten Zeile oben schon die nächste Seite.
    private func aufschlagen(_ z: Int) {
        zeile = z
        let neu = z / jeSeite, vor = z % jeSeite == jeSeite - 1 && jeSeite > 1 && neu + 1 < seiten
        if neu != seite || vor != vorschau { withAnimation(.easeInOut(duration: 0.25)) { seite = neu; vorschau = vor } }
    }

    func vonVorn() { if satz != nil { springen(zu: 0) } }
    func stoppen() { takt = nil; vorschau = false }
    func zeitAbholen() -> Double { defer { gespielt = 0; letzteTaste = nil }; return gespielt }
}

/// Nur die Noten, Seite für Seite. Blättert auf Wunsch von selbst weiter, wenn die App das Klavier hört.
/// Mit "Start" laufen Band, andere Hand und Metronom im Tempo mit, ab der aufgeschlagenen Seite und ohne Bewertung.
struct Notenblatt: View {
    @ObservedObject var m: SpielModell
    @ObservedObject var b: BlattModell
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var midi: MIDIEingang

    private var score: Score { m.score }
    private var hand: HandWahl { m.hand }
    private var optionen: Satz.Optionen { .init(finger: studio.fingersatz, akkorde: studio.akkorde, namen: studio.notennamen, pedal: studio.pedal) }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                let platz = CGSize(width: g.size.width - 72, height: g.size.height - 28)
                seite(platz)
                    .padding(.horizontal, 36).padding(.vertical, 14)
                    .frame(width: g.size.width, height: g.size.height, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture { ort in if m.phase == .laeuft { m.pause() } else { m.blaettern(ort.x > g.size.width / 2 ? 1 : -1) } }
                    .gesture(DragGesture(minimumDistance: 40).onEnded { d in
                        if abs(d.translation.width) > abs(d.translation.height) { m.blaettern(d.translation.width < 0 ? 1 : -1) }
                    })
                    .onAppear { b.setzen(score, hand, platz, optionen) }
                    .onChange(of: "\(score.fifths)\(score.events.count)\(hand)\(optionen)\(platz)") { b.setzen(score, hand, platz, optionen) }
            }
            .background(Farbe.papier)
            leiste.frame(height: 78).background(Farbe.einband)
        }
        .onChange(of: studio.umblaettern) { _, an in if !an { b.stoppen() } }
        .task(id: m.phase == .laeuft) {
            while m.phase == .laeuft, !Task.isCancelled {
                if studio.umblaettern { b.mitgehen(takt: score.takt(bei: max(m.start ?? 0, Int(m.practice.bild().pos)))) }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func seite(_ platz: CGSize) -> some View {
        let plaetze = b.plaetze, h = platz.height / CGFloat(max(1, b.jeSeite))
        return VStack(spacing: 0) {
            ForEach(plaetze.indices, id: \.self) { k in
                let zeile = plaetze[k]
                Canvas { ctx, size in
                    guard let s = b.satz, let z = zeile else { return }
                    var c = ctx; c.translateBy(x: 0, y: max(0, (size.height - s.zeilenHoehe) / 2))
                    s.zeichnen(zeile: z, c, markiert: studio.umblaettern ? b.takt : nil)
                }
                .id(zeile ?? -1 - k).transition(.opacity)
                .frame(width: platz.width, height: h)
                .overlay(alignment: .bottom) {
                    if b.vorschau && k == b.jeSeite - 2 { Rectangle().fill(Farbe.filz).frame(height: 3).padding(.horizontal, -36) }
                }
            }
        }
        .accessibilityElement().accessibilityLabel("Noten, Seite \(b.seite + 1) von \(b.seiten)")
    }

    private var leiste: some View {
        HStack(spacing: 10) {
            StartKnopf(m: m)
            pfeil("chevron.left", "Vorige Seite", -1, b.seite > 0 || b.vorschau)
            Text("Seite \(b.seite + 1) von \(b.seiten)").font(.ui(18, .medium)).monospacedDigit().foregroundStyle(Farbe.tinte)
            pfeil("chevron.right", "Nächste Seite", 1, b.seite + 1 < b.seiten)
            Spacer()
            if studio.umblaettern && m.phase != .laeuft { Text(quelle).font(.ui(16)).foregroundStyle(Farbe.tinteLeise).lineLimit(1) }
            Toggle("Automatisch umblättern", isOn: $studio.umblaettern).font(.ui(18, .medium)).foregroundStyle(Farbe.tinte).tint(Farbe.tinte)
                .fixedSize().padding(.leading, 14)
        }
        .padding(.horizontal, 20)
    }

    private var quelle: String {
        if let k = midi.geraete.first { return "Hört auf \(k)" }
        return studio.mikrofonAn ? "Hört über das Mikrofon" : "Kein Klavier verbunden"
    }

    private func pfeil(_ bild: String, _ name: String, _ d: Int, _ an: Bool) -> some View {
        Button { m.blaettern(d) } label: { Image(systemName: bild).font(.ui(20, .semibold)).foregroundStyle(Farbe.tinte).frame(width: 52, height: 52) }
            .disabled(!an).opacity(an ? 1 : 0.3).accessibilityLabel(name)
    }
}
