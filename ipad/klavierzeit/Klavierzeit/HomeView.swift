import SwiftUI

struct Startseite: View {
    enum Reiter: String, CaseIterable { case uebersicht = "Übersicht", kurs = "Lektionen", stuecke = "Stücke", statistik = "Statistik" }
    enum Offen: Identifiable {
        case lektion(Lektion, auswahl: Bool), stueck(Auftrag)
        var id: String { switch self { case .lektion(let l, _): return "l" + l.id; case .stueck(let a): return "s" + a.score.id } }
    }
    @EnvironmentObject var bib: Bibliothek
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var midi: MIDIEingang
    @State private var reiter: Reiter = .uebersicht
    @State private var offen: Offen?
    @State private var einstellungen = false
    @State private var profile = false
    @State private var fehler: String?
    @State private var band: BandDatei?
    @State private var werSpielt = false

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) { kopf(mitName: true); kopf(mitName: false) }
            switch reiter {
            case .uebersicht: UebersichtSeite(lektion: { offen = .lektion($0, auswahl: false) }, stueck: spielen, wechseln: { reiter = $0 })
            case .kurs: KursSeite(oeffnen: { offen = .lektion($0, auswahl: true) }, training: { offen = .stueck($0) })
            case .stuecke: StueckeSeite(oeffnen: spielen, importieren: importieren)
            case .statistik: StatistikSeite(stueck: spielen)
            }
        }
        .background(Farbe.einband.ignoresSafeArea())
        .overlay { if werSpielt && bib.profile.count > 1 { ProfilWahl(verwalten: { profile = true }) { withAnimation(.easeOut(duration: 0.2)) { werSpielt = false } } } }
        .fullScreenCover(item: $offen) { o in
            switch o {
            case .lektion(let l, let auswahl): Lektionen(lektion: l, auswahl: auswahl) { offen = nil }
            case .stueck(let a): Spieler(auftrag: a) { _ in offen = nil }
            }
        }
        .sheet(isPresented: $einstellungen) { Einstellungen().presentationSizing(.page) }
        .sheet(isPresented: $profile) { Profile(angelegt: { werSpielt = false }).presentationSizing(.page) }
        .sheet(item: $band) { b in StimmenWahl(datei: b) { i in band = nil; uebernehmen(b.daten, b.name, i) }.presentationSizing(.page) }
        .alert("Import nicht möglich", isPresented: Binding(get: { fehler != nil }, set: { if !$0 { fehler = nil } })) { Button("OK") {} } message: { Text(fehler ?? "") }
        .onOpenURL { importieren($0) }
        .onAppear { werSpielt = bib.profile.count > 1; startwunsch() }
    }

    /// Im Hochformat reicht der Platz nicht für den Namen der App.
    private func kopf(mitName: Bool) -> some View {
        HStack(spacing: 14) {
            if mitName { Text("Klavierzeit").font(.titel(32, .bold)).foregroundStyle(Farbe.tinte).fixedSize().padding(.trailing, 14) }
            HStack(spacing: 4) {
                ForEach(Reiter.allCases, id: \.self) { r in
                    Button { reiter = r } label: {
                        Text(r.rawValue).font(.ui(20, reiter == r ? .semibold : .regular)).foregroundStyle(Farbe.tinte).fixedSize()
                            .padding(.horizontal, 16).frame(height: 52)
                            .overlay(alignment: .bottom) { if reiter == r { Rectangle().fill(Farbe.filz).frame(height: 3).padding(.horizontal, 16) } }
                    }
                    .accessibilityAddTraits(reiter == r ? .isSelected : [])
                }
            }
            Spacer()
            Menu {
                Picker("Profil", selection: Binding(get: { bib.aktiv }, set: { bib.wechseln(zu: $0) })) { ForEach(bib.profile) { Text($0.name).tag($0.id) } }
                Button { profile = true } label: { Label("Profile verwalten", systemImage: "person.2") }
            } label: {
                Label(bib.profil.name, systemImage: "person.crop.circle").font(.ui(17, .medium)).lineLimit(1)
                    .foregroundStyle(Farbe.tinte).padding(.horizontal, 16).frame(height: 48)
                    .background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel("Profil \(bib.profil.name)")
            Button { einstellungen = true } label: {
                HStack(spacing: 9) {
                    Circle().fill(midi.geraete.isEmpty ? Farbe.hilfe : Farbe.richtig).frame(width: 11, height: 11)
                    Text(midi.geraete.first ?? "Klavier verbinden").font(.ui(17, .medium)).lineLimit(1)
                    Image(systemName: "gearshape").font(.ui(18))
                }
                .foregroundStyle(Farbe.tinte).padding(.horizontal, 16).frame(height: 48)
                .background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel(midi.geraete.isEmpty ? "Klavier verbinden und Einstellungen" : "Verbunden mit \(midi.geraete[0]), Einstellungen")
        }
        .padding(.horizontal, 32).padding(.vertical, 14)
    }

    private func spielen(_ s: Score) {
        offen = .stueck(Auftrag(score: s, hand: s.level == 1 && s.hat(.rechts) ? .rechts : .beide))
    }

    private func importieren(_ u: URL) {
        do {
            let (d, name) = try Bibliothek.daten(u)
            if d.starts(with: Array("MThd".utf8)) {
                let x = try MIDIDatei.lesen(d)
                if MIDIDatei.istBand(x) { band = BandDatei(daten: d, name: name, spuren: x.spuren, empfohlen: MIDIDatei.melodie(x)); return }
            }
            uebernehmen(d, name, nil)
        } catch { fehler = error.localizedDescription }
    }

    private func uebernehmen(_ d: Data, _ name: String, _ melodie: Int?) {
        do {
            let s = try bib.importieren(d, name: name, melodie: melodie); reiter = .stuecke
            DispatchQueue.main.asyncAfter(deadline: .now() + (melodie == nil ? 0 : 0.6)) { offen = .stueck(Auftrag(score: s, hand: .rechts)) }
        } catch { fehler = error.localizedDescription }
    }

    /// Startargumente für automatische Tests im Simulator, z. B. "-zeige song:ode".
    private func startwunsch() {
        #if DEBUG
        guard let w = UserDefaults.standard.string(forKey: "zeige") else { return }
        let t = w.split(separator: ":").map(String.init)
        switch t[0] {
        case "kurs": reiter = .kurs
        case "stuecke": reiter = .stuecke
        case "statistik": reiter = .statistik
        case "einstellungen": einstellungen = true
        case "profile": profile = true
        case "import": importieren(URL(fileURLWithPath: t[1]))
        case "lektion", "auswahl": offen = bib.alleLektionen.first { $0.id == t[1] }.map { .lektion($0, auswahl: t[0] == "auswahl") }
        case "song":
            if let s = bib.song(t[1]) {
                offen = .stueck(Auftrag(score: s, modus: t.count > 2 ? Modus(rawValue: t[2]) ?? .ueben : .ueben, hand: t.count > 3 ? HandWahl(rawValue: t[3])! : .beide, noten: t.count > 2 && t[2] == "noten"))
            }
        default: break
        }
        #endif
    }
}

struct BandDatei: Identifiable { let id = UUID(); var daten: Data; var name: String; var spuren: [MIDIDatei.Spur]; var empfohlen: Int }

/// Bei einer MIDI-Datei mit ganzer Band: Welche Stimme spielt die rechte Hand?
struct StimmenWahl: View {
    let datei: BandDatei
    var waehlen: (Int) -> Void
    @Environment(\.dismiss) private var zu
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(datei.spuren.indices.sorted { ($0 == datei.empfohlen ? 0 : 1, $0) < ($1 == datei.empfohlen ? 0 : 1, $1) }, id: \.self) { i in
                        Button { waehlen(i) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(datei.spuren[i].titel).font(.ui(19, i == datei.empfohlen ? .semibold : .regular)).foregroundStyle(Farbe.tinte)
                                    Text("\(datei.spuren[i].toene.count) Töne, Kanal \(datei.spuren[i].kanal + 1)" + (i == datei.empfohlen ? ", wahrscheinlich die Melodie" : "")).font(.ui(15)).foregroundStyle(Farbe.tinteLeise)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Farbe.linie)
                            }.padding(.vertical, 5)
                        }
                    }
                } footer: { Text("Die gewählte Stimme spielt die rechte Hand, die linke bekommt die Basstöne. Der Rest wird Begleitung.") }
            }
            .navigationTitle("Welche Stimme ist die Melodie?").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { zu() } } }
        }
    }
}
