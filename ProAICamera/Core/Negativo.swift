import Foundation
import CoreImage

struct SorgenteAperta: @unchecked Sendable {
    var immagine: CIImage
    var tetto: Float = 1        // luce massima, oltre 1 se c'è gamma da recuperare
    var daRaw = false
}

/// Sviluppo dei file RAW (ProRAW e Bayer). Il risultato è in luce lineare con le alte luci oltre 1:
/// esposizione, bilanciamento e look lavorano su quei dati, non su un JPEG.
enum Negativo {
    static func apri(_ u: URL, latoMax: CGFloat?) -> SorgenteAperta? {
        guard let f = CIRAWFilter(imageURL: u) else { return nil }
        // Tutta la gamma disponibile: il rientro delle alte luci lo fa `Base`, uguale per ogni look.
        f.extendedDynamicRangeAmount = 2
        let n = max(f.nativeSize.width, f.nativeSize.height)
        if let latoMax, n > latoMax { f.scaleFactor = Float(latoMax / n) }
        guard let uscita = f.outputImage, uscita.extent.width > 8, uscita.extent.height > 8, !uscita.extent.isInfinite else { return nil }
        let img = uscita.transformed(by: CGAffineTransform(translationX: -uscita.extent.minX, y: -uscita.extent.minY))
        guard latoMax != nil else {
            // A piena risoluzione il buffer sarebbe enorme: Core Image lavora a pezzi e la gamma si misura su una copia piccola.
            guard let p = apri(u, latoMax: 600) else { return nil }
            return SorgenteAperta(immagine: img, tetto: p.tetto, daRaw: true)
        }
        // Decodificare è lento: si fa una volta e si tiene il risultato in virgola mobile.
        guard let fissa = Pellicola.condivisa.negativo(img) else { return nil }
        let m = Pellicola.condivisa.misura(fissa)
        // Un RAW illeggibile esce tutto nero: meglio la versione dell'iPhone.
        guard m.media > 0.0002 else { return nil }
        return SorgenteAperta(immagine: fissa, tetto: m.tetto, daRaw: true)
    }
}
