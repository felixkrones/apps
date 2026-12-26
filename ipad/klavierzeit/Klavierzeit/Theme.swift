import SwiftUI

/// Farbwelt: weiße Notenblätter auf dem Blaugrau alter Urtext-Einbände, Tinte, Ebenholz, Filz und Messing.
enum Farbe {
    static let einband = Color(red: 0.776, green: 0.827, blue: 0.863)     // C6D3DC
    static let einbandTief = Color(red: 0.62, green: 0.70, blue: 0.755)   // 9EB3C1
    static let papier = Color.white
    static let tinte = Color(red: 0.075, green: 0.125, blue: 0.227)       // 13203A
    static let tinteLeise = Color(red: 0.30, green: 0.36, blue: 0.45)     // 4D5C73
    static let linie = Color(red: 0.55, green: 0.60, blue: 0.67)
    static let ebenholz = Color(red: 0.13, green: 0.14, blue: 0.16)
    static let filz = Color(red: 0.51, green: 0.10, blue: 0.17)           // 82192B
    static let messing = Color(red: 0.76, green: 0.55, blue: 0.16)        // C28C29
    static let rechts = Color(red: 0.12, green: 0.38, blue: 0.80)         // 1F61CC
    static let links = Color(red: 0.49, green: 0.25, blue: 0.70)          // 7D40B3
    static let richtig = Color(red: 0.05, green: 0.55, blue: 0.37)        // 0D8C5E
    static let hilfe = Color(red: 0.80, green: 0.54, blue: 0.05)
    static let falsch = Color(red: 0.82, green: 0.18, blue: 0.14)
    static let verpasst = Color(red: 0.70, green: 0.74, blue: 0.79)

    static func hand(_ h: Hand) -> Color { h == .rechts ? rechts : links }
}

extension Font {
    static func titel(_ g: CGFloat, _ w: Font.Weight = .semibold) -> Font { .system(size: g, weight: w, design: .serif) }
    static func ui(_ g: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: g, weight: w) }
}

/// Hauptknopf: volle Tinte, große Fläche, gut mit einer Hand vom Klavier aus zu treffen.
struct Hauptknopf: ButtonStyle {
    var farbe = Farbe.tinte
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.ui(20, .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 28).frame(minHeight: 58)
            .background(farbe.opacity(c.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct Nebenknopf: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.ui(18, .medium)).foregroundStyle(Farbe.tinte)
            .padding(.horizontal, 22).frame(minHeight: 52)
            .background(Color.white.opacity(c.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Farbe.tinte.opacity(0.25), lineWidth: 1))
    }
}

struct Sterne: View {
    var n: Int
    var groesse: CGFloat = 16
    var body: some View {
        HStack(spacing: groesse * 0.2) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < n ? "star.fill" : "star").font(.system(size: groesse))
                    .foregroundStyle(i < n ? Farbe.messing : Farbe.linie.opacity(0.6))
            }
        }
        .accessibilityLabel("\(n) von 3 Sternen")
    }
}

/// Weißes Notenblatt als Karte.
struct Blatt<Inhalt: View>: View {
    @ViewBuilder var inhalt: Inhalt
    var body: some View {
        inhalt.background(Farbe.papier, in: RoundedRectangle(cornerRadius: 4))
            .shadow(color: Farbe.tinte.opacity(0.16), radius: 1, y: 1)
    }
}
