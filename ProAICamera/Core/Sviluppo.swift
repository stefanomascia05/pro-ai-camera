import Foundation
import simd

typealias RGB = SIMD3<Float>

// Tutta la parte "colore" è una funzione pura RGB -> RGB, che poi diventa un cubo LUT per Core Image.

@inline(__always) func inLineare(_ v: Float) -> Float {
    v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
}
@inline(__always) func inGamma(_ v: Float) -> Float {
    v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055
}
@inline(__always) func inLineare(_ c: RGB) -> RGB { RGB(inLineare(c.x), inLineare(c.y), inLineare(c.z)) }
@inline(__always) func inGamma(_ c: RGB) -> RGB { RGB(inGamma(max(0, c.x)), inGamma(max(0, c.y)), inGamma(max(0, c.z))) }

enum OKLab {
    static func da(_ c: RGB) -> RGB {   // c lineare
        let l = cbrtf(max(0, 0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z))
        let m = cbrtf(max(0, 0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z))
        let s = cbrtf(max(0, 0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z))
        return RGB(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                   1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                   0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }
    static func a(_ c: RGB) -> RGB {    // restituisce lineare
        let l0 = c.x + 0.3963377774 * c.y + 0.2158037573 * c.z
        let m0 = c.x - 0.1055613458 * c.y - 0.0638541728 * c.z
        let s0 = c.x - 0.0894841775 * c.y - 1.2914855480 * c.z
        let l = l0 * l0 * l0, m = m0 * m0 * m0, s = s0 * s0 * s0
        return RGB(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                   -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                   -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }
}

/// Curva monotona passante per i punti, campionata in tabella.
struct Tabella {
    static let n = 512
    var v: [Float]
    let identita: Bool

    init(_ punti: [PuntoCurva]) {
        let p = punti.sorted { $0.x < $1.x }
        identita = p.count == 2 && p[0] == PuntoCurva(0, 0) && p[1] == PuntoCurva(1, 1)
        v = [Float](repeating: 0, count: Tabella.n)
        guard p.count >= 2 else {
            for i in 0..<Tabella.n { v[i] = Float(i) / Float(Tabella.n - 1) }
            return
        }
        // Interpolazione di Fritsch–Carlson
        let k = p.count
        var d = [Float](repeating: 0, count: k - 1)
        for i in 0..<(k - 1) { d[i] = (p[i + 1].y - p[i].y) / max(1e-5, p[i + 1].x - p[i].x) }
        var m = [Float](repeating: 0, count: k)
        m[0] = d[0]
        m[k - 1] = d[k - 2]
        if k > 2 {
            for i in 1..<(k - 1) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 }
        }
        for i in 0..<(k - 1) {
            if d[i] == 0 { m[i] = 0; m[i + 1] = 0; continue }
            let a = m[i] / d[i], b = m[i + 1] / d[i]
            let s = a * a + b * b
            if s > 9 {
                let t = 3 / s.squareRoot()
                m[i] = t * a * d[i]
                m[i + 1] = t * b * d[i]
            }
        }
        var j = 0
        for i in 0..<Tabella.n {
            let x = Float(i) / Float(Tabella.n - 1)
            if x <= p[0].x { v[i] = p[0].y; continue }
            if x >= p[k - 1].x { v[i] = p[k - 1].y; continue }
            while j < k - 2 && x > p[j + 1].x { j += 1 }
            let h = max(1e-5, p[j + 1].x - p[j].x)
            let t = (x - p[j].x) / h
            let t2 = t * t, t3 = t2 * t
            let y0 = (2 * t3 - 3 * t2 + 1) * p[j].y + (t3 - 2 * t2 + t) * h * m[j]
            let y1 = (-2 * t3 + 3 * t2) * p[j + 1].y + (t3 - t2) * h * m[j + 1]
            v[i] = min(1, max(0, y0 + y1))
        }
    }

    @inline(__always) func callAsFunction(_ x: Float) -> Float {
        let f = min(1, max(0, x)) * Float(Tabella.n - 1)
        let i = min(Tabella.n - 2, Int(f))
        return v[i] + (v[i + 1] - v[i]) * (f - Float(i))
    }
}

/// Applica un blocco di regolazioni `Colore`.
struct Stadio {
    let c: Colore
    let luce: Tabella, rosso: Tabella, verde: Tabella, blu: Tabella
    let curvaAttiva: Bool, bandeAttive: Bool, ruoteAttive: Bool
    let matrice: simd_float3x3?
    let offOmbre: SIMD2<Float>, offMedi: SIMD2<Float>, offLuci: SIMD2<Float>
    private static let angoli: [Float] = Tinta.allCases.map(\.gradi)

