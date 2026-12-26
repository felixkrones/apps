import SwiftUI

/// Profile anlegen, wechseln, umbenennen, zurücksetzen und löschen.
struct Profile: View {
    @EnvironmentObject var bib: Bibliothek
    var angelegt: () -> Void = {}
    @Environment(\.dismiss) private var zu
    private enum Eingabe: Equatable { case neu, umbenennen(String) }
    private enum Frage: Equatable { case zuruecksetzen(Bibliothek.Profil), loeschen(Bibliothek.Profil) }
    @State private var eingabe: Eingabe?
    @State private var frage: Frage?
    @State private var name = ""
    @State private var einstufen = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(bib.profile) { zeile($0) }
                    Button { name = ""; eingabe = .neu } label: { Label("Profil hinzufügen", systemImage: "plus") }
                } footer: { Text("Jedes Profil hat eigene Lektionen, Sterne und Übungszeit. Stücke und Einstellungen gelten für alle.") }
            }
            .navigationTitle("Profile").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu() } } }
            .navigationDestination(isPresented: $einstufen) { Einstufung { bib.einstufen($0); angelegt(); zu() } }
        }
        .tint(Farbe.tinte)
        .alert(eingabe == .neu ? "Neues Profil" : "Profil umbenennen", isPresented: offen($eingabe), presenting: eingabe) { e in
            TextField("Name", text: $name)
            Button("Abbrechen", role: .cancel) {}
            Button("Speichern") { speichern(e) }
        }
        .alert(titel, isPresented: offen($frage), presenting: frage) { f in
            Button("Abbrechen", role: .cancel) {}
            switch f {
            case .zuruecksetzen(let p): Button("Zurücksetzen", role: .destructive) { bib.profilZuruecksetzen(p.id) }
            case .loeschen(let p): Button("Löschen", role: .destructive) { bib.profilLoeschen(p.id) }
            }
        } message: { _ in Text("Lektionen, Sterne und Übungszeit gehen verloren.") }
    }

    private func zeile(_ p: Bibliothek.Profil) -> some View {
        let f = bib.fortschritt(von: p.id), stuecke = bib.stuecke.filter { (f.songs[$0.id]?.sterne ?? 0) > 0 }.count
        return HStack(spacing: 14) {
            Button { bib.wechseln(zu: p.id) } label: {
                HStack(spacing: 14) {
                    Image(systemName: p.id == bib.aktiv ? "checkmark.circle.fill" : "circle").font(.ui(22)).foregroundStyle(p.id == bib.aktiv ? Farbe.richtig : Farbe.linie)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.ui(19, .medium)).foregroundStyle(Farbe.tinte)
                        Text("\(f.fertig.count) von \(bib.alleLektionen.count) Lektionen, \(stuecke) von \(bib.stuecke.count) Stücken").font(.ui(15)).foregroundStyle(Farbe.tinteLeise)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(p.id == bib.aktiv ? .isSelected : [])
            Menu {
                Button { name = p.name; eingabe = .umbenennen(p.id) } label: { Label("Umbenennen", systemImage: "pencil") }
                Button(role: .destructive) { frage = .zuruecksetzen(p) } label: { Label("Zurücksetzen", systemImage: "arrow.counterclockwise") }
                if bib.profile.count > 1 { Button(role: .destructive) { frage = .loeschen(p) } label: { Label("Löschen", systemImage: "trash") } }
            } label: { Image(systemName: "ellipsis.circle").font(.ui(22)).foregroundStyle(Farbe.tinte).frame(width: 44, height: 44) }
                .accessibilityLabel("\(p.name) bearbeiten")
        }
        .padding(.vertical, 4)
    }

    private var titel: String {
        switch frage {
        case .zuruecksetzen(let p): return "\(p.name) zurücksetzen?"
        case .loeschen(let p): return "\(p.name) löschen?"
        case nil: return ""
        }
    }

    private func speichern(_ e: Eingabe) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        if case .umbenennen(let id) = e { bib.profilUmbenennen(id, n) } else { bib.profilHinzufuegen(n); einstufen = true }
    }

    private func offen<T>(_ b: Binding<T?>) -> Binding<Bool> { Binding(get: { b.wrappedValue != nil }, set: { if !$0 { b.wrappedValue = nil } }) }
}

/// Eine Frage nach dem Können, damit ein neues Profil bei der passenden Lektion beginnt.
struct Einstufung: View {
    var fertig: (Int) -> Void           // Kapitel, 0 = ganz vorn
    static let stufen = [
        "Ich fange ganz neu an",
        "Ich spiele einfache Melodien mit der rechten Hand",
        "Ich spiele leichte Stücke mit beiden Händen",
        "Ich begleite Lieder mit Akkorden",
        "Ich spiele Tonleitern und Stücke mit schwarzen Tasten",
        "Ich benutze dabei auch das Pedal"
    ]

    var body: some View {
        List {
            Section {
                ForEach(Self.stufen.indices, id: \.self) { i in
                    Button { fertig(i) } label: {
                        HStack {
                            Text(Self.stufen[i]).font(.ui(19)).foregroundStyle(Farbe.tinte)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Farbe.linie)
                        }.padding(.vertical, 8)
                    }
                }
            } footer: { Text("Danach richtet sich nur, mit welcher Lektion du beginnst. Alle Lektionen bleiben offen.") }
        }
        .navigationTitle("Was kannst du schon?").navigationBarTitleDisplayMode(.inline).navigationBarBackButtonHidden()
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Überspringen") { fertig(0) } } }
    }
}

/// Beim Start mit mehreren Profilen: Wer sitzt am Klavier?
struct ProfilWahl: View {
    @EnvironmentObject var bib: Bibliothek
    var verwalten: () -> Void
    var gewaehlt: () -> Void

    var body: some View {
        VStack(spacing: 44) {
            Text("Wer spielt?").font(.titel(46, .bold)).foregroundStyle(Farbe.tinte)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(180), spacing: 32), count: min(4, bib.profile.count)), spacing: 32) {
                ForEach(bib.profile) { p in
                    Button { bib.wechseln(zu: p.id); gewaehlt() } label: {
                        VStack(spacing: 14) {
                            Text(p.name.prefix(1).uppercased()).font(.titel(76, .bold)).foregroundStyle(.white)
                                .frame(width: 180, height: 180).background(Farbe.tinte, in: RoundedRectangle(cornerRadius: 16))
                            Text(p.name).font(.ui(22, .medium)).foregroundStyle(Farbe.tinte).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .buttonStyle(.plain).accessibilityLabel(p.name)
                }
            }
            Button(action: verwalten) { Label("Profile verwalten", systemImage: "person.2") }.buttonStyle(Nebenknopf())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Farbe.einband.ignoresSafeArea())
    }
}
