import SwiftUI

/// Einstellungen und Eingänge, für die ganze App gemeinsam.
final class Studio: ObservableObject {
    @AppStorage("tastennamen") var tastennamen = Tastennamen.alle
    @AppStorage("notennamen") var notennamen = false
    @AppStorage("fingersatz") var fingersatz = true
    @AppStorage("akkorde") var akkorde = true
    @AppStorage("hilfe") var hilfe = 1               // 0 immer, 1 nach 3 Sekunden, 2 nie
    @AppStorage("metronom") var metronom = false
    @AppStorage("begleitung") var begleitung = true
    @AppStorage("andereHand") var andereHand = false
    @AppStorage("andereHandLaut") var andereHandLaut = 0.8 { didSet { Klang.shared.andereHandLautstaerke = Float(andereHandLaut) } }
    @AppStorage("bandLaut") var bandLaut = 0.7 { didSet { Klang.shared.bandLautstaerke = Float(bandLaut) } }
    @AppStorage("mikrofon") var mikrofonWunsch = true
    @AppStorage("umblaettern") var umblaettern = true
    @AppStorage("pedal") var pedal = false           // ab der Pedal-Lektion an
    @AppStorage("vorlesen") var vorlesen = true { didSet { if !vorlesen { vorleser.stopp() } } }
    @AppStorage("sprachbefehle") var sprachbefehle = false

    let midi = MIDIEingang()
    let mikro = MikrofonEingang()
    let vorleser = Vorleser()
    lazy var sprache = Sprachsteuerung(vorleser)
    @Published private(set) var mikrofonAn = false

    /// Wer gerade zuhört (der offene Spieler). Quelle: true = Bildschirmtaste, also Ton über die App.
    private(set) var beiTaste: ((Int, Int, Bool) -> Void)?
    private(set) var beiPedal: ((Bool) -> Void)?
    private weak var hoerer: AnyObject?
    func zuhoeren(_ wer: AnyObject, pedal: ((Bool) -> Void)? = nil, _ f: @escaping (Int, Int, Bool) -> Void) { hoerer = wer; beiTaste = f; beiPedal = pedal }
    /// Meldet nur ab, wer noch dran ist: beim Wechsel zweier Ansichten kommt das Schließen der alten oft nach dem Öffnen der neuen.
    func weghoeren(_ wer: AnyObject) { if hoerer === wer { hoerer = nil; beiTaste = nil; beiPedal = nil } }

    var hilfeNach: Double? { hilfe == 0 ? 0 : hilfe == 1 ? 3 : nil }

    init() {
        midi.beiTaste = { [weak self] p, v in self?.beiTaste?(p, v, false) }
        midi.beiPedal = { [weak self] unten in self?.beiPedal?(unten) }
        mikro.beiTaste = { [weak self] p, v in if self?.vorleser.spricht == false { self?.beiTaste?(p, v, false) } }      // die eigene Stimme ist kein Klavier
        Klang.shared.bandLautstaerke = Float(bandLaut)
        Klang.shared.andereHandLautstaerke = Float(andereHandLaut)
    }

    /// Ohne angeschlossenes Klavier hört die App über das Mikrofon mit.
    func mikrofonPruefen() {
        let soll = mikrofonWunsch && midi.geraete.isEmpty
        guard soll != mikrofonAn else { return }
        if soll {
            MikrofonEingang.erlaubnis { ok in
                guard ok, self.midi.geraete.isEmpty else { return }
                self.mikro.start(); self.mikrofonAn = true
            }
        } else {
            mikro.stop(); mikrofonAn = false
        }
    }
}

@main
struct KlavierzeitApp: App {
    @StateObject private var studio = Studio()
    @StateObject private var bib = Bibliothek()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Startseite()
                .environmentObject(studio).environmentObject(bib).environmentObject(studio.midi)
                .preferredColorScheme(.light)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
        }
        .onChange(of: phase) { _, p in
            if p == .active {
                Klang.shared.start(); studio.midi.suchen(); studio.midi.bluetoothWiederverbinden()
                UIApplication.shared.isIdleTimerDisabled = true
            }
        }
    }
}
