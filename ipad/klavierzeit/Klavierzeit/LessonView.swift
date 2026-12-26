import SwiftUI

/// Führt Schritt für Schritt durch eine Lektion.
struct LektionsAblauf: View {
    @EnvironmentObject var bib: Bibliothek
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
            geladen = true
        }
    }

    private func weiter() { bib.schrittFertig(lektion, i); i += 1 }

    private func auftrag(_ s: Schritt) -> Auftrag? {
        let w = i + 1 < lektion.schritte.count ? "Weiter" : "Lektion abschließen"
        if s.art == "tasten" {
            return Auftrag(score: .uebung(titel: s.titel, noten: s.noten ?? [60], hand: s.hand == "L" ? .links : .rechts, anzahl: s.anzahl ?? 8),
                           hand: s.hand == "L" ? .links : .rechts, titel: s.titel, weiter: w)
        }
        guard let id = s.song, let score = bib.song(id) else { return nil }
        let b = s.von.flatMap { v in s.bis.map { v...$0 } }
        return Auftrag(score: score, modus: s.modus == "vorspielen" ? .vorspielen : .ueben, hand: HandWahl(rawValue: s.hand) ?? .beide,
                       tempo: s.tempo ?? 100, bereich: b, titel: s.titel, weiter: w)
    }

    private var schrittAnzeige: some View {
        HStack(spacing: 7) {
            ForEach(lektion.schritte.indices, id: \.self) { k in
                RoundedRectangle(cornerRadius: 2).fill(k <= i ? Farbe.tinte : Farbe.tinte.opacity(0.2)).frame(width: 34, height: 6)
            }
        }.accessibilityLabel("Schritt \(i + 1) von \(lektion.schritte.count)")
    }

    private func erklaerung(_ s: Schritt) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { ende(nil) } label: { Image(systemName: "xmark").font(.ui(20, .semibold)).foregroundStyle(Farbe.tinte).frame(width: 52, height: 52) }
                    .accessibilityLabel("Schließen")
                Text(lektion.titel).font(.titel(22)).foregroundStyle(Farbe.tinte)
                Spacer()
                schrittAnzeige.padding(.trailing, 12)
            }.padding(.horizontal, 12).frame(height: 74)
            Spacer()
            VStack(alignment: .leading, spacing: 20) {
                Text(s.titel).font(.titel(46, .bold)).foregroundStyle(Farbe.tinte)
                Text(s.text ?? "").font(.ui(25)).lineSpacing(7).foregroundStyle(Farbe.tinte).frame(maxWidth: 860, alignment: .leading)
                HStack(spacing: 14) {
                    if i > 0 { Button("Zurück") { i -= 1 }.buttonStyle(Nebenknopf()) }
                    Button("Verstanden") { weiter() }.buttonStyle(Hauptknopf())
                }.padding(.top, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 64)
            Spacer()
            if let t = s.tasten {
                let h: Hand = s.hand == "L" ? .links : .rechts
                KlaviaturBild(hinweise: t.enumerated().map { k, p in .init(p: p, hand: h, finger: s.finger.flatMap { k < $0.count ? $0[k] : nil }) })
                    .frame(height: 260)
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private var geschafft: some View {
        let alle = bib.alleLektionen
        let n = alle.firstIndex { $0.id == lektion.id }.flatMap { $0 + 1 < alle.count ? alle[$0 + 1] : nil }
        return VStack(spacing: 18) {
            Image(systemName: "checkmark").font(.system(size: 60, weight: .bold)).foregroundStyle(Farbe.richtig)
            Text("\(lektion.titel): geschafft").font(.titel(44, .bold)).foregroundStyle(Farbe.tinte).multilineTextAlignment(.center)
            if let n { Text("Als Nächstes: \(n.titel)").font(.ui(22)).foregroundStyle(Farbe.tinteLeise) }
            HStack(spacing: 14) {
                Button("Fertig") { ende(nil) }.buttonStyle(Nebenknopf())
                if let n { Button("Nächste Lektion") { ende(n) }.buttonStyle(Hauptknopf()) }
            }.padding(.top, 14)
        }.padding(40)
    }
}
