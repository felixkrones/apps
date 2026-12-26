import SwiftUI

/// Startseite: nächster Schritt, Stand, Stücke zum Weiterüben.
struct UebersichtSeite: View {
    @EnvironmentObject var bib: Bibliothek
    var lektion: (Lektion) -> Void
    var stueck: (Score) -> Void
    var wechseln: (Startseite.Reiter) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if let l = bib.naechste { naechsterSchritt(l) }
                stand
                weiterueben
            }
            .padding(.horizontal, 32).padding(.top, 8).padding(.bottom, 32)
        }
    }

    private func naechsterSchritt(_ l: Lektion) -> some View {
        let n = bib.stand.lektionen[l.id] ?? 0, mitten = n > 0 && n < l.schritte.count
        return Button { lektion(l) } label: {
            Blatt {
                HStack(spacing: 28) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Lektion \(l.nummer)").font(.ui(18)).foregroundStyle(Farbe.tinteLeise)
                        Text(l.titel).font(.titel(34, .bold)).foregroundStyle(Farbe.tinte).fixedSize(horizontal: false, vertical: true)
                        Label(mitten ? "Weiter mit Schritt \(n + 1) von \(l.schritte.count)" : "Lektion starten", systemImage: "play.fill")
                            .font(.ui(20, .semibold)).foregroundStyle(.white).padding(.horizontal, 24).frame(height: 58)
                            .background(Farbe.tinte, in: RoundedRectangle(cornerRadius: 12)).padding(.top, 14)
                    }
                    .frame(width: 370, alignment: .leading)
                    if let s = bib.leitstueck(l) { Incipit(score: s).frame(height: 200) }
                }
                .padding(32)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Stand

    private var stand: some View {
        let fertig = bib.stand.fertig.count, stuecke = bib.stuecke, gespielt = stuecke.filter { bib.sterne($0) > 0 }.count, woche = bib.woche, minuten = woche.reduce(0) { $0 + $1.minuten }
        return Blatt {
            HStack(alignment: .top, spacing: 0) {
                Button { wechseln(.kurs) } label: {
                    feld("\(fertig) von \(bib.alleLektionen.count)", "Lektionen geschafft") {
                        HStack(spacing: 10) {
                            ForEach(bib.kurs) { k in
                                HStack(spacing: 3) { ForEach(k.lektionen) { l in balken(bib.stand.fertig.contains(l.id) ? 1 : 0) } }
                            }
                        }
                    }
                }
                Divider()
                Button { wechseln(.stuecke) } label: {
                    feld("\(gespielt) von \(stuecke.count)", "Stücke mit Sternen") { balken(Double(gespielt) / Double(max(1, stuecke.count))) }
                }
                Divider()
                Button { wechseln(.statistik) } label: {
                    feld(StatistikSeite.dauer(minuten), "Diese Woche" + (bib.tageInFolge > 1 ? ", \(bib.tageInFolge) Tage in Folge" : "")) {
                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(woche, id: \.tag) { w in
                                VStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 2).fill(w.minuten > 0 ? Farbe.richtig : Farbe.tinte.opacity(0.14))
                                        .frame(height: 6 + 34 * min(1, Double(w.minuten) / 30))
                                    Text(w.tag).font(.ui(13, w.heute ? .bold : .regular)).foregroundStyle(w.heute ? Farbe.tinte : Farbe.tinteLeise)
                                }
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain).padding(.vertical, 28)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func feld(_ zahl: String, _ text: String, @ViewBuilder _ bild: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(zahl).font(.titel(30)).monospacedDigit().foregroundStyle(Farbe.tinte)
            Text(text).font(.ui(17)).foregroundStyle(Farbe.tinteLeise)
            Spacer(minLength: 12)
            bild()
        }
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .leading).padding(.horizontal, 28).contentShape(Rectangle())
    }

    private func balken(_ anteil: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2).fill(Farbe.tinte.opacity(0.14))
                if anteil > 0 { RoundedRectangle(cornerRadius: 2).fill(Farbe.richtig).frame(width: max(4, g.size.width * anteil)) }
            }
        }
        .frame(height: 6)
    }

    // MARK: Weiterüben

    private var weiterueben: some View {
        let (liste, begonnen) = bib.weiterueben(4)
        return VStack(alignment: .leading, spacing: 14) {
            Text(begonnen ? "Weiterüben" : "Leichte Stücke für den Anfang").font(.titel(24)).foregroundStyle(Farbe.tinte)
            HStack(alignment: .top, spacing: 18) {
                ForEach(liste) { s in
                    Button { stueck(s) } label: {
                        Blatt {
                            VStack(alignment: .leading, spacing: 5) {
                                Incipit(score: s).frame(height: 110).clipped()
                                Text(s.title).font(.titel(19)).foregroundStyle(Farbe.tinte).lineLimit(1).minimumScaleFactor(0.75).frame(height: 24)
                                HStack {
                                    Text(s.composer).font(.ui(15)).foregroundStyle(Farbe.tinteLeise).lineLimit(1).minimumScaleFactor(0.75)
                                    Spacer(minLength: 6)
                                    Sterne(n: bib.sterne(s), groesse: 14)
                                }
                            }
                            .padding(16)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
