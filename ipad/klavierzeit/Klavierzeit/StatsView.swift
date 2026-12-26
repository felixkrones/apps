import SwiftUI
import Charts

/// Wann und wie viel geübt wurde, dazu die meistgespielten Stücke.
struct StatistikSeite: View {
    @EnvironmentObject var bib: Bibliothek
    var stueck: (Score) -> Void
    @State private var auswahl: Date?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                Blatt {
                    HStack(spacing: 0) {
                        zahl(Self.dauer(bib.woche.reduce(0) { $0 + $1.minuten }), "Diese Woche")
                        Divider()
                        zahl(Self.dauer(bib.minutenInsgesamt), "Insgesamt")
                        Divider()
                        zahl("\(bib.tageInFolge)", bib.tageInFolge == 1 ? "Tag in Folge" : "Tage in Folge")
                    }
                    .padding(.vertical, 24)
                }
                .fixedSize(horizontal: false, vertical: true)
                abschnitt("Minuten pro Tag", "Die letzten vier Wochen") { Blatt { diagramm.frame(height: 230).padding(28) } }
                abschnitt("Am meisten gespielt", "") { Blatt { liste.padding(.horizontal, 24).padding(.vertical, 6) } }
            }
            .padding(.horizontal, 32).padding(.top, 8).padding(.bottom, 48)
        }
    }

    static func dauer(_ min: Int) -> String {
        let h = min / 60, m = min % 60
        if h == 0 { return m == 1 ? "1 Minute" : "\(m) Minuten" }
        return "\(h) Std." + (m > 0 ? " \(m) Min." : "")
    }

    private func zahl(_ wert: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(wert).font(.titel(30)).monospacedDigit().foregroundStyle(Farbe.tinte)
            Text(text).font(.ui(17)).foregroundStyle(Farbe.tinteLeise)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 28)
    }

    private func abschnitt(_ titel: String, _ text: String, @ViewBuilder _ inhalt: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(titel).font(.titel(24)).foregroundStyle(Farbe.tinte)
                Text(text).font(.ui(17)).foregroundStyle(Farbe.tinteLeise)
            }
            inhalt()
        }
    }

    /// Ein Balken je Tag. Antippen zeigt Tag und Minuten.
    private var diagramm: some View {
        let tage = bib.verlauf(28), kal = Calendar.current
        let gewaehlt = auswahl.flatMap { a in tage.first { kal.isDate($0.tag, inSameDayAs: a) } }
        return Chart(tage, id: \.tag) { t in
            BarMark(x: .value("Tag", t.tag, unit: .day), y: .value("Minuten", t.minuten), width: .ratio(0.6))
                .foregroundStyle(gewaehlt == nil || gewaehlt?.tag == t.tag ? Farbe.richtig : Farbe.richtig.opacity(0.35)).cornerRadius(4)
                .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    if gewaehlt?.tag == t.tag {
                        Text("\(t.tag.formatted(.dateTime.weekday(.wide).day().month().locale(Locale(identifier: "de")))): \(Self.dauer(t.minuten))").font(.ui(15, .medium)).foregroundStyle(Farbe.tinte).fixedSize()
                    }
                }
        }
        .chartYScale(domain: 0...max(30, tage.map(\.minuten).max()! + 8))
        .chartXSelection(value: $auswahl)
        .chartXAxis {
            AxisMarks(values: .stride(by: .weekOfYear)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Locale(identifier: "de"))).font(.ui(14)).foregroundStyle(Farbe.tinteLeise)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Farbe.tinte.opacity(0.1)); AxisValueLabel().font(.ui(14)).foregroundStyle(Farbe.tinteLeise)
            }
        }
    }

    @ViewBuilder private var liste: some View {
        let oft = bib.meistgespielt(5)
        if oft.isEmpty { Text("Hier stehen deine Stücke, sobald du eines durchgespielt hast.").font(.ui(17)).foregroundStyle(Farbe.tinteLeise).padding(.vertical, 20).frame(maxWidth: .infinity, alignment: .leading) }
        VStack(spacing: 0) {
            ForEach(Array(oft.enumerated()), id: \.element.id) { i, s in
                Button { stueck(s) } label: { zeile(s, linie: i > 0) }.buttonStyle(.plain)
            }
        }
    }

    private func zeile(_ s: Score, linie: Bool) -> some View {
        let st = bib.stand.songs[s.id]!
        return HStack(spacing: 24) {
            Text(s.title).font(.titel(19)).foregroundStyle(Farbe.tinte).lineLimit(1)
            Spacer()
            if let z = st.zuletzt { Text("Zuletzt am \(z.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "de"))))").font(.ui(15)).foregroundStyle(Farbe.tinteLeise) }
            Text("\(st.gespielt) Mal").font(.ui(17, .medium)).monospacedDigit().foregroundStyle(Farbe.tinte).frame(width: 80, alignment: .trailing)
            Sterne(n: st.sterne, groesse: 15)
        }
        .frame(height: 58).contentShape(Rectangle())
        .overlay(alignment: .top) { if linie { Rectangle().fill(Farbe.tinte.opacity(0.12)).frame(height: 1) } }
    }
}