    init(_ c: Colore) {
        self.c = c
        luce = Tabella(c.curve.luce)
        rosso = Tabella(c.curve.rosso)
        verde = Tabella(c.curve.verde)
        blu = Tabella(c.curve.blu)
        curvaAttiva = !(luce.identita && rosso.identita && verde.identita && blu.identita)
        bandeAttive = c.bande.contains { !$0.neutra }
        ruoteAttive = !(c.ruotaOmbre.neutra && c.ruotaMedi.neutra && c.ruotaLuci.neutra)

        if c.calibrazione.neutra {
            matrice = nil
        } else {
            func primario(_ base: RGB, _ tinta: Float, _ sat: Float) -> RGB {
                var lab = OKLab.da(base)
                let ang = tinta * 0.45
                let y = lab.y * cosf(ang) - lab.z * sinf(ang)
                let z = lab.y * sinf(ang) + lab.z * cosf(ang)
                lab.y = y * (1 + sat * 0.6)
                lab.z = z * (1 + sat * 0.6)
                return OKLab.a(lab)
            }
            let k = c.calibrazione
            var r = primario(RGB(1, 0, 0), k.rossoTinta, k.rossoSat)
            var g = primario(RGB(0, 1, 0), k.verdeTinta, k.verdeSat)
            var b = primario(RGB(0, 0, 1), k.bluTinta, k.bluSat)
            // Il grigio deve restare grigio.
            let somma = r + g + b
            r /= somma; g /= somma; b /= somma
            matrice = simd_float3x3(columns: (r, g, b))
        }
        func off(_ r: Ruota) -> SIMD2<Float> {
            let a = r.tinta * 2 * .pi
            return SIMD2(cosf(a), sinf(a)) * r.forza * 0.11
        }
        offOmbre = off(c.ruotaOmbre)
        offMedi = off(c.ruotaMedi)
        offLuci = off(c.ruotaLuci)
    }

    @inline(__always) private func tono(_ x0: Float) -> Float {
        var x = x0
        if c.contrasto > 0 {
            let p: Float = 0.46, k = 1 + c.contrasto * 0.9
            x = x < p ? p * powf(max(0, x) / p, k) : 1 - (1 - p) * powf(max(0, 1 - x) / (1 - p), k)
        } else if c.contrasto < 0 {
            x = 0.46 + (x - 0.46) * (1 + c.contrasto * 0.45)
        }
        let u = 1 - x
        if c.ombre != 0 { x += c.ombre * 0.105 * (x * u * u * u) / 0.1055 }
        if c.luci != 0 { x += c.luci * 0.105 * (x0 * x0 * x0 * (1 - x0)) / 0.1055 - (c.luci < 0 ? -c.luci * 0.05 * x0 * x0 * x0 : 0) }
        if c.bianchi != 0 { x += c.bianchi * 0.16 * x * x * x }
        if c.neri != 0 { let q = u * u; x += c.neri * 0.09 * q * q }
        return min(1, max(0, x))
    }

