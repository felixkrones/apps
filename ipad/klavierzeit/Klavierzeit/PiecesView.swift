import SwiftUI

/// Verzeichnis aller Stücke, nach Art gruppiert und nach Stufe sortiert.
struct StueckeSeite: View {
    @EnvironmentObject var bib: Bibliothek
    var oeffnen: (Score) -> Void
    var importieren: (URL) -> Void
    @State private var filter = "Alle"
    @State private var hinzufuegen = false
    @State private var waehlen = false
    @State private var umbenennen: Score?
    @State private var neuerName = ""

    private static let arten = [("Eigene", "Eigene"), ("Pop", "Pop"), ("Ruhig", "Ruhig"), ("Klassik", "Klassik"), ("Lieder", "Lieder"), ("Übung", "Übungen")]
    private var gruppen: [(art: String, name: String, stuecke: [Score])] {
        let nach = Dictionary(grouping: bib.songs, by: \.category)
        return Self.arten.compactMap { a, n in nach[a].map { (a, n, $0.sorted { ($0.level, $0.title) < ($1.level, $1.title) }) } }
    }

    var body: some View {
        let g = gruppen
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Umschalter(wahl: $filter, werte: [("Alle", "Alle")] + g.map { ($0.art, $0.name) })
                Spacer()
                Button { hinzufuegen = true } label: { Label("Hinzufügen", systemImage: "plus") }.buttonStyle(Nebenknopf())
                    .popover(isPresented: $hinzufuegen) { hilfe }
            }
            .padding(.horizontal, 32).padding(.top, 8).padding(.bottom, 16)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(g.filter { filter == "Alle" || $0.art == filter }, id: \.art) { verzeichnis($0.name, $0.stuecke) }
                }
                .padding(.horizontal, 32).padding(.bottom, 48)
            }
        }
        .onChange(of: g.map(\.art)) { _, a in if !a.contains(filter) { filter = "Alle" } }
        .fileImporter(isPresented: $waehlen, allowedContentTypes: NotenImport.typen) { if case .success(let u) = $0 { importieren(u) } }
        .alert("Umbenennen", isPresented: Binding(get: { umbenennen != nil }, set: { if !$0 { umbenennen = nil } })) {
            TextField("Titel", text: $neuerName)
            Button("Abbrechen", role: .cancel) {}
            Button("Speichern") { if let s = umbenennen, !neuerName.isEmpty { bib.umbenennen(s, neuerName) } }
        }
    }

    private func verzeichnis(_ name: String, _ stuecke: [Score]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.titel(24)).foregroundStyle(Farbe.tinte)
                Spacer()
                Text("\(stuecke.filter { bib.sterne($0) > 0 }.count) von \(stuecke.count)").font(.ui(17)).monospacedDigit().foregroundStyle(Farbe.tinteLeise)
            }
            Blatt {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 48), count: 2), spacing: 0) {
                    ForEach(Array(stuecke.enumerated()), id: \.element.id) { i, s in
                        Button { oeffnen(s) } label: { zeile(s, linie: i > 1) }.buttonStyle(.plain)
                            .contextMenu {
                                if s.istEigen {
                                    Button { neuerName = s.title; umbenennen = s } label: { Label("Umbenennen", systemImage: "pencil") }
                                    Button(role: .destructive) { bib.loeschen(s) } label: { Label("Löschen", systemImage: "trash") }
                                }
                            }
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 6)
            }
        }
    }

    private func zeile(_ s: Score, linie: Bool) -> some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 1) {
                Text(s.title).font(.titel(19)).foregroundStyle(Farbe.tinte)
                if !s.composer.isEmpty { Text(s.composer).font(.ui(15)).foregroundStyle(Farbe.tinteLeise) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text("Stufe \(s.level)").font(.ui(15)).monospacedDigit().foregroundStyle(Farbe.tinteLeise)
            Sterne(n: bib.sterne(s), groesse: 15)
        }
        .frame(height: 62).contentShape(Rectangle())
        .overlay(alignment: .top) { if linie { Rectangle().fill(Farbe.tinte.opacity(0.12)).frame(height: 1) } }
    }

    private var hilfe: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Stück hinzufügen").font(.titel(22))
            Text("Die App liest MIDI (.mid) und MusicXML (.musicxml, .mxl), aber kein PDF.")
            Text("MIDI gibt es bei geerdes.media. Dort im Warenkorb GM und SMF-1 wählen. MusicXML gibt es bei musescore.com.")
            Button("Datei wählen") { hinzufuegen = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { waehlen = true } }.buttonStyle(Hauptknopf()).padding(.top, 4)
        }
        .font(.ui(17)).foregroundStyle(Farbe.tinte).padding(24).frame(width: 420)
    }
}
