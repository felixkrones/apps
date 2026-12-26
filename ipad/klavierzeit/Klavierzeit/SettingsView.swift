import SwiftUI

struct Einstellungen: View {
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var midi: MIDIEingang
    @Environment(\.dismiss) private var zu
    @State private var bluetooth = false
    @State private var letzte: String?
    @State private var ich = NSObject()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Circle().fill(midi.geraete.isEmpty ? Farbe.hilfe : Farbe.richtig).frame(width: 12, height: 12)
                        Text(midi.geraete.isEmpty ? "Kein Klavier verbunden" : midi.geraete.joined(separator: ", "))
                        Spacer()
                        if let l = letzte { Text("Letzte Taste: \(l)").foregroundStyle(.secondary) }
                    }
                    Button("Per Bluetooth verbinden") { bluetooth = true }
                    Button("Neu suchen") { midi.suchen() }
                } footer: {
                    Text("Bluetooth: Klavier einschalten, auf \"Per Bluetooth verbinden\" tippen und das GEWA in der Liste auswählen. Taucht es nicht auf, beende zuerst die GEWA-App.\nKabel: vom Anschluss \"USB to Host\" am Klavier zum USB-C-Anschluss des iPads. Danach erscheint das Klavier hier von selbst.")
                }
                Section {
                    Toggle("Über das Mikrofon mithören, wenn kein Klavier verbunden ist", isOn: $studio.mikrofonWunsch)
                } footer: { Text("Bei Akkorden und Hintergrundgeräuschen ungenauer. Die Begleitung läuft dabei nur über Kopfhörer.") }
                Section { } footer: { Text("Notenschrift: Bravura (SIL Open Font License). Klänge: GeneralUser GS von S. Christian Collins.") }
            }
            .navigationTitle("Klavier").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu() } } }
        }
        .tint(Farbe.tinte)
        .sheet(isPresented: $bluetooth, onDismiss: { midi.bluetoothMerken() }) { BluetoothFenster() }
        .onAppear { studio.zuhoeren(ich) { p, v, _ in if v > 0 { DispatchQueue.main.async { letzte = Ton.mitOktave(p) } } } }
        .onDisappear { studio.weghoeren(ich); studio.mikrofonPruefen() }
    }
}
