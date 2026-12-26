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
    private var mikrofon = false
    private var zuhoerer: ((AVAudioPCMBuffer) -> Void)?

    var bandLautstaerke: Float = 0.7 { didSet { bandMix.outputVolume = bandLautstaerke } }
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
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in self?.start() }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] n in
            if (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue { self?.start() }
        }
    }

    func start() { lade.async { [self] in anwerfen() } }

    /// Reihenfolge ist wichtig: erst Audiositzung, dann Mikrofonabgriff, dann Motor. Nur auf der Lade-Queue aufrufen.
    private func anwerfen() {
        let s = AVAudioSession.sharedInstance()
        do {
            if mikrofon { try s.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP]) }
            else { try s.setCategory(.playback) }
            try? s.setPreferredIOBufferDuration(0.005)
            try s.setActive(true)
            if programm[.klavier] == nil { laden(.klavier, 0) }
            if !engine.isRunning {
                if let h = zuhoerer {
                    let ein = engine.inputNode
                    ein.removeTap(onBus: 0)
                    if ein.inputFormat(forBus: 0).sampleRate > 0 { ein.installTap(onBus: 0, bufferSize: 1024, format: nil) { buf, _ in h(buf) } }
                }
                engine.prepare(); try engine.start()
            }
        } catch { print("Ton konnte nicht gestartet werden:", error) }
    }

    /// Schaltet das Mithören ein (mit Empfänger) oder aus (nil).
    func mithoeren(_ h: ((AVAudioPCMBuffer) -> Void)?) {
        lade.async { [self] in
            engine.stop()
            if zuhoerer != nil { engine.inputNode.removeTap(onBus: 0) }
            zuhoerer = h; mikrofon = h != nil
            anwerfen()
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

    /// Lädt die Instrumente für einen Stil und meldet sich auf dem Hauptthread zurück.
    func vorbereiten(_ stil: String, fertig: @escaping () -> Void) {
        start()
        lade.async { [self] in
            let b = Band.besetzung(stil)
            laden(.flaeche, b.flaeche); laden(.bass, b.bass); laden(.zupf, b.zupf); laden(.schlagzeug, b.kit)
            DispatchQueue.main.async(execute: fertig)
        }
    }

    func an(_ k: Kanal, _ p: Int, _ v: Int) {
        guard engine.isRunning, (0...127).contains(p) else { return }
        sampler[k]!.startNote(UInt8(p), withVelocity: UInt8(max(1, min(127, v))), onChannel: 0)
    }
    func aus(_ k: Kanal, _ p: Int) {
        guard engine.isRunning, (0...127).contains(p) else { return }
        sampler[k]!.stopNote(UInt8(p), onChannel: 0)
    }
    func klick(betont: Bool) {
        an(.schlagzeug, betont ? 76 : 77, betont ? 100 : 74)
    }
    func stille() {
        guard engine.isRunning else { return }
        for s in sampler.values { s.sendController(64, withValue: 0, onChannel: 0); for p in 21...108 { s.stopNote(UInt8(p), onChannel: 0) } }
    }
}
