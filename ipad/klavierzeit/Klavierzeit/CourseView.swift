import SwiftUI

/// Alle Lektionen nach Kapiteln, darunter das Notentraining.
struct KursSeite: View {
    @EnvironmentObject var bib: Bibliothek
    var oeffnen: (Lektion) -> Void
    var training: (Auftrag) -> Void
    private let spalten = Array(repeating: GridItem(.flexible(), spacing: 18), count: 5)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                ForEach(bib.kurs) { k in
                    abschnitt(k.titel, k.text, "\(k.lektionen.filter { bib.stand.fertig.contains($0.id) }.count) von \(k.lektionen.count)") {
                        LazyVGrid(columns: spalten, spacing: 18) { ForEach(k.lektionen) { karte($0) } }
                    }
                }
                abschnitt("Noten lesen", "Zwanzig zufällige Noten, jedes Mal neu gemischt.", nil) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18), count: 3), spacing: 18) {
                        ForEach(uebungen, id: \.titel) { uebungskarte($0) }
                    }
                }
            }
            .padding(.horizontal, 32).padding(.top, 8).padding(.bottom, 48)
        }
    }

    private func abschnitt(_ titel: String, _ text: String, _ stand: String?, @ViewBuilder _ inhalt: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(titel).font(.titel(24)).foregroundStyle(Farbe.tinte)
                Text(text).font(.ui(17)).foregroundStyle(Farbe.tinteLeise)
                Spacer()
                if let stand { Text(stand).font(.ui(17)).monospacedDigit().foregroundStyle(Farbe.tinteLeise) }
            }
            inhalt()
        }
    }

    private func karte(_ l: Lektion) -> some View {
        let fertig = bib.stand.fertig.contains(l.id), n = bib.stand.lektionen[l.id] ?? 0, dran = bib.naechste?.id == l.id && !fertig
        return Button { oeffnen(l) } label: {
            Blatt {
                VStack(alignment: .leading, spacing: 6) {
                    if let s = bib.leitstueck(l) { Incipit(score: s).frame(height: 84).clipped() }
                    HStack(alignment: .firstTextBaseline) {
                        Text(l.nummer).font(.ui(16, .medium)).monospacedDigit().foregroundStyle(Farbe.tinteLeise)
                        Text(l.titel).font(.titel(18)).foregroundStyle(Farbe.tinte).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if fertig { Image(systemName: "checkmark").font(.ui(17, .bold)).foregroundStyle(Farbe.richtig).accessibilityLabel("Erledigt") }
                        else if n > 0 { Text("\(n)/\(l.schritte.count)").font(.ui(15)).monospacedDigit().foregroundStyle(Farbe.tinteLeise) }
                    }
                }
                .padding(16)
            }
            .overlay { if dran { RoundedRectangle(cornerRadius: 4).stroke(Farbe.tinte, lineWidth: 3) } }
        }
        .buttonStyle(.plain)
        .accessibilityHint(dran ? "Nächste Lektion" : "")
    }

    // MARK: Notentraining

    private struct Uebung { var titel: String; var text: String; var noten: [Int]; var hand: Hand; var quinten = 0 }
    private let uebungen: [Uebung] = [
        .init(titel: "Rechts, fünf Töne", text: "Von C bis G", noten: [60, 62, 64, 65, 67], hand: .rechts),
        .init(titel: "Rechts, zwei Oktaven", text: "Alle weißen Tasten von C bis C", noten: [60, 62, 64, 65, 67, 69, 71, 72, 74, 76, 77, 79, 81, 83, 84], hand: .rechts),
        .init(titel: "Rechts mit Kreuzen", text: "D-Dur mit Fis und Cis", noten: [62, 64, 66, 67, 69, 71, 73, 74], hand: .rechts, quinten: 2),
        .init(titel: "Links, fünf Töne", text: "Von C bis G im Bassschlüssel", noten: [48, 50, 52, 53, 55], hand: .links),
        .init(titel: "Links, zwei Oktaven", text: "Alle weißen Tasten im Bass", noten: [36, 38, 40, 41, 43, 45, 47, 48, 50, 52, 53, 55, 57, 59, 60], hand: .links),
        .init(titel: "Links mit B", text: "F-Dur mit B statt H", noten: [41, 43, 45, 46, 48, 50, 52, 53], hand: .links, quinten: -1)
    ]

    private func uebungskarte(_ u: Uebung) -> some View {
        Button {
            training(Auftrag(score: .uebung(titel: u.titel, noten: u.noten, hand: u.hand, anzahl: 20, quinten: u.quinten), hand: u.hand == .rechts ? .rechts : .links))
        } label: {
            Blatt {
                HStack(spacing: 18) {
                    KlaviaturBild(hinweise: u.noten.map { .init(p: $0, hand: u.hand) }, namen: .keine).frame(width: 130, height: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(u.titel).font(.titel(18)).foregroundStyle(Farbe.tinte)
                        Text(u.text).font(.ui(15)).foregroundStyle(Farbe.tinteLeise)
                    }
                    Spacer(minLength: 0)
                }.padding(16)
            }
        }.buttonStyle(.plain)
    }
}
