import SwiftUI

/// Eine Lektion und auf Wunsch gleich die nächste, ohne Umweg über die Startseite.
struct Lektionen: View {
    @EnvironmentObject var studio: Studio
    @State var lektion: Lektion
    let auswahl: Bool                   // aus dem Verzeichnis geöffnet: erst die Schritte zeigen
    var zu: () -> Void
    @State private var ersteLektion = true

    var body: some View {
        LektionsAblauf(lektion: lektion, verzeichnis: auswahl, amAnfang: ersteLektion) { n in
            if let n { ersteLektion = false; withAnimation(.easeInOut(duration: 0.25)) { lektion = n } } else { zu() }
        }
            .id(lektion.id).transition(.opacity).statusBarHidden()
            .onAppear { if studio.sprachbefehle { studio.sprache.start() } }
            .onDisappear { studio.vorleser.stopp(); studio.sprache.setzen([]); studio.sprache.stopp() }
    }
}

/// Führt Schritt für Schritt durch eine Lektion.
struct LektionsAblauf: View {
    @EnvironmentObject var bib: Bibliothek
    @EnvironmentObject var studio: Studio
    let lektion: Lektion
    let verzeichnis: Bool               // Schließen führt zurück zu den Schritten
    let amAnfang: Bool
    var ende: (Lektion?) -> Void
    @State private var i = 0
    @State private var durchgang = 1     // Im Tempo: erst langsamer, dann im vollen Tempo
    @State private var auswahl = false
    @State private var geladen = false

