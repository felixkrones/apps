import Foundation
import SwiftUI

/// Stücke, Kurs und Importe für alle, Fortschritt je Profil.
final class Bibliothek: ObservableObject {
    struct Stand: Codable { var sterne = 0; var beste = 0.0; var gespielt = 0; var zuletzt: Date? = nil }
    struct Fortschritt: Codable {
        var songs: [String: Stand] = [:]
        var lektionen: [String: Int] = [:]      // Anzahl erledigter Schritte, nur noch für alte Stände
        var schritte: [String: Set<Int>]?       // erledigte Schritte
        var fertig: Set<String> = []
        var minuten: [String: Double] = [:]     // Tag: Sekunden
        var start: String?                      // erste Lektion nach der Einstufung, nil = ganz vorn
    }

    struct Profil: Codable, Identifiable, Equatable { var id = UUID().uuidString; var name: String }

    @Published private(set) var profile: [Profil] = [] { didSet { speicher.set(try? JSONEncoder().encode(profile), forKey: "profile") } }
    @Published private(set) var aktiv = "" { didSet { speicher.set(aktiv, forKey: "aktivesProfil") } }
    @Published private(set) var songs: [Score] = []
    @Published private(set) var kurs: [Kapitel] = []
    @Published var stand = Fortschritt() { didSet { sichern() } }

