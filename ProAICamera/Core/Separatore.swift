import Foundation
import Vision
import CoreImage
import CoreGraphics
import CoreVideo
import ImageIO
import UniformTypeIdentifiers

/// Separa il soggetto dallo sfondo con Vision, tutto sul telefono. La maschera è in grigi: bianco = soggetto.
enum Separatore {
    /// `immagine` dev'essere dritta. Nil se non c'è un soggetto riconoscibile.
    static func calcola(_ immagine: CGImage) -> CGImage? {
        let h = VNImageRequestHandler(cgImage: immagine)
        let r = VNGenerateForegroundInstanceMaskRequest()
        #if targetEnvironment(simulator)
        Occhio.soloCPU(r)
        #endif
        if (try? h.perform([r])) != nil, let o = r.results?.first, !o.allInstances.isEmpty,
           let b = try? o.generateScaledMaskForImage(forInstances: o.allInstances, from: h), let m = grigi(b) { return m }

        let p = VNGeneratePersonSegmentationRequest()
        p.qualityLevel = .accurate
        p.outputPixelFormat = kCVPixelFormatType_OneComponent8
        #if targetEnvironment(simulator)
        Occhio.soloCPU(p)
        #endif
        if (try? h.perform([p])) != nil, let b = p.results?.first?.pixelBuffer, let m = grigi(b) { return m }
        #if targetEnvironment(simulator)
        return prova(immagine.width, immagine.height)       // il simulatore spesso non sa separare: serve solo a provare i comandi
        #else
        return nil
        #endif
    }

    /// Dal buffer di Vision a un'immagine in grigi. Nil se la zona trovata è quasi nulla o quasi tutta la foto.
    private static func grigi(_ b: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(b) else { return nil }
        let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), riga = CVPixelBufferGetBytesPerRow(b)
        let tipo = CVPixelBufferGetPixelFormatType(b)
        var v = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let p = base + y * riga
            switch tipo {
            case kCVPixelFormatType_OneComponent8:
                let q = p.assumingMemoryBound(to: UInt8.self)
                for x in 0..<w { v[y * w + x] = q[x] }
            case kCVPixelFormatType_OneComponent32Float:
                let q = p.assumingMemoryBound(to: Float.self)
                for x in 0..<w { v[y * w + x] = UInt8(min(1, max(0, q[x])) * 255 + 0.5) }
            default: return nil
            }
        }
        var piene = 0
        for i in stride(from: 0, to: v.count, by: 7) where v[i] > 127 { piene += 1 }
        let quota = Double(piene * 7) / Double(v.count)
        guard quota > 0.004, quota < 0.985 else { return nil }
        return immagine(v, w, h)
    }

    static func immagine(_ v: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
        guard let d = CGDataProvider(data: Data(v) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: d, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Un ovale morbido, solo per le prove.
    static func prova(_ w: Int, _ h: Int) -> CGImage? {
        var v = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let a = (Double(x) / Double(w) - 0.42) / 0.26, b = (Double(y) / Double(h) - 0.5) / 0.38
                v[y * w + x] = UInt8(min(1, max(0, (1 - (a * a + b * b).squareRoot()) * 24 + 0.5)) * 255)
            }
        }
        return immagine(v, w, h)
    }

    static func scrivi(_ m: CGImage, _ u: URL) {
        guard let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(d, m, nil)
        CGImageDestinationFinalize(d)
    }

    static func leggi(_ u: URL) -> CIImage? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let c = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
        return valori(c)
    }

    /// I grigi sono quantità, non colori: niente conversioni di spazio.
    static func valori(_ c: CGImage) -> CIImage { CIImage(cgImage: c, options: [.colorSpace: NSNull()]) }
}