    var body: some View {
        ZStack {
            Farbe.einband.ignoresSafeArea()
            if geladen {
                if auswahl { schrittWahl }
                else if i >= lektion.schritte.count { geschafft }
                else {
                    let s = lektion.schritte[i]
                    Group {
                        if s.art == "info" {
                            erklaerung(s)
                                #if DEBUG
                                .onAppear { if UserDefaults.standard.string(forKey: "bot") != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { weiter() } } }
                                #endif
                        }
                        else if let a = auftrag(s) { Spieler(auftrag: a) { ok in if ok { weiter() } else { schliessen() } } }
                    }.id("\(i) \(durchgang)")
                }
            }
        }
        .onAppear {
            i = bib.naechsterSchritt(lektion); auswahl = verzeichnis && amAnfang
            #if DEBUG
            if let k = UserDefaults.standard.string(forKey: "schritt").flatMap(Int.init) { i = k }
            #endif
            geladen = true
        }
        .onChange(of: "\(geladen) \(i) \(auswahl) \(studio.vorlesen)") { ansagen() }
    }

    private func gehe(zu k: Int) { i = k; durchgang = 1 }

    private func weiter() {
        if i < lektion.schritte.count, durchgang < lektion.durchgaenge(i) { studio.vorleser.stopp(); durchgang += 1; return }
        if i < lektion.schritte.count, lektion.schritte[i].pedal == true, !studio.pedal { studio.pedal = true }
        studio.vorleser.stopp(); bib.schrittFertig(lektion, i)
        // Wer Schritte übersprungen hat, wählt am Ende aus den offenen
        if i + 1 == lektion.schritte.count, !bib.stand.fertig.contains(lektion.id) { auswahl = true } else { gehe(zu: i + 1) }
    }

    private func schliessen() { if verzeichnis { studio.vorleser.stopp(); auswahl = true } else { ende(nil) } }

    /// Liest die Erklärung vor und meldet die sichtbaren Knöpfe für die Sprachsteuerung an. Im Spieler macht das der Spieler.
    private func ansagen() {
        if auswahl {
            studio.sprache.setzen([.init(worte: ["start", "starten", "weiter"]) { starten(bib.naechsterSchritt(lektion)) }])
        } else if i >= lektion.schritte.count {
            let n = folgende
            studio.sprache.setzen((n.map { n in [.haupt("Nächste Lektion") { ende(n) }] } ?? []) + [.init(worte: ["fertig"]) { ende(nil) }])
        } else if lektion.schritte[i].art == "info" {
            let s = lektion.schritte[i]
            if studio.vorlesen { studio.vorleser.lesen(lektion.ansage(i, nil)) }
            studio.sprache.setzen([.haupt("Verstanden") { weiter() }] + (i > 0 ? [.init(worte: ["zurück"]) { gehe(zu: i - 1) }] : []))
        }
    }

    private var folgende: Lektion? {
        let alle = bib.alleLektionen
        return alle.firstIndex { $0.id == lektion.id }.flatMap { $0 + 1 < alle.count ? alle[$0 + 1] : nil }
    }

    private func auftrag(_ s: Schritt) -> Auftrag? {
        let w = durchgang < lektion.durchgaenge(i) ? "Weiter zu Durchgang \(durchgang + 1)" : i + 1 < lektion.schritte.count ? "Weiter" : "Lektion abschließen"
        if s.art == "tasten" {
            return Auftrag(score: .uebung(titel: s.titel, noten: s.noten ?? [60], hand: s.hand == "L" ? .links : .rechts, anzahl: s.anzahl ?? 8),
                           hand: s.hand == "L" ? .links : .rechts, titel: lektion.ueberschrift(i, nil), stelle: stelle, ansage: lektion.ansage(i, nil), weiter: w)
        }
        guard let id = s.song, var score = bib.song(id) else { return nil }
        if let t = s.tipp { score.tip = t }
        let titel = lektion.ueberschrift(i, score, durchgang), ansage = lektion.ansage(i, score, durchgang)
        let tempo = durchgang == 1 ? s.tempo ?? 100 : 100, runden = lektion.durchgaenge(i)
        let hinweis = runden == 1 ? nil : "Durchgang \(durchgang) von \(runden) mit \(tempo) % Tempo" + (durchgang == 1 ? ", danach mit 100 %." : ".")
        var b = s.von.flatMap { v in s.bis.map { v...$0 } }
        if s.nurToene == true { score = score.takte(b ?? 0...(score.bars.count - 1)).nurToene(s.hand == "L" ? .links : .rechts); b = nil }
        return Auftrag(score: score, modus: s.modus == "vorspielen" ? .vorspielen : .ueben, hand: HandWahl(rawValue: s.hand) ?? .beide,
                       tempo: tempo, bereich: b, titel: titel, stelle: stelle, hinweis: hinweis, ansage: ansage, weiter: w, pedal: s.pedal ?? false)
    }

    private var stelle: Stelle { .init(lektion: lektion, nr: i) { studio.vorleser.stopp(); gehe(zu: $0) } }

    // MARK: Schritte wählen

    private func starten(_ k: Int) { gehe(zu: k); auswahl = false }

    private var schrittWahl: some View {
        VStack(spacing: 0) {
            kopf(zu: { ende(nil) }) { Text(lektion.name).font(.titel(22)).foregroundStyle(Farbe.tinte) }
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Button { starten(bib.naechsterSchritt(lektion)) } label: { Label(bib.startText(lektion), systemImage: "play.fill") }.buttonStyle(Hauptknopf())
                    Blatt { SchrittListe(lektion: lektion, waehlen: starten) }
                }
                .padding(.horizontal, 64).padding(.top, 20).padding(.bottom, 48)
            }
        }
    }

    // MARK: Erklärung

    private func kopf(zu: @escaping () -> Void, @ViewBuilder titel: () -> some View) -> some View {
        HStack(spacing: 8) {
            Button(action: zu) { Image(systemName: "xmark").font(.ui(20, .semibold)).foregroundStyle(Farbe.tinte).frame(width: 52, height: 52) }
                .accessibilityLabel("Schließen")
            titel()
            Spacer()
            StimmSchalter(sprache: studio.sprache)
        }.padding(.horizontal, 12).frame(height: 74)
    }

    private func erklaerung(_ s: Schritt) -> some View {
        VStack(spacing: 0) {
            kopf(zu: schliessen) { LektionsTitel(stelle: stelle, zusatz: "Erklärung") }
            Spacer()
            VStack(alignment: .leading, spacing: 20) {
                Text(s.titel).font(.titel(46, .bold)).foregroundStyle(Farbe.tinte)
                Text(ohneWitwe(s.text ?? "")).font(.ui(25)).lineSpacing(7).foregroundStyle(Farbe.tinte)
                HStack(spacing: 14) {
                    if i > 0 { Button("Zurück") { gehe(zu: i - 1) }.buttonStyle(Nebenknopf()) }
                    Button("Verstanden") { weiter() }.buttonStyle(Hauptknopf())
                    if studio.sprachbefehle { Text("Oder sag \"Verstanden\".").font(.ui(18)).foregroundStyle(Farbe.tinteLeise) }
                }.padding(.top, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 64)
            Spacer()
            if let t = s.tasten {
                let h: Hand = s.hand == "L" ? .links : .rechts
                KlaviaturBild(hinweise: t.enumerated().map { k, p in .init(p: p, hand: h, finger: s.finger.flatMap { k < $0.count ? $0[k] : nil }) })
                    .frame(height: 260)
            } else if let id = s.song, let von = s.von, let bis = s.bis, let score = bib.song(id) {
                NotenBild(score: score.takte(von...bis), hand: HandWahl(rawValue: s.hand) ?? .beide).frame(height: 260)
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    /// Kein einzelnes Wort in der letzten Zeile.
    private func ohneWitwe(_ t: String) -> String {
        guard let r = t.range(of: " ", options: .backwards) else { return t }
        return t.replacingCharacters(in: r, with: "\u{a0}")
    }

    private var geschafft: some View {
        let n = folgende
        return VStack(spacing: 18) {
            Image(systemName: "checkmark").font(.system(size: 60, weight: .bold)).foregroundStyle(Farbe.richtig)
            Text("\(lektion.name): Geschafft").font(.titel(44, .bold)).foregroundStyle(Farbe.tinte).multilineTextAlignment(.center)
            if let n { Text("Als Nächstes: \(n.name)").font(.ui(22)).foregroundStyle(Farbe.tinteLeise) }
            HStack(spacing: 14) {
                Button("Fertig") { ende(nil) }.buttonStyle(Nebenknopf())
                if let n { Button("Nächste Lektion") { ende(n) }.buttonStyle(Hauptknopf()) }
            }.padding(.top, 14)
        }.padding(40)
    }
}

/// Wie die Schritte überall heißen: in der Liste, oben im Schritt und beim Vorlesen.
extension Lektion {
    /// Im Tempo gibt es zwei Durchgänge, wenn der Schritt langsamer beginnt.
    func durchgaenge(_ k: Int) -> Int { schritte[k].modus == "vorspielen" && schritte[k].tempo ?? 100 < 100 ? 2 : 1 }

    /// Hand und Takte, zum Beispiel "beide Hände, Takte 1 bis 8".
    private func umfang(_ k: Int, _ stueck: Score?) -> String {
        let s = schritte[k], hand = s.hand == "R" ? "rechte Hand" : s.hand == "L" ? "linke Hand" : "beide Hände"
        if let stueck, let a = s.von, let b = s.bis { return "\(hand), Takte \(stueck.nummer(a)) bis \(stueck.nummer(b))" }
        let inTeilen = schritte.contains { $0.art == "spiel" && $0.song == s.song && $0.von != nil }
        return s.art == "spiel" && inTeilen ? hand + ", ganzes Stück" : hand
    }

    /// Was zu tun ist, zum Beispiel "Üben, beide Hände, Takte 1 bis 8".
    func aufgabe(_ k: Int, _ stueck: Score?) -> String {
        let s = schritte[k]
        if s.art == "info" { return "Erklärung" }
        let art = s.art == "tasten" ? "Tasten finden" : s.modus == "vorspielen" ? Modus.vorspielen.name + (durchgaenge(k) == 2 ? " (\(s.tempo!) %, dann 100 %)" : "") : Modus.ueben.name
        return art + ", " + umfang(k, stueck)
    }

    /// Zum Beispiel "Jingle Bells: Rechte Hand". Heißt die Lektion schon wie ihr einziges Stück, reicht "Rechte Hand".
    /// Bei zwei Durchgängen steht dort "Durchgang 1 von 2".
    func ueberschrift(_ k: Int, _ stueck: Score?, _ durchgang: Int = 1) -> String {
        let s = schritte[k], u = durchgaenge(k) == 2 ? "Durchgang \(durchgang) von 2" : umfang(k, stueck), gross = u.prefix(1).uppercased() + u.dropFirst()
        let einStueck = Set(schritte.filter { $0.art == "spiel" }.map(\.song)).count == 1
        if s.art == "spiel", einStueck, let wort = s.titel.split(separator: " ").first, titel.contains(wort) { return gross }
        return s.titel + ": " + gross
    }

    /// Was die App zu Beginn des Schritts vorliest.
    func ansage(_ k: Int, _ stueck: Score?, _ durchgang: Int = 1) -> String {
        let s = schritte[k]
        if durchgang == 2 { return "Durchgang 2 von 2, jetzt mit 100 % Tempo." }
        if s.art == "info" { return "\(s.titel). \(s.text ?? "")" }
        return "\(s.titel). \(aufgabe(k, stueck)). \(s.nurToene == true ? Score.ohneRhythmus : stueck?.tip ?? "")".trimmingCharacters(in: .whitespaces)
    }
}

/// Wo man in einer Lektion gerade ist, und der Weg zu einem anderen Schritt.
struct Stelle {
    var lektion: Lektion
    var nr: Int
    var springen: (Int) -> Void
}

/// Name der Lektion, darunter der Schritt als Knopf: Antippen zeigt alle Schritte.
struct LektionsTitel: View {
    let stelle: Stelle
    let zusatz: String
    var beimOeffnen: () -> Void = {}
    @State private var offen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(stelle.lektion.name).font(.titel(22)).foregroundStyle(Farbe.tinte).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 10) {
                Button { beimOeffnen(); offen = true } label: {
                    HStack(spacing: 6) {
                        Text("Schritt \(stelle.nr + 1) von \(stelle.lektion.schritte.count)").font(.ui(15, .medium)).monospacedDigit()
                        Image(systemName: "chevron.down").font(.ui(11, .bold))
                    }
                    .foregroundStyle(Farbe.tinte).fixedSize().padding(.horizontal, 10).frame(height: 28)
                    .background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle().inset(by: -8))
                }
                .accessibilityHint("Zeigt alle Schritte")
                .popover(isPresented: $offen, arrowEdge: .top) {
                    SchrittListe(lektion: stelle.lektion, aktuell: stelle.nr) { k in
                        offen = false
                        if k != stelle.nr { stelle.springen(k) }
                    }
                    .frame(width: 440).presentationBackground(Farbe.papier)
                }
                Text(zusatz).font(.ui(15)).foregroundStyle(Farbe.tinteLeise).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }
}

/// Alle Schritte einer Lektion, die erledigten mit Haken. Buch: lesen, Tasten: spielen.
struct SchrittListe: View {
    @EnvironmentObject var bib: Bibliothek
    let lektion: Lektion
    var aktuell: Int? = nil
    var waehlen: (Int) -> Void

    var body: some View {
        let fertig = bib.erledigt(lektion)
        VStack(spacing: 0) {
            ForEach(lektion.schritte.indices, id: \.self) { k in
                Button { waehlen(k) } label: { zeile(k, fertig: fertig.contains(k)) }.buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
    }

    private func zeile(_ k: Int, fertig: Bool) -> some View {
        HStack(spacing: 18) {
            Text("\(k + 1)").font(.ui(17, .medium)).monospacedDigit().foregroundStyle(Farbe.tinteLeise).frame(width: 16, alignment: .leading)
            Image(systemName: lektion.schritte[k].art == "info" ? "book" : "pianokeys").font(.ui(21)).foregroundStyle(Farbe.tinte).frame(width: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(lektion.schritte[k].titel).font(.titel(19)).foregroundStyle(Farbe.tinte)
                Text(lektion.aufgabe(k, lektion.schritte[k].song.flatMap(bib.song))).font(.ui(15)).foregroundStyle(Farbe.tinteLeise)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if fertig { Image(systemName: "checkmark").font(.ui(17, .bold)).foregroundStyle(Farbe.richtig).accessibilityLabel("Erledigt") }
        }
        .frame(height: 62)
        .overlay(alignment: .top) { if k > 0 { Rectangle().fill(Farbe.tinte.opacity(0.12)).frame(height: 1) } }
        .padding(.horizontal, 24).background(k == aktuell ? Farbe.einband.opacity(0.5) : .clear).contentShape(Rectangle())
    }
}