    private let ordner: URL = {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Eigene Noten")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    private let speicher: UserDefaults

    init(speicher: UserDefaults = .standard) {
        self.speicher = speicher
        func lade<T: Decodable>(_ n: String, _ t: T.Type) -> T {
            let u = Bundle.main.url(forResource: n, withExtension: "json")!
            return try! JSONDecoder().decode(t, from: Data(contentsOf: u))
        }
        songs = lade("songs", [Score].self)
        if Bundle.main.url(forResource: "gekauft", withExtension: "json") != nil { songs += lade("gekauft", [Score].self) }     // nur privat, nicht in git
        kurs = lade("kurs", [Kapitel].self)
        profileLaden()
        eigeneLaden()
    }

    // MARK: Profile

    private func schluessel(_ id: String) -> String { "fortschritt-" + id }
    private func sichern() { speicher.set(try? JSONEncoder().encode(stand), forKey: schluessel(aktiv)) }

    private func profileLaden() {
        let liste = speicher.data(forKey: "profile").flatMap { try? JSONDecoder().decode([Profil].self, from: $0) } ?? []
        if liste.isEmpty {
            let p = Profil(name: "Felix")
            speicher.set(speicher.data(forKey: "fortschritt"), forKey: schluessel(p.id))       // Stand aus der Zeit vor den Profilen
            speicher.removeObject(forKey: "fortschritt")
            profile = [p]
        } else { profile = liste }
        wechseln(zu: speicher.string(forKey: "aktivesProfil") ?? "")
    }

    var profil: Profil { profile.first { $0.id == aktiv } ?? profile[0] }

    func fortschritt(von id: String) -> Fortschritt {
        id == aktiv ? stand : speicher.data(forKey: schluessel(id)).flatMap { try? JSONDecoder().decode(Fortschritt.self, from: $0) } ?? .init()
    }

    func wechseln(zu id: String) {
        let ziel = profile.first { $0.id == id } ?? profile[0], f = fortschritt(von: ziel.id)
        aktiv = ziel.id; stand = f
    }

    func profilHinzufuegen(_ name: String) { let p = Profil(name: name); profile.append(p); wechseln(zu: p.id) }

    func profilUmbenennen(_ id: String, _ name: String) { if let i = profile.firstIndex(where: { $0.id == id }) { profile[i].name = name } }

    func profilZuruecksetzen(_ id: String) { if id == aktiv { stand = .init() } else { speicher.removeObject(forKey: schluessel(id)) } }

    /// Das letzte Profil bleibt immer bestehen.
    func profilLoeschen(_ id: String) {
        guard profile.count > 1 else { return }
        profile.removeAll { $0.id == id }
        if id == aktiv { wechseln(zu: profile[0].id) }
        speicher.removeObject(forKey: schluessel(id))
    }

    func song(_ id: String) -> Score? { songs.first { $0.id == id } }
    func sterne(_ s: Score) -> Int { stand.songs[s.id]?.sterne ?? 0 }

    /// Alle Stücke ohne die kurzen Übungen aus dem Kurs.
    var stuecke: [Score] { songs.filter { $0.category != "Übung" } }

    /// Zuletzt gespielte Stücke ohne volle Sterne, aufgefüllt mit den leichtesten neuen.
    func weiterueben(_ n: Int) -> (liste: [Score], begonnen: Bool) {
        let offen = stuecke.filter { stand.songs[$0.id]?.zuletzt != nil && sterne($0) < 3 }.sorted { stand.songs[$0.id]!.zuletzt! > stand.songs[$1.id]!.zuletzt! }
        let neu = stuecke.filter { stand.songs[$0.id] == nil }.enumerated().sorted { ($0.element.level, $0.offset) < ($1.element.level, $1.offset) }.map(\.element)
        return (Array((offen + neu).prefix(n)), !offen.isEmpty)
    }

    private func eigeneLaden() {
        let dateien = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil)) ?? []
        for u in dateien where u.pathExtension == "json" {
            if let d = try? Data(contentsOf: u), let s = try? JSONDecoder().decode(Score.self, from: d) { songs.append(s) }
        }
    }

    static func daten(_ url: URL) throws -> (Data, String) {
        let frei = url.startAccessingSecurityScopedResource()
        defer { if frei { url.stopAccessingSecurityScopedResource() } }
        return (try Data(contentsOf: url), url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " "))
    }

    /// melodie: gewählte Spur bei einer MIDI-Datei mit ganzer Band.
    func importieren(_ d: Data, name: String, melodie: Int? = nil) throws -> Score {
        var s = try melodie.map { try MIDIDatei.lade(d, name: name, melodie: $0) } ?? NotenImport.lade(d, name: name)
        s.id = "eigen-" + UUID().uuidString.prefix(8).lowercased()
        s.category = "Eigene"
        try JSONEncoder().encode(s).write(to: ordner.appendingPathComponent(s.id + ".json"))
        songs.append(s)
        return s
    }

    func loeschen(_ s: Score) {
        guard s.istEigen else { return }
        try? FileManager.default.removeItem(at: ordner.appendingPathComponent(s.id + ".json"))
        songs.removeAll { $0.id == s.id }
        stand.songs[s.id] = nil
    }

    func umbenennen(_ s: Score, _ titel: String) {
        guard let i = songs.firstIndex(where: { $0.id == s.id }) else { return }
        songs[i].title = titel
        try? JSONEncoder().encode(songs[i]).write(to: ordner.appendingPathComponent(s.id + ".json"))
    }

    func eintragen(_ id: String, _ e: Ergebnis, ganz: Bool) {
        guard id != "uebung" else { return }
        var s = stand.songs[id] ?? Stand()
        s.gespielt += 1; s.zuletzt = Date()
        if ganz && e.modus == .vorspielen { s.sterne = max(s.sterne, e.sterne); s.beste = max(s.beste, e.quote) }
        stand.songs[id] = s
    }

    // MARK: Übungszeit

    private static let tag: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f }()
    func geuebt(_ sek: Double) { stand.minuten[Self.tag.string(from: Date()), default: 0] += sek }
    /// Minuten je Tag der laufenden Woche, Montag bis Sonntag.
    var woche: [(tag: String, minuten: Int, heute: Bool)] {
        var kal = Calendar(identifier: .gregorian); kal.firstWeekday = 2
        let montag = kal.dateInterval(of: .weekOfYear, for: Date())!.start
        return ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"].enumerated().map { i, n in
            let d = kal.date(byAdding: .day, value: i, to: montag)!
            return (n, Int((stand.minuten[Self.tag.string(from: d)] ?? 0) / 60), kal.isDateInToday(d))
        }
    }
    var minutenInsgesamt: Int { Int(stand.minuten.values.reduce(0, +) / 60) }
    /// Minuten je Tag bis heute, auch Tage ohne Üben.
    func verlauf(_ tage: Int) -> [(tag: Date, minuten: Int)] {
        let kal = Calendar.current, heute = kal.startOfDay(for: Date())
        return (0..<tage).reversed().map { k in
            let d = kal.date(byAdding: .day, value: -k, to: heute)!
            return (d, Int((stand.minuten[Self.tag.string(from: d)] ?? 0) / 60))
        }
    }
    func meistgespielt(_ n: Int) -> [Score] {
        Array(songs.filter { (stand.songs[$0.id]?.gespielt ?? 0) > 0 }.sorted { stand.songs[$0.id]!.gespielt > stand.songs[$1.id]!.gespielt }.prefix(n))
    }
    var tageInFolge: Int {
        var n = 0, d = Date()
        let kal = Calendar.current
        if (stand.minuten[Self.tag.string(from: d)] ?? 0) < 60 { d = kal.date(byAdding: .day, value: -1, to: d)! }
        while (stand.minuten[Self.tag.string(from: d)] ?? 0) >= 60 { n += 1; d = kal.date(byAdding: .day, value: -1, to: d)! }
        return n
    }

    // MARK: Kurs

    var alleLektionen: [Lektion] { kurs.flatMap(\.lektionen) }
    var naechste: Lektion? {
        let alle = alleLektionen, ab = alle.firstIndex { $0.id == stand.start } ?? 0
        return (alle[ab...] + alle[..<ab]).first { !stand.fertig.contains($0.id) } ?? alle.last
    }
    /// Beginnt mit dem Kapitel, das zum Können passt. Die Lektionen davor bleiben offen.
    func einstufen(_ kapitel: Int) { stand.start = kapitel > 0 ? kurs[kapitel].lektionen.first?.id : nil }
    func erledigt(_ l: Lektion) -> Set<Int> {
        stand.fertig.contains(l.id) ? Set(l.schritte.indices) : stand.schritte?[l.id] ?? Set(0..<min(l.schritte.count, stand.lektionen[l.id] ?? 0))
    }
    /// Der erste offene Schritt, bei einer fertigen Lektion wieder der erste.
    func naechsterSchritt(_ l: Lektion) -> Int { let e = erledigt(l); return l.schritte.indices.first { !e.contains($0) } ?? 0 }
    /// Beschriftung des Startknopfs, überall gleich.
    func startText(_ l: Lektion) -> String {
        let n = naechsterSchritt(l)
        return n > 0 ? "Weiter mit Schritt \(n + 1) von \(l.schritte.count)" : "Lektion starten"
    }
    func schrittFertig(_ l: Lektion, _ i: Int) {
        let e = erledigt(l).union([i])
        stand.schritte = (stand.schritte ?? [:]).merging([l.id: e]) { $1 }
        if e.count == l.schritte.count { stand.fertig.insert(l.id) }
    }
    /// Bild der Lektion: das Stück, das am Ende vorgespielt wird.
    func leitstueck(_ l: Lektion) -> Score? { (l.schritte.last { $0.modus == "vorspielen" } ?? l.schritte.last { $0.art == "spiel" })?.song.flatMap(song) }
}
