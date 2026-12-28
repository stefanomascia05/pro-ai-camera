import Foundation
import Vision
import CoreVideo
import VideoToolbox
import simd

/// Tiene il riquadro "incollato" alla scena mentre il telefono si muove: confronta ogni fotogramma con uno di riferimento.
final class Aggancio {
    private(set) var riquadro: CGRect       // normalizzato, origine in alto a sinistra
    private(set) var perso = 0              // fotogrammi consecutivi senza riscontro
    private var chiave: CVPixelBuffer
    private var angoliChiave: [CGPoint]     // pixel del fotogramma ridotto, origine in basso a sinistra
    private var sessione: VTPixelTransferSession?
    private let w = 360, h = 480

    init?(fotogramma: CVPixelBuffer, riquadro: CGRect) {
        self.riquadro = riquadro
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &sessione)
        guard let s = sessione, let k = Self.riduci(fotogramma, s, 360, 480) else { return nil }
        chiave = k
        angoliChiave = Self.angoli(riquadro, 360, 480)
    }

    deinit { if let sessione { VTPixelTransferSessionInvalidate(sessione) } }

    private static func riduci(_ b: CVPixelBuffer, _ s: VTPixelTransferSession, _ w: Int, _ h: Int) -> CVPixelBuffer? {
        var out: CVPixelBuffer?
        let attributi = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        guard CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attributi, &out) == kCVReturnSuccess, let out,
              VTPixelTransferSessionTransferImage(s, from: b, to: out) == noErr else { return nil }
        return out
    }

    private static func angoli(_ r: CGRect, _ w: Int, _ h: Int) -> [CGPoint] {
        let W = CGFloat(w), H = CGFloat(h)
        return [CGPoint(x: r.minX * W, y: (1 - r.minY) * H), CGPoint(x: r.maxX * W, y: (1 - r.minY) * H),
                CGPoint(x: r.maxX * W, y: (1 - r.maxY) * H), CGPoint(x: r.minX * W, y: (1 - r.maxY) * H)]
    }

    /// Restituisce true se il riquadro è stato aggiornato.
    @discardableResult
    func aggiorna(_ fotogramma: CVPixelBuffer) -> Bool {
        guard let s = sessione, let ora = Self.riduci(fotogramma, s, w, h) else { return false }
        guard let m = Self.omografia(da: chiave, a: ora) else { perso += 1; return false }
        let a = angoliChiave.map { Self.applica(m, $0) }
        guard let nuovo = plausibile(a) else { perso += 1; return false }
        perso = 0
        riquadro = nuovo
        // Quando l'inquadratura è cambiata abbastanza si riparte da qui: il confronto resta tra immagini simili.
        let k = angoliChiave
        let scala = hypot(a[1].x - a[3].x, a[1].y - a[3].y) / max(1, hypot(k[1].x - k[3].x, k[1].y - k[3].y))
        let c0 = CGPoint(x: (k[0].x + k[2].x) / 2, y: (k[0].y + k[2].y) / 2)
        let c1 = CGPoint(x: (a[0].x + a[2].x) / 2, y: (a[0].y + a[2].y) / 2)
        if scala > 1.12 || scala < 0.89 || hypot(c1.x - c0.x, c1.y - c0.y) > CGFloat(w) * 0.14 {
            chiave = ora
            angoliChiave = Self.angoli(nuovo, w, h)
        }
        return true
    }

    private func plausibile(_ a: [CGPoint]) -> CGRect? {
        guard a.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        func d(_ i: Int, _ j: Int) -> CGFloat { hypot(a[i].x - a[j].x, a[i].y - a[j].y) }
        let su = d(0, 1), giu = d(3, 2), sin = d(0, 3), des = d(1, 2)
        guard su > 4, giu > 4, sin > 4, des > 4 else { return nil }
        // Troppa prospettiva = confronto sbagliato.
        guard (0.6...1.67).contains(su / giu), (0.6...1.67).contains(sin / des) else { return nil }
        let k = Self.angoli(riquadro, w, h)
        let area = (su + giu) * (sin + des) / 4, prima = abs((k[1].x - k[0].x) * (k[0].y - k[3].y))
        let scala = (area / max(1, prima)).squareRoot()
        guard (0.6...1.65).contains(scala) else { return nil }
        let cx = a.reduce(0) { $0 + $1.x } / 4 / CGFloat(w), cy = 1 - a.reduce(0) { $0 + $1.y } / 4 / CGFloat(h)
        guard hypot(cx - riquadro.midX, cy - riquadro.midY) < 0.35 else { return nil }
        let nw = riquadro.width * scala, nh = riquadro.height * scala
        return CGRect(x: cx - nw / 2, y: cy - nh / 2, width: nw, height: nh)
    }

    /// Trasformazione che porta i punti di `da` nei punti di `a` (pixel, origine in basso a sinistra).
    static func omografia(da: CVPixelBuffer, a: CVPixelBuffer) -> simd_float3x3? {
        let r = VNHomographicImageRegistrationRequest(targetedCVPixelBuffer: da)
        do { try VNImageRequestHandler(cvPixelBuffer: a).perform([r]) } catch { return nil }
        guard let o = r.results?.first else { return nil }
        let m = o.warpTransform
        guard abs(m.determinant) > 1e-8 else { return nil }
        return m
    }

    static func applica(_ m: simd_float3x3, _ p: CGPoint) -> CGPoint {
        let v = m * SIMD3<Float>(Float(p.x), Float(p.y), 1)
        return CGPoint(x: CGFloat(v.x / v.z), y: CGFloat(v.y / v.z))
    }
}
