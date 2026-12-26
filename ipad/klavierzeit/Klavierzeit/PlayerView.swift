import SwiftUI
import AVFoundation

struct Auftrag {
    var score: Score
    var modus: Modus = .ueben
    var hand: HandWahl = .beide
    var noten = false                         // gleich das Notenblatt zeigen
    var tempo = 100
    var bereich: ClosedRange<Int>? = nil      // Takte
    var titel: String? = nil
    var weiter: String? = nil                 // Beschriftung, wenn es Teil einer Lektion ist
}

@MainActor
final class SpielModell: ObservableObject {
    enum Phase: Equatable { case laden, bereit, laeuft, pause, ergebnis(Ergebnis) }
    @Published var phase: Phase = .laden
    @Published var modus: Modus
    @Published var hand: HandWahl
    @Published var tempo: Int
    @Published var bereich: ClosedRange<Int>?
    @Published var leicht = false
    @Published private(set) var blatt = false            // nur Noten statt Spieler
    let seiten = BlattModell()
    @Published private(set) var practice: Practice
    @Published var guete: [Double]
    let original: Score
    private(set) var score: Score
    private var seit: Date?
    unowned let studio: Studio
    unowned let bib: Bibliothek

    init(_ a: Auftrag, studio: Studio, bib: Bibliothek) {
        original = a.score; score = a.score
        modus = a.modus; tempo = a.tempo; bereich = a.bereich
        hand = a.score.haende.contains(a.hand) ? a.hand : a.score.haende[0]
        self.studio = studio; self.bib = bib
        let p = Practice(score: a.score)
        guete = p.abschnitte.map { _ in .nan }
        practice = p; blatt = a.noten
    }

    var bereichTicks: (Int, Int) {
        guard let b = bereich else { return (0, score.ende) }
        return (score.bars[b.lowerBound][0], score.bars[b.upperBound][0] + score.bars[b.upperBound][1])
    }

