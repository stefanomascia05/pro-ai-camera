import Foundation
import simd

/// Trasforma look e regolazioni in un file .cube per DaVinci Resolve e gli altri programmi video.
/// Ingresso e uscita sono Rec.709: su un girato log va messo dopo la conversione in Rec.709.
enum EsportaLUT {
    // Il look nasce in Display P3: i colori ci entrano e ne escono con queste matrici (luce lineare).
    private static let versoP3 = simd_float3x3(rows: [RGB(0.8224621, 0.1775380, 0), RGB(0.0331941, 0.9668058, 0), RGB(0.0170827, 0.0723974, 0.9105199)])
    private static let versoRec = simd_float3x3(rows: [RGB(1.2249401, -0.2249404, 0), RGB(-0.0420569, 1.0420571, 0), RGB(-0.0196376, -0.0786361, 1.0982735)])

    static func applica(_ c: RGB, _ s: Sviluppo, _ b: Base) -> RGB {
        let p = simd_max(versoP3 * inLineare(c), RGB(repeating: 0))
        let o = inLineare(s.applica(b.applica(p)))
        return simd_clamp(inGamma(versoRec * o), RGB(repeating: 0), RGB(repeating: 1))
    }

    static func cubo(_ r: Ricetta, nome: String, lato n: Int = 33) -> Data {
        let s = Sviluppo(colore: r.colore, look: Look.trova(r.look), forza: r.forzaLook), b = Base(r.colore, tetto: 1)
        let passo = 1 / Float(n - 1)
        // Un pezzo di testo per ogni livello di blu, calcolati in parallelo e poi uniti in ordine.
        let blocchi = Blocchi(n)
        DispatchQueue.concurrentPerform(iterations: n) { ib in
            var t = [UInt8]()
            t.reserveCapacity(n * n * 28)
            for ig in 0..<n {
                for ir in 0..<n {
                    let o = applica(RGB(Float(ir) * passo, Float(ig) * passo, Float(ib) * passo), s, b)
                    numero(o.x, &t); t.append(32)
                    numero(o.y, &t); t.append(32)
                    numero(o.z, &t); t.append(10)
                }
            }
            blocchi.metti(t, ib)
        }
        var d = Data("# Pro AI Camera - \(nome)\n# Rec.709 in, Rec.709 out\nTITLE \"\(nome)\"\nLUT_3D_SIZE \(n)\nDOMAIN_MIN 0.0 0.0 0.0\nDOMAIN_MAX 1.0 1.0 1.0\n".utf8)
        for t in blocchi.tutti { d.append(contentsOf: t) }
        return d
    }

    /// Sei decimali, sempre col punto.
    private static func numero(_ v: Float, _ t: inout [UInt8]) {
        let i = Int((Double(v) * 1_000_000).rounded())
        t.append(UInt8(48 + min(1, i / 1_000_000)))
        t.append(46)
        var r = i % 1_000_000, k = 100_000
        while k > 0 { t.append(UInt8(48 + r / k)); r %= k; k /= 10 }
    }

    private final class Blocchi: @unchecked Sendable {
        private var v: [[UInt8]]
        private let l = NSLock()
        init(_ n: Int) { v = Array(repeating: [], count: n) }
        func metti(_ t: [UInt8], _ i: Int) { l.lock(); v[i] = t; l.unlock() }
        var tutti: [[UInt8]] { v }
    }
}
