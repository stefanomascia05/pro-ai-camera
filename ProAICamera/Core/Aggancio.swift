import Foundation
import CoreGraphics
import CoreVideo
import VideoToolbox

/// Tiene il riquadro "incollato" alla scena mentre il telefono si muove. Il calcolo vero sta in `inseguitore.c`.
final class Aggancio {
    private(set) var riquadro: CGRect       // normalizzato sull'anteprima 3:4, origine in alto a sinistra
    private(set) var perso = 0              // fotogrammi consecutivi senza riscontro
    private let inizio: CGRect
    private let motore: OpaquePointer
    private let sessione: VTPixelTransferSession
    private var ridotto: CVPixelBuffer
    let w: Int, h: Int
    /// Dal fotogramma di partenza a quello attuale, in pixel dell'immagine ridotta (origine in alto a sinistra).
    private(set) var trasformazione = CGAffineTransform.identity

    init?(fotogramma: CVPixelBuffer, riquadro: CGRect, larghezza: Int = 240, altezza: Int = 320) {
        w = larghezza
        h = altezza
        var s: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &s)
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, larghezza, altezza, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &b)
        guard let s, let b, let m = ins_crea(Int32(larghezza), Int32(altezza)) else { return nil }
        sessione = s
        ridotto = b
        motore = m
        self.riquadro = riquadro
        inizio = riquadro
        guard conGrigi(fotogramma, { ins_inizia(motore, $0, $1) }) != nil, ins_punti(m) >= 8 else { return nil }
    }

    deinit {
        ins_libera(motore)
        VTPixelTransferSessionInvalidate(sessione)
    }

    private func conGrigi<R>(_ f: CVPixelBuffer, _ fai: (UnsafePointer<UInt8>, Int32) -> R) -> R? {
        guard VTPixelTransferSessionTransferImage(sessione, from: f, to: ridotto) == noErr else { return nil }
        CVPixelBufferLockBaseAddress(ridotto, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(ridotto, .readOnly) }
        guard let p = CVPixelBufferGetBaseAddressOfPlane(ridotto, 0) else { return nil }
        return fai(p.assumingMemoryBound(to: UInt8.self), Int32(CVPixelBufferGetBytesPerRowOfPlane(ridotto, 0)))
    }

    /// Restituisce true se il riquadro è stato aggiornato.
    @discardableResult
    func aggiorna(_ fotogramma: CVPixelBuffer) -> Bool {
        var t: [Float] = [1, 0, 0, 0]
        let q = conGrigi(fotogramma) { p, passo in t.withUnsafeMutableBufferPointer { ins_aggiorna(motore, p, passo, $0.baseAddress!) } } ?? 0
        guard q > 0, t.allSatisfy(\.isFinite) else { perso += 1; return false }
        perso = 0
        let W = CGFloat(w), H = CGFloat(h)
        let a = CGFloat(t[0]), b = CGFloat(t[1])
        trasformazione = CGAffineTransform(a: a, b: b, c: -b, d: a, tx: CGFloat(t[2]), ty: CGFloat(t[3]))
        let cx = inizio.midX * W, cy = inizio.midY * H
        let x = (a * cx - b * cy + CGFloat(t[2])) / W, y = (b * cx + a * cy + CGFloat(t[3])) / H
        let k = hypot(a, b)
        riquadro = CGRect(x: x - inizio.width * k / 2, y: y - inizio.height * k / 2, width: inizio.width * k, height: inizio.height * k)
        return true
    }
}
