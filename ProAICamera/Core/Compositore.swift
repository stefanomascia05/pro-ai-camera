import Foundation
import CoreGraphics

// Il "compositore" ragiona come un fotografo: per ogni cosa interessante della scena immagina più scatti
// (primo piano, figura intera, dettaglio, soggetto piccolo nel posto...), li giudica e ne tiene pochi e diversi.
// Non vede l'immagine: riceve quello che Vision ha trovato. Le coordinate sono normalizzate 0...1 con origine
// in alto a sinistra, sull'immagine dritta.

enum TipoSoggetto: String, Codable {
    case persona, gruppo, animale, oggetto, scena
}

/// Una persona con i punti che servono a tagliarla bene (altezze 0...1, nil se non si vedono).
struct Persona {
    var volto: CGRect?
    var nuca: CGRect? = nil                 // di spalle: dove sarebbe il viso
    var viso: CGRect? { volto ?? nuca }
    var corpo: CGRect
    var sguardo: CGFloat = 0                // -1 guarda a sinistra, +1 a destra
    var anche: CGFloat?
    var ginocchia: CGFloat?
    var caviglie: CGFloat?
}

struct Scena {
    var rapporto: CGFloat = 0.75            // larghezza / altezza dell'immagine
    var persone: [Persona] = []
    var animali: [CGRect] = []
    var musi: [CGRect] = []
    var sagome: [CGRect] = []               // soggetti ritagliati dallo sfondo
    var oggetti: [CGRect] = []              // salienza per oggetti
    var orizzonte: CGFloat? = nil           // altezza 0...1
    var inclinazione: Double = 0            // gradi, positivo = pende a destra
    var simmetria: (x: CGFloat, forza: Double)? = nil
    var mappa: Mappa? = nil                 // dove cade lo sguardo
    var trama: Mappa? = nil                 // dove ci sono dettagli fini
    var parole: [String] = []
    var lumaMedia: Double = 0.45
    var lumaSoggetto: Double? = nil
    var bruciati: Double = 0                // quota di pixel quasi bianchi
}

