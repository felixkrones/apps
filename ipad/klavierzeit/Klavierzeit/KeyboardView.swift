import SwiftUI

/// Geometrie einer Klaviatur für einen Tastenbereich.
struct Tastatur {
    var von: Int, bis: Int
    static func schwarz(_ p: Int) -> Bool { [1, 3, 6, 8, 10].contains(p % 12) }

    init(von: Int, bis: Int) { self.von = von; self.bis = bis }

    /// Bereich um die Töne eines Stücks, auf ganze Handlagen erweitert, mindestens zwei Oktaven.
    init(umfang: ClosedRange<Int>, minWeisse: Int = 15) {
        var a = umfang.lowerBound, b = umfang.upperBound
        while ![0, 5].contains(a % 12) { a -= 1 }
        while ![4, 11].contains(b % 12) { b += 1 }
        func weisse() -> Int { (a...b).filter { !Tastatur.schwarz($0) }.count }
        var links = false
        while weisse() < minWeisse && (a > 21 || b < 108) {
            if links { a -= 1; while ![0, 5].contains(a % 12) { a -= 1 } } else { b += 1; while ![4, 11].contains(b % 12) { b += 1 } }
            links.toggle()
        }
        von = max(21, a); bis = min(108, b)
    }

    var weisse: [Int] { (von...bis).filter { !Tastatur.schwarz($0) } }

    func rahmen(_ p: Int, _ size: CGSize) -> CGRect {
        let n = CGFloat(weisse.count), w = size.width / n
        if !Tastatur.schwarz(p) {
            let i = (von..<max(von, p)).filter { !Tastatur.schwarz($0) }.count
            return CGRect(x: CGFloat(i) * w, y: 0, width: w, height: size.height)
        }
        let i = (von..<p).filter { !Tastatur.schwarz($0) }.count
        let b = w * 0.58, shift: CGFloat = [1: -0.08, 3: 0.08, 6: -0.1, 8: 0, 10: 0.1][p % 12]! * w
        return CGRect(x: CGFloat(i) * w - b / 2 + shift, y: 0, width: b, height: size.height * 0.62)
    }

    func taste(_ pt: CGPoint, _ size: CGSize) -> Int? {
        guard pt.y >= 0, pt.y <= size.height else { return nil }
        for p in von...bis where Tastatur.schwarz(p) { if rahmen(p, size).insetBy(dx: -3, dy: 0).contains(pt) { return p } }
        return (von...bis).first { !Tastatur.schwarz($0) && rahmen($0, size).contains(pt) }
    }
}

enum Tastennamen: String, CaseIterable, Identifiable {
    case alle = "Alle", nurC = "Nur C", keine = "Keine"
    var id: String { rawValue }
}

struct TastenHinweis { var p: Int; var hand: Hand; var finger: Int? }

func klaviaturZeichnen(_ ctx: GraphicsContext, _ size: CGSize, _ t: Tastatur, hinweise: [TastenHinweis], gedrueckt: [Int: Bool], namen: Tastennamen) {
    let r = Dictionary(hinweise.map { ($0.p, $0) }, uniquingKeysWith: { a, _ in a })
    ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Farbe.ebenholz))
    func fuellung(_ p: Int, _ schwarz: Bool) -> Color {
        if let ok = gedrueckt[p] { return ok ? Farbe.richtig : Farbe.falsch }
        if let h = r[p] { return Farbe.hand(h.hand) }
        return schwarz ? Farbe.ebenholz : .white
    }
    for p in t.von...t.bis where !Tastatur.schwarz(p) {
        let f = t.rahmen(p, size).insetBy(dx: 0.75, dy: 0)
        let markiert = gedrueckt[p] != nil || r[p] != nil
        let form = Path(roundedRect: CGRect(x: f.minX, y: -8, width: f.width, height: f.height + 5), cornerRadius: 6)
        ctx.fill(form, with: .color(fuellung(p, false)))
        let zeigen = namen == .alle || (namen == .nurC && p % 12 == 0)
        let finger = gedrueckt[p] == nil ? r[p]?.finger : nil
        if let n = finger {
            let d = min(40, f.width * 0.66), c = CGPoint(x: f.midX, y: size.height - d * 0.9 - (zeigen ? 26 : 10))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .color(.white))
            ctx.draw(Text("\(n)").font(.ui(d * 0.6, .bold)).foregroundStyle(Farbe.hand(r[p]!.hand)), at: c)
        }
        if zeigen {
            ctx.draw(Text(Ton.tastenname(p)).font(.ui(min(19, f.width * 0.34), p == 60 ? .bold : .medium))
                .foregroundStyle(markiert ? .white : p == 60 ? Farbe.tinte : Farbe.tinteLeise), at: .init(x: f.midX, y: size.height - 17))
        }
        if p == 60 && !markiert && f.width > 16 {   // das mittlere C als Orientierung
            ctx.fill(Path(ellipseIn: CGRect(x: f.midX - 4, y: size.height - 41, width: 8, height: 8)), with: .color(Farbe.filz))
        }
    }
    for p in t.von...t.bis where Tastatur.schwarz(p) {
        let f = t.rahmen(p, size)
        ctx.fill(Path(roundedRect: CGRect(x: f.minX - 1.5, y: -6, width: f.width + 3, height: f.height + 8), cornerRadius: 5), with: .color(Farbe.ebenholz))
        ctx.fill(Path(roundedRect: CGRect(x: f.minX, y: -6, width: f.width, height: f.height + 6), cornerRadius: 4), with: .color(fuellung(p, true)))
        if gedrueckt[p] == nil && r[p] == nil {
            ctx.fill(Path(roundedRect: CGRect(x: f.minX + f.width * 0.14, y: -6, width: f.width * 0.72, height: f.height - 4), cornerRadius: 3), with: .color(.white.opacity(0.09)))
        }
        if gedrueckt[p] == nil, let n = r[p]?.finger {
            let d = min(30, f.width * 0.8), c = CGPoint(x: f.midX, y: f.maxY - d * 0.8)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .color(.white))
            ctx.draw(Text("\(n)").font(.ui(d * 0.6, .bold)).foregroundStyle(Farbe.hand(r[p]!.hand)), at: c)
        }
    }
    // Filzstreifen, wie er hinter den Tasten liegt
    if size.height > 120 { ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 5)), with: .color(Farbe.filz)) }
}

