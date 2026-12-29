import Foundation
import CoreGraphics
import simd

/// Ricava da una foto di riferimento le regolazioni che ne imitano toni e colori: curva, viraggi, saturazione, tinte.
/// Il risultato è un normale blocco `Colore`, quindi si può dosare, salvare come look ed esportare in LUT.
enum CopiaStile {
    static func colore(da riferimento: CGImage, per foto: CGImage) -> Colore? {
        guard let r = campioni(riferimento), let t = campioni(foto) else { return nil }
        var c = Colore()
        c.curve.luce = curva(r, t)

        let labR = r.map(lab)
        let crome = labR.map(croma).sorted()
        let bianconero = crome[crome.count * 95 / 100] < 0.02
        if bianconero { c.saturazione = -1 } else {
            // Quanto è colorato nel complesso, guardando i colori più pieni e non le superfici grigie.
            let dopo = sviluppa(t, c).map(croma).sorted()
            // Metà del confronto è con una foto tipica: un soggetto molto acceso non deve ingannare.
            let k = crome[crome.count * 80 / 100] / (0.45 * dopo[dopo.count * 80 / 100] + 0.55 * 0.085)
            c.saturazione = min(0.28, max(-0.42, (k - 1) * 0.5))
            bande(&c, labR, sviluppa(t, c))
        }
        // Dominanti di ombre, mezzi toni e luci: contano solo le zone quasi grigie del riferimento, che rivelano il viraggio
        // e non i colori della scena. Si cercano i viraggi che danno la stessa tinta a una scala di grigi.
        let meta = medie(labR), grigi = (2...30).map { RGB(repeating: Float($0) / 32) }
        var o = [SIMD2<Float>](repeating: .zero, count: 3)
        for _ in 0..<8 {
            let ora = medie(sviluppa(grigi, c), prudente: false)
            for z in 0..<3 {
                o[z] += (meta[z] - ora[z]) * 0.6
                let l = simd_length(o[z]), m: Float = 0.055
                if l > m { o[z] *= m / l }
            }
            c.ruotaOmbre = ruota(o[0])
            c.ruotaMedi = ruota(o[1])
            c.ruotaLuci = ruota(o[2])
        }
        return c
    }

    private static func ruota(_ v: SIMD2<Float>) -> Ruota {
        let l = simd_length(v)
        guard l > 0.0015 else { return Ruota() }
        var a = atan2f(v.y, v.x) / (2 * .pi)
        if a < 0 { a += 1 }
        return Ruota(tinta: a, forza: min(1, l / 0.11))
    }

    private static func lab(_ c: RGB) -> RGB { OKLab.da(inLineare(c)) }
    private static func croma(_ l: RGB) -> Float { (l.y * l.y + l.z * l.z).squareRoot() }
    private static func sviluppa(_ v: [RGB], _ c: Colore) -> [RGB] {
        let s = Stadio(c)
        return v.map { lab(s.resto($0)) }
    }

    /// Circa quattromila punti in valori gamma P3, senza i bordi.
    private static func campioni(_ i: CGImage) -> [RGB]? {
        let n = 68
        var v = [UInt8](repeating: 0, count: n * n * 4)
        let ok = v.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: Pellicola.p3,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard ok else { return nil }
        var r: [RGB] = []
        for y in 2..<(n - 2) { for x in 2..<(n - 2) { let j = (y * n + x) * 4; r.append(RGB(Float(v[j]), Float(v[j + 1]), Float(v[j + 2])) / 255) } }
        return r
    }