    func oeffnen() {
        studio.zuhoeren(self) { [weak self] p, v, schirm in
            guard let self else { return }
            if self.blatt {
                if v > 0 { DispatchQueue.main.async { self.seiten.taste(p, folgen: self.studio.umblaettern) } }
                return
            }
            self.practice.taste(p, v, echo: schirm, alter: !schirm && self.studio.mikrofonAn ? MikrofonEingang.verzug : 0)
            if v > 0 { DispatchQueue.main.async { self.tasteImStand(p, v) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { if self.phase != .laeuft { self.objectWillChange.send() } }    // gedrückte Taste auch im Stand zeigen
        }
        Klang.shared.vorbereiten(score.style) { [weak self] in
            guard let self else { return }
            if self.phase == .laden { self.phase = .bereit }
            #if DEBUG
            self.automat()
            #endif
        }
        einrichten()
    }

    func schliessen() { studio.weghoeren(self); zeitStoppen(); practice.pause() }

    /// Wechselt zwischen Spieler und Notenblatt.
    func zeigen(noten: Bool) {
        guard noten != blatt else { return }
        practice.pause(); zeitStoppen()
        blatt = noten; bereich = nil
        einrichten()
    }

    /// Im Üben-Modus startet die erste richtige Taste das Stück, die Hände bleiben am Klavier.
    private func tasteImStand(_ p: Int, _ v: Int) {
        guard phase == .bereit, modus == .ueben, practice.bild().ziel.contains(where: { $0.p == p }) else { return }
        start(); practice.taste(p, v)
    }

    func einrichten() {
        var e = Practice.Einstellung()
        e.modus = modus; e.hand = hand; e.tempo = Double(tempo) / 100
        (e.von, e.bis) = bereichTicks
        e.hilfeNach = studio.hilfeNach; e.metronom = studio.metronom
        let lautsprecher = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
        e.begleitung = studio.begleitung && !(studio.mikrofonAn && lautsprecher)
        e.andereHand = studio.andereHand && !(studio.mikrofonAn && lautsprecher)
        practice.einstellen(e)
        practice.beiEnde = { [weak self] erg in self?.fertig(erg) }
        studio.mikro.erwartung = blatt ? { [weak seiten] in seiten?.erwartung() ?? ([], 0) } : { [weak practice] in practice?.erwartung() ?? ([], 0) }
        zeitStoppen()
        if phase != .laden { phase = .bereit }
    }

    func fassung(_ l: Bool) {
        practice.pause()
        leicht = l; score = l ? original.leicht() : original
        if !score.haende.contains(hand) { hand = score.haende[0] }
        practice = Practice(score: score)
        einrichten()
    }

    func start() { phase = .laeuft; seit = Date(); practice.start() }
    func pause() { practice.pause(); zeitStoppen(); phase = .pause }
    func nochmal() { einrichten(); start() }

    private func zeitStoppen() {
        if let s = seit { bib.geuebt(Date().timeIntervalSince(s)); seit = nil }
        let s = seiten.zeitAbholen(); if s > 0 { bib.geuebt(s) }
    }

    private func fertig(_ e: Ergebnis) {
        zeitStoppen()
        if modus == .anhoeren { einrichten(); return }
        for (i, g) in e.abschnitte.enumerated() where !g.isNaN && i < guete.count { guete[i] = g }
        bib.eintragen(original.id, e, ganz: bereich == nil && hand == (original.haende.count > 1 ? .beide : original.haende[0]) || bereich == nil && hand == .rechts)
        phase = .ergebnis(e)
    }

    #if DEBUG
    /// Spielt im Simulator von selbst ("-bot 0" fehlerfrei, "-bot 20" mit 20 % falschen Tasten).
    private func automat() {
        guard let b = UserDefaults.standard.string(forKey: "bot").flatMap(Int.init) else { return }
        if blatt {
            let bis = UserDefaults.standard.string(forKey: "botBis").flatMap(Int.init) ?? .max
            let toene = score.angeschlagen(hand).filter { score.takt(bei: $0.t) <= bis }
            for (i, n) in toene.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(i) * 0.02) { self.studio.beiTaste?(Int.random(in: 0..<100) < b ? n.p + 1 : n.p, 80, false) }
            }
            return
        }
        start()
        var gespielt = Set<Int>()
        Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.phase == .laeuft else { t.invalidate(); return }
                let m = self.practice.bild()
                for n in m.ziel where !gespielt.contains(n.id) && (m.wartet || self.modus == .vorspielen && m.pos >= Double(n.t)) {
                    gespielt.insert(n.id)
                    let p = Int.random(in: 0..<100) < b ? n.p + 1 : n.p
                    self.studio.beiTaste?(p, 80, false)
                    if p != n.p && self.modus == .ueben { gespielt.remove(n.id) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.studio.beiTaste?(p, 0, false) }
                }
            }
        }
    }
    #endif

    /// Der Abschnitt mit den meisten Fehlern, wenn er sich lohnt.
    var schwaechster: ClosedRange<Int>? {
        let k = guete.enumerated().filter { !$0.element.isNaN && $0.element < 0.85 }.min { $0.element < $1.element }
        guard let i = k?.offset, practice.abschnitte.count > 1 else { return nil }
        return practice.abschnitte[i]
    }
}

struct Spieler: View {
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var bib: Bibliothek
    let auftrag: Auftrag
    var beiEnde: (Bool) -> Void           // true = geschafft, weiter
    @State private var modell: SpielModell?

    var body: some View {
        ZStack {
            Farbe.papier.ignoresSafeArea()
            if let m = modell { SpielerInhalt(m: m, auftrag: auftrag, beiEnde: { m.schliessen(); beiEnde($0) }) }
        }
        .onAppear {
            guard modell == nil else { return }
            studio.mikrofonPruefen()
            let m = SpielModell(auftrag, studio: studio, bib: bib)
            modell = m; m.oeffnen()
        }
        .onDisappear { modell?.schliessen() }
        .statusBarHidden()
    }
}