/// Unbewegte Klaviatur für Erklärungen.
struct KlaviaturBild: View {
    var hinweise: [TastenHinweis]
    var gedrueckt: [Int: Bool] = [:]
    var namen: Tastennamen = .alle
    var bereich: ClosedRange<Int>? = nil
    var body: some View {
        let ps = hinweise.map(\.p)
        let t = bereich.map { Tastatur(von: $0.lowerBound, bis: $0.upperBound) } ?? Tastatur(umfang: (ps.min() ?? 60)...(ps.max() ?? 72))
        Canvas { ctx, size in klaviaturZeichnen(ctx, size, t, hinweise: hinweise, gedrueckt: gedrueckt, namen: namen) }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel("Klaviatur, markiert: " + ps.map(Ton.tastenname).joined(separator: ", "))
    }
}

/// Alle 88 Tasten klein, damit man den Ausschnitt am echten Klavier wiederfindet.
struct KlavierUebersicht: View {
    var tasten: [TastenHinweis]
    var body: some View {
        Canvas { ctx, size in
            let t = Tastatur(von: 21, bis: 108)
            let r = Dictionary(tasten.map { ($0.p, $0.hand) }, uniquingKeysWith: { a, _ in a })
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Farbe.ebenholz))
            for p in 21...108 where !Tastatur.schwarz(p) {
                ctx.fill(Path(t.rahmen(p, size).insetBy(dx: 0.5, dy: 0)), with: .color(r[p].map(Farbe.hand) ?? .white))
            }
            for p in 21...108 where Tastatur.schwarz(p) { ctx.fill(Path(t.rahmen(p, size)), with: .color(r[p].map(Farbe.hand) ?? Farbe.ebenholz)) }
            let c = t.rahmen(60, size)
            if r[60] == nil { ctx.fill(Path(ellipseIn: CGRect(x: c.midX - 2.5, y: size.height - 9, width: 5, height: 5)), with: .color(Farbe.filz)) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .accessibilityHidden(true)
    }
}

/// Nimmt mehrere Finger gleichzeitig entgegen, damit man auch ohne Klavier spielen kann.
struct TastenBeruehrung: UIViewRepresentable {
    var tastatur: Tastatur
    var taste: (Int, Int) -> Void

    final class Flaeche: UIView {
        var tastatur = Tastatur(von: 60, bis: 72)
        var taste: ((Int, Int) -> Void)?
        private var aktiv: [UITouch: Int] = [:]
        override init(frame: CGRect) { super.init(frame: frame); isMultipleTouchEnabled = true; backgroundColor = .clear }
        required init?(coder: NSCoder) { fatalError() }
        override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) {
            for x in t { if let p = tastatur.taste(x.location(in: self), bounds.size) { aktiv[x] = p; taste?(p, 88) } }
        }
        override func touchesMoved(_ t: Set<UITouch>, with e: UIEvent?) {
            for x in t {
                let p = tastatur.taste(x.location(in: self), bounds.size)
                if p != aktiv[x] { if let a = aktiv[x] { taste?(a, 0) }; aktiv[x] = p; if let p { taste?(p, 80) } }
            }
        }
        override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { for x in t { if let p = aktiv.removeValue(forKey: x) { taste?(p, 0) } } }
        override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) { touchesEnded(t, with: e) }
    }
    func makeUIView(context: Context) -> Flaeche { Flaeche() }
    func updateUIView(_ v: Flaeche, context: Context) { v.tastatur = tastatur; v.taste = taste }
}
