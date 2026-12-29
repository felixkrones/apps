import AVFoundation
import Speech
import SwiftUI

/// Liest Texte mit der besten deutschen Stimme vor, die auf dem iPad geladen ist.
final class Vorleser: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    private var stimme: AVSpeechSynthesisVoice?
    /// Was gerade zu hören ist, sonst nil.
    private(set) var text: String? {
        didSet {
            if (oldValue == nil) != (text == nil) { Klang.shared.vorlesen(text != nil) }
            if oldValue != nil && text == nil { beiEnde?() }
        }
    }
    private var aktuell: AVSpeechUtterance?
    /// Die Stimme ist wirklich zu hören.
    private(set) var spricht = false
    var beiEnde: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
        DispatchQueue.global(qos: .utility).async {
            let gut = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "de-DE" && $0.quality != .default }.max { $0.quality.rawValue < $1.quality.rawValue }
            let s = gut ?? AVSpeechSynthesisVoice(language: "de-DE")
            DispatchQueue.main.async { self.stimme = s }
        }
    }

    func lesen(_ t: String) {
        guard !t.isEmpty else { stopp(); return }
        let u = AVSpeechUtterance(string: t)
        aktuell = u; text = t
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            Klang.shared.bereit { [self] in          // erst wenn das Mikrofon aus ist
                guard aktuell === u else { return }
                u.voice = stimme ?? AVSpeechSynthesisVoice(language: "de-DE")
                synth.speak(u)
            }
        }
    }

    func stopp() { aktuell = nil; text = nil; if synth.isSpeaking { synth.stopSpeaking(at: .immediate) } }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) { spricht = true }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { vorbei(u) }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { vorbei(u) }
    private func vorbei(_ u: AVSpeechUtterance) {
        spricht = false
        DispatchQueue.main.async { if self.aktuell === u { self.aktuell = nil; self.text = nil } }
    }
}

/// Ein Knopf, der sich auch mit der Stimme drücken lässt.
struct Sprachknopf {
    var worte: [String]
    var tun: () -> Void

    /// Der Hauptknopf hört auf seine Beschriftung und auf "weiter".
    static func haupt(_ name: String, _ tun: @escaping () -> Void) -> Sprachknopf {
        .init(worte: [name, "weiter", "next", "nächste", "nächster", "nächstes"], tun: tun)
    }

    static func worte(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    /// Der Knopf, dessen Wort zuletzt gesagt wurde.
    static func finde(_ gesagt: String, _ knoepfe: [Sprachknopf]) -> Int? {
        let g = worte(gesagt)
        var beste: (ende: Int, knopf: Int)?
        for (i, k) in knoepfe.enumerated() { for w in k.worte.map(worte) where !w.isEmpty && w.count <= g.count {
            if let a = (0...(g.count - w.count)).last(where: { Array(g[$0..<($0 + w.count)]) == w }), a + w.count > beste?.ende ?? 0 { beste = (a + w.count, i) }
        } }
        return beste?.knopf
    }
}

/// Drückt Knöpfe auf Zuruf. Hört nur in Lektionen zu, und nicht, während vorgelesen oder gespielt wird.
final class Sprachsteuerung: ObservableObject {
    @Published var fehlt = false                       // keine Erlaubnis oder keine Spracherkennung
    private let vorleser: Vorleser
    private let erkenner = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    private var knoepfe: [Sprachknopf] = []
    private var laeuft = false, mikrofon = false
    private var aufgabe: SFSpeechRecognitionTask?
    private var anfrage: SFSpeechAudioBufferRecognitionRequest?
    private let schloss = NSLock()
    private var runde = 0, begonnen = Date(), pannen = 0

    init(_ v: Vorleser) {
        vorleser = v
        v.beiEnde = { [weak self] in self?.neu() }     // hört erst zu, wenn fertig vorgelesen ist
    }

    func start() {
        guard !laeuft else { return }
        laeuft = true
        SFSpeechRecognizer.requestAuthorization { s in
            MikrofonEingang.erlaubnis { mikro in
                guard self.laeuft else { return }
                guard s == .authorized, mikro, self.erkenner != nil else { self.laeuft = false; self.fehlt = true; return }
                self.neu()
            }
        }
    }

