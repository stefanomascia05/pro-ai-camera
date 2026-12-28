import Foundation
import CoreGraphics

// Il "compositore" non vede l'immagine: riceve quello che Vision ha trovato e sceglie i ritagli migliori.
// Tutte le coordinate sono normalizzate 0...1 con origine in alto a sinistra, sull'immagine dritta.

enum TipoSoggetto: String, Codable {
    case persona, gruppo, animale, oggetto, scena
}

struct Scena {
    var rapporto: CGFloat = 0.75            // larghezza / altezza dell'immagine
    var volti: [CGRect] = []
    var corpi: [CGRect] = []
    var animali: [CGRect] = []
    var oggetti: [CGRect] = []              // salienza per oggetti
    var sagome: [CGRect] = []               // soggetti ritagliati dallo sfondo
    var musi: [CGRect] = []
    var attenzione: [CGRect] = []
    var sguardo: CGFloat = 0                // -1 guarda a sinistra, +1 a destra
    var orizzonte: CGFloat? = nil           // altezza 0...1
    var inclinazione: Double = 0            // gradi, positivo = pende a destra
    var mappa: Mappa? = nil
    var parole: [String] = []
    var lumaMedia: Double = 0.45
    var lumaSoggetto: Double? = nil
    var bruciati: Double = 0                // quota di pixel quasi bianchi
}

/// Mappa di salienza a bassa risoluzione, con somme cumulative per calcolare in fretta la massa in un rettangolo.
struct Mappa {
    let w: Int, h: Int
    private(set) var cumulata: [Double]
    let totale: Double

    init(w: Int, h: Int, valori: [Float]) {
        self.w = w
        self.h = h
        var c = [Double](repeating: 0, count: (w + 1) * (h + 1))
        for y in 0..<h {
            var riga = 0.0
            for x in 0..<w {
                riga += Double(max(0, valori[y * w + x]))
                c[(y + 1) * (w + 1) + x + 1] = c[y * (w + 1) + x + 1] + riga
            }
        }
        cumulata = c
        totale = max(1e-6, c[(w + 1) * (h + 1) - 1])
    }

    func massa(_ r: CGRect) -> Double {
        func ix(_ v: CGFloat, _ n: Int) -> Int { min(n, max(0, Int((v * CGFloat(n)).rounded()))) }
        let x0 = ix(r.minX, w), x1 = ix(r.maxX, w), y0 = ix(r.minY, h), y1 = ix(r.maxY, h)
        guard x1 > x0, y1 > y0 else { return 0 }
        let k = w + 1
        return (cumulata[y1 * k + x1] - cumulata[y0 * k + x1] - cumulata[y1 * k + x0] + cumulata[y0 * k + x0]) / totale
    }

    var baricentro: CGPoint {
        var sx = 0.0, sy = 0.0
        for y in 0..<h {
            for x in 0..<w {
                let m = massa(CGRect(x: CGFloat(x) / CGFloat(w), y: CGFloat(y) / CGFloat(h), width: 1 / CGFloat(w), height: 1 / CGFloat(h)))
                sx += m * (Double(x) + 0.5) / Double(w)
                sy += m * (Double(y) + 0.5) / Double(h)
            }
        }
        return CGPoint(x: sx, y: sy)
    }
}

enum Schema: String, Codable {
    case terziSinistra, terziDestra, centro, primoPiano, figuraIntera, respiro, cieloAmpio, primoTerreno, tutto

    var titolo: String {
        switch self {
        case .terziSinistra: return "Soggetto sul terzo sinistro"
        case .terziDestra: return "Soggetto sul terzo destro"
        case .centro: return "Soggetto al centro"
        case .primoPiano: return "Primo piano"
        case .figuraIntera: return "Figura intera"
        case .respiro: return "Spazio attorno al soggetto"
        case .cieloAmpio: return "Orizzonte basso, più cielo"
        case .primoTerreno: return "Orizzonte alto, più terra"
        case .tutto: return "Scena intera"
        }
    }
}

