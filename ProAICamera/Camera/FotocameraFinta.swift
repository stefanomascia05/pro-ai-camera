#if targetEnvironment(simulator)
import SwiftUI
import CoreImage
import CoreVideo
import ImageIO

/// Nel simulatore non c'è fotocamera: una foto più grande dell'inquadratura si comporta come la scena davanti al telefono.
@MainActor @Observable
final class FotocameraFinta {
    static let stato: StatoFotocamera = {
        var s = StatoFotocamera()
        s.pronta = true
        s.obiettivi = [Obiettivo(etichetta: ",5", zoom: 0.5, tipo: .builtInUltraWideCamera), Obiettivo(etichetta: "1", zoom: 1, tipo: .builtInWideAngleCamera),
                       Obiettivo(etichetta: "2", zoom: 2, tipo: .builtInWideAngleCamera), Obiettivo(etichetta: "5", zoom: 5, tipo: .builtInTelephotoCamera)]
        s.zoomMin = 0.5
        s.zoomMax = 10
        s.haFlash = true
        s.manuale = true
        s.haMacro = true
        return s
    }()

    private(set) var immagine: CGImage?
    @ObservationIgnored var suFotogramma: ((CVPixelBuffer, CGFloat) -> Void)?
    @ObservationIgnored private var scena: CIImage?
    @ObservationIgnored private var orologio: Timer?
    @ObservationIgnored private var centro = CGPoint(x: 0.5, y: 0.5)
    @ObservationIgnored private(set) var fattore: CGFloat = 1
    @ObservationIgnored private var voluto: CGFloat = 1
    @ObservationIgnored private let contesto = CIContext()
    @ObservationIgnored private let coda = DispatchQueue(label: "proai.finta")
    @ObservationIgnored private var occupata = false
    @ObservationIgnored private var ultima = CGRect.zero

    func avvia() {
        guard orologio == nil else { return }
        if let p = Prova.valore("foto"), let i = CIImage(contentsOf: URL(fileURLWithPath: p)) { scena = i } else {
            scena = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 1200, height: 1600))
        }
        orologio = Timer.scheduledTimer(withTimeInterval: 1 / 8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.passo() }
        }
    }
    func ferma() { orologio?.invalidate(); orologio = nil }
    func zoom(_ z: CGFloat) { voluto = min(10, max(0.5, z)) }

    /// Sposta la "scena" come farebbe chi muove il telefono; valori in frazioni dell'inquadratura.
    func sposta(_ v: CGVector) {
        let f = finestra
        guard let e = scena?.extent else { return }
        centro.x += v.dx * f.width / e.width
        centro.y -= v.dy * f.height / e.height
    }

    private var finestra: CGRect {
        guard let e = scena?.extent else { return .zero }
        let h = min(e.height, e.width / 0.75) * 0.46 / fattore, w = h * 0.75
        let x = min(e.width - w, max(0, centro.x * e.width - w / 2)), y = min(e.height - h, max(0, centro.y * e.height - h / 2))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func passo() {
        guard let scena, !occupata else { return }
        occupata = true
        // Stessa velocità dello zoom vero: 2,2 raddoppi al secondo.
        let passo = CGFloat(2.2 / 8), manca = log2(voluto / fattore)
        fattore = abs(manca) <= passo ? voluto : fattore * pow(2, manca > 0 ? passo : -passo)
        let f = finestra
        // Disegna su un'altra coda e solo se l'inquadratura cambia: i Mac delle prove sono lenti e l'app deve restare libera.
        let nuova = f != ultima
        ultima = f
        let s = suFotogramma, contesto = contesto, z = fattore
        coda.async { [weak self] in
            var b: CVPixelBuffer?
            CVPixelBufferCreate(nil, 1080, 1440, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &b)
            var cg: CGImage?
            if let b {
                let k = 1080 / f.width
                let img = scena.cropped(to: f).transformed(by: CGAffineTransform(translationX: -f.minX, y: -f.minY)).transformed(by: CGAffineTransform(scaleX: k, y: k))
                contesto.render(img, to: b)
                if nuova { cg = contesto.createCGImage(img, from: CGRect(x: 0, y: 0, width: 1080, height: 1440)) }
                s?(b, z)
            }
            let fatta = cg
            Task { @MainActor in
                if let fatta { self?.immagine = fatta }
                self?.occupata = false
            }
        }
    }

    func foto() -> Data? {
        guard let scena else { return nil }
        let i = scena.cropped(to: finestra)
        return contesto.jpegRepresentation(of: i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)), colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}

/// Argomenti di avvio usati solo dalle prove automatiche nel simulatore.
enum Prova {
    static func valore(_ k: String) -> String? { UserDefaults.standard.string(forKey: k) }
}
#endif
