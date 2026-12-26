import SwiftUI

struct Einstellungen: View {
    @EnvironmentObject var studio: Studio
    @EnvironmentObject var midi: MIDIEingang
    @Environment(\.dismiss) private var zu
    @State private var bluetooth = false
    @State private var letzte: String?
    @State private var ich = NSObject()
    @State private var spielen = false

    var body: some View {
        NavigationStack {
            Form {
                if spielen { Section { SpielOptionen(pedal: true).padding(.vertical, 8) } } else { klavier }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Bereich", selection: $spielen) { Text("Klavier").tag(false); Text("Anzeige und Ton").tag(true) }.pickerStyle(.segmented).frame(width: 340)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { zu() } }
            }
        }
        .tint(Farbe.tinte)
        .sheet(isPresented: $bluetooth, onDismiss: { midi.bluetoothMerken() }) { BluetoothFenster() }
        .onAppear { studio.zuhoeren(ich, pedal: { if $0 { DispatchQueue.main.async { letzte = "Pedal" } } }) { p, v, _ in if v > 0 { DispatchQueue.main.async { letzte = Ton.tastenname(p) } } } }
        .onDisappear { studio.weghoeren(ich); studio.mikrofonPruefen() }
    }

    @ViewBuilder private var klavier: some View {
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
            Text("Klavier einschalten, \"Per Bluetooth verbinden\" tippen, GEWA auswählen. Fehlt es in der Liste, erst die GEWA-App beenden.")
        }
        Section {
            Toggle("Über das Mikrofon mithören, wenn kein Klavier verbunden ist", isOn: $studio.mikrofonWunsch)
        } footer: { Text("Bei Akkorden und Hintergrundgeräuschen ungenauer. Die Begleitung läuft dabei nur über Kopfhörer.") }
        Section {
            LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        }
    }
}