    func resto(_ colore: RGB) -> RGB {
        var x = RGB(tono(colore.x), tono(colore.y), tono(colore.z))
        if curvaAttiva {
            x = RGB(rosso(luce(x.x)), verde(luce(x.y)), blu(luce(x.z)))
        }
        let serveLab = matrice != nil || bandeAttive || ruoteAttive || c.saturazione != 0 || c.vividezza != 0
        if serveLab {
            var l = inLineare(x)
            if let matrice { l = simd_max(matrice * l, RGB(repeating: 0)) }
            var lab = OKLab.da(l)
            var croma = (lab.y * lab.y + lab.z * lab.z).squareRoot()
            if bandeAttive && croma > 1e-4 {
                var g = atan2f(lab.z, lab.y) * 180 / .pi
                if g < 0 { g += 360 }
                let angoli = Stadio.angoli
                let n = angoli.count
                var i = n - 1
                for j in 0..<n where g >= angoli[j] { i = j }
                let k = (i + 1) % n
                let g0 = angoli[i]
                var g1 = angoli[k]
                if g1 <= g0 { g1 += 360 }
                var gg = g
                if gg < g0 { gg += 360 }
                var t = (gg - g0) / (g1 - g0)
                t = t * t * (3 - 2 * t)
                let a = c.bande[i], b = c.bande[k]
                let peso = min(1, croma / 0.05)
                let dT = (a.tinta * (1 - t) + b.tinta * t) * 0.55 * peso
                let dS = (a.saturazione * (1 - t) + b.saturazione * t) * peso
                let dL = (a.luce * (1 - t) + b.luce * t) * min(1, croma / 0.14)
                let y = lab.y * cosf(dT) - lab.z * sinf(dT)
                let z = lab.y * sinf(dT) + lab.z * cosf(dT)
                let s = max(0, 1 + dS)
                lab.y = y * s
                lab.z = z * s
                lab.x = min(1, max(0, lab.x + dL * 0.16))
                croma *= s
            }
            if c.saturazione != 0 || c.vividezza != 0 {
                let v = c.vividezza * (1 - min(1, croma / 0.22)) * 0.8
                let s = max(0, 1 + c.saturazione + v)
                lab.y *= s
                lab.z *= s
            }
            if ruoteAttive {
                let L = lab.x
                let po = powf(max(0, 1 - L), 1.6), pl = powf(max(0, L), 1.8)
                let pm = max(0, 1 - abs(L - 0.55) / 0.45)
                // Neri e bianchi puri restano quasi neutri.
                let tieni = min(1, L / 0.12) * min(1, (1.02 - L) / 0.10)
                let o = (offOmbre * po + offMedi * pm + offLuci * pl) * max(0, tieni)
                lab.y += o.x
                lab.z += o.y
                lab.x = min(1, max(0, L + (c.ruotaOmbre.luce * po + c.ruotaMedi.luce * pm + c.ruotaLuci.luce * pl) * 0.12 * min(1, L / 0.1)))
            }
            x = inGamma(rientra(lab))
        }
        if c.sbiadito != 0 {
            let f = c.sbiadito
            x = RGB(repeating: 0.13 * f) + x * (1 - 0.19 * f)
        }
        return simd_clamp(x, RGB(repeating: 0), RGB(repeating: 1))
    }

}

/// Se un colore esce dalla gamma lo desatura quanto basta, senza cambiare tinta né luminosità.
func rientra(_ lab: RGB) -> RGB {
    let l = min(1, lab.x)
    let rgb = OKLab.a(RGB(l, lab.y, lab.z))
    if rgb.min() >= -0.0005 && rgb.max() <= 1.0005 { return simd_clamp(rgb, RGB(repeating: 0), RGB(repeating: 1)) }
    var basso: Float = 0, alto: Float = 1
    for _ in 0..<9 {
        let k = (basso + alto) / 2
        let r = OKLab.a(RGB(l, lab.y * k, lab.z * k))
        if r.min() >= -0.0005 && r.max() <= 1.0005 { basso = k } else { alto = k }
    }
    return simd_clamp(OKLab.a(RGB(l, lab.y * basso, lab.z * basso)), RGB(repeating: 0), RGB(repeating: 1))
}

/// Primo passo, uguale per tutti: dai dati lineari (anche oltre il bianco, come nei RAW) ai valori 0...1.
/// Esposizione e bilanciamento agiscono sulla luce vera; le alte luci rientrano con una spalla morbida.
struct Base {
    let guadagni: RGB
    let bianco: Float           // valore lineare che diventa bianco pieno
    let ginocchio: Float

    init(_ c: Colore, tetto: Float) {
        let m = powf(2, c.esposizione)
        let g = Base.bilancia(c.temperatura, c.verdeMagenta)
        guadagni = g * m
        bianco = max(1, max(1, tetto) * m * g.max())
        // Con "Alte luci" negativo la compressione parte prima e recupera più dettaglio.
        ginocchio = 0.5 * (1 + min(0, c.luci) * 0.6)
    }

    static func bilancia(_ t: Float, _ g: Float) -> RGB {
        var k = RGB(1 + 0.30 * t, 1 - 0.18 * g, 1 - 0.34 * t)
        k += RGB(0.05 * g, 0, 0.05 * g)
        return k / max(0.2, simd_dot(k, RGB(0.2126, 0.7152, 0.0722)))
    }

    var neutra: Bool { bianco <= 1.0001 && simd_distance(guadagni, RGB(repeating: 1)) < 1e-4 }

    @inline(__always) func spalla(_ x: Float) -> Float {
        guard bianco > 1.0001, x > ginocchio else { return min(1, max(0, x)) }
        let s = (bianco - ginocchio) / (1 - ginocchio)
        let t = min(1, (x - ginocchio) / (bianco - ginocchio))
        return ginocchio + (1 - ginocchio) * (s * t / (1 + (s - 1) * t))
    }

