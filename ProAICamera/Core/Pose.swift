import Foundation
import CoreGraphics
import Vision

struct Posa: Decodable, Identifiable, Hashable {
    struct Figura: Decodable, Hashable {
        var lean, sh, hip, head: Double
        var aU, aF, bU, bF, aT, aS, bT, bS: Double
        var sw, hw: Double
        var len: [String: Double]
        var x, scale: Double
        var turn: Int
    }
    var id: String
    var cat: String
    var nome: String
    var nota: String
    var figure: [Figura]
    var prop: String?
    var taglio: String

    static let tutte: [Posa] = {
        guard let u = Bundle.main.url(forResource: "pose", withExtension: "json"), let d = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([Posa].self, from: d)) ?? []
    }()
    static let categorie = ["In piedi", "Seduti", "In movimento", "Mezzo busto", "In coppia"]
}

/// Posizione delle giunture in "teste" (y verso l'alto, 0 = terra).
struct Scheletro {
    var j: [String: CGPoint] = [:]
    var angoloTesta: Double = 0
    var s: CGFloat = 1

    init(_ g: Posa.Figura) {
        let s = CGFloat(g.scale)
        self.s = s
        func l(_ k: String, _ d: CGFloat) -> CGFloat { d * CGFloat(g.len[k] ?? 1) * s }
        func v(_ a: Double, _ r: CGFloat) -> CGPoint { CGPoint(x: sin(a * .pi / 180) * r, y: -cos(a * .pi / 180) * r) }
        func piu(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
        func lati(_ c: CGPoint, _ w: CGFloat, _ gradi: Double) -> (CGPoint, CGPoint) {
            let a = gradi * .pi / 180
            return (CGPoint(x: c.x - cos(a) * w, y: c.y + sin(a) * w), CGPoint(x: c.x + cos(a) * w, y: c.y - sin(a) * w))
        }
        let lean = g.lean * .pi / 180
        let t = l("torso", 2.35)
        var p: [String: CGPoint] = ["hip": .zero]
        let collo = CGPoint(x: sin(lean) * t, y: cos(lean) * t)
        p["neck"] = collo
        let spalle = lati(collo, 0.82 * CGFloat(g.sw) * s, g.lean - g.sh)
        p["aSh"] = spalle.0
        p["bSh"] = spalle.1
        let anche = lati(.zero, 0.46 * CGFloat(g.hw) * s, -g.hip)
        p["aHip"] = anche.0
        p["bHip"] = anche.1
        angoloTesta = g.lean + g.head
        let h = angoloTesta * .pi / 180
        p["headBase"] = piu(collo, CGPoint(x: sin(h) * 0.32 * s, y: cos(h) * 0.32 * s))
        p["head"] = piu(collo, CGPoint(x: sin(h) * 0.86 * s, y: cos(h) * 0.86 * s))
        for (c, u, f, th, sn, fuori) in [("a", g.aU, g.aF, g.aT, g.aS, -1.0), ("b", g.bU, g.bF, g.bT, g.bS, 1.0)] {
            p[c + "El"] = piu(p[c + "Sh"]!, v(u, l(c + "U", 1.32)))
            p[c + "Wr"] = piu(p[c + "El"]!, v(f, l(c + "F", 1.15)))
            p[c + "Ha"] = piu(p[c + "Wr"]!, v(f, 0.42 * s))
            p[c + "Kn"] = piu(p[c + "Hip"]!, v(th, l(c + "T", 1.85)))
            p[c + "An"] = piu(p[c + "Kn"]!, v(sn, l(c + "S", 1.75)))
            p[c + "To"] = piu(p[c + "An"]!, CGPoint(x: fuori * 0.30 * Double(s), y: -0.20 * Double(s)))
        }
        let terra = min(p["aTo"]!.y, p["bTo"]!.y, -0.45 * s)
        for (k, q) in p { j[k] = CGPoint(x: q.x + CGFloat(g.x), y: q.y - terra) }
    }

    subscript(_ k: String) -> CGPoint { j[k] ?? .zero }

    var limiti: CGRect {
        var r = CGRect(origin: self["head"], size: .zero).insetBy(dx: -0.45 * s, dy: -0.58 * s)
        for q in j.values { r = r.union(CGRect(origin: q, size: .zero).insetBy(dx: -0.22 * s, dy: -0.12 * s)) }
        return r
    }
}

/// Confronta le persone nell'inquadratura con la posa scelta.
enum ConfrontoPosa {
    /// Angoli dei segmenti di una persona, 0 = verso il basso, 90 = verso destra di chi guarda.
    typealias Angoli = [String: Double]