    func stopp() {
        guard laeuft else { return }
        laeuft = false; stumm()
    }

    /// Welche Knöpfe gerade zu sehen sind. Leer: nicht zuhören. nach: so lange darf der letzte Ton noch ausklingen.
    func setzen(_ k: [Sprachknopf], nach: Double = 0) {
        knoepfe = k; pannen = 0; ende()
        if nach > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + nach) { self.neu() } } else { neu() }
    }

    /// Schaltet das Mikrofon aus, bis wieder Knöpfe zu sehen sind.
    func stumm() {
        knoepfe = []; ende()
        if mikrofon { mikrofon = false; Klang.shared.mithoeren("sprache", nil) }
    }

    private func ende() {
        runde += 1
        let alt = schloss.withLock { defer { anfrage = nil }; return anfrage }
        alt?.endAudio(); aufgabe?.cancel(); aufgabe = nil
    }

    private func neu() {
        ende()
        guard laeuft, !knoepfe.isEmpty, vorleser.text == nil, let e = erkenner, SFSpeechRecognizer.authorizationStatus() == .authorized else { return }
        if !mikrofon {
            mikrofon = true
            Klang.shared.mithoeren("sprache") { [weak self] buf in
                guard let self else { return }
                self.schloss.withLock { self.anfrage }?.append(buf)
            }
        }
        let r = SFSpeechAudioBufferRecognitionRequest(), nr = runde
        r.taskHint = .confirmation
        r.contextualStrings = knoepfe.flatMap(\.worte)
        r.requiresOnDeviceRecognition = e.supportsOnDeviceRecognition
        begonnen = Date()
        schloss.withLock { anfrage = r }
        aufgabe = e.recognitionTask(with: r) { [weak self] erg, fehler in
            DispatchQueue.main.async {
                guard let self, nr == self.runde else { return }
                if let t = erg?.bestTranscription.formattedString, let i = Sprachknopf.finde(t, self.knoepfe) {
                    let tun = self.knoepfe[i].tun
                    self.setzen([])                     // die nächste Ansicht meldet ihre eigenen Knöpfe an
                    tun()
                } else if fehler != nil || erg?.isFinal == true {
                    // Die Erkennung endet nach Stille oder etwa einer Minute von selbst.
                    self.pannen = Date().timeIntervalSince(self.begonnen) < 1 ? self.pannen + 1 : 0
                    self.ende()
                    if self.pannen < 5 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if self.aufgabe == nil { self.neu() } } } else { self.fehlt = true }
                }
            }
        }
    }
}

/// Vorlesen und Sprachsteuerung an und aus, oben rechts in jeder Lektion.
struct StimmSchalter: View {
    @EnvironmentObject var studio: Studio
    @ObservedObject var sprache: Sprachsteuerung

    var body: some View {
        HStack(spacing: 8) {
            schalter("speaker.wave.2.fill", "speaker.slash", "Vorlesen", studio.vorlesen) { studio.vorlesen.toggle() }
            schalter("mic.fill", "mic.slash", "Knöpfe per Sprache bedienen", studio.sprachbefehle) { studio.sprachbefehle.toggle() }
        }
        .onChange(of: studio.sprachbefehle) { _, an in an ? sprache.start() : sprache.stopp() }
        .onChange(of: sprache.fehlt) { _, f in if f { studio.sprachbefehle = false } }
        .alert("Sprachsteuerung nicht möglich", isPresented: $sprache.fehlt) {
            Button("Abbrechen", role: .cancel) {}
            Button("Einstellungen öffnen") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
        } message: { Text("Erlaube Klavierzeit das Mikrofon und die Spracherkennung.") }
    }

    private func schalter(_ an: String, _ aus: String, _ name: String, _ wert: Bool, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            Image(systemName: wert ? an : aus).font(.ui(19, .medium)).foregroundStyle(wert ? .white : Farbe.tinte).frame(width: 50, height: 46)
                .background(wert ? Farbe.tinte : .white.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
        }
        .accessibilityLabel(name).accessibilityValue(wert ? "An" : "Aus")
    }
}
