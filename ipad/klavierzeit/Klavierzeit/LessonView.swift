import SwiftUI

/// Eine Lektion und auf Wunsch gleich die nächste, ohne Umweg über die Startseite.
struct Lektionen: View {
    @EnvironmentObject var studio: Studio
    @State var lektion: Lektion
    var zu: () -> Void

    var body: some View {
        LektionsAblauf(lektion: lektion) { n in if let n { withAnimation(.easeInOut(duration: 0.25)) { lektion = n } } else { zu() } }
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
    var ende: (Lektion?) -> Void
    @State private var i = 0
    @State private var geladen = false

    var body: some View {
        ZStack {
            Farbe.einband.ignoresSafeArea()
            if geladen {
                if i >= lektion.schritte.count { geschafft }
                else {
                    let s = lektion.schritte[i]
                    Group {
                        if s.art == "info" {
                            erklaerung(s)
                                #if DEBUG
                                .onAppear { if UserDefaults.standard.string(forKey: "bot") != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { weiter() } } }
                                #endif
                        }
                        else if let a = auftrag(s) { Spieler(auftrag: a) { ok in if ok { weiter() } else { ende(nil) } } }
                    }.id(i)
                }
            }
        }
        .onAppear {
            let n = bib.stand.lektionen[lektion.id] ?? 0
            i = n >= lektion.schritte.count ? 0 : n
            #if DEBUG
            if let k = UserDefaults.standard.string(forKey: "schritt").flatMap(Int.init) { i = k }
            #endif
            geladen = true
        }
        .onChange(of: "\(geladen) \(i) \(studio.vorlesen)") { ansagen() }
    }

    private func weiter() {
        if i < lektion.schritte.count, lektion.schritte[i].pedal == true, !studio.pedal { studio.pedal = true }
        studio.vorleser.stopp(); bib.schrittFertig(lektion, i); i += 1
    }

    /// Liest die Erklärung vor und meldet die sichtbaren Knöpfe für die Sprachsteuerung an. Im Spieler macht das der Spieler.
    private func ansagen() {
        if i >= lektion.schritte.count {
            let n = folgende
            studio.sprache.setzen((n.map { n in [.haupt("Nächste Lektion") { ende(n) }] } ?? []) + [.init(worte: ["fertig"]) { ende(nil) }])
        } else if lektion.schritte[i].art == "info" {
            let s = lektion.schritte[i]
            if studio.vorlesen { studio.vorleser.lesen("\(s.titel). \(s.text ?? "")") }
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
                           hand: s.hand == "L" ? .links : .rechts, titel: s.titel, lektion: lektion.name, schritt: schritt, weiter: w)
        }
        guard let id = s.song, var score = bib.song(id) else { return nil }
        var b = s.von.flatMap { v in s.bis.map { v...$0 } }
        if s.nurToene == true { score = score.takte(b ?? 0...(score.bars.count - 1)).nurToene(s.hand == "L" ? .links : .rechts); b = nil }
        return Auftrag(score: score, modus: s.modus == "vorspielen" ? .vorspielen : .ueben, hand: HandWahl(rawValue: s.hand) ?? .beide,
                       tempo: s.tempo ?? 100, bereich: b, titel: s.titel, lektion: lektion.name, schritt: schritt, weiter: w, pedal: s.pedal ?? false)
    }

    private var schritt: String { "Schritt \(i + 1) von \(lektion.schritte.count)" }

    private var schrittAnzeige: some View {
        HStack(spacing: 7) {
            ForEach(lektion.schritte.indices, id: \.self) { k in
                RoundedRectangle(cornerRadius: 2).fill(k <= i ? Farbe.tinte : Farbe.tinte.opacity(0.2)).frame(width: 34, height: 6)
            }
        }.accessibilityLabel(schritt)
    }

    private func erklaerung(_ s: Schritt) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { ende(nil) } label: { Image(systemName: "xmark").font(.ui(20, .semibold)).foregroundStyle(Farbe.tinte).frame(width: 52, height: 52) }
                    .accessibilityLabel("Schließen")
                Text(lektion.name).font(.titel(22)).foregroundStyle(Farbe.tinte)
                Spacer()
                schrittAnzeige.padding(.trailing, 12)
                StimmSchalter(sprache: studio.sprache)
            }.padding(.horizontal, 12).frame(height: 74)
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
