import Foundation
import CoreImage
import ImageIO

struct SorgenteAperta: @unchecked Sendable {
    var immagine: CIImage
    var tetto: Float = 1        // luce massima, oltre 1 se c'è gamma da recuperare
    var daRaw = false
}

/// Sviluppo dei file RAW (ProRAW e Bayer). Il risultato è in luce lineare con le alte luci oltre 1:
/// esposizione, bilanciamento e look lavorano su quei dati, non su un JPEG.
enum Negativo {
    /// Che cosa è successo all'ultima apertura: si mostra all'utente solo se il RAW non si apre.
    private(set) static var diagnosi = ""

    static func apri(_ u: URL, latoMax: CGFloat?) -> SorgenteAperta? {
        var note: [String] = []
        for (nome, crea) in lettori(u) {
            guard let f = crea() else { note.append("\(nome): nessun filtro"); continue }
            // Un formato non riconosciuto dà comunque un filtro, ma senza dimensioni e con un'immagine vuota.
            guard f.nativeSize.width > 8, f.nativeSize.height > 8 else { note.append("\(nome): dimensioni assenti"); continue }
            if let a = sviluppa(f, u, latoMax) { return a }
            note.append("\(nome): immagine vuota")
        }
        if let a = conImageIO(u, latoMax) { return a }
        diagnosi = (note + ["ImageIO: niente"]).joined(separator: ", ")
        return nil
    }

    private static func lettori(_ u: URL) -> [(String, () -> CIRAWFilter?)] {
        [
            ("file", { CIRAWFilter(imageURL: u) }),
            ("dati", { (try? Data(contentsOf: u)).flatMap { CIRAWFilter(imageData: $0, identifierHint: "com.adobe.raw-image") } }),
        ]
    }

    private static func sviluppa(_ f: CIRAWFilter, _ u: URL, _ latoMax: CGFloat?) -> SorgenteAperta? {
        // Tutta la gamma disponibile: il rientro delle alte luci lo fa `Base`, uguale per ogni look.
        f.extendedDynamicRangeAmount = 2
        let n = max(f.nativeSize.width, f.nativeSize.height)
        if let latoMax, n > latoMax { f.scaleFactor = Float(latoMax / n) }
        guard let uscita = f.outputImage, !uscita.extent.isInfinite, !uscita.extent.isNull, uscita.extent.width > 8, uscita.extent.height > 8 else { return nil }
        let img = uscita.transformed(by: CGAffineTransform(translationX: -uscita.extent.minX, y: -uscita.extent.minY))
        guard latoMax != nil else {
            // A piena risoluzione il buffer sarebbe enorme: Core Image lavora a pezzi e la gamma si misura su una copia piccola.
            guard let p = apri(u, latoMax: 600) else { return nil }
            return SorgenteAperta(immagine: img, tetto: p.tetto, daRaw: true)
        }
        // Decodificare è lento: si fa una volta e si tiene il risultato in virgola mobile.
        guard let fissa = Pellicola.condivisa.negativo(img) else { return nil }
        let m = Pellicola.condivisa.misura(fissa)
        guard m.media > 0.0002 else { return nil }      // tutto nero: decodifica fallita
        return SorgenteAperta(immagine: fissa, tetto: m.tetto, daRaw: true)
    }

    /// Seconda strada: lo sviluppo RAW di ImageIO, a 16 bit. Si scarta se restituisce solo l'anteprima incorporata.
    private static func conImageIO(_ u: URL, _ latoMax: CGFloat?) -> SorgenteAperta? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldAllowFloat: true, kCGImageSourceShouldCache: false] as CFDictionary),
              max(cg.width, cg.height) > 1500 else { return nil }
        let o = ((CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any])?[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        var img = CIImage(cgImage: cg).oriented(CGImagePropertyOrientation(rawValue: o) ?? .up)
        img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        guard let latoMax else { return SorgenteAperta(immagine: img, daRaw: true) }
        let k = min(1, latoMax / max(img.extent.width, img.extent.height))
        guard let fissa = Pellicola.condivisa.negativo(img.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true)),
              Pellicola.condivisa.misura(fissa).media > 0.0002 else { return nil }
        return SorgenteAperta(immagine: fissa, daRaw: true)
    }
}
