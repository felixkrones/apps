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
    var stelle: Stelle? = nil                 // Lektion und Schritt, dann stehen sie oben
    var hinweis: String? = nil                // steht vor dem Tipp des Stücks
    var ansage: String? = nil                 // wird zu Beginn vorgelesen
    var weiter: String? = nil                 // Beschriftung, wenn es Teil einer Lektion ist
    var pedal: Bool? = nil                    // in Lektionen fest, sonst nach Wunsch
}

@MainActor
final class SpielModell: ObservableObject {
    enum Phase: Equatable { case laden, bereit, laeuft, pause, ergebnis(Ergebnis) }
    @Published var phase: Phase = .laden
    @Published var modus: Modus
    @Published var hand: HandWahl
    @Published var tempo: Int
    @Published var bereich: ClosedRange<Int>? { didSet { if bereich != oldValue { start = nil } } }
    @Published private(set) var start: Int?               // angetippte Note oder aufgeschlagene Seite, ab der gespielt wird (Ticks)
    @Published private(set) var lage = 0                  // zählt hoch, wenn die Noten neu stehen
    @Published var leicht = false
    @Published private(set) var blatt = false            // nur Noten statt Spieler
    let seiten = BlattModell()
    @Published private(set) var practice: Practice
    @Published var guete: [Double]
    let original: Score
    private(set) var score: Score
    private var seit: Date?
    private let pedalFest: Bool?
    private var zu = false
    unowned let studio: Studio
    unowned let bib: Bibliothek

    init(_ a: Auftrag, studio: Studio, bib: Bibliothek) {
        original = a.score; score = a.score
        modus = a.modus; tempo = a.tempo; bereich = a.bereich
        hand = a.score.haende.contains(a.hand) ? a.hand : a.score.haende[0]
        self.studio = studio; self.bib = bib
        let p = Practice(score: a.score)
        guete = p.abschnitte.map { _ in .nan }
        practice = p; blatt = a.noten; pedalFest = a.pedal
    }

    var bereichTicks: (Int, Int) {
        guard let b = bereich else { return (0, score.ende) }
        return (score.bars[b.lowerBound][0], score.bars[b.upperBound][0] + score.bars[b.upperBound][1])
    }

    /// Pedal anzeigen. Bewertet wird es nur mit verbundenem Klavier.
    var pedal: Bool { score.pedal != nil && (pedalFest ?? studio.pedal) }

