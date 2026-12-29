import AVFoundation

/// Klangerzeugung: fünf Sampler mit dem freien Soundfont GeneralUser GS.
final class Klang {
    static let shared = Klang()
    private let engine = AVAudioEngine()
    private var sampler: [Kanal: AVAudioUnitSampler] = [:]
    private var programm: [Kanal: Int] = [:]
    private let hall = AVAudioUnitReverb()
    private let bandMix = AVAudioMixerNode(), klavierMix = AVAudioMixerNode()
    private let lade = DispatchQueue(label: "klang.laden", qos: .userInitiated)
    private var zuhoerer: [String: (AVAudioPCMBuffer) -> Void] = [:]      // nur auf der Lade-Queue
    private var empfaenger: [(AVAudioPCMBuffer) -> Void] = []             // dieselben für den Tonthread
    private let schloss = NSLock()
    private enum Zustand { case nurTon, sprache, tasten }
    private var zustand: Zustand?, ohr: AVAudioEngine?, liestVor = false, umgestellt = 0.0       // nur auf der Lade-Queue

    var bandLautstaerke: Float = 0.7 { didSet { bandMix.outputVolume = bandLautstaerke } }
    /// So laut spielt die App die andere Hand mit, von 0 bis 1.
    var andereHandLautstaerke: Float = 0.8
    var klavierLautstaerke: Float = 0.9 { didSet { klavierMix.outputVolume = klavierLautstaerke } }

    /// Verzögerung zwischen Auslösen und Hören in Sekunden (bei Bluetooth-Ton spürbar).
    var verzoegerung: Double {
        let s = AVAudioSession.sharedInstance()
        return min(0.5, s.outputLatency + s.ioBufferDuration)
    }