    static func persone(_ b: CVPixelBuffer, _ orientamento: CGImagePropertyOrientation = .up) -> [(angoli: Angoli, x: CGFloat)] {
        let r = VNDetectHumanBodyPoseRequest()
        try? VNImageRequestHandler(cvPixelBuffer: b, orientation: orientamento).perform([r])
        return (r.results ?? []).compactMap { angoli($0, larghezza: CGFloat(CVPixelBufferGetWidth(b)), altezza: CGFloat(CVPixelBufferGetHeight(b))) }
    }

    private static func angoli(_ o: VNHumanBodyPoseObservation, larghezza: CGFloat, altezza: CGFloat) -> (Angoli, CGFloat)? {
        guard let p = try? o.recognizedPoints(.all) else { return nil }
        let nomi: [(String, VNHumanBodyPoseObservation.JointName)] = [
            ("collo", .neck), ("sS", .leftShoulder), ("sG", .leftElbow), ("sP", .leftWrist), ("sA", .leftHip), ("sK", .leftKnee), ("sC", .leftAnkle),
            ("dS", .rightShoulder), ("dG", .rightElbow), ("dP", .rightWrist), ("dA", .rightHip), ("dK", .rightKnee), ("dC", .rightAnkle),
        ]
        var q: [String: CGPoint] = [:]
        for (k, n) in nomi {
            if let v = p[n], v.confidence > 0.25 { q[k] = CGPoint(x: v.location.x * larghezza, y: v.location.y * altezza) }
        }
        return angoli(q)
    }

    /// Punti con y verso l'alto; "s" e "d" sono sinistra e destra della persona.
    static func angoli(_ q: [String: CGPoint]) -> (Angoli, CGFloat)? {
        guard let ls = q["sS"] ?? q["collo"], let rs = q["dS"] ?? q["collo"] else { return nil }
        // "a" è il lato che chi guarda vede a sinistra.
        let destroASinistra = rs.x <= ls.x
        var a: Angoli = [:]
        for (lato, chi) in [("a", destroASinistra ? "d" : "s"), ("b", destroASinistra ? "s" : "d")] {
            for (k, i, j) in [("U", "S", "G"), ("F", "G", "P"), ("T", "A", "K"), ("S", "K", "C")] {
                if let da = q[chi + i], let al = q[chi + j] { a[lato + k] = Double(atan2(al.x - da.x, -(al.y - da.y))) * 180 / .pi }
            }
        }
        return a.count >= 2 ? (a, (ls.x + rs.x) / 2) : nil
    }

    static func punteggio(_ g: Posa.Figura, _ a: Angoli, soloBusto: Bool) -> Double {
        let segmenti: [(String, Double, Double)] = [
            ("aU", g.aU, 1.2), ("aF", g.aF, 1.0), ("bU", g.bU, 1.2), ("bF", g.bF, 1.0),
            ("aT", g.aT, 1.0), ("aS", g.aS, 0.7), ("bT", g.bT, 1.0), ("bS", g.bS, 0.7),
        ]
        var somma = 0.0, pesi = 0.0
        for (k, voluto, peso) in segmenti {
            if soloBusto && (k.hasSuffix("T") || k.hasSuffix("S")) { continue }
            guard let v = a[k] else {
                somma += 0.35 * peso * 0.4      // non visibile: conta poco
                pesi += peso * 0.4
                continue
            }
            var d = abs(v - voluto).truncatingRemainder(dividingBy: 360)
            if d > 180 { d = 360 - d }
            somma += peso * max(0, 1 - max(0, d - 8) / 50)
            pesi += peso
        }
        return pesi > 0 ? somma / pesi : 0
    }

    static func specchiata(_ g: Posa.Figura) -> Posa.Figura {
        var s = g
        (s.aU, s.bU) = (-g.bU, -g.aU)
        (s.aF, s.bF) = (-g.bF, -g.aF)
        (s.aT, s.bT) = (-g.bT, -g.aT)
        (s.aS, s.bS) = (-g.bS, -g.aS)
        s.lean = -g.lean; s.head = -g.head; s.sh = -g.sh; s.hip = -g.hip; s.x = -g.x
        var l = g.len
        for k in ["U", "F", "T", "S"] { l["a" + k] = g.len["b" + k]; l["b" + k] = g.len["a" + k] }
        s.len = l
        return s
    }

    static func confronta(_ posa: Posa, specchio: Bool, _ persone: [(angoli: Angoli, x: CGFloat)]) -> Double? {
        guard !persone.isEmpty else { return nil }
        let figure = (specchio ? posa.figure.map(specchiata) : posa.figure).sorted { $0.x < $1.x }
        let ordinate = persone.sorted { $0.x < $1.x }
        let busto = posa.taglio == "busto"
        if figure.count == 1 { return ordinate.map { punteggio(figure[0], $0.angoli, soloBusto: busto) }.max() }
        guard ordinate.count >= figure.count else { return punteggio(figure[0], ordinate[0].angoli, soloBusto: busto) * 0.5 }
        return zip(figure, ordinate).map { punteggio($0, $1.angoli, soloBusto: busto) }.reduce(0, +) / Double(figure.count)
    }
}

/// Disegna la sagoma di una posa (bianca su trasparente).
enum DisegnoPosa {
    struct Sagoma {
        var immagine: CGImage
        /// Rettangolo coperto dall'immagine, in "teste" (y verso l'alto).
        var campo: CGRect
    }