    /// Avvicina la distribuzione dei toni, senza inseguirla: una scena scura non deve spegnere una foto di giorno.
    private static func curva(_ r: [RGB], _ t: [RGB]) -> [PuntoCurva] {
        func y(_ v: [RGB]) -> [Float] { v.map { simd_dot($0, RGB(0.30, 0.59, 0.11)) }.sorted() }
        let a = y(t), b = y(r)
        func q(_ v: [Float], _ p: Float) -> Float { v[min(v.count - 1, Int(p * Float(v.count - 1)))] }
        let nero = min(0.10, q(b, 0.01) * 0.55), bianco = 1 - min(0.10, (1 - q(b, 0.99)) * 0.45)
        var punti = [PuntoCurva(0, nero)]
        for p in [0.08, 0.25, 0.5, 0.75, 0.92] as [Float] {
            let x = q(a, p)
            guard x > punti.last!.x + 0.07, x < 0.93 else { continue }
            let d = min(0.13, max(-0.13, (q(b, p) - x) * 0.55))
            var v = x + d
            let u = punti.last!, passo = x - u.x
            v = min(u.y + passo * 2.0, max(u.y + passo * 0.45, v))
            punti.append(PuntoCurva(x, min(bianco - 0.01, v)))
        }
        // L'ultimo tratto non deve impennarsi né appiattirsi.
        let u = punti.last!
        punti.append(PuntoCurva(1, max(bianco, min(1, u.y + (1 - u.x) * 0.45))))
        return punti
    }

    /// Tinta media delle tre zone. Con `prudente` pesano solo i punti quasi grigi, e se sono pochi il risultato si avvicina a zero.
    private static func medie(_ v: [RGB], prudente: Bool = true) -> [SIMD2<Float>] {
        var s = [SIMD3<Float>](repeating: .zero, count: 3), tutto = SIMD3<Float>(repeating: 0)
        for l in v {
            let c = croma(l), n = prudente ? expf(-(c / 0.045) * (c / 0.045)) : 1
            let w = [powf(max(0, 1 - l.x), 1.6), max(0, 1 - abs(l.x - 0.55) / 0.45), powf(max(0, l.x), 1.8)]
            for z in 0..<3 { s[z] += SIMD3(l.y, l.z, 1) * w[z] * n; tutto[z] += w[z] }
        }
        return (0..<3).map { z in
            guard s[z].z > 0.5 else { return .zero }
            let quota = s[z].z / max(1, tutto[z])
            return SIMD2(s[z].x, s[z].y) / s[z].z * (prudente ? min(1, quota / 0.18) : 1)
        }
    }

    /// Tinta e forza di ogni colore, solo per quelli presenti in entrambe le foto.
    private static func bande(_ c: inout Colore, _ r: [RGB], _ t: [RGB]) {
        func riassumi(_ v: [RGB]) -> [(quota: Float, dir: SIMD2<Float>, croma: Float)] {
            var s = [(quota: Float, dir: SIMD2<Float>, croma: Float)](repeating: (0, .zero, 0), count: 8)
            for l in v {
                let k = croma(l)
                guard k > 0.035 else { continue }
                var g = atan2f(l.z, l.y) * 180 / .pi
                if g < 0 { g += 360 }
                let i = Tinta.allCases.min { dist($0.gradi, g) < dist($1.gradi, g) }!.rawValue
                s[i].quota += 1
                s[i].dir += SIMD2(l.y, l.z) / k
                s[i].croma += k
            }
            return s.map { ($0.quota / Float(v.count), $0.dir, $0.quota > 0 ? $0.croma / $0.quota : 0) }
        }
        let a = riassumi(r), b = riassumi(t)
        for i in Tinta.allCases {
            let x = a[i.rawValue], y = b[i.rawValue]
            let fiducia = min(1, min(x.quota, y.quota) / 0.05)
            guard fiducia > 0.2 else { continue }
            var d = atan2f(x.dir.y, x.dir.x) - atan2f(y.dir.y, y.dir.x)
            d = atan2f(sinf(d), cosf(d))
            // La pelle sta tra rosso e arancio: lì si va piano.
            let piano: Float = i == .rosso || i == .arancio || i == .magenta ? 0.2 : 0.55
            c.bande[i.rawValue].tinta = min(0.45, max(-0.45, d / 0.55)) * fiducia * piano
            c.bande[i.rawValue].saturazione = min(0.35, max(-0.35, x.croma / max(0.02, y.croma) - 1)) * fiducia * piano
        }
    }
    private static func dist(_ a: Float, _ b: Float) -> Float { let d = abs(a - b).truncatingRemainder(dividingBy: 360); return min(d, 360 - d) }
}