    func applica(_ l: RGB) -> RGB {
        let v = simd_max(l, RGB(repeating: 0)) * guadagni
        return inGamma(RGB(spalla(v.x), spalla(v.y), spalla(v.z)))
    }

    /// Tabella per CIColorCurves: ingresso codificato sRGB da 0 a `dominio`, uscita 0...1.
    func tabella(_ n: Int, dominio: Float) -> Data {
        var d = [Float](repeating: 0, count: n * 3)
        for i in 0..<n {
            let o = applica(RGB(repeating: inLineare(dominio * Float(i) / Float(n - 1))))
            d[i * 3] = o.x
            d[i * 3 + 1] = o.y
            d[i * 3 + 2] = o.z
        }
        return d.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

/// La pellicola: riceve e restituisce valori sRGB 0...1.
struct Emulsione {
    private let f: Film
    private let luce: Tabella, rosso: Tabella, verde: Tabella, blu: Tabella
    private let guadagni: RGB?
    private let dT: [Float], dS: [Float], dL: [Float]
    private let conBande: Bool, conViraggio: Bool
    private let vO: SIMD2<Float>, vM: SIMD2<Float>, vL: SIMD2<Float>
    private static let angoli: [Float] = Tinta.allCases.map(\.gradi)

    init(_ f: Film) {
        self.f = f
        luce = Tabella(f.luce)
        rosso = Tabella(f.rosso)
        verde = Tabella(f.verde)
        blu = Tabella(f.blu)
        guadagni = f.caldo != 0 || f.magenta != 0 ? Base.bilancia(f.caldo, f.magenta) : nil
        dT = Tinta.allCases.map { (f.bande[$0]?.x ?? 0) * .pi / 180 }
        dS = Tinta.allCases.map { f.bande[$0]?.y ?? 0 }
        dL = Tinta.allCases.map { f.bande[$0]?.z ?? 0 }
        conBande = !f.bande.isEmpty
        conViraggio = f.ombre.y != 0 || f.medi.y != 0 || f.luci.y != 0
        func v(_ r: SIMD2<Float>) -> SIMD2<Float> { SIMD2(cosf(r.x * .pi / 180), sinf(r.x * .pi / 180)) * r.y * 0.11 }
        vO = v(f.ombre)
        vM = v(f.medi)
        vL = v(f.luci)
    }

    @inline(__always) private func limita(_ x: Float) -> Float { min(1, max(0, x)) }
    @inline(__always) private func gradi(_ y: Float, _ x: Float) -> Float {
        let g = atan2f(y, x) * 180 / .pi
        return g < 0 ? g + 360 : g
    }

    func applica(_ c: RGB) -> RGB {
        var l = inLineare(c)
        let partenza = OKLab.da(l)
        if let guadagni { l *= guadagni }
        if let m = f.mono {
            l = RGB(repeating: limita(simd_dot(l, m)))
        } else if f.densita != 1 {
            // Densità dei coloranti: allontana i canali tra loro in scala logaritmica.
            let e: Float = 0.004
            let d = RGB(-log10f(max(0, l.x) + e), -log10f(max(0, l.y) + e), -log10f(max(0, l.z) + e))
            let media = simd_dot(d, RGB(0.30, 0.50, 0.20))
            let k = RGB(repeating: media) + (d - media) * f.densita
            l = simd_max(RGB(powf(10, -k.x) - e, powf(10, -k.y) - e, powf(10, -k.z) - e), RGB(repeating: 0))
        }
        var x = inGamma(simd_clamp(l, RGB(repeating: 0), RGB(repeating: 1)))
        x = RGB(rosso(luce(x.x)), verde(luce(x.y)), blu(luce(x.z)))
        var lab = OKLab.da(inLineare(x))
        let colore = f.mono == nil

        if colore {
            let croma = (lab.y * lab.y + lab.z * lab.z).squareRoot()
            var forza: Float = 1
            if conBande && croma > 1e-4 {
                let g = gradi(lab.z, lab.y)
                let a = Emulsione.angoli
                let n = a.count
                var i = n - 1
                for j in 0..<n where g >= a[j] { i = j }
                let k = (i + 1) % n
                let g0 = a[i]
                let g1 = a[k] <= g0 ? a[k] + 360 : a[k]
                var t = ((g < g0 ? g + 360 : g) - g0) / (g1 - g0)
                t = t * t * (3 - 2 * t)
                func tra(_ v: [Float]) -> Float { v[i] * (1 - t) + v[k] * t }
                let w = min(1, croma / 0.05)
                // La zona degli incarnati si sposta meno delle altre.
                let p = expf(-powf((g - 55) / 20, 2)) * limita((croma - 0.02) / 0.03) * limita((0.17 - croma) / 0.05) * limita((lab.x - 0.35) / 0.15)
                let tieni = 1 - 0.6 * p
                let r = tra(dT) * w * tieni
                forza = max(0, 1 + tra(dS) * w * tieni)
                let y = lab.y * cosf(r) - lab.z * sinf(r), z = lab.y * sinf(r) + lab.z * cosf(r)
                lab = RGB(limita(lab.x + tra(dL) * 0.16 * min(1, croma / 0.14) * tieni), y * forza, z * forza)
            }
            var s = 1 + f.saturazione
            s *= 1 - f.satOmbre * powf(limita((0.32 - lab.x) / 0.32), 1.3)
            s *= 1 - f.satLuci * powf(limita((lab.x - 0.80) / 0.20), 1.2)
            lab.y *= s
            lab.z *= s
        }
        if conViraggio {
            let L = lab.x
            let o = vO * powf(max(0, 1 - L), 1.6) + vM * max(0, 1 - abs(L - 0.55) / 0.45) + vL * powf(max(0, L), 2.2)
            let t = min(1, L / 0.14) * limita((1.015 - L) / 0.09)
            lab.y += o.x * t
            lab.z += o.y * t
        }
        if colore {
            let ci = (partenza.y * partenza.y + partenza.z * partenza.z).squareRoot()
            let hi = gradi(partenza.z, partenza.y)
            let w = expf(-powf((hi - 54) / 19, 2)) * limita((ci - 0.018) / 0.025) * limita((0.150 - ci) / 0.045) * limita((partenza.x - 0.30) / 0.15) * f.pelle
            let co = (lab.y * lab.y + lab.z * lab.z).squareRoot(), ho = atan2f(lab.z, lab.y)
            var cn = co + (min(co, ci * f.cromaPelle) - co) * w
            var dh = (hi + f.tintaPelle) * .pi / 180 - ho
            dh = atan2f(sinf(dh), cosf(dh))
            let hn = ho + dh * w * 0.6
            // I coloranti veri hanno un limite: i colori elettrici si comprimono invece di gridare.
            let T = f.tettoCroma
            if cn > T { let q = cn - T; cn = T + q / (1 + q / 0.075) }
            lab.y = cn * cosf(hn)
            lab.z = cn * sinf(hn)
        }
        return inGamma(rientra(lab))
    }
}

/// Secondo passo: pellicola e regolazioni dell'utente, riunite in un cubo LUT.
struct Sviluppo {
    let utente: Stadio
    let film: Emulsione?
    let stile: Stadio?
    let forza: Float

    init(colore: Colore, look: Look, forza: Float, stile: Colore? = nil) {
        utente = Stadio(colore)
        film = forza > 0 ? look.film.map(Emulsione.init) : nil
        self.stile = forza > 0 ? stile.map(Stadio.init) : nil
        self.forza = forza
    }
    init(_ r: Ricetta) {
        self.init(colore: r.colore, look: Look.trova(r.look), forza: r.forzaLook, stile: r.look == Ricetta.copiato ? r.stile : nil)
    }

    func applica(_ ingresso: RGB) -> RGB {
        var x = ingresso
        if let film { x += (film.applica(x) - x) * forza }
        if let stile { x += (stile.resto(x) - x) * forza }
        return utente.resto(x)
    }

    /// Cubo per CIColorCube: il rosso varia più velocemente.
    func cubo(_ n: Int) -> Data {
        var dati = [Float](repeating: 1, count: n * n * n * 4)
        let passo = 1 / Float(n - 1)
        dati.withUnsafeMutableBufferPointer { p in
            let base = SendabilePuntatore(p.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: n) { b in
                var i = b * n * n * 4
                for g in 0..<n {
                    for r in 0..<n {
                        let o = applica(RGB(Float(r) * passo, Float(g) * passo, Float(b) * passo))
                        base.p[i] = o.x
                        base.p[i + 1] = o.y
                        base.p[i + 2] = o.z
                        i += 4
                    }
                }
            }
        }
        return dati.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

private struct SendabilePuntatore: @unchecked Sendable {
    let p: UnsafeMutablePointer<Float>
    init(_ p: UnsafeMutablePointer<Float>) { self.p = p }
}