    static func sagoma(_ posa: Posa, specchio: Bool = false, puntiPerTesta u: CGFloat = 60) -> Sagoma? {
        let figure = (specchio ? posa.figure.map(ConfrontoPosa.specchiata) : posa.figure)
        let ossa = figure.map(Scheletro.init)
        guard var campo = ossa.first?.limiti else { return nil }
        for o in ossa.dropFirst() { campo = campo.union(o.limiti) }
        if posa.taglio == "busto" {
            let sotto = (ossa.map { $0["hip"].y }.min() ?? 0) - 0.1
            campo = CGRect(x: campo.minX, y: sotto, width: campo.width, height: campo.maxY - sotto)
        }
        campo = campo.insetBy(dx: -0.12, dy: posa.taglio == "busto" ? 0 : -0.12)
        let W = Int(campo.width * u), H = Int(campo.height * u)
        guard W > 0, H > 0, let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: u, y: u)
        c.translateBy(x: -campo.minX, y: -campo.minY)
        c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        c.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        for (i, o) in ossa.enumerated() {
            c.saveGState()
            if i > 0 {
                // La figura davanti "buca" quella dietro con un contorno, così restano leggibili entrambe.
                c.setBlendMode(.destinationOut)
                figura(c, o, figure[i], bordo: 0.11)
                c.setBlendMode(.normal)
            }
            c.beginTransparencyLayer(auxiliaryInfo: nil)
            figura(c, o, figure[i], bordo: 0)
            c.endTransparencyLayer()
            c.restoreGState()
        }
        guard let img = c.makeImage() else { return nil }
        return Sagoma(immagine: img, campo: campo)
    }

    private static let gamba: [(String, String, CGFloat, CGFloat)] = [("Hip", "Kn", 0.40, 0.27), ("Kn", "An", 0.26, 0.15), ("An", "To", 0.16, 0.11)]
    private static let braccio: [(String, String, CGFloat, CGFloat)] = [("Sh", "El", 0.25, 0.18), ("El", "Wr", 0.18, 0.12), ("Wr", "Ha", 0.13, 0.10)]

    private static func figura(_ c: CGContext, _ o: Scheletro, _ g: Posa.Figura, bordo: CGFloat) {
        let s = o.s
        func arto(_ p: CGPoint, _ q: CGPoint, _ r1: CGFloat, _ r2: CGFloat) {
            let a = atan2(q.y - p.y, q.x - p.x)
            let m = CGMutablePath()
            m.addArc(center: p, radius: r1, startAngle: a + .pi / 2, endAngle: a + 3 * .pi / 2, clockwise: false)
            m.addArc(center: q, radius: r2, startAngle: a - .pi / 2, endAngle: a + .pi / 2, clockwise: false)
            m.closeSubpath()
            c.addPath(m)
            c.fillPath()
        }
        func catena(_ lato: String, _ pezzi: [(String, String, CGFloat, CGFloat)], taglia: Bool) {
            if taglia && bordo == 0 {
                c.setBlendMode(.destinationOut)
                for (a, b, r1, r2) in pezzi { arto(o[lato + a], o[lato + b], (r1 + 0.09) * s, (r2 + 0.09) * s) }
                c.setBlendMode(.normal)
            }
            for (a, b, r1, r2) in pezzi { arto(o[lato + a], o[lato + b], (r1 + bordo) * s, (r2 + bordo) * s) }
        }
        catena("a", gamba, taglia: false)
        catena("b", gamba, taglia: true)
        let busto = CGMutablePath()
        busto.addLines(between: [o["aSh"], o["bSh"], o["bHip"], o["aHip"]])
        busto.closeSubpath()
        c.setLineJoin(.round)
        c.setLineWidth((0.5 + 2 * bordo) * s)
        c.addPath(busto)
        c.drawPath(using: .fillStroke)
        arto(o["neck"], o["headBase"], (0.24 + bordo) * s, (0.2 + bordo) * s)
        c.saveGState()
        c.translateBy(x: o["head"].x, y: o["head"].y)
        c.rotate(by: -CGFloat(o.angoloTesta) * .pi / 180)
        c.fillEllipse(in: CGRect(x: -(0.42 + bordo) * s, y: -(0.54 + bordo) * s, width: 2 * (0.42 + bordo) * s, height: 2 * (0.54 + bordo) * s))
        c.restoreGState()
        for l in g.turn == 1 ? ["b", "a"] : ["a", "b"] { catena(l, braccio, taglia: true) }
    }
}