/// Mappa a bassa risoluzione, con somme cumulative per calcolare in fretta la massa in un rettangolo.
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

    /// Quante volte più della media è piena la zona.
    func densita(_ r: CGRect) -> Double { massa(r) / max(1e-6, Double(r.width * r.height)) }

    /// Dove cade il peso dentro un rettangolo (0...1 rispetto al rettangolo) e quanta parte sta appoggiata ai bordi.
    func equilibrio(_ r: CGRect) -> (centro: CGPoint, bordo: Double) {
        var sx = 0.0, sy = 0.0, tot = 1e-9
        let n = 6
        for j in 0..<n {
            for i in 0..<n {
                let m = massa(CGRect(x: r.minX + r.width * CGFloat(i) / CGFloat(n), y: r.minY + r.height * CGFloat(j) / CGFloat(n), width: r.width / CGFloat(n), height: r.height / CGFloat(n)))
                sx += m * (Double(i) + 0.5) / Double(n)
                sy += m * (Double(j) + 0.5) / Double(n)
                tot += m
            }
        }
        let interno = massa(r.insetBy(dx: r.width * 0.08, dy: r.height * 0.08)), tutto = max(1e-9, massa(r))
        return (CGPoint(x: sx / tot, y: sy / tot), 1 - interno / tutto)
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

/// I tipi di scatto che sa immaginare.
enum Taglio: String, Codable, CaseIterable {
    case primissimoPiano, primoPiano, mezzoBusto, pianoAmericano, figuraIntera, ambientato
    case occhi, insieme, visi, muso, ritratto, animaleIntero
    case riempi, diLato, dettaglio, minimale, simmetrico
    case panorama, cieloAmpio, primoTerreno, stretto

    var titolo: String {
        switch self {
        case .primissimoPiano: return "Primissimo piano"
        case .primoPiano: return "Primo piano"
        case .mezzoBusto: return "Mezzo busto"
        case .pianoAmericano: return "Piano americano"
        case .figuraIntera: return "Figura intera"
        case .ambientato: return "Persona nel posto"
        case .occhi: return "Dettaglio del viso"
        case .insieme: return "Tutti insieme"
        case .visi: return "Solo i visi"
        case .muso: return "Solo il muso"
        case .ritratto: return "Ritratto"
        case .animaleIntero: return "Tutto intero"
        case .riempi: return "Riempi la foto"
        case .diLato: return "Soggetto di lato"
        case .dettaglio: return "Dettaglio"
        case .minimale: return "Piccolo nel vuoto"
        case .simmetrico: return "Simmetrica"
        case .panorama: return "Tutta la scena"
        case .cieloAmpio: return "Più cielo"
        case .primoTerreno: return "Più terra"
        case .stretto: return "Taglio stretto"
        }
    }

    var motivo: String {
        switch self {
        case .primissimoPiano: return "Solo il viso, con gli occhi in alto"
        case .primoPiano: return "Viso e spalle, sfondo più semplice"
        case .mezzoBusto: return "Taglio alla vita, il più naturale"
        case .pianoAmericano: return "Taglio a metà coscia, mai alle ginocchia"
        case .figuraIntera: return "Dalla testa ai piedi, con un po' d'aria"
        case .ambientato: return "Piccola nella scena: racconta il luogo"
        case .occhi: return "Così vicino che contano solo gli occhi"
        case .insieme: return "Tutti dentro, senza spazio sprecato"
        case .visi: return "Vicini: contano le espressioni"
        case .muso: return "Occhi e naso riempiono la foto"
        case .ritratto: return "Testa e petto, occhi in primo piano"
        case .animaleIntero: return "Dalla coda alle orecchie"
        case .riempi: return "Il soggetto occupa quasi tutto"
        case .diLato: return "Su un terzo, con spazio dall'altra parte"
        case .dettaglio: return "Il particolare più interessante"
        case .minimale: return "Tanto vuoto attorno: lo fa risaltare"
        case .simmetrico: return "Asse perfettamente al centro"
        case .panorama: return "Larga e in equilibrio"
        case .cieloAmpio: return "Orizzonte basso: il cielo è protagonista"
        case .primoTerreno: return "Orizzonte alto: conta quello che hai davanti"
        case .stretto: return "Toglie il superfluo e avvicina i piani"
        }
    }

    /// Quanto è forte in partenza, a parità di tutto il resto.
    fileprivate var forza: Double {
        switch self {
        case .primoPiano: return 1.00
        case .mezzoBusto, .insieme, .visi, .ritratto: return 0.95
        case .figuraIntera, .ambientato, .riempi, .diLato: return 0.88
        case .muso, .animaleIntero, .simmetrico: return 0.84
        case .primissimoPiano, .pianoAmericano: return 0.78
        case .dettaglio, .panorama, .cieloAmpio, .primoTerreno: return 0.74
        case .minimale, .stretto, .occhi: return 0.68
        }
    }
    fileprivate var diPersona: Bool { [.primissimoPiano, .primoPiano, .mezzoBusto, .pianoAmericano, .figuraIntera, .ambientato, .occhi, .insieme, .visi].contains(self) }
    var finestra: Bool { self == .stretto || self == .dettaglio }
}

struct Inquadratura: Identifiable, Equatable {
    var id = UUID()
    var riquadro: CGRect
    var taglio: Taglio
    var punti: Double
    var manuale = false
    var soggetto = -1                       // quale interesse riguarda
    var motivo = ""
    var fuoco: CGPoint? = nil               // dove mettere a fuoco, se non al centro
    var zoom: CGFloat = 1                   // zoom da raggiungere
    var titolo: String { manuale ? "Il tuo riquadro" : taglio.titolo }
}

/// Una cosa che vale la pena fotografare.
struct Interesse {
    var rect: CGRect
    var fuoco: CGPoint                      // dove deve cadere l'attenzione (occhi, muso, centro)
    var tipo: TipoSoggetto
    var volto: CGRect? = nil
    var persona: Persona? = nil
    var peso: Double = 0.5
}

enum Compositore {
    /// Cosa sa il compositore di com'è fatta la ripresa.
    struct Ripresa {
        var rapporto: CGFloat = 0.75                                    // larghezza / altezza della foto finale
        var vista = CGRect(x: 0, y: 0, width: 1, height: 1)             // quello che stavi inquadrando, dentro l'immagine analizzata
        var zoom: CGFloat = 1                                           // zoom mostrato quando l'immagine è stata presa
        var zoomMax: CGFloat = 15
        var lenti: [CGFloat] = [1]                                      // zoom a cui la qualità è piena
    }

    private static let unita = CGRect(x: 0, y: 0, width: 1, height: 1)
    private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }
    private static func unione(_ r: [CGRect]) -> CGRect { r.dropFirst().reduce(r[0]) { $0.union($1) } }
    private static func campana(_ x: Double, _ centro: Double, _ larghezza: Double) -> Double { exp(-pow((x - centro) / larghezza, 2)) }
    private static func coperto(_ r: CGRect, da q: CGRect) -> Double { Double(area(r.intersection(q)) / max(1e-9, area(r))) }

    static func iou(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = area(a.intersection(b))
        return i / max(1e-9, area(a) + area(b) - i)
    }

    /// Il ritaglio più grande con il rapporto richiesto, centrato.
    static func pieno(rapporto: CGFloat, immagine: CGFloat) -> CGRect {
        let w = min(1, rapporto / immagine), h = min(1, immagine / rapporto)
        return CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h)
    }

    /// Zoom che serve per ottenere quel riquadro.
    static func zoom(_ r: CGRect, _ p: Ripresa, immagine: CGFloat) -> CGFloat { p.zoom * pieno(rapporto: p.rapporto, immagine: immagine).width / max(0.01, r.width) }

    // MARK: Che cosa c'è di interessante

    static func interessi(_ s: Scena, vista: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> [Interesse] {
        var out: [Interesse] = []
        func pesa(_ r: CGRect, _ base: Double) -> Double {
            // Quello che stavi già guardando conta di più, ma non è l'unica possibilità.
            let c = CGPoint(x: r.midX, y: r.midY)
            let d = hypot(Double((c.x - vista.midX) / vista.width), Double((c.y - vista.midY) / vista.height))
            return base + 0.45 * (s.mappa?.massa(r) ?? 0.3) + 0.25 * min(1, Double(area(r)) * 5) + 0.40 * campana(d, 0, 0.55)
        }

        // Persone: chi è molto più piccolo della più grande sta sullo sfondo.
        func altezza(_ p: Persona) -> CGFloat { max(p.corpo.height, (p.viso?.height ?? 0) * 5) }
        let massima = s.persone.map(altezza).max() ?? 0
        let persone = s.persone.filter { altezza($0) > massima * 0.42 && altezza($0) > 0.05 }.sorted { altezza($0) > altezza($1) }
        func occhi(_ p: Persona) -> CGPoint {
            if let v = p.viso { return CGPoint(x: v.midX, y: v.minY + v.height * 0.42) }
            return CGPoint(x: p.corpo.midX, y: p.corpo.minY + p.corpo.height * 0.09)
        }
        if persone.count > 1 {
            // Il gruppo è fatto da chi sta abbastanza vicino agli altri.
            var gruppo = [persone[0]]
            for p in persone.dropFirst() {
                let u = unione(gruppo.map(\.corpo))
                if u.insetBy(dx: -p.corpo.width * 1.3, dy: -0.1).intersects(p.corpo) { gruppo.append(p) }
            }
            if gruppo.count > 1 {
                let r = unione(gruppo.map(\.corpo) + gruppo.compactMap(\.viso))
                let e = gruppo.map(occhi)
                let v = gruppo.compactMap(\.viso)
                out.append(Interesse(rect: r, fuoco: CGPoint(x: r.midX, y: e.map(\.y).reduce(0, +) / CGFloat(e.count)), tipo: .gruppo,
                                     volto: v.isEmpty ? nil : unione(v), persona: nil, peso: pesa(r, 0.80)))
            }
        }
        for p in persone.prefix(3) {
            let r = p.viso.map { p.corpo.union($0) } ?? p.corpo
            out.append(Interesse(rect: r, fuoco: occhi(p), tipo: .persona, volto: p.viso, persona: p, peso: pesa(r, persone.count > 1 ? 0.50 : 0.75)))
        }
        for a in s.animali.sorted(by: { area($0) > area($1) }).prefix(3) where area(a) > 0.004 {
            // Se lo scheletro dell'animale non si vede, il muso è dove cade di più lo sguardo.
            let m = s.musi.first { coperto($0, da: a.insetBy(dx: -0.03, dy: -0.03)) > 0.6 && $0.height > a.height * 0.12 } ?? musoStimato(a, s)
            let f = m.map { CGPoint(x: $0.midX, y: $0.minY + $0.height * 0.42) } ?? CGPoint(x: a.midX, y: a.minY + a.height * 0.30)
            out.append(Interesse(rect: a, fuoco: f, tipo: .animale, volto: m, peso: pesa(a, 0.62)))
        }
        // Oggetti: prima le sagome, più precise, poi la salienza. Niente doppioni.
        for (elenco, base) in [(s.sagome, 0.42), (s.oggetti, 0.30)] {
            for r in elenco.sorted(by: { area($0) > area($1) }).prefix(5) where area(r) > 0.003 && area(r) < 0.88 {
                if out.contains(where: { iou($0.rect, r) > 0.35 || coperto(r, da: $0.rect) > 0.75 }) { continue }
                out.append(Interesse(rect: r, fuoco: CGPoint(x: r.midX, y: r.midY), tipo: .oggetto, peso: pesa(r, base)))
            }
        }
        return Array(out.sorted { $0.peso > $1.peso }.prefix(6))
    }

    private static func musoStimato(_ a: CGRect, _ s: Scena) -> CGRect? {
        guard let m = s.mappa else { return nil }
        let h = 0.46 * min(a.height, a.width * s.rapporto), w = h / s.rapporto
        var migliore: (CGRect, Double)?
        for j in 0...8 {
            for i in 0...8 {
                let q = CGRect(x: a.minX + (a.width - w) * CGFloat(i) / 8, y: a.minY + (a.height - h) * CGFloat(j) / 8, width: w, height: h)
                let v = m.densita(q) * (1 - 0.03 * Double(j))
                if v > (migliore?.1 ?? 0) { migliore = (q, v) }
            }
        }
        guard let migliore, migliore.1 > 1.25 * m.densita(a) else { return nil }
        return migliore.0
    }

    /// Il soggetto principale, per fuoco e consigli.
    static func soggetto(_ s: Scena) -> Interesse? { interessi(s).first }

    // MARK: Gli scatti possibili

    /// Un'idea prima di essere sistemata: altezza del riquadro e punti in cui può cadere il fuoco.
    private struct Idea {
        var taglio: Taglio
        var altezza: CGFloat
        var punto: CGPoint                  // punto della scena da posizionare
        var x: [CGFloat]                    // dove metterlo nella foto, 0...1
        var y: [CGFloat]
    }

    private static func idee(_ g: Interesse, _ s: Scena, kx: CGFloat) -> [Idea] {
        var out: [Idea] = []
        let terzi: [CGFloat] = [1 / 3.0, 2 / 3.0]
        let r = g.rect, c = CGPoint(x: r.midX, y: r.midY)
        /// Altezza che contiene `q` lasciandogli la quota indicata in entrambe le direzioni.
        func conTiene(_ q: CGRect, _ quota: CGFloat, _ quotaX: CGFloat? = nil) -> CGFloat { max(q.height / quota, q.width / (quotaX ?? quota) / kx) }
        /// Chi guarda di lato ha bisogno di spazio davanti agli occhi.
        func lato(_ sguardo: CGFloat) -> [CGFloat] { sguardo > 0.25 ? [1 / 3.0] : (sguardo < -0.25 ? [2 / 3.0] : [1 / 3.0, 0.5, 2 / 3.0]) }

        switch g.tipo {
        case .persona:
            let p = g.persona, gu = p?.sguardo ?? 0
            let corpo = p?.corpo ?? r
            let stretto: [CGFloat] = [0.5 - 0.10 * max(-1, min(1, gu))]
            if let v = g.volto {
                let testa = min(v.minY - v.height * 0.32, corpo.minY)
                if p?.volto != nil {
                    out.append(Idea(taglio: .primissimoPiano, altezza: v.height / 0.50, punto: g.fuoco, x: stretto, y: [0.40, 0.44]))
                    if v.height > 0.22 { out.append(Idea(taglio: .occhi, altezza: v.height * 0.92, punto: g.fuoco, x: stretto, y: [0.36, 0.42])) }
                } else {
                    out.append(Idea(taglio: .primissimoPiano, altezza: v.height / 0.42, punto: g.fuoco, x: [0.5], y: [0.40, 0.44]))
                }
                out.append(Idea(taglio: .primoPiano, altezza: v.height / 0.29, punto: g.fuoco, x: stretto, y: [0.36, 0.40]))
                // Vita e metà coscia dallo scheletro; se non c'è si stimano dal viso.
                let vita = p?.anche.map { $0 - ($0 - v.maxY) * 0.12 } ?? (v.minY + v.height * 4.0)
                if vita < min(0.99, corpo.maxY + 0.02), vita > v.maxY + v.height {
                    let h = (vita - testa) / 0.91
                    out.append(Idea(taglio: .mezzoBusto, altezza: h, punto: CGPoint(x: g.fuoco.x, y: vita), x: lato(gu), y: [1.0]))
                }
                if let a = p?.anche, let k = p?.ginocchia, k < 0.99 {
                    let coscia = a + (k - a) * 0.50
                    out.append(Idea(taglio: .pianoAmericano, altezza: (coscia - testa) / 0.92, punto: CGPoint(x: g.fuoco.x, y: coscia), x: lato(gu), y: [1.0]))
                }
            }
            let alta = corpo.height
            let intera = corpo.maxY < 0.985 && (g.volto.map { alta > $0.height * 3.6 } ?? (corpo.height > corpo.width * 1.2 * s.rapporto))
            if intera {
                out.append(Idea(taglio: .figuraIntera, altezza: conTiene(corpo, 0.80), punto: CGPoint(x: corpo.midX, y: corpo.maxY), x: lato(gu), y: [0.92]))
                out.append(Idea(taglio: .ambientato, altezza: alta / 0.42, punto: CGPoint(x: corpo.midX, y: corpo.maxY), x: gu > 0.25 ? [1 / 3.0] : (gu < -0.25 ? [2 / 3.0] : terzi), y: [0.80, 0.88]))
            } else if let v = g.volto {
                out.append(Idea(taglio: .ambientato, altezza: v.height / 0.10, punto: g.fuoco, x: gu > 0.25 ? [1 / 3.0] : (gu < -0.25 ? [2 / 3.0] : terzi), y: [0.36, 0.42]))
            }
        case .gruppo:
            out.append(Idea(taglio: .insieme, altezza: conTiene(r, 0.88, 0.86), punto: c, x: [0.5], y: [0.5, 0.52]))
            if let v = g.volto {
                // Solo i visi, vicini: di solito è la foto di gruppo più bella.
                let q = v.insetBy(dx: -v.width * 0.16, dy: -v.height * 0.5)
                out.append(Idea(taglio: .visi, altezza: conTiene(q, 0.86, 0.90), punto: CGPoint(x: v.midX, y: v.midY), x: [0.5], y: [0.40, 0.46]))
            }
            out.append(Idea(taglio: .ambientato, altezza: r.height / 0.45, punto: CGPoint(x: r.midX, y: r.maxY), x: terzi + [0.5], y: [0.82, 0.88]))
        case .animale:
            if let v = g.volto {
                out.append(Idea(taglio: .muso, altezza: conTiene(v, 0.66), punto: g.fuoco, x: [0.5], y: [0.42]))
                out.append(Idea(taglio: .ritratto, altezza: conTiene(v, 0.38), punto: g.fuoco, x: [1 / 3.0, 0.5, 2 / 3.0], y: [0.36, 0.42]))
            }
            out.append(Idea(taglio: .animaleIntero, altezza: conTiene(r, 0.80, 0.82), punto: c, x: [0.5, 0.45, 0.55], y: [0.5, 0.54]))
            out.append(Idea(taglio: .ambientato, altezza: max(r.height / 0.36, r.width / 0.42 / kx), punto: c, x: terzi, y: [0.60, 0.66]))
        case .oggetto, .scena:
            out.append(Idea(taglio: .riempi, altezza: conTiene(r, 0.80, 0.80), punto: c, x: [0.5], y: [0.5]))
            out.append(Idea(taglio: .diLato, altezza: max(r.height / 0.56, r.width / 0.48 / kx), punto: c, x: terzi + [0.38, 0.62], y: [0.5, 0.58, 0.42]))
            out.append(Idea(taglio: .minimale, altezza: max(r.height / 0.24, r.width / 0.26 / kx), punto: c, x: terzi, y: terzi))
        }
        return out
    }

    /// Quanto è ben messo un peso: al centro o sui punti di forza dei terzi.
    private static func posizione(_ c: CGPoint) -> Double {
        let x = Double(c.x), y = Double(c.y)
        return [(0.5, 0.5, 0.9), (0.36, 0.40, 1.0), (0.64, 0.40, 1.0), (0.36, 0.60, 1.0), (0.64, 0.60, 1.0), (0.5, 0.40, 0.95), (0.5, 0.60, 0.95)]
            .map { $0.2 * campana(hypot(x - $0.0, y - $0.1), 0, 0.09) }.max()!
    }

    /// Finestre strette dentro la scena: particolari del soggetto o pezzi di panorama che stanno in piedi da soli.
    private static func finestre(_ s: Scena, _ g: [Interesse], kx: CGFloat, massima: CGFloat) -> [(CGRect, Taglio, Int)] {
        // Con una persona nella foto un pezzo di sfondo non interessa a nessuno.
        guard let m = s.mappa, !g.contains(where: { [.persona, .gruppo].contains($0.tipo) && $0.rect.height > 0.18 }) else { return [] }
        var out: [(CGRect, Taglio, Int, Double)] = []
        for k in [0.24, 0.32, 0.42, 0.54] as [CGFloat] {
            let h = massima * k, w = h * kx
            guard w < 0.98, h < 0.98 else { continue }
            var y: CGFloat = 0
            while y <= 1 - h + 1e-6 {
                var x: CGFloat = 0
                while x <= 1 - w + 1e-6 {
                    let r = CGRect(x: x, y: y, width: w, height: h)
                    // Dentro un oggetto grande è un dettaglio, altrimenti è un taglio stretto della scena.
                    let i = g.firstIndex { [.oggetto, .scena, .animale].contains($0.tipo) && area($0.rect) > area(r) * 1.6 && coperto(r, da: $0.rect) > 0.55 }
                    let vivo = g.contains { $0.tipo != .oggetto && $0.tipo != .scena && area($0.rect.intersection(r)) > area(r) * 0.02 }
                    // Di un animale interessa solo un particolare forte e vicino: gli occhi, non la coperta.
                    let animale = i.map { g[$0].tipo == .animale && $0 == 0 && area(g[$0].rect) > 0.30 && m.densita(r) > 2.4 } ?? false
                    if !vivo || animale {
                        let e = m.equilibrio(r)
                        let d = 0.55 * log2(max(0.2, m.densita(r))) + 0.35 * log2(max(0.2, s.trama?.densita(r) ?? 1))
                            + 0.7 * posizione(e.centro) - 1.6 * max(0, e.bordo - 0.20)
                        out.append((r, i == nil ? .stretto : .dettaglio, i ?? -1, d))
                    }
                    x += w * 0.16
                }
                y += h * 0.16
            }
        }
        // Le più ricche, distanti tra loro.
        var scelte: [(CGRect, Taglio, Int)] = []
        for o in out.sorted(by: { $0.3 > $1.3 }) {
            if scelte.contains(where: { iou($0.0, o.0) > 0.38 }) { continue }
            scelte.append((o.0, o.1, o.2))
            if scelte.count == 12 { break }
        }
        return scelte
    }

    static func candidati(_ s: Scena, _ p: Ripresa) -> [Inquadratura] {
        let kx = p.rapporto / s.rapporto                    // larghezza = altezza * kx, in coordinate normalizzate
        let massima = min(1, 1 / kx)
        // Oltre un certo punto lo zoom digitale rovina la foto.
        let stop = max(p.zoomMax, 1) / max(0.1, p.zoom)
        let minima = massima / min(stop, max(6, 3.0 * (p.lenti.max() ?? 1) / p.zoom))
        let g = interessi(s, vista: p.vista)
        var out: [Inquadratura] = []

        for (i, sog) in g.enumerated() {
            for idea in idee(sog, s, kx: kx) {
                var migliore: Inquadratura?
                for f in [1, 0.92, 1.10] as [CGFloat] {
                    let voluta = idea.altezza * f
                    // Un taglio che non ci sta diventa un altro taglio: lo proporrà qualcun altro.
                    guard voluta < massima * 1.10, voluta > minima * 0.9 else { continue }
                    let h = min(massima, max(minima, voluta)), w = h * kx
                    for ax in idea.x {
                        for ay in idea.y {
                            let o = CGPoint(x: idea.punto.x - w * ax, y: idea.punto.y - h * ay)
                            let r = CGRect(x: min(1 - w, max(0, o.x)), y: min(1 - h, max(0, o.y)), width: w, height: h)
                            let errore = Double(hypot((r.minX - o.x) / w, (r.minY - o.y) / h))
                            let v = giudica(r, idea.taglio, sog, s, g, p, errore: errore) - (f == 1 ? 0 : 0.02)
                            if v > (migliore?.punti ?? -.infinity) { migliore = Inquadratura(riquadro: r, taglio: idea.taglio, punti: v, soggetto: i, fuoco: sog.fuoco) }
                        }
                    }
                }
                if let migliore { out.append(migliore) }
            }
        }

        // La scena intera: orizzonte su un terzo, oppure tutto in equilibrio.
        for k in [1, 0.86] as [CGFloat] {
            let h = massima * k, w = h * kx
            var posti: [(CGPoint, Taglio)] = []
            let b = g.first?.fuoco ?? s.mappa?.baricentro ?? CGPoint(x: 0.5, y: 0.5)
            for ax in [1 / 3.0, 0.5, 2 / 3.0] as [CGFloat] {
                if let o = s.orizzonte {
                    posti.append((CGPoint(x: b.x - w * ax, y: o - h * 0.68), .cieloAmpio))
                    posti.append((CGPoint(x: b.x - w * ax, y: o - h * 0.32), .primoTerreno))
                }
                posti.append((CGPoint(x: b.x - w * ax, y: b.y - h * 0.5), .panorama))
            }
            for (o, t) in posti {
                let r = CGRect(x: min(1 - w, max(0, o.x)), y: min(1 - h, max(0, o.y)), width: w, height: h)
                out.append(Inquadratura(riquadro: r, taglio: t, punti: giudica(r, t, nil, s, g, p, errore: Double(abs(r.minY - o.y) / h) * (t == .panorama ? 0.2 : 1))))
            }
        }

        // Una persona dritta è sempre simmetrica: conta solo la simmetria del posto.
        if let sim = s.simmetria, sim.forza > (g.first?.persona == nil ? 0.42 : 0.62) {
            for k in [1, 0.8, 0.62, 0.46] as [CGFloat] {
                let h = massima * k, w = h * kx, x = sim.x - w / 2
                guard x > -0.01, x + w < 1.01 else { continue }
                for ay in [0.42, 0.5, 0.58] as [CGFloat] {
                    let r = CGRect(x: min(1 - w, max(0, x)), y: min(1 - h, max(0, (g.first?.rect.midY ?? 0.5) - h * ay)), width: w, height: h)
                    out.append(Inquadratura(riquadro: r, taglio: .simmetrico, punti: giudica(r, .simmetrico, nil, s, g, p, errore: 0) + 0.3 * (sim.forza - 0.5), soggetto: g.isEmpty ? -1 : 0))
                }
            }
        }

        for (r, t, i) in finestre(s, g, kx: kx, massima: massima) where r.height >= minima {
            out.append(Inquadratura(riquadro: r, taglio: t, punti: giudica(r, t, i < 0 ? nil : g[i], s, g, p, errore: 0), soggetto: i))
        }

        return out.map {
            var n = alleLenti($0, s, p)
            n.zoom = zoom(n.riquadro, p, immagine: s.rapporto)
            if n.fuoco == nil, !n.taglio.finestra { n.fuoco = g.first?.fuoco }
            if let f = n.fuoco, !n.riquadro.contains(f) { n.fuoco = nil }
            return n
        }.sorted { $0.punti > $1.punti }
    }

    /// Se lo zoom è quasi quello di un obiettivo si usa proprio quello: la foto è più nitida.
    private static func alleLenti(_ i: Inquadratura, _ s: Scena, _ p: Ripresa) -> Inquadratura {
        let z = zoom(i.riquadro, p, immagine: s.rapporto)
        guard let l = p.lenti.min(by: { abs(log2($0 / z)) < abs(log2($1 / z)) }), abs(log2(l / z)) < 0.14, l >= p.zoom * 0.999 else { return i }
        let k = z / l, r = i.riquadro, w = r.width * k, h = r.height * k
        guard w <= 1.0001, h <= 1.0001 else { return i }
        var n = i
        n.riquadro = CGRect(x: min(1 - w, max(0, r.midX - w / 2)), y: min(1 - h, max(0, r.midY - h / 2)), width: w, height: h)
        // I tagli del corpo sono ancorati in basso: ingrandendo non devono scendere fino alle giunture.
        if [.mezzoBusto, .pianoAmericano].contains(i.taglio) { n.riquadro.origin.y = min(1 - h, max(0, r.maxY - h)) }
        return n
    }

    // MARK: Il giudizio

    private static func giudica(_ r: CGRect, _ t: Taglio, _ g: Interesse?, _ s: Scena, _ tutti: [Interesse], _ p: Ripresa, errore: Double) -> Double {
        var v = t.forza
        // Più la foto è lontana da come la si voleva, peggio è.
        v -= min(1.5, errore * 1.6)
        if let g { v += 0.45 * (g.peso - 0.9) }

        // Persone, animali e oggetti tagliati a metà dal bordo.
        for (i, a) in tutti.enumerated() {
            let dentro = coperto(a.rect, da: r)
            guard dentro > 0.04, dentro < 0.96 else { continue }
            let suo = g.map { iou($0.rect, a.rect) > 0.9 } ?? false
            let parte = g.map { area(a.rect.intersection($0.rect)) > area(a.rect) * 0.6 } ?? false
            if suo || (parte && t.diPersona) { continue }           // il taglio del proprio soggetto è voluto
            if t == .dettaglio { continue }
            let grave = a.tipo == .oggetto ? 0.30 : 0.70
            v -= grave * min(dentro, 1 - dentro) * 2 * min(1, 1.6 - Double(i) * 0.2)
        }
        // Un viso non si taglia mai, tranne che nel primissimo piano.
        var visi: [(CGRect, Double)] = s.persone.compactMap { p in p.volto.map { ($0, 1.0) } ?? p.nuca.map { ($0, 0.45) } }
        if t != .dettaglio { visi += s.musi.map { ($0, 1.0) } }
        for (q, quanto) in visi where t != .occhi {
            let d = coperto(q, da: r)
            if d > 0.05 && d < 0.985 { v -= t == .primissimoPiano ? 0.5 * quanto : quanto }
        }
        // Un ginocchio, una caviglia o un polso sul bordo stonano.
        if let c = g?.persona, t.diPersona {
            for y in [c.ginocchia, c.caviglie].compactMap({ $0 }) where abs((y - r.maxY) / r.height) < 0.035 { v -= 0.45 }
            if t == .mezzoBusto || t == .primoPiano, let f = g?.volto, (f.minY - f.height * 0.30 - r.minY) / r.height < 0 { v -= 0.25 }
        }

        if let m = s.mappa {
            let dentro = max(1e-6, m.massa(r)), interno = m.massa(r.insetBy(dx: r.width * 0.06, dy: r.height * 0.06))
            // Quello che attira lo sguardo deve stare dentro, non appoggiato ai bordi.
            v -= 0.55 * max(0, (dentro - interno) / dentro - 0.18)
            if let g, t != .dettaglio {
                // Distrazioni: roba che attira l'occhio e non è il soggetto.
                let sua = m.massa(g.rect.intersection(r).isNull ? .zero : g.rect.intersection(r))
                v -= (t == .ambientato || t == .minimale ? 0.18 : 0.30) * max(0, 1 - sua / dentro - 0.35)
            }
            if t.finestra {
                let e = m.equilibrio(r)
                v += 0.40 * posizione(e.centro) - 0.24 - 1.1 * max(0, e.bordo - 0.22)
            }
            if g == nil || t == .dettaglio {
                // Una finestra senza niente di forte dentro non è una foto.
                v += 0.16 * max(-1.5, min(1.5, log2(max(0.1, m.densita(r)))))
                let b = (x: Double((m.baricentro.x - r.minX) / r.width), y: 0.0)
                if t == .panorama { v += 0.12 * [0.5, 1 / 3.0, 2 / 3.0].map { campana(b.x, $0, 0.07) }.max()! }
            }
            let mezza = m.massa(CGRect(x: r.minX, y: r.minY, width: r.width / 2, height: r.height)) / dentro
            if t == .panorama || t == .simmetrico || t == .insieme { v -= 0.22 * abs(2 * mezza - 1) }
        }
        if let d = s.trama {
            if t == .dettaglio || t == .stretto { v += 0.10 * max(-2, min(1.5, log2(max(0.1, d.densita(r))))) }
            if t == .minimale, let g {
                // Il vuoto dev'essere davvero vuoto.
                let fuori = max(0, d.massa(r) - d.massa(g.rect.intersection(r).isNull ? .zero : g.rect.intersection(r))) / max(1e-6, Double(area(r) - area(g.rect.intersection(r))))
                v += 0.35 * max(-1, min(1, 0.75 - fuori))
            }
        }

        if let o = s.orizzonte {
            let y = Double((o - r.minY) / r.height)
            if y > 0 && y < 1 {
                if y < 0.07 || y > 0.93 { v -= 0.25 }
                if g == nil || t == .ambientato || t == .minimale {
                    v += 0.14 * max(campana(y, 2 / 3.0, 0.07), campana(y, 1 / 3.0, 0.07)) - 0.10 * campana(y, 0.5, 0.05)
                }
                // L'orizzonte non deve tagliare la testa.
                if let f = g?.volto, t.diPersona, o > f.minY, o < f.maxY { v -= 0.12 }
            }
        }

        // Qualità: oltre l'obiettivo più vicino si ingrandiscono i pixel.
        let z = zoom(r, p, immagine: s.rapporto), lente = p.lenti.filter { $0 <= z * 1.05 }.max() ?? p.lenti.min() ?? 1
        v -= 0.24 * max(0, log2(Double(z / lente)) - 0.45)
        // L'ultragrandangolo deforma ed è meno nitido: si usa se serve davvero.
        if z < 0.9, p.zoom / p.vista.width > 0.9 { v -= 0.14 }

        // Proporre quello che stavi già inquadrando non serve a niente.
        v -= 0.75 * max(0, Double(iou(r, attuale(p, immagine: s.rapporto))) - 0.55) / 0.45
        return v
    }

    /// La foto che verrebbe scattando subito.
    static func attuale(_ p: Ripresa, immagine: CGFloat) -> CGRect {
        let b = pieno(rapporto: p.rapporto, immagine: immagine)
        return CGRect(x: p.vista.minX + b.minX * p.vista.width, y: p.vista.minY + b.minY * p.vista.height, width: b.width * p.vista.width, height: b.height * p.vista.height)
    }

    // MARK: La scelta

    /// Poche idee, buone e davvero diverse: per soggetto, per tipo di taglio e per zoom.
    static func migliori(_ c: [Inquadratura], quante: Int, _ p: Ripresa = Ripresa(), minimo: Double = 0.75, finestre: Int = 2) -> [Inquadratura] {
        guard let prima = c.max(by: { $0.punti < $1.punti }) else { return [] }
        var scelte = [prima], resto = c.filter { $0.id != prima.id && $0.punti > prima.punti - minimo }
        func somiglia(_ a: Inquadratura, _ b: Inquadratura) -> Double {
            let i = Double(iou(a.riquadro, b.riquadro))
            var v = i > 0.60 ? 2 : i * 0.9
            if a.taglio == b.taglio { v += a.soggetto == b.soggetto ? 0.55 : 0.18 }
            if abs(log2(Double(a.riquadro.width / b.riquadro.width))) < 0.35 { v += 0.12 }
            return v
        }
        func sfoltisci() {
            let strette = scelte.filter { $0.taglio.finestra }.count, larghe = scelte.filter { [.panorama, .cieloAmpio, .primoTerreno].contains($0.taglio) }.count
            resto.removeAll { q in
                (q.taglio.finestra && strette >= finestre) || (larghe >= 2 && [.panorama, .cieloAmpio, .primoTerreno].contains(q.taglio))
                    || scelte.contains { iou($0.riquadro, q.riquadro) > ($0.taglio.finestra && q.taglio.finestra ? 0.20 : 0.60) }
                    || (finestre < 4 && q.taglio == .dettaglio && scelte.contains { $0.taglio == .dettaglio && $0.soggetto == q.soggetto && abs(log2(Double($0.riquadro.width / q.riquadro.width))) < 0.3 })
            }
        }
        sfoltisci()
        while scelte.count < quante, !resto.isEmpty {
            let v = resto.map { q in q.punti - 0.75 * scelte.map { somiglia(q, $0) }.max()! }
            guard let i = v.indices.max(by: { v[$0] < v[$1] }), v[i] > prima.punti - minimo - 0.35, v[i] > -0.6 else { break }
            scelte.append(resto.remove(at: i))
            sfoltisci()
        }
        return scelte
    }

    // MARK: Consigli a parole

    /// Quello che uno zoom non può fare: spostarsi, abbassarsi, girarsi.
    static func consigli(_ s: Scena, _ p: Ripresa, beccheggio: Double?) -> [String] {
        var c: [String] = []
        let g = soggetto(s)
        let persona = g?.tipo == .persona || g?.tipo == .gruppo
        let controluce = persona && (s.lumaSoggetto ?? 1) < 0.30 && s.lumaMedia > 0.42
        if let ev = esposizione(s) { c.append(ev < 0 ? "Scurisci di \(numero(-ev)) EV" : "Schiarisci di \(numero(ev)) EV") }
        if controluce { c.append("Sei in controluce: gira attorno finché la luce gli arriva sul viso") }
        // Da vicino (meno di 80 cm circa) col grandangolo il viso si deforma.
        if let v = g?.persona?.volto, p.zoom / max(0.02, v.height) < (s.rapporto < 1 ? 5 : 3.4), p.zoom <= 1.05 { c.append("Fai un passo indietro e usa lo zoom: il viso viene più naturale") }
        if let b = beccheggio, let g {
            if persona, b < -16, g.rect.height > 0.30 { c.append("Abbassa il telefono all'altezza del petto") }
            if g.tipo == .animale, b < -18 { c.append("Scendi all'altezza dei suoi occhi") }
            if g.tipo == .oggetto, cibo(s), b > -65, b < -20 { c.append("Prova anche dall'alto, col telefono piatto") }
        }
        if s.orizzonte != nil, area(g?.rect ?? .zero) < 0.25, abs(s.inclinazione) > 2, abs(s.inclinazione) < 15 { c.append("Raddrizza l'orizzonte") }
        // Una scena larga in verticale perde i lati, e viceversa.
        if let g, g.tipo != .persona {
            let lungo = Double(g.rect.width * s.rapporto / g.rect.height)
            if p.rapporto < 1 && lungo > 1.9 && g.rect.width > 0.7 { c.append("Prova in orizzontale: il soggetto è largo") }
            if p.rapporto > 1 && lungo < 0.45 && g.rect.height > 0.7 { c.append("Prova in verticale: il soggetto è alto") }
        }
        return Array(c.prefix(3))
    }

    private static func cibo(_ s: Scena) -> Bool {
        s.parole.contains { ["food", "coffee", "drink", "dessert", "fruit", "vegetable", "bread", "meat", "pizza", "salad", "plate", "bowl", "cup", "tableware"].contains($0) }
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

    /// "2×", "2,4×", ",5×": come nell'app Fotocamera.
    static func testoZoom(_ z: CGFloat) -> String {
        let v = (Double(z) * 10).rounded() / 10
        let t = v == v.rounded() ? "\(Int(v))" : numero(v)
        return (t.hasPrefix("0,") ? String(t.dropFirst()) : t) + "×"
    }
}
