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
                    }.id(i)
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

    private func weiter() {
        if i < lektion.schritte.count, lektion.schritte[i].pedal == true, !studio.pedal { studio.pedal = true }
        studio.vorleser.stopp(); bib.schrittFertig(lektion, i)
        // Wer Schritte übersprungen hat, wählt am Ende aus den offenen
        if i + 1 == lektion.schritte.count, !bib.stand.fertig.contains(lektion.id) { auswahl = true } else { i += 1 }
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
            if studio.vorlesen { studio.vorleser.lesen(s.ansage(nil)) }
            studio.sprache.setzen([.haupt("Verstanden") { weiter() }] + (i > 0 ? [.init(worte: ["zurück"]) { i -= 1 }] : []))
        }
    }

    private var folgende: Lektion? {
        let alle = bib.alleLektionen
        return alle.firstIndex { $0.id == lektion.id }.flatMap { $0 + 1 < alle.count ? alle[$0 + 1] : nil }
    }

    private func auftrag(_ s: Schritt) -> Auftrag? {
        let w = i + 1 < lektion.schritte.count ? "Weiter" : "Lektion abschließen"
        if s.art == "tasten" {
            return Auftrag(score: .uebung(titel: s.titel, noten: s.noten ?? [60], hand: s.hand == "L" ? .links : .rechts, anzahl: s.anzahl ?? 8),
                           hand: s.hand == "L" ? .links : .rechts, titel: s.titel, lektion: lektion.name, schritt: schritt, ansage: s.ansage(nil), weiter: w)
        }
        guard let id = s.song, var score = bib.song(id) else { return nil }
        var b = s.von.flatMap { v in s.bis.map { v...$0 } }
        if s.nurToene == true { score = score.takte(b ?? 0...(score.bars.count - 1)).nurToene(s.hand == "L" ? .links : .rechts); b = nil }
        return Auftrag(score: score, modus: s.modus == "vorspielen" ? .vorspielen : .ueben, hand: HandWahl(rawValue: s.hand) ?? .beide,
                       tempo: s.tempo ?? 100, bereich: b, titel: s.titel, lektion: lektion.name, schritt: schritt, ansage: s.ansage(score), weiter: w, pedal: s.pedal ?? false)
    }

    private var schritt: String { "Schritt \(i + 1) von \(lektion.schritte.count)" }

    private var schrittAnzeige: some View {
        HStack(spacing: 7) {
            ForEach(lektion.schritte.indices, id: \.self) { k in
                RoundedRectangle(cornerRadius: 2).fill(k <= i ? Farbe.tinte : Farbe.tinte.opacity(0.2)).frame(width: 34, height: 6)
            }
        }.accessibilityLabel(schritt)
    }

    // MARK: Schritte wählen

    private func starten(_ k: Int) { i = k; auswahl = false }

    private var schrittWahl: some View {
        let fertig = bib.erledigt(lektion)
        return VStack(spacing: 0) {
            kopf(zu: { ende(nil) }) { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Button { starten(bib.naechsterSchritt(lektion)) } label: { Label(bib.startText(lektion), systemImage: "play.fill") }.buttonStyle(Hauptknopf())
                    Blatt {
                        VStack(spacing: 0) {
                            ForEach(lektion.schritte.indices, id: \.self) { k in
                                Button { starten(k) } label: { zeile(k, fertig: fertig.contains(k)) }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 24).padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 64).padding(.top, 20).padding(.bottom, 48)
            }
        }
    }

    private func zeile(_ k: Int, fertig: Bool) -> some View {
        HStack(spacing: 18) {
            Text("\(k + 1)").font(.ui(17, .medium)).monospacedDigit().foregroundStyle(Farbe.tinteLeise).frame(width: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(lektion.schritte[k].titel).font(.titel(19)).foregroundStyle(Farbe.tinte)
                Text(beschreibung(lektion.schritte[k])).font(.ui(15)).foregroundStyle(Farbe.tinteLeise)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if fertig { Image(systemName: "checkmark").font(.ui(17, .bold)).foregroundStyle(Farbe.richtig).accessibilityLabel("Erledigt") }
        }
        .frame(height: 62).contentShape(Rectangle())
        .overlay(alignment: .top) { if k > 0 { Rectangle().fill(Farbe.tinte.opacity(0.12)).frame(height: 1) } }
    }

    /// Was in dem Schritt zu tun ist, zum Beispiel "Üben, beide Hände, Takte 1 bis 8".
    private func beschreibung(_ s: Schritt) -> String {
        if s.art == "info" { return "Erklärung" }
        if s.art == "tasten" { return "Tasten finden" }
        var t = [(s.modus == "vorspielen" ? Modus.vorspielen : .ueben).name]
        if let song = s.song.flatMap(bib.song) {
            if song.haende.count > 1 { t.append(s.hand == "R" ? "rechte Hand" : s.hand == "L" ? "linke Hand" : "beide Hände") }
            if let a = s.von, let b = s.bis, !s.titel.contains("Takte") { t.append("Takte \(song.nummer(a)) bis \(song.nummer(b))") }
        }
        if let p = s.tempo, p != 100 { t.append("\(p) % Tempo") }
        return t.joined(separator: ", ")
    }

    // MARK: Erklärung

    private func kopf(zu: @escaping () -> Void, @ViewBuilder _ mitte: () -> some View) -> some View {
        HStack(spacing: 8) {
            Button(action: zu) { Image(systemName: "xmark").font(.ui(20, .semibold)).foregroundStyle(Farbe.tinte).frame(width: 52, height: 52) }
                .accessibilityLabel("Schließen")
            Text(lektion.name).font(.titel(22)).foregroundStyle(Farbe.tinte)
            Spacer()
            mitte()
            StimmSchalter(sprache: studio.sprache)
        }.padding(.horizontal, 12).frame(height: 74)
    }

    private func erklaerung(_ s: Schritt) -> some View {
        VStack(spacing: 0) {
            kopf(zu: schliessen) { schrittAnzeige.padding(.trailing, 12) }
            Spacer()
            VStack(alignment: .leading, spacing: 20) {
                Text(s.titel).font(.titel(46, .bold)).foregroundStyle(Farbe.tinte)
                Text(ohneWitwe(s.text ?? "")).font(.ui(25)).lineSpacing(7).foregroundStyle(Farbe.tinte)
                HStack(spacing: 14) {
                    if i > 0 { Button("Zurück") { i -= 1 }.buttonStyle(Nebenknopf()) }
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