    private init() {
        engine.attach(hall); engine.attach(bandMix); engine.attach(klavierMix)
        for k in Kanal.allCases {
            let s = AVAudioUnitSampler()
            sampler[k] = s
            engine.attach(s)
            engine.connect(s, to: k == .klavier ? klavierMix : bandMix, format: nil)
        }
        hall.loadFactoryPreset(.mediumHall)
        hall.wetDryMix = 14
        engine.connect(bandMix, to: hall, format: nil)
        engine.connect(klavierMix, to: engine.mainMixerNode, format: nil)
        engine.connect(hall, to: engine.mainMixerNode, format: nil)
        bandMix.outputVolume = bandLautstaerke
        klavierMix.outputVolume = klavierLautstaerke
        let nc = NotificationCenter.default
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [weak self] _ in self?.start() }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] n in
            if (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue { self?.start() }
        }
    }

    func start() { lade.async { [self] in anwerfen() } }

    /// Bringt Audiositzung, Ton und Mikrofon in den Zustand, der gerade gebraucht wird. Nur auf der Lade-Queue aufrufen.
    /// Ohne Mikrofon ist der Ton am besten. Darum ist es nur an, wenn jemand zuhört und die App nicht gerade vorliest.
    private func anwerfen() {
        let neu: Zustand = zuhoerer.isEmpty || liestVor ? .nurTon : zuhoerer["tasten"] != nil ? .tasten : .sprache
        let s = AVAudioSession.sharedInstance()
        do {
            if neu != zustand {
                ohr?.inputNode.removeTap(onBus: 0); ohr?.stop(); ohr = nil
                engine.stop()
                if neu == .nurTon { try s.setCategory(.playback) }
                else { try s.setCategory(.playAndRecord, mode: neu == .tasten ? .measurement : .default, options: [.defaultToSpeaker, .allowBluetoothA2DP]) }
                try? s.setPreferredIOBufferDuration(0.005)
                zustand = neu
            }
            try s.setActive(true)
            if !engine.isRunning {
                engine.prepare(); try engine.start(); umgestellt = CACurrentMediaTime()
                // Nach einem Neustart haben die Sampler ihr Instrument verloren und geben nur noch einen Dauerton von sich.
                let bisher = programm.isEmpty ? [.klavier: 0] : programm
                programm = [:]
                for (k, p) in bisher { laden(k, p) }
            }
            if neu != .nurTon, ohr?.isRunning != true {
                // Eigener Motor: So bleibt der Ton vom Mikrofon unberührt.
                let o = AVAudioEngine()
                if o.inputNode.inputFormat(forBus: 0).sampleRate > 0 {
                    o.inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buf, _ in
                        guard let self else { return }
                        for h in self.schloss.withLock({ self.empfaenger }) { h(buf) }
                    }
                    o.prepare(); try o.start(); ohr = o
                }
            }
        } catch { print("Ton konnte nicht gestartet werden:", error) }
    }

    /// Schaltet das Mikrofon für einen Zuhörer ein (mit Empfänger) oder aus (nil). Tonerkennung und Sprachsteuerung teilen es sich.
    func mithoeren(_ wer: String, _ h: ((AVAudioPCMBuffer) -> Void)?) {
        lade.async { [self] in
            zuhoerer[wer] = h
            schloss.withLock { empfaenger = Array(zuhoerer.values) }
            anwerfen()
        }
    }

    /// Solange die App vorliest, ist das Mikrofon aus, sonst ist die Stimme sehr leise.
    func vorlesen(_ an: Bool) { lade.async { [self] in liestVor = an; anwerfen() } }

    /// Meldet sich auf dem Hauptthread, sobald der Ton läuft und sich seit einer Umstellung 0,3 Sekunden nichts mehr geändert hat.
    func bereit(_ f: @escaping () -> Void) {
        lade.async { [self] in
            let rest = umgestellt + 0.3 - CACurrentMediaTime()
            if rest > 0 { lade.asyncAfter(deadline: .now() + rest) { self.bereit(f) } } else { DispatchQueue.main.async(execute: f) }
        }
    }

    private func laden(_ k: Kanal, _ p: Int) {
        guard programm[k] != p, let url = Bundle.main.url(forResource: "GeneralUser-GS", withExtension: "sf2") else { return }
        do {
            try sampler[k]!.loadSoundBankInstrument(at: url, program: UInt8(p),
                bankMSB: UInt8(k == .schlagzeug ? kAUSampler_DefaultPercussionBankMSB : kAUSampler_DefaultMelodicBankMSB),
                bankLSB: UInt8(kAUSampler_DefaultBankLSB))
            programm[k] = p
        } catch { print("Instrument fehlt:", k, p, error) }
    }

    /// Lädt die Instrumente für ein Stück und meldet sich auf dem Hauptthread zurück.
    func vorbereiten(_ stil: String, klang: String?, fertig: @escaping () -> Void) {
        start()
        lade.async { [self] in
            let b = Band.besetzung(stil)
            laden(.klavier, Band.instrument(klang))
            laden(.flaeche, b.flaeche); laden(.bass, b.bass); laden(.zupf, b.zupf); laden(.schlagzeug, b.kit)
            DispatchQueue.main.async(execute: fertig)
        }
    }

    func an(_ k: Kanal, _ p: Int, _ v: Int) {
        guard engine.isRunning, (0...127).contains(p) else { return }
        sampler[k]!.startNote(UInt8(p), withVelocity: UInt8(max(1, min(127, v))), onChannel: 0)
    }
    /// Lauter heißt hier auch heller angeschlagen, so sind tiefe Töne über den Lautsprecher besser zu hören.
    func andereHand(_ p: Int) { if andereHandLautstaerke > 0 { an(.klavier, p, 30 + Int(97 * andereHandLautstaerke)) } }
    func aus(_ k: Kanal, _ p: Int) {
        guard engine.isRunning, (0...127).contains(p) else { return }
        sampler[k]!.stopNote(UInt8(p), onChannel: 0)
    }
    func pedal(_ unten: Bool) {
        guard engine.isRunning else { return }
        sampler[.klavier]!.sendController(64, withValue: unten ? 127 : 0, onChannel: 0)
    }
    func klick(betont: Bool) {
        an(.schlagzeug, betont ? 76 : 77, betont ? 100 : 74)
    }
    func stille() {
        guard engine.isRunning else { return }
        for s in sampler.values { s.sendController(64, withValue: 0, onChannel: 0); for p in 21...108 { s.stopNote(UInt8(p), onChannel: 0) } }
    }
}
