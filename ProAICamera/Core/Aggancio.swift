import Foundation
import CoreGraphics
import CoreVideo
import VideoToolbox

/// Tiene il riquadro "incollato" alla scena mentre il telefono si muove. Il calcolo vero sta in `inseguitore.c`.
final class Aggancio {
    private var attuale: CGRect
    var riquadro: CGRect { blocco.withLock { attuale } }       // normalizzato sull'anteprima 3:4, origine in alto a sinistra
    private(set) var perso = 0              // fotogrammi consecutivi senza riscontro
    private var inizio: CGRect
    private var zoomAttuale: CGFloat
    /// Zoom del fotogramma a cui si riferisce il riquadro.
    var zoom: CGFloat { blocco.withLock { zoomAttuale } }
    private let blocco = NSLock()
    private let motore: OpaquePointer
    private let sessione: VTPixelTransferSession
    private var ridotto: CVPixelBuffer
    let w: Int, h: Int
    /// Dal fotogramma di partenza a quello attuale, in pixel dell'immagine ridotta (origine in alto a sinistra).
    private(set) var trasformazione = CGAffineTransform.identity

    init?(fotogramma: CVPixelBuffer, riquadro: CGRect, zoom: CGFloat = 1, larghezza: Int = 240, altezza: Int = 320) {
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
        attuale = riquadro
        inizio = riquadro
        zoomAttuale = zoom
        ins_zoom(m, Float(zoom))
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
    func aggiorna(_ fotogramma: CVPixelBuffer, zoom: CGFloat = 1) -> Bool {
        ins_zoom(motore, Float(zoom))
        var t: [Float] = [1, 0, 0, 0]
        let q = conGrigi(fotogramma) { p, passo in t.withUnsafeMutableBufferPointer { ins_aggiorna(motore, p, passo, $0.baseAddress!) } } ?? 0
        guard q > 0, t.allSatisfy(\.isFinite) else { perso += 1; return false }
        perso = 0
        let a = CGFloat(t[0]), b = CGFloat(t[1])
        blocco.withLock {
            trasformazione = CGAffineTransform(a: a, b: b, c: -b, d: a, tx: CGFloat(t[2]), ty: CGFloat(t[3]))
            attuale = portato(inizio)
            zoomAttuale = zoom
        }
        return true
    }

    /// Dal fotogramma di partenza a quello attuale.
    private func portato(_ r: CGRect) -> CGRect {
        let W = CGFloat(w), H = CGFloat(h), c = CGPoint(x: r.midX * W, y: r.midY * H).applying(trasformazione), k = hypot(trasformazione.a, trasformazione.b)
        return CGRect(x: c.x / W - r.width * k / 2, y: c.y / H - r.height * k / 2, width: r.width * k, height: r.height * k)
    }

    /// Passa a un altro riquadro dello stesso fotogramma di partenza, senza ricominciare a cercare.
    func cambia(_ r: CGRect) -> CGRect {
        blocco.withLock {
            inizio = r
            attuale = portato(r)
            return attuale
        }
    }
}