private struct SpielerInhalt: View {
    @ObservedObject var m: SpielModell
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var midi: MIDIEingang
    @Environment(\.scenePhase) private var szene
    let auftrag: Auftrag
    var beiEnde: (Bool) -> Void
    @State private var satz: Satz?
    @State private var satzKey = ""
    @State private var optionen = false
    private let hinweisH: CGFloat = 66          // Zeile über den Noten, bleibt beim Spielen frei

    private var tastatur: Tastatur {
        Tastatur(umfang: m.score.tonumfang(m.hand))
    }

    var body: some View {
        GeometryReader { g in
            let klavierH = min(250, g.size.height * 0.25)
            let blattH = g.size.height - 74 - 78 - klavierH
            VStack(spacing: 0) {
                kopfzeile.frame(height: 74).background(Farbe.einband)
                if m.blatt { Notenblatt(b: m.seiten, score: m.score, hand: m.hand) } else { spielflaeche(blattH, klavierH) }
            }
        }
        .ignoresSafeArea(edges: .bottom)
        .onChange(of: m.modus) { m.einrichten() }
        .onChange(of: m.hand) { m.einrichten() }
        .onChange(of: m.bereich) { m.einrichten() }
        .onChange(of: studio.hilfe) { m.einrichten() }
        .onChange(of: studio.andereHand) { m.einrichten() }
        .onChange(of: m.tempo) { m.practice.tempo(Double(m.tempo) / 100) }
        .onChange(of: studio.metronom) { m.practice.metronom(studio.metronom) }
        .onChange(of: studio.begleitung) { m.practice.begleitung(studio.begleitung) }
        .onChange(of: midi.geraete) { studio.mikrofonPruefen() }
        .onChange(of: studio.mikrofonAn) { if m.phase == .bereit { m.einrichten() } }
        .onChange(of: szene) { _, p in if p != .active && m.phase == .laeuft { m.pause() } }
        #if DEBUG
        .onChange(of: m.phase) { _, p in
            if case .ergebnis = p, auftrag.weiter != nil, UserDefaults.standard.string(forKey: "bot") != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { beiEnde(true) }
            }
        }
        #endif
    }

    @ViewBuilder private func spielflaeche(_ blattH: CGFloat, _ klavierH: CGFloat) -> some View {
        TimelineView(.animation(paused: m.phase != .laeuft)) { _ in
            let b = m.practice.bild()
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in blatt(ctx, size, b) }
                if let n = b.vorzaehler, n > 0, m.phase == .laeuft {
                    Text("\(n)").font(.titel(150, .bold)).foregroundStyle(Farbe.tinte.opacity(0.85))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(height: blattH)
        .contentShape(Rectangle())
        .onTapGesture { if m.phase == .laeuft { m.pause() } }
        .overlay(alignment: .topLeading) { hinweis }
        .overlay { ergebnis }
        .onAppear { setzen(blattH) }
        .onChange(of: schluessel) { setzen(blattH) }
        .onChange(of: blattH) { setzen(blattH) }
        steuerleiste.frame(height: 78).background(Farbe.einband)
        TimelineView(.animation(paused: m.phase != .laeuft)) { _ in
            let b = m.practice.bild()
            Canvas { ctx, size in
                klaviaturZeichnen(ctx, size, tastatur, hinweise: hinweise(b), gedrueckt: b.gedrueckt, namen: studio.tastennamen)
            }
        }
        .overlay { TastenBeruehrung(tastatur: tastatur) { p, v in studio.beiTaste?(p, v, true) } }
        .frame(height: klavierH)
    }

    // MARK: Notenblatt

    private var schluessel: String { "\(m.hand)\(m.leicht)\(studio.fingersatz)\(studio.akkorde)\(studio.notennamen)" }
    private func setzen(_ h: CGFloat) {
        satz = Satz.passend(score: m.score, wahl: m.hand, hoehe: h - hinweisH, optionen: .init(finger: studio.fingersatz, akkorde: studio.akkorde, namen: studio.notennamen))
    }

    private func blatt(_ ctx: GraphicsContext, _ size: CGSize, _ b: Momentbild) {
        guard let s = satz else { return }
        let strich = max(s.kopfBreite + 5 * s.sp, size.width * 0.27)
        var ctx = ctx
        // Spielstrich
        ctx.fill(Path(CGRect(x: strich - 1.1 * s.sp, y: hinweisH, width: 2.2 * s.sp, height: size.height - hinweisH)), with: .color(Farbe.rechts.opacity(b.wartet ? 0.16 : 0.08)))
        ctx.translateBy(x: 0, y: hinweisH)
        let (von, bis) = m.bereichTicks
        s.zeichnen(ctx, breite: size.width, strichX: strich, pos: b.pos, stand: b.stand, fehler: b.fehler, bereich: m.bereich == nil ? nil : von...bis)
    }

    private func hinweise(_ b: Momentbild) -> [TastenHinweis] {
        guard b.hilfe || m.phase == .bereit || m.phase == .laden else { return [] }
        return b.ziel.map { .init(p: $0.p, hand: $0.h, finger: $0.finger) }
    }

    @ViewBuilder private var hinweis: some View {
        if m.phase == .bereit || m.phase == .laden {
            VStack(alignment: .leading, spacing: 4) {
                Text(m.modus.erklaerung + (m.modus == .ueben ? " Los geht es mit der ersten Taste." : "")).font(.ui(18, .medium)).foregroundStyle(Farbe.tinte)
                if !m.score.tip.isEmpty { Text(m.score.tip).font(.ui(17)).foregroundStyle(Farbe.tinteLeise).lineLimit(1).minimumScaleFactor(0.75) }
            }
            .padding(.horizontal, 24).padding(.top, 13)
        }
    }

    // MARK: Kopfzeile

    /// Anhören, Üben, Vorspielen oder (nil) nur die Noten.
    private var ansicht: Binding<Modus?> {
        Binding(get: { m.blatt ? nil : m.modus }, set: { w in
            if let w { m.modus = w }
            m.zeigen(noten: w == nil)
        })
    }

    private var kopfzeile: some View {
        HStack(spacing: 16) {
            Button { beiEnde(false) } label: {
                Image(systemName: "xmark").font(.ui(20, .semibold)).foregroundStyle(Farbe.tinte).frame(width: 52, height: 52)
            }.accessibilityLabel("Schließen")
            VStack(alignment: .leading, spacing: 1) {
                Text(auftrag.titel ?? m.score.title).font(.titel(22)).foregroundStyle(Farbe.tinte).lineLimit(1).minimumScaleFactor(0.7)
                if !m.score.composer.isEmpty { Text(m.score.composer).font(.ui(15)).foregroundStyle(Farbe.tinteLeise).lineLimit(1) }
            }
            Spacer(minLength: 12)
            if m.original.istImport { Umschalter(wahl: Binding(get: { m.leicht }, set: { m.fassung($0) }), werte: [(false, "Original"), (true, "Leicht")]) }
            if m.score.haende.count > 1 { Umschalter(wahl: $m.hand, werte: m.score.haende.map { ($0, $0.name) }) }
            Umschalter(wahl: ansicht, werte: Modus.allCases.map { ($0, $0.name) } + (auftrag.weiter == nil ? [(nil, "Noten")] : []))
            if !m.blatt {
                Menu {
                    Picker("Tempo", selection: $m.tempo) { ForEach([50, 60, 70, 80, 90, 100, 110], id: \.self) { Text("\($0) %").tag($0) } }
                } label: {
                    Label("\(m.tempo) %", systemImage: "metronome").font(.ui(17, .medium)).monospacedDigit().foregroundStyle(Farbe.tinte).lineLimit(1).fixedSize()
                        .padding(.horizontal, 14).frame(height: 46).background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
                }.accessibilityLabel("Tempo \(m.tempo) Prozent")
            }
            Button { optionen = true } label: {
                Image(systemName: "slider.horizontal.3").font(.ui(20, .medium)).foregroundStyle(Farbe.tinte).frame(width: 52, height: 52)
            }.accessibilityLabel("Anzeige und Ton")
            .popover(isPresented: $optionen) { SpielOptionen(nurNoten: m.blatt).padding(22).frame(width: 400) }
        }
        .padding(.horizontal, 12)
    }

    // MARK: Steuerleiste

    private var steuerleiste: some View {
        HStack(spacing: 14) {
            Button { m.phase == .laeuft ? m.pause() : m.start() } label: {
                Label(m.phase == .laeuft ? "Pause" : m.phase == .pause ? "Weiter" : "Start", systemImage: m.phase == .laeuft ? "pause.fill" : "play.fill")
                    .frame(width: 108)
            }
            .buttonStyle(Hauptknopf()).disabled(m.phase == .laden)
            Button { m.einrichten() } label: { Image(systemName: "backward.end.fill").font(.ui(20)).foregroundStyle(Farbe.tinte).frame(width: 48, height: 58) }
                .accessibilityLabel("Von vorn").opacity(m.phase == .bereit ? 0.35 : 1)
            if m.practice.abschnitte.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        abschnitt("Ganzes Stück", nil, .nan)
                        ForEach(Array(m.practice.abschnitte.enumerated()), id: \.offset) { i, r in
                            abschnitt("\(m.score.nummer(r.lowerBound))-\(m.score.nummer(r.upperBound))", r, m.guete[i])
                        }
                    }
                }
            } else { Spacer() }
            KlavierUebersicht(tasten: ausschnitt).frame(width: 250, height: 34)
                .overlay(alignment: .top) { Text("So liegt es auf deinem Klavier").font(.ui(12)).foregroundStyle(Farbe.tinteLeise).offset(y: -17) }
                .padding(.top, 14)
        }
        .padding(.horizontal, 20)
    }

    private var ausschnitt: [TastenHinweis] {
        let (von, bis) = m.bereichTicks
        return Hand.allCases.filter { m.hand.enthaelt($0) && m.score.hat($0) }.flatMap { h -> [TastenHinweis] in
            let r = m.score.tonumfang(h == .rechts ? .rechts : .links, von: von, bis: bis)
            return r.map { TastenHinweis(p: $0, hand: h, finger: nil) }
        }
    }

    private func abschnitt(_ name: String, _ r: ClosedRange<Int>?, _ g: Double) -> some View {
        let an = m.bereich == r
        return Button { m.bereich = r } label: {
            Text(name).font(.ui(16, an ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(an ? .white : Farbe.tinte)
                .padding(.horizontal, 14).frame(height: 48)
                .background(an ? Farbe.tinte : .white.opacity(0.7))
                .overlay(alignment: .bottom) {
                    if !g.isNaN { Rectangle().fill(g >= 0.9 ? Farbe.richtig : g >= 0.65 ? Farbe.hilfe : Farbe.falsch).frame(height: 5) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: Ergebnis

    @ViewBuilder private var ergebnis: some View {
        if case .ergebnis(let e) = m.phase {
            ZStack {
                Farbe.einband.opacity(0.92)
                VStack(spacing: 14) {
                    if e.modus == .vorspielen { Sterne(n: e.sterne, groesse: 54).padding(.bottom, 4) }
                    Text(ueberschrift(e)).font(.titel(38)).foregroundStyle(Farbe.tinte)
                    Text(zahlen(e)).font(.ui(20)).foregroundStyle(Farbe.tinteLeise).multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        if let s = m.schwaechster, m.bereich != s {
                            Button("Takte \(m.score.nummer(s.lowerBound)) bis \(m.score.nummer(s.upperBound)) üben") { m.modus = .ueben; m.bereich = s }
                                .buttonStyle(Nebenknopf())
                        }
                        Button("Nochmal") { m.nochmal() }.buttonStyle(Nebenknopf())
                        if let w = auftrag.weiter { Button(w) { beiEnde(true) }.buttonStyle(Hauptknopf()) }
                        else if m.modus == .ueben { Button("Jetzt vorspielen") { m.bereich = nil; m.modus = .vorspielen }.buttonStyle(Hauptknopf()) }
                        else { Button("Fertig") { beiEnde(true) }.buttonStyle(Hauptknopf()) }
                    }
                    .padding(.top, 12)
                }
            }
            .transition(.opacity)
        }
    }

    private func ueberschrift(_ e: Ergebnis) -> String {
        if e.modus == .ueben { return e.falsch == 0 && e.mitHilfe == 0 ? "Fehlerfrei durchgespielt" : "Durchgespielt" }
        return ["Noch etwas üben", "Das sitzt schon halb", "Richtig gut", "Ausgezeichnet"][e.sterne]
    }

    private func zahlen(_ e: Ergebnis) -> String {
        var t = "\(e.richtig) von \(e.gesamt) Tönen getroffen"
        if e.falsch > 0 { t += ", \(e.falsch) \(e.falsch == 1 ? "falsche Taste" : "falsche Tasten")" }
        if e.mitHilfe > 0 { t += ", \(e.mitHilfe) mit Hilfe" }
        t += "."
        if e.modus == .vorspielen && e.richtig > 4 {
            let v = Int(e.versatzMs.rounded())
            t += abs(v) < 40 ? "\nDein Timing passt genau." : v > 0 ? "\nDu bist im Schnitt etwas spät dran (\(v) ms)." : "\nDu bist im Schnitt etwas zu früh (\(-v) ms)."
        }
        return t
    }
}

/// Auswahl aus wenigen Möglichkeiten mit großen Flächen.
struct Umschalter<T: Hashable>: View {
    @Binding var wahl: T
    var werte: [(T, String)]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(werte, id: \.0) { w, name in
                Button { wahl = w } label: {
                    Text(name).font(.ui(17, wahl == w ? .semibold : .regular)).foregroundStyle(wahl == w ? .white : Farbe.tinte).lineLimit(1).fixedSize()
                        .padding(.horizontal, 14).frame(height: 46).background(wahl == w ? Farbe.tinte : .clear)
                }
                .accessibilityAddTraits(wahl == w ? .isSelected : [])
            }
        }
        .background(.white.opacity(0.75)).clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct SpielOptionen: View {
    @EnvironmentObject var studio: Studio
    var nurNoten = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !nurNoten {
                Text("Tasten zeigen").font(.ui(17, .semibold))
                Picker("Tasten zeigen", selection: $studio.hilfe) {
                    Text("Immer").tag(0); Text("Nach 3 Sekunden").tag(1); Text("Nie").tag(2)
                }.pickerStyle(.segmented)
                Text("Namen auf den Tasten").font(.ui(17, .semibold))
                Picker("Namen auf den Tasten", selection: $studio.tastennamen) {
                    ForEach(Tastennamen.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            }
            Toggle("Notennamen in den Noten", isOn: $studio.notennamen)
            Toggle("Fingersatz", isOn: $studio.fingersatz)
            Toggle("Akkordsymbole", isOn: $studio.akkorde)
            if !nurNoten {
                Divider()
                Toggle("Begleitband", isOn: $studio.begleitung)
                Toggle("Andere Hand mitspielen lassen", isOn: $studio.andereHand)
                Toggle("Metronom", isOn: $studio.metronom)
                HStack { Image(systemName: "speaker.fill"); Slider(value: $studio.bandLaut, in: 0...1); Image(systemName: "speaker.wave.3.fill") }
                    .foregroundStyle(Farbe.tinteLeise).accessibilityLabel("Lautstärke der Begleitung")
            }
        }
        .font(.ui(17)).tint(Farbe.tinte)
    }
}