struct Inquadratura: Identifiable, Equatable {
    var id = UUID()
    var riquadro: CGRect
    var schema: Schema
    var punti: Double
    var manuale = false
    var titolo: String { manuale ? "Il tuo riquadro" : schema.titolo }
    /// Quanto ingrandire rispetto al ritaglio pieno con lo stesso rapporto.
    func ingrandimento(pieno: CGRect) -> CGFloat { pieno.width / max(0.01, riquadro.width) }
}

struct Soggetto {
    var rect: CGRect
    var fuoco: CGPoint          // dove deve cadere l'attenzione (occhi, muso, centro)
    var tipo: TipoSoggetto
    var volto: CGRect?
}

enum Compositore {
    static func soggetto(_ s: Scena) -> Soggetto? {
        func unione(_ r: [CGRect]) -> CGRect { r.dropFirst().reduce(r[0]) { $0.union($1) } }
        func area(_ r: CGRect) -> CGFloat { r.width * r.height }

        if !s.volti.isEmpty || !s.corpi.isEmpty {
            let voltoMax = s.volti.max { area($0) < area($1) }
            // I volti piccolissimi sullo sfondo non contano.
            let volti = s.volti.filter { area($0) > area(voltoMax!) * 0.22 }
            let corpoMax = s.corpi.max { area($0) < area($1) }
            let corpi = s.corpi.filter { area($0) > area(corpoMax!) * 0.25 }
            var tutto = (volti + corpi).isEmpty ? CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4) : unione(volti + corpi)
            if corpi.isEmpty, let v = voltoMax {
                // Solo il volto: si stima il busto.
                tutto = unione(volti.map { CGRect(x: $0.midX - $0.width * 1.15, y: $0.minY - $0.height * 0.35, width: $0.width * 2.3, height: $0.height * 2.9) })
                    .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                if tutto.isNull { tutto = v }
            }
            let fuoco: CGPoint
            if !volti.isEmpty {
                let u = unione(volti)
                fuoco = CGPoint(x: u.midX, y: u.minY + u.height * 0.42)
            } else {
                fuoco = CGPoint(x: tutto.midX, y: tutto.minY + tutto.height * 0.14)
            }
            let quanti = max(volti.count, corpi.count)
            return Soggetto(rect: tutto, fuoco: fuoco, tipo: quanti > 1 ? .gruppo : .persona, volto: volti.isEmpty ? nil : unione(volti))
        }
        if let a = s.animali.max(by: { area($0) < area($1) }) {
            let m = s.musi.first { a.intersects($0) && $0.height > a.height * 0.12 }
            let f = m.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: a.midX, y: a.minY + a.height * 0.36)
            return Soggetto(rect: a, fuoco: f, tipo: .animale, volto: m)
        }
        // Tra le sagome conta quella che attira di più lo sguardo; se sono vicine si prendono insieme.
        if !s.sagome.isEmpty {
            func peso(_ r: CGRect) -> Double { (s.mappa?.massa(r) ?? 0) + Double(area(r)) * 0.5 }
            let prima = s.sagome.max { peso($0) < peso($1) }!
            let tutte = unione(s.sagome.filter { peso($0) > peso(prima) * 0.45 && $0.insetBy(dx: -0.06, dy: -0.06).intersects(prima) })
            if area(tutte) < 0.80 { return Soggetto(rect: tutte, fuoco: CGPoint(x: tutte.midX, y: tutte.midY), tipo: .oggetto, volto: nil) }
        }
        if let o = s.oggetti.max(by: { area($0) < area($1) }), area(o) < 0.72 {
            return Soggetto(rect: o, fuoco: CGPoint(x: o.midX, y: o.midY), tipo: .oggetto, volto: nil)
        }
        if let t = s.attenzione.max(by: { area($0) < area($1) }), area(t) < 0.45 {
            return Soggetto(rect: t, fuoco: CGPoint(x: t.midX, y: t.midY), tipo: .oggetto, volto: nil)
        }
        return nil
    }

    /// Il ritaglio più grande con il rapporto richiesto, centrato.
    static func pieno(rapporto: CGFloat, immagine: CGFloat) -> CGRect {
        let w = min(1, rapporto / immagine), h = min(1, immagine / rapporto)
        return CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }

    static func candidati(_ s: Scena, rapporto: CGFloat) -> [Inquadratura] {
        let base = pieno(rapporto: rapporto, immagine: s.rapporto)
        let sog = soggetto(s)
        var out: [Inquadratura] = []
        let scale: [CGFloat] = [1, 0.88, 0.78, 0.68, 0.6, 0.52, 0.45, 0.38, 0.32]
        let fuoco = sog?.fuoco ?? s.mappa?.baricentro ?? CGPoint(x: 0.5, y: 0.5)
        let ancoreX: [CGFloat] = [1 / 3.0, 0.382, 0.5, 0.618, 2 / 3.0]
        var ancoreY: [CGFloat] = sog?.volto != nil || sog?.tipo == .persona ? [0.27, 1 / 3.0, 0.42] : [1 / 3.0, 0.5, 0.56, 2 / 3.0]
        if sog == nil { ancoreY = [1 / 3.0, 0.5, 2 / 3.0] }
        var visti = Set<String>()
        for k in scale {
            let w = base.width * k, h = base.height * k
            var origini: [CGPoint] = []
            for ax in ancoreX {
                for ay in ancoreY { origini.append(CGPoint(x: fuoco.x - w * ax, y: fuoco.y - h * ay)) }
                if let o = s.orizzonte {
                    for ay in [1 / 3.0, 2 / 3.0, 0.75] as [CGFloat] { origini.append(CGPoint(x: fuoco.x - w * ax, y: o - h * ay)) }
                }
            }
            if let r = sog?.rect {
                // Centrato sull'intero soggetto, non solo sul punto di fuoco.
                origini.append(CGPoint(x: r.midX - w / 2, y: r.midY - h / 2))
                origini.append(CGPoint(x: r.midX - w / 2, y: r.maxY + h * 0.06 - h))
            }
            for o in origini {
                let r = CGRect(x: min(1 - w, max(0, o.x)), y: min(1 - h, max(0, o.y)), width: w, height: h)
                let chiave = "\(Int(r.minX * 200)),\(Int(r.minY * 200)),\(Int(w * 200))"
                guard visti.insert(chiave).inserted else { continue }
                let (p, schema) = valuta(r, scala: k, scena: s, soggetto: sog)
                out.append(Inquadratura(riquadro: r, schema: schema, punti: p))
            }
        }
        return out.sorted { $0.punti > $1.punti }
    }

    /// Prende le migliori, evitando doppioni troppo simili.
    static func migliori(_ c: [Inquadratura], quante: Int) -> [Inquadratura] {
        var scelte: [Inquadratura] = []
        let ordinate = c.sorted { $0.punti > $1.punti }
        for i in ordinate {
            if let prima = ordinate.first, quante <= 3, i.punti < prima.punti - 1.7 { break }     // meglio poche che brutte
            if scelte.contains(where: { iou($0.riquadro, i.riquadro) > 0.62 || ($0.schema == i.schema && iou($0.riquadro, i.riquadro) > 0.45) }) { continue }
            scelte.append(i)
            if scelte.count == quante { break }
        }
        return scelte
    }

    static func iou(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        guard !i.isNull else { return 0 }
        let ai = i.width * i.height
        return ai / (a.width * a.height + b.width * b.height - ai)
    }

    private static func campana(_ x: Double, _ centro: Double, _ larghezza: Double) -> Double {
        exp(-pow((x - centro) / larghezza, 2))
    }

    static func valuta(_ r: CGRect, scala: CGFloat, scena s: Scena, soggetto: Soggetto?) -> (Double, Schema) {
        var p = 0.0
        var schema: Schema = .tutto
        func dentro(_ q: CGPoint) -> CGPoint { CGPoint(x: (q.x - r.minX) / r.width, y: (q.y - r.minY) / r.height) }

        if let g = soggetto {
            let f = dentro(g.fuoco)
            let i = g.rect.intersection(r)
            let tenuto = i.isNull ? 0 : Double(i.width * i.height / max(1e-6, g.rect.width * g.rect.height))
            let quota = Double((g.rect.width * g.rect.height) / (r.width * r.height))
            let persona = g.tipo == .persona || g.tipo == .gruppo

            // Il volto non si taglia mai; il corpo si può tagliare, ma non alle giunture.
            if let v = g.volto {
                let m = v.insetBy(dx: -v.width * 0.18, dy: -v.height * 0.30)
                if !r.contains(m.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))) { p -= 3 }
                let altezzaVolto = Double(v.height / r.height)
                let ideale = g.tipo == .gruppo ? 0.16 : (g.tipo == .animale ? 0.42 : 0.24)
                let ritratto = campana(altezzaVolto, ideale, 0.15)
                // Se la persona si vede tutta, la figura intera è un'alternativa forte al ritratto stretto.
                let alta = Double(g.rect.height / r.height)
                let intera = tenuto > 0.985 && persona && g.rect.maxY < 0.975 && altezzaVolto < 0.16 ? 1.45 * campana(alta, 0.80, 0.16) : 0
                p += max(ritratto, intera)
                if altezzaVolto > (g.tipo == .animale ? 0.7 : 0.45) { p -= 1.2 }
                let aria = Double((v.minY - r.minY) / r.height)
                p += 0.5 * campana(aria, 0.13, 0.08)
                if g.tipo == .animale { p -= (1 - tenuto) * 0.4 }
                if aria < 0.03 { p -= 0.8 }
            } else {
                p -= (1 - tenuto) * (persona ? 1.2 : 2.6)
                p += 1.1 * campana(quota, persona ? 0.36 : 0.32, 0.22)
                // Margine attorno al soggetto
                let margini = [g.rect.minX - r.minX, r.maxX - g.rect.maxX].map { Double($0 / r.width) } + [g.rect.minY - r.minY, r.maxY - g.rect.maxY].map { Double($0 / r.height) }
                if let m = margini.min(), m < 0.03 { p -= 0.5 }
            }
            if persona && tenuto < 0.97 {
                // Quanto corpo si vede: tagliare a metà coscia o alla vita va bene, a ginocchia e caviglie no.
                let visto = Double((min(r.maxY, g.rect.maxY) - g.rect.minY) / max(1e-6, g.rect.height))
                if g.rect.height > g.rect.width * 1.6 * s.rapporto || g.rect.height > 0.55 {
                    if (0.68...0.76).contains(visto) || (0.88...0.985).contains(visto) { p -= 0.55 }
                    if (0.52...0.64).contains(visto) || (0.36...0.47).contains(visto) { p += 0.18 }
                }
            }
            // Posizione
            let terzi = [1 / 3.0, 2 / 3.0]
            let dx = terzi.map { abs(Double(f.x) - $0) }.min()!
            let dy = terzi.map { abs(Double(f.y) - $0) }.min()!
            let suTerzi = 0.75 * campana(dx, 0, 0.055) + 0.45 * campana(dy, 0, 0.07)
            let cx = Double((g.rect.midX - r.minX) / r.width)
            let simmetrico = campana(cx, 0.5, 0.04)
            let centrale = simmetrico * (quota > 0.30 ? 0.95 : 0.60) + 0.25 * campana(Double(f.y), persona ? 0.33 : 0.5, 0.08)
            p += max(suTerzi, centrale)
            // Spazio davanti allo sguardo
            if abs(s.sguardo) > 0.25 {
                p += Double(s.sguardo) * (0.5 - Double(f.x)) * 1.6
            }
            if centrale >= suTerzi { schema = .centro } else { schema = f.x < 0.5 ? .terziSinistra : .terziDestra }
            if let v = g.volto, v.height / r.height > 0.27 { schema = .primoPiano }
            else if persona, tenuto > 0.97, g.rect.height / r.height > 0.55, g.volto.map({ $0.height / r.height < 0.2 }) ?? true { schema = .figuraIntera }
            else if quota < 0.12 { schema = .respiro }
        } else {
            // Paesaggio o scena senza soggetto: meglio tenere quasi tutto.
            p += 0.7 * Double(scala)
            if let m = s.mappa {
                let b = dentro(m.baricentro)
                p += 0.35 * max(campana(Double(b.x), 0.5, 0.08), max(campana(Double(b.x), 1 / 3.0, 0.07), campana(Double(b.x), 2 / 3.0, 0.07)))
            }
            schema = scala > 0.93 ? .tutto : .respiro
        }

        if let o = s.orizzonte {
            let y = Double((o - r.minY) / r.height)
            if (0.08...0.92).contains(y) {
                let basso = campana(y, 2 / 3.0, 0.06), alto = campana(y, 1 / 3.0, 0.06)
                p += (soggetto == nil ? 0.8 : 0.25) * max(basso, alto)
                if soggetto == nil {
                    p -= 0.35 * campana(y, 0.5, 0.05)
                    if basso > 0.5 { schema = .cieloAmpio } else if alto > 0.5 { schema = .primoTerreno }
                }
            } else if (0.0...1.0).contains(y) {
                p -= 0.3     // orizzonte schiacciato sul bordo
            }
        }

        if let m = s.mappa {
            let dentroMassa = m.massa(r)
            p += 0.9 * dentroMassa
            // Cose interessanti tagliate dal bordo distraggono.
            let b: CGFloat = 0.045
            let interno = r.insetBy(dx: r.width * b, dy: r.height * b)
            let bordo = (dentroMassa - m.massa(interno))
            p -= 1.1 * bordo
            // Equilibrio tra metà sinistra e destra
            let sinistra = m.massa(CGRect(x: r.minX, y: r.minY, width: r.width / 2, height: r.height))
            if dentroMassa > 1e-6 { p -= 0.12 * abs(2 * sinistra / dentroMassa - 1) }
        }
        // Ritagliare molto costa qualità.
        p -= 1.35 * pow(Double(1 - scala), 2)
        return (p, schema)
    }

    /// Consigli a parole che accompagnano l'inquadratura.
    static func consigli(_ s: Scena, scelta: Inquadratura, beccheggio: Double?) -> [String] {
        var c: [String] = []
        let sog = soggetto(s)
        if let ev = esposizione(s) {
            c.append(ev < 0 ? "Scurisci di \(numero(-ev)) EV" : "Schiarisci di \(numero(ev)) EV")
        }
        if abs(s.inclinazione) > 1.2 && abs(s.inclinazione) < 20 { c.append("Raddrizza l'orizzonte") }
        if let g = sog {
            let persona = g.tipo == .persona || g.tipo == .gruppo
            if persona, g.rect.maxY > 0.985, g.rect.height > 0.86, (g.volto?.height ?? 0) < 0.2 {
                c.append("Fai un passo indietro: i piedi sono al limite")
            } else if persona, let b = beccheggio, b < -14, g.rect.height > 0.45 {
                c.append("Abbassa il telefono all'altezza del petto")
            } else if g.tipo == .animale, let b = beccheggio, b < -20 {
                c.append("Scendi all'altezza dei suoi occhi")
            } else if g.tipo == .oggetto, g.rect.width * g.rect.height < 0.03 {
                c.append("Avvicinati: il soggetto è piccolo")
            }
        }
        return Array(c.prefix(2))
    }

    /// Correzione consigliata in EV, arrotondata a un terzo; nil se va già bene.
    static func esposizione(_ s: Scena) -> Double? {
        var ev = 0.0
        if let l = s.lumaSoggetto {
            if l < 0.30 { ev = min(1.3, log2(0.42 / max(0.05, l)) * 0.9) } else if l > 0.78 { ev = -min(1.0, log2(l / 0.66) * 1.6) }
        } else if s.bruciati > 0.10 {
            ev = -min(1.0, 0.33 + s.bruciati * 1.5)
        } else if s.lumaMedia < 0.16 {
            ev = 0.67
        }
        if s.bruciati > 0.18 && ev > 0.67 { ev = 0.67 }
        let t = (ev * 3).rounded() / 3
        return abs(t) < 0.3 ? nil : t
    }

    static func numero(_ v: Double) -> String { String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") }
}