    func oeffnen() {
        studio.zuhoeren(self, pedal: { [weak self] unten in
            self?.practice.pedal(unten)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { if self?.phase != .laeuft { self?.objectWillChange.send() } }
        }) { [weak self] p, v, schirm in
            guard let self else { return }
            if self.blatt {
                if v > 0 { DispatchQueue.main.async { if self.phase != .laeuft { self.seiten.taste(p, folgen: self.studio.umblaettern) } } }
                return
            }
            self.practice.taste(p, v, echo: schirm, alter: !schirm && self.studio.mikrofonAn ? MikrofonEingang.verzug : 0)
            if v > 0 { DispatchQueue.main.async { self.tasteImStand(p, v) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { if self.phase != .laeuft { self.objectWillChange.send() } }    // gedrückte Taste auch im Stand zeigen
        }
        Klang.shared.vorbereiten(score.style, klang: score.klang) { [weak self] in
            guard let self else { return }
            if self.phase == .laden { self.phase = .bereit }
            #if DEBUG
            self.automat()
            #endif
        }
        einrichten()
    }

    func schliessen() { studio.weghoeren(self); zeitStoppen(); zu = true; practice.pause() }

    /// Wechselt zwischen Spieler und Notenblatt.
    func zeigen(noten: Bool) {
        guard noten != blatt else { return }
        practice.pause(); zeitStoppen()
        blatt = noten; bereich = nil; start = nil
        einrichten()
    }

    /// Im Üben-Modus startet die erste richtige Taste das Stück, die Hände bleiben am Klavier.
    private func tasteImStand(_ p: Int, _ v: Int) {
        guard !blatt, phase == .bereit, modus == .ueben, practice.bild().ziel.contains(where: { $0.p == p }) else { return }
        los(sofort: true); practice.taste(p, v)
    }

    func einrichten() {
        var e = Practice.Einstellung()
        e.modus = blatt ? .vorspielen : modus; e.hand = hand; e.tempo = Double(tempo) / 100
        (e.von, e.bis) = bereichTicks
        if let start { e.von = start }
        e.pedal = pedal && !blatt && !studio.midi.geraete.isEmpty
        e.hilfeNach = studio.hilfeNach; e.metronom = studio.metronom
        let lautsprecher = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
        e.begleitung = studio.begleitung && !(studio.mikrofonAn && lautsprecher)
        e.andereHand = studio.andereHand && !(studio.mikrofonAn && lautsprecher)
        practice.einstellen(e)
        practice.beiEnde = { [weak self] erg in self?.fertig(erg) }
        studio.mikro.erwartung = blatt ? { [weak seiten] in seiten?.erwartung() ?? ([], 0) } : { [weak practice] in practice?.erwartung() ?? ([], 0) }
        zeitStoppen()
        if phase != .laden { phase = .bereit }
        lage += 1
    }

    /// Stellt das Stück auf die Note, die der Stelle am nächsten liegt.
    func springen(zu t: Int) {
        let einsaetze = Set(score.events.filter { hand.enthaelt($0.h) && $0.n.contains { !$0.haelt } }.map(\.t))
        guard let ziel = einsaetze.min(by: { abs($0 - t) < abs($1 - t) }) else { return }
        let (von, bis) = bereichTicks
        if ziel < von || ziel >= bis { bereich = nil }
        start = ziel > einsaetze.filter { $0 >= bereichTicks.0 }.min()! ? ziel : nil
        einrichten()
    }

    func vonVorn() { start = nil; if blatt { seiten.vonVorn() }; einrichten() }

    /// Wer im Notenblatt von Hand blättert, hält das Stück an. "Start" beginnt dann auf der neuen Seite.
    func blaettern(_ d: Int) {
        if phase == .laeuft || phase == .pause { einrichten() }
        seiten.blaettern(d)
    }

    func fassung(_ l: Bool) {
        practice.pause()
        leicht = l; score = l ? original.leicht() : original; start = nil
        if !score.haende.contains(hand) { hand = score.haende[0] }
        practice = Practice(score: score)
        einrichten()
    }

    /// Geht erst los, wenn der Ton ohne Mikrofon läuft, damit kein Vorzähler fehlt. Mit der ersten Taste sofort, damit sie zählt.
    func los(sofort: Bool = false) {
        if blatt && phase == .bereit { start = seiten.anfang; einrichten() }
        studio.sprache.stumm(); studio.vorleser.stopp(); phase = .laeuft; seit = Date()
        if sofort { practice.start() } else { Klang.shared.bereit { [weak self] in if let self, self.phase == .laeuft, !self.zu { self.practice.start() } } }
    }
    func pause() { practice.pause(); zeitStoppen(); phase = .pause; lage += 1 }
    /// Beim Üben geht es erst mit der ersten Taste oder "Start" wieder los, im festen Tempo gleich mit dem Vorzähler.
    func nochmal() { einrichten(); if modus != .ueben { los() } }

    private func zeitStoppen() {
        if let s = seit { bib.geuebt(Date().timeIntervalSince(s)); seit = nil }
        let s = seiten.zeitAbholen(); if s > 0 { bib.geuebt(s) }
    }

    private func fertig(_ e: Ergebnis) {
        zeitStoppen()
        if blatt { vonVorn(); return }        // im Notenblatt wird nicht bewertet
        if modus == .anhoeren { einrichten(); return }
        for (i, g) in e.abschnitte.enumerated() where !g.isNaN && i < guete.count { guete[i] = g }
        bib.eintragen(original.id, e, ganz: bereich == nil && start == nil && (hand == .rechts || hand == (original.haende.count > 1 ? .beide : original.haende[0])))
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
        los()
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
            let schmal = g.size.width < 1150          // Hochformat: Kopfzeile in zwei Reihen
            let klavierH = min(250, g.size.height * 0.25), kopfH: CGFloat = schmal ? 128 : 74
            let blattH = g.size.height - kopfH - 78 - klavierH
            VStack(spacing: 0) {
                kopfzeile(schmal).frame(height: kopfH).background(Farbe.einband)
                if m.blatt { Notenblatt(m: m, b: m.seiten) } else { spielflaeche(blattH, klavierH) }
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
        .onChange(of: midi.geraete) { studio.mikrofonPruefen(); if m.phase == .bereit { m.einrichten() } }
        .onChange(of: studio.mikrofonAn) { if m.phase == .bereit { m.einrichten() } }
        .onChange(of: szene) { _, p in if p != .active && m.phase == .laeuft { m.pause() } }
        .onChange(of: studio.pedal) { m.einrichten() }
        .onChange(of: m.phase, initial: true) { ansagen() }
        .onChange(of: studio.vorlesen) { _, an in if an, m.phase == .bereit, let t = auftrag.ansage { studio.vorleser.lesen(t) } }
        #if DEBUG
        .onChange(of: m.phase) { _, p in
            if case .ergebnis = p, auftrag.weiter != nil, UserDefaults.standard.string(forKey: "bot") != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { beiEnde(true) }
            }
        }
        #endif
    }

    @ViewBuilder private func spielflaeche(_ blattH: CGFloat, _ klavierH: CGFloat) -> some View {
        Notenband(m: m, satz: satz, oben: hinweisH)
        .frame(height: blattH)
        .overlay(alignment: .topLeading) { hinweis.allowsHitTesting(false) }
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

    private var schluessel: String { "\(m.hand)\(m.leicht)\(studio.fingersatz)\(studio.akkorde)\(studio.notennamen)\(m.pedal)" }
    private func setzen(_ h: CGFloat) {
        satz = Satz.passend(score: m.score, wahl: m.hand, hoehe: h - hinweisH, optionen: .init(finger: studio.fingersatz, akkorde: studio.akkorde, namen: studio.notennamen, pedal: m.pedal))
    }

    private func hinweise(_ b: Momentbild) -> [TastenHinweis] {
        guard b.hilfe || m.phase == .bereit || m.phase == .laden else { return [] }
        return b.ziel.map { .init(p: $0.p, hand: $0.h, finger: $0.finger) }
    }

    @ViewBuilder private var hinweis: some View {
        if m.phase == .bereit || m.phase == .laden {
            VStack(alignment: .leading, spacing: 4) {
                Text(m.modus.erklaerung + (m.modus == .ueben ? " Los geht es mit der ersten Taste." : "")).font(.ui(18, .medium)).foregroundStyle(Farbe.tinte)
                if !zusatz.isEmpty { Text(zusatz).font(.ui(17)).foregroundStyle(Farbe.tinteLeise).lineLimit(1).minimumScaleFactor(0.75) }
            }
            .padding(.horizontal, 24).padding(.top, 13)
        }
    }

    /// Tipp zum Stück, dazu was gerade am Klavier zu beachten ist.
    private var zusatz: String {
        var t = [auftrag.hinweis ?? "", m.score.tip].filter { !$0.isEmpty }
        if let k = m.score.klang, !midi.geraete.isEmpty, m.modus != .anhoeren { t.append("Passender Klang am Klavier: \(k).") }
        if m.pedal && midi.geraete.isEmpty, m.modus != .anhoeren { t.append("Das Pedal erkennt die App erst, wenn das Klavier verbunden ist.") }
        return t.joined(separator: " ")
    }

    // MARK: Stimme

    /// In Lektionen: liest Aufgabe und Ergebnis vor und meldet die sichtbaren Knöpfe für die Sprachsteuerung an.
    private func ansagen() {
        guard let weiter = auftrag.weiter else { return }
        func lesen(_ t: String) { if studio.vorlesen { studio.vorleser.lesen(t) } }
        switch m.phase {
        case .laden: lesen(auftrag.ansage ?? "")
        case .bereit: studio.sprache.setzen([.init(worte: ["start", "starten", "los"]) { m.los() }])
        case .laeuft: studio.sprache.stumm()
        case .pause: studio.sprache.setzen([.init(worte: ["weiter", "start"]) { m.los() }, .init(worte: ["von vorn", "von vorne"]) { m.vonVorn() }])
        case .ergebnis(let e):
            lesen(e.ueberschrift)
            studio.sprache.setzen([.haupt(weiter) { beiEnde(true) }, .init(worte: ["nochmal", "noch einmal", "noch mal"]) { m.nochmal() }]
                + (uebenswert.map { s in [.init(worte: ["üben", "takte"]) { m.modus = .ueben; m.bereich = s }] } ?? []), nach: 0.5)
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

    @ViewBuilder private func kopfzeile(_ schmal: Bool) -> some View {
        if schmal {
            VStack(spacing: 6) {
                HStack(spacing: 16) { titel; Spacer(minLength: 12); werkzeuge }
                HStack(spacing: 16) { umschalter }
            }
            .padding(.horizontal, 12)
        } else {
            HStack(spacing: 16) { titel; Spacer(minLength: 12); umschalter; werkzeuge }.padding(.horizontal, 12)
        }
    }

    @ViewBuilder private var titel: some View {
        Button { beiEnde(false) } label: {
            Image(systemName: "xmark").font(.ui(20, .semibold)).foregroundStyle(Farbe.tinte).frame(width: 52, height: 52)
        }.accessibilityLabel("Schließen")
        if let s = auftrag.stelle {
            LektionsTitel(stelle: .init(lektion: s.lektion, nr: s.nr) { m.schliessen(); s.springen($0) }, zusatz: auftrag.titel ?? m.score.title) { if m.phase == .laeuft { m.pause() } }
        } else {
            VStack(alignment: .leading, spacing: 1) {
                Text(m.score.title).font(.titel(22)).foregroundStyle(Farbe.tinte).lineLimit(1).minimumScaleFactor(0.7)
                if !m.score.composer.isEmpty { Text(m.score.composer).font(.ui(15)).foregroundStyle(Farbe.tinteLeise).lineLimit(1).minimumScaleFactor(0.8) }
            }
        }
    }

    @ViewBuilder private var umschalter: some View {
        if m.original.istImport { Umschalter(wahl: Binding(get: { m.leicht }, set: { m.fassung($0) }), werte: [(false, "Original"), (true, "Leicht")]) }
        if m.score.haende.count > 1 { Umschalter(wahl: $m.hand, werte: m.score.haende.map { ($0, $0.name) }) }
        Umschalter(wahl: ansicht, werte: Modus.allCases.map { ($0, $0.name) } + (auftrag.weiter == nil ? [(nil, "Noten")] : []))
    }

    @ViewBuilder private var werkzeuge: some View {
        Menu {
            Picker("Tempo", selection: $m.tempo) { ForEach([50, 60, 70, 80, 90, 100, 110], id: \.self) { Text("\($0) %").tag($0) } }
        } label: {
            Label("\(m.tempo) %", systemImage: "metronome").font(.ui(17, .medium)).monospacedDigit().foregroundStyle(Farbe.tinte).lineLimit(1).fixedSize()
                .padding(.horizontal, 14).frame(height: 46).background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
        }.accessibilityLabel("Tempo \(m.tempo) Prozent")
        Button { optionen = true } label: {
            Image(systemName: "slider.horizontal.3").font(.ui(20, .medium)).foregroundStyle(Farbe.tinte).frame(width: 52, height: 52)
        }.accessibilityLabel("Anzeige und Ton")
        .popover(isPresented: $optionen) { SpielOptionen(pedal: m.score.pedal != nil && auftrag.pedal == nil).padding(22).frame(width: 400) }
        if auftrag.weiter != nil { StimmSchalter(sprache: studio.sprache) }
    }

    // MARK: Steuerleiste

    private var steuerleiste: some View {
        HStack(spacing: 14) {
            StartKnopf(m: m)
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
                    Text(e.ueberschrift).font(.titel(38)).foregroundStyle(Farbe.tinte)
                    Text(zahlen(e)).font(.ui(20)).foregroundStyle(Farbe.tinteLeise).multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        if let s = uebenswert {
                            Button("Takte \(m.score.nummer(s.lowerBound)) bis \(m.score.nummer(s.upperBound)) üben") { m.modus = .ueben; m.bereich = s }
                                .buttonStyle(Nebenknopf())
                        }
                        Button("Nochmal") { m.nochmal() }.buttonStyle(Nebenknopf())
                        if let w = auftrag.weiter { Button(w) { beiEnde(true) }.buttonStyle(Hauptknopf()) }
                        else if m.modus == .ueben { Button("Jetzt im Tempo") { m.bereich = nil; m.modus = .vorspielen }.buttonStyle(Hauptknopf()) }
                        else { Button("Fertig") { beiEnde(true) }.buttonStyle(Hauptknopf()) }
                    }
                    .padding(.top, 12)
                }
            }
            .transition(.opacity)
        }
    }

    private var uebenswert: ClosedRange<Int>? { m.schwaechster.flatMap { $0 == m.bereich ? nil : $0 } }

    private func zahlen(_ e: Ergebnis) -> String {
        var t = "\(e.richtig) von \(e.gesamt) Tönen getroffen"
        if e.unzeitig > 0 { t += ", \(e.unzeitig) zu früh oder zu spät" }
        if e.falsch > 0 { t += ", \(e.falsch) \(e.falsch == 1 ? "falsche Taste" : "falsche Tasten")" }
        if e.mitHilfe > 0 { t += ", \(e.mitHilfe) mit Hilfe" }
        t += "."
        if e.pedalGesamt > 0 { t += "\nPedal: \(e.pedalRichtig) von \(e.pedalGesamt) Mal zur richtigen Zeit getreten." }
        if e.modus == .vorspielen && e.richtig > 4 {
            let v = Int(e.versatzMs.rounded())
            t += abs(v) < 40 ? (e.unzeitig == 0 ? "\nDein Timing passt genau." : "") : v > 0 ? "\nDu bist im Schnitt etwas spät dran (\(v) ms)." : "\nDu bist im Schnitt etwas zu früh (\(-v) ms)."
        }
        return t
    }
}

/// Start, Pause, Weiter und Von vorn, im Spieler wie im Notenblatt.
struct StartKnopf: View {
    @ObservedObject var m: SpielModell
    var body: some View {
        Button { m.phase == .laeuft ? m.pause() : m.los() } label: {
            Label(m.phase == .laeuft ? "Pause" : m.phase == .pause ? "Weiter" : "Start", systemImage: m.phase == .laeuft ? "pause.fill" : "play.fill")
                .frame(width: 108)
        }
        .buttonStyle(Hauptknopf()).disabled(m.phase == .laden)
        Button { m.vonVorn() } label: { Image(systemName: "backward.end.fill").font(.ui(20)).foregroundStyle(Farbe.tinte).frame(width: 48, height: 58) }
            .accessibilityLabel("Von vorn").opacity(m.phase == .bereit && m.start == nil ? 0.35 : 1)
    }
}

/// Das laufende Notenband. Steht das Stück, lässt es sich mit dem Finger verschieben, und ein Tipp auf eine Note springt dorthin.
private struct Notenband: View {
    @ObservedObject var m: SpielModell
    let satz: Satz?
    let oben: CGFloat                               // Platz für die Hinweise über den Noten
    @State private var rolle = ScrollPosition()
    @State private var gezogen: Double?             // vom Finger verschobene Stelle in Ticks, nil = dort, wo gespielt wird
    @State private var finger = false

    var body: some View {
        GeometryReader { g in
            if let s = satz {
                let strich = max(s.kopfBreite + 5 * s.sp, g.size.width * 0.27), ppt = s.ppq / CGFloat(Q)
                let vorlauf = CGFloat(2 * m.score.taktLaenge) * ppt          // der Vorzähler beginnt vor dem ersten Takt
                ZStack(alignment: .topLeading) {
                    TimelineView(.animation(paused: m.phase != .laeuft)) { _ in
                        let b = m.practice.bild()
                        ZStack(alignment: .topLeading) {
                            Canvas { ctx, size in zeichnen(ctx, size, s, strich, b) }
                            if let n = b.vorzaehler, n > 0, m.phase == .laeuft {
                                Text("\(n)").font(.titel(150, .bold)).foregroundStyle(Farbe.tinte.opacity(0.85))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            if b.pedalFehlt, m.phase == .laeuft, let y = s.pedalY {
                                Text(b.pedal ? "Pedal wechseln" : "Pedal treten").font(.ui(18, .semibold)).foregroundStyle(.white)
                                    .padding(.horizontal, 14).frame(height: 38).background(Farbe.hilfe, in: Capsule())
                                    .position(x: strich - 95, y: oben + y - 0.4 * s.sp)
                            }
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        Color.clear.frame(width: vorlauf + s.x(Double(m.score.ende)) + g.size.width, height: g.size.height)
                            .contentShape(Rectangle())
                            .onTapGesture { ort in
                                let stelle = Double((ort.x - strich - vorlauf) / ppt), sicht = gezogen ?? m.practice.bild().pos
                                if strich + CGFloat(stelle - sicht) * ppt > s.kopfBreite { m.springen(zu: Int(stelle)) }
                            }
                    }
                    .scrollPosition($rolle)
                    .onScrollPhaseChange { _, p in finger = p == .tracking || p == .interacting || p == .decelerating }
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in if finger { gezogen = Double((x - vorlauf) / ppt) } }
                    .allowsHitTesting(m.phase != .laeuft)
                }
                .contentShape(Rectangle())
                .onTapGesture { if m.phase == .laeuft { m.pause() } }
                .onChange(of: "\(m.lage) \(s.ppq)", initial: true) { gezogen = nil; rolle.scrollTo(x: vorlauf + CGFloat(m.practice.bild().pos) * ppt) }
                .onChange(of: m.phase) { if m.phase == .laeuft { gezogen = nil } }
            }
        }
        .accessibilityElement().accessibilityLabel("Noten")
    }

    private func zeichnen(_ ctx: GraphicsContext, _ size: CGSize, _ s: Satz, _ strich: CGFloat, _ b: Momentbild) {
        var ctx = ctx
        // Spielstrich, er bleibt beim Verschieben an seiner Note
        let pos = gezogen ?? b.pos, sx = strich + CGFloat(b.pos - pos) * s.ppq / CGFloat(Q)
        ctx.fill(Path(CGRect(x: sx - 1.1 * s.sp, y: oben, width: 2.2 * s.sp, height: size.height - oben)), with: .color(Farbe.rechts.opacity(b.wartet ? 0.16 : 0.08)))
        ctx.translateBy(x: 0, y: oben)
        let (von, bis) = m.bereichTicks
        s.zeichnen(ctx, breite: size.width, strichX: strich, pos: pos, stand: b.stand, fehler: b.fehler, bereich: m.bereich == nil ? nil : von...bis)
        if let y = s.pedalY, b.pedal {
            ctx.fill(Path(ellipseIn: CGRect(x: strich - 0.45 * s.sp, y: y - 0.45 * s.sp, width: 0.9 * s.sp, height: 0.9 * s.sp)), with: .color(Farbe.rechts))
        }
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
    var pedal = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tasten zeigen").font(.ui(17, .semibold))
            Picker("Tasten zeigen", selection: $studio.hilfe) {
                Text("Immer").tag(0); Text("Nach 3 Sekunden").tag(1); Text("Nie").tag(2)
            }.pickerStyle(.segmented)
            Text("Namen auf den Tasten").font(.ui(17, .semibold))
            Picker("Namen auf den Tasten", selection: $studio.tastennamen) {
                ForEach(Tastennamen.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Toggle("Notennamen in den Noten", isOn: $studio.notennamen)
            Toggle("Fingersatz", isOn: $studio.fingersatz)
            Toggle("Akkordsymbole", isOn: $studio.akkorde)
            if pedal { Toggle("Pedal", isOn: $studio.pedal) }
            Divider()
            Toggle("Begleitband", isOn: $studio.begleitung)
            regler("Lautstärke der Band", $studio.bandLaut, an: studio.begleitung)
            Toggle("Andere Hand mitspielen lassen", isOn: $studio.andereHand)
            regler("Lautstärke der anderen Hand", $studio.andereHandLaut, an: studio.andereHand)
            Toggle("Metronom", isOn: $studio.metronom)
        }
        .font(.ui(17)).tint(Farbe.tinte)
    }

    private func regler(_ name: String, _ wert: Binding<Double>, an: Bool) -> some View {
        HStack(spacing: 14) {
            Text(name).fixedSize()
            Slider(value: wert, in: 0...1).accessibilityLabel(name)
        }
        .disabled(!an).opacity(an ? 1 : 0.4)
    }
}
