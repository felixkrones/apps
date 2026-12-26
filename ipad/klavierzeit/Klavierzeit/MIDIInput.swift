import CoreMIDI
import CoreBluetooth
import CoreAudioKit
import SwiftUI

/// Liest Tasten vom Digitalpiano, per USB-Kabel oder Bluetooth MIDI.
final class MIDIEingang: NSObject, ObservableObject, CBCentralManagerDelegate {
    @Published private(set) var geraete: [String] = []
    /// Taste, Anschlagstärke (0 = losgelassen)
    var beiTaste: ((Int, Int) -> Void)?
    /// Haltepedal, true = getreten
    var beiPedal: ((Bool) -> Void)?

    private var client = MIDIClientRef(), port = MIDIPortRef()
    private var verbunden: Set<MIDIEndpointRef> = []
    private var zentrale: CBCentralManager?
    private var bekannte: [CBPeripheral] = []
    private static let midiDienst = CBUUID(string: "03B80E5A-EDE8-4B33-A751-6CE34EC4C700")

    override init() {
        super.init()
        MIDIClientCreateWithBlock("Klavierzeit" as CFString, &client) { [weak self] n in
            let id = n.pointee.messageID
            if id == .msgSetupChanged || id == .msgObjectAdded || id == .msgObjectRemoved {
                DispatchQueue.main.async { self?.suchen() }
            }
        }
        MIDIInputPortCreateWithProtocol(client, "Eingang" as CFString, ._1_0, &port) { [weak self] liste, _ in
            self?.lesen(liste)
        }
        suchen()
    }

    /// Nach der ersten Kopplung verbindet sich die App beim Start selbst wieder mit dem Klavier.
    func bluetoothWiederverbinden() {
        guard CBCentralManager.authorization == .allowedAlways,
              UserDefaults.standard.string(forKey: "bleKlavier") != nil, zentrale == nil else { return }
        zentrale = CBCentralManager(delegate: self, queue: .main)
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        guard c.state == .poweredOn, let s = UserDefaults.standard.string(forKey: "bleKlavier"), let id = UUID(uuidString: s) else { return }
        bekannte = c.retrievePeripherals(withIdentifiers: [id])
        bekannte.forEach { c.connect($0) }
    }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        MIDIBluetoothDriverActivateAllConnections()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.suchen() }
    }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) { c.connect(p) }

    /// Merkt sich das gekoppelte Klavier (nach Schließen des Bluetooth-Fensters aufrufen).
    func bluetoothMerken() {
        if zentrale == nil { zentrale = CBCentralManager(delegate: self, queue: .main) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            guard let c = zentrale, c.state == .poweredOn else { return }
            if let p = c.retrieveConnectedPeripherals(withServices: [Self.midiDienst]).first {
                UserDefaults.standard.set(p.identifier.uuidString, forKey: "bleKlavier")
                bekannte = [p]; c.connect(p)
            }
            suchen()
        }
    }

    func suchen() {
        var namen: [String] = [], jetzt: Set<MIDIEndpointRef> = []
        for i in 0..<MIDIGetNumberOfSources() {
            let q = MIDIGetSource(i)
            var aus: Int32 = 0
            MIDIObjectGetIntegerProperty(q, kMIDIPropertyOffline, &aus)
            var cf: Unmanaged<CFString>?
            MIDIObjectGetStringProperty(q, kMIDIPropertyDisplayName, &cf)
            let name = (cf?.takeRetainedValue() as String?) ?? "MIDI"
            if aus != 0 || name.localizedCaseInsensitiveContains("Network Session") || name.localizedCaseInsensitiveContains("Netzwerk") { continue }
            jetzt.insert(q)
            if !verbunden.contains(q) { MIDIPortConnectSource(port, q, nil) }
            namen.append(name)
        }
        verbunden = jetzt
        geraete = namen
    }

    func lesen(_ liste: UnsafePointer<MIDIEventList>) {
        for paket in liste.unsafeSequence() {
            let n = Int(paket.pointee.wordCount)
            withUnsafePointer(to: paket.pointee.words) { z in
                z.withMemoryRebound(to: UInt32.self, capacity: 64) { w in
                    var i = 0
                    while i < min(n, 64) {
                        let wort = w[i], typ = wort >> 28
                        if typ == 2 {
                            let status = (wort >> 20) & 0xF, note = Int((wort >> 8) & 0x7F), vel = Int(wort & 0x7F)
                            if status == 9 { beiTaste?(note, vel) } else if status == 8 { beiTaste?(note, 0) } else if status == 11 && note == 64 { beiPedal?(vel >= 64) }
                        }
                        i += [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4][Int(typ)]
                    }
                }
            }
        }
    }
}

/// Apples Bluetooth-MIDI-Fenster.
struct BluetoothFenster: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(rootViewController: CABTMIDICentralViewController())
    }
    func updateUIViewController(_ vc: UINavigationController, context: Context) {}
}
