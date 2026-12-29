import Foundation
import CoreImage
import CoreGraphics
import CoreVideo

/// Lunga esposizione a mano libera: allinea i fotogrammi al primo e li somma.
/// Ciò che è fermo resta nitido (e con meno rumore), ciò che si muove diventa seta oppure scia.
final class LungaPosa {
    enum Tipo: String, CaseIterable, Identifiable {
        case acqua, luci
        var id: String { rawValue }
        var nome: String { self == .acqua ? "Acqua" : "Luci" }
    }
    enum Esito { case aggiunto, saltato, troppoLontano }

    let tipo: Tipo
    private(set) var quanti = 0
    private(set) var saltati = 0
    private let registro: Aggancio
    private let e: CGRect
    private var media: [CVPixelBuffer] = []
    private var massimo: [CVPixelBuffer] = []
    private var qui = 0                         // quale dei due buffer contiene il risultato attuale
    private var ultima = CGAffineTransform.identity
    private let contesto = Pellicola.condivisa.contesto

    init?(_ primo: CVPixelBuffer, tipo: Tipo) {
        guard let a = Aggancio(fotogramma: primo, riquadro: CGRect(x: 0, y: 0, width: 1, height: 1), larghezza: 480, altezza: 640) else { return nil }
        registro = a
        self.tipo = tipo
        let w = CGFloat(CVPixelBufferGetWidth(primo)), h = CGFloat(CVPixelBufferGetHeight(primo))
        // Con le scie servono il doppio dei buffer: si tiene l'immagine un po' più piccola.
        let k = min(1, (tipo == .acqua ? 3000 : 2400) / max(w, h))
        e = CGRect(x: 0, y: 0, width: (w * k).rounded(), height: (h * k).rounded())
        for _ in 0..<2 {
            guard let b = Self.buffer(e.size) else { return nil }
            media.append(b)
            if tipo == .luci {
                guard let c = Self.buffer(e.size) else { return nil }
                massimo.append(c)
            }
        }
        let f = adatta(primo)
        disegna(f, media[0])
        if tipo == .luci { disegna(f, massimo[0]) }
        quanti = 1
    }

    private static func buffer(_ s: CGSize) -> CVPixelBuffer? {
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(s.width), Int(s.height), kCVPixelFormatType_64RGBAHalf,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &b)
        return b
    }
    private func apri(_ b: CVPixelBuffer) -> CIImage { CIImage(cvPixelBuffer: b, options: [.colorSpace: Pellicola.lineare]) }
    private func disegna(_ i: CIImage, _ b: CVPixelBuffer) { contesto.render(i, to: b, bounds: e, colorSpace: Pellicola.lineare) }
    private func adatta(_ b: CVPixelBuffer) -> CIImage {
        let i = CIImage(cvPixelBuffer: b)
        return i.transformed(by: CGAffineTransform(scaleX: e.width / i.extent.width, y: e.height / i.extent.height), highQualityDownsample: true)
    }

    /// Dal fotogramma attuale al primo, nelle coordinate dell'immagine (origine in basso).
    private var raddrizza: CGAffineTransform {
        let t = registro.trasformazione, w = CGFloat(registro.w), h = CGFloat(registro.h)
        // I punti dell'inseguitore stanno al centro dei pixel, con l'origine in alto.
        let verso = CGAffineTransform(a: w / e.width, b: 0, c: 0, d: -h / e.height, tx: -0.5, ty: h - 0.5)
        return verso.concatenating(t).concatenating(verso.inverted()).inverted()
    }

    func aggiungi(_ b: CVPixelBuffer) -> Esito {
        guard registro.aggiorna(b) else { return salta() }
        let t = raddrizza
        let centro = CGPoint(x: e.midX, y: e.midY), p = centro.applying(t), q = centro.applying(ultima)
        let lontano = hypot(p.x - centro.x, p.y - centro.y) / e.width, scala = hypot(t.a, t.b)
        if lontano > 0.14 { return .troppoLontano }
        // Un salto improvviso è un errore dell'aggancio, non un movimento della mano.
        guard hypot(p.x - q.x, p.y - q.y) < e.width * 0.03 * CGFloat(1 + saltati), abs(scala - 1) < 0.05, abs(atan2(t.b, t.a)) < 0.09 else { return salta() }
        saltati = 0
        ultima = t
        quanti += 1
        let altro = 1 - qui
        let nuovo = adatta(b).transformed(by: t)
        let prima = apri(media[qui])
        // Dove il fotogramma spostato non arriva resta quello che c'era.
        let intero = nuovo.composited(over: prima).cropped(to: e)
        disegna(prima.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: intero, kCIInputTimeKey: 1 / Double(quanti)]).cropped(to: e), media[altro])
        if tipo == .luci {
            let m = apri(massimo[qui])
            disegna(nuovo.composited(over: m).applyingFilter("CILightenBlendMode", parameters: [kCIInputBackgroundImageKey: m]).cropped(to: e), massimo[altro])
        }
        qui = altro
        return .aggiunto
    }

    private func salta() -> Esito {
        saltati += 1
        return saltati > 25 ? .troppoLontano : .saltato
    }

    /// Il risultato fino a questo momento, in luce lineare.
    var immagine: CIImage {
        let m = apri(media[qui])
        guard tipo == .luci else { return m }
        let x = apri(massimo[qui])
        // Il massimo si usa solo dove passano luci vere: nelle ombre raccoglierebbe il rumore.
        let k = 1 / 0.22
        let dove = x.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.40 * k, y: 0.45 * k, z: 0.15 * k, w: 0),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: -0.05 * k, y: 0, z: 0, w: 0),
        ]).applyingFilter("CIColorClamp", parameters: ["inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0), "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)])
        return x.applyingFilter("CIBlendWithRedMask", parameters: [kCIInputBackgroundImageKey: m, kCIInputMaskImageKey: dove]).cropped(to: e)
    }

    /// Copia piccola e indipendente, da mostrare nel mirino mentre la posa continua.
    func perMirino() -> CIImage? {
        let k = 1100 / max(e.width, e.height)
        return Pellicola.condivisa.fissa(immagine.transformed(by: CGAffineTransform(scaleX: min(1, k), y: min(1, k))))
    }

    /// Foto finita. La media di tanti fotogrammi è pulita ma un filo morbida: una nitidezza leggera la rimette a posto.
    func foto(_ orientamento: CGImagePropertyOrientation, durata: Double) -> Data? {
        let i = immagine.clampedToExtent()
            .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: 1.2, kCIInputIntensityKey: 0.45])
            .cropped(to: e).oriented(orientamento)
            .settingProperties([
                kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifExposureTime as String: durata],
                kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFModel as String: "iPhone", kCGImagePropertyTIFFMake as String: "Apple"],
            ])
        let q = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.93]
        return (try? contesto.heif10Representation(of: i, colorSpace: Pellicola.p3, options: q))
            ?? contesto.heifRepresentation(of: i, format: .RGBA8, colorSpace: Pellicola.p3, options: q)
            ?? contesto.jpegRepresentation(of: i, colorSpace: Pellicola.p3, options: q)
    }
}
