import Foundation
import CoreImage
import CoreMotion
import CoreVideo
import Vision
import SwiftUI

/// Com'è tenuto il telefono: serve a ragionare sempre sull'immagine dritta anche se l'interfaccia resta verticale.
enum Giro: Equatable {
    case dritto, sinistra, destra       // "sinistra" = la parte alta del telefono punta a sinistra

    var orizzontale: Bool { self != .dritto }
    var angoloIcone: Angle { self == .dritto ? .zero : (self == .sinistra ? .degrees(90) : .degrees(-90)) }
    var exif: CGImagePropertyOrientation { self == .dritto ? .up : (self == .sinistra ? .left : .right) }

    /// Da coordinate dell'immagine dritta a coordinate dell'anteprima verticale.
    func versoAnteprima(_ r: CGRect) -> CGRect {
        switch self {
        case .dritto: return r
        case .sinistra: return CGRect(x: 1 - r.maxY, y: r.minX, width: r.height, height: r.width)
        case .destra: return CGRect(x: r.minY, y: 1 - r.maxX, width: r.height, height: r.width)
        }
    }
    func versoDritto(_ r: CGRect) -> CGRect {
        switch self {
        case .dritto: return r
        case .sinistra: return CGRect(x: r.minY, y: 1 - r.maxX, width: r.height, height: r.width)
        case .destra: return CGRect(x: 1 - r.maxY, y: r.minX, width: r.height, height: r.width)
        }
    }
    /// Uno spostamento dell'anteprima visto da chi tiene il telefono (x destra, y basso).
    func versoDritto(_ v: CGVector) -> CGVector {
        switch self {
        case .dritto: return v
        case .sinistra: return CGVector(dx: v.dy, dy: -v.dx)
        case .destra: return CGVector(dx: -v.dy, dy: v.dx)
        }
    }
}

@MainActor @Observable
final class Livella {
    private(set) var rollio: Double = 0         // gradi di errore rispetto all'orizzontale più vicina
    private(set) var beccheggio: Double = 0     // negativo = il telefono guarda in basso
    private(set) var giro: Giro = .dritto
    @ObservationIgnored private let gestore = CMMotionManager()

    func avvia() {
        guard gestore.isDeviceMotionAvailable, !gestore.isDeviceMotionActive else { return }
        gestore.deviceMotionUpdateInterval = 1 / 20
        gestore.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let m else { return }
            MainActor.assumeIsolated { self?.leggi(m.gravity.x, m.gravity.y, m.gravity.z) }
        }
    }
    func ferma() { gestore.stopDeviceMotionUpdates() }

    private func leggi(_ x: Double, _ y: Double, _ z: Double) {
        let b = asin(max(-1, min(1, z))) * 180 / .pi
        if abs(b - beccheggio) > 0.5 { beccheggio = b }
        // Se il telefono è quasi piatto l'orientamento non è affidabile: si tiene l'ultimo.
        guard abs(z) < 0.86 else { return }
        let nuovo: Giro
        switch giro {
        case .dritto: nuovo = x < -0.72 ? .sinistra : (x > 0.72 ? .destra : .dritto)
        case .sinistra: nuovo = x > -0.48 ? .dritto : .sinistra
        case .destra: nuovo = x < 0.48 ? .dritto : .destra
        }
        if nuovo != giro { giro = nuovo }
        var a = atan2(x, -y) * 180 / .pi
        if giro == .sinistra { a += 90 } else if giro == .destra { a -= 90 }
        if abs(a - rollio) > 0.15 { rollio = a }
    }
}

/// Lavora sui fotogrammi fuori dal thread principale: aggancio del riquadro, confronto della posa, istogramma.
final class Elaboratore: @unchecked Sendable {
    private let blocco = NSLock()
    private var ultimoFotogramma: CVPixelBuffer?
    private var ultimoZoom: CGFloat = 1
    private var aggancio: Aggancio?
    private var posa: (posa: Posa, specchio: Bool, exif: CGImagePropertyOrientation)?
    private var istogrammaAttivo = false
    private var n = 0
    private var look: Ricetta?
    private var tela: Disegnatore?
    private var lunga: ((CVPixelBuffer) -> CIImage?)?

    var suRiquadro: (@Sendable (CGRect, Int, CGFloat) -> Void)?
    var suPosa: (@Sendable (Double?) -> Void)?
    var suIstogramma: (@Sendable ([Float]) -> Void)?

    var fotogramma: CVPixelBuffer? { blocco.withLock { ultimoFotogramma } }
    /// Ultimo fotogramma con lo zoom a cui è stato preso.
    var fotogrammaConZoom: (CVPixelBuffer, CGFloat)? { blocco.withLock { ultimoFotogramma.map { ($0, ultimoZoom) } } }

    /// Falso se nella scena ci sono troppo pochi dettagli per seguirla.
    func segui(_ b: CVPixelBuffer, _ r: CGRect, zoom: CGFloat) -> Bool {
        let a = Aggancio(fotogramma: b, riquadro: r, zoom: zoom)
        blocco.withLock { aggancio = a }
        return a != nil
    }
    /// Cambia riquadro nella stessa scansione; restituisce dove si trova adesso e a che zoom.
    func cambia(_ r: CGRect) -> (CGRect, CGFloat)? { blocco.withLock { aggancio }.map { ($0.cambia(r), $0.zoom) } }
    func lascia() { blocco.withLock { aggancio = nil } }
    func guida(_ p: Posa?, specchio: Bool, exif: CGImagePropertyOrientation) {
        blocco.withLock { posa = p.map { ($0, specchio, exif) } }
    }
    /// Look da mostrare nel mirino e tela su cui disegnarlo.
    func look(_ r: Ricetta?) { blocco.withLock { look = r } }
    func disegna(su t: Disegnatore) { blocco.withLock { tela = t } }
    /// Cambiando fotocamera la tela nuova nasce prima che la vecchia sparisca: si stacca solo la propria.
    func smetti(_ t: Disegnatore) { blocco.withLock { if tela === t { tela = nil } } }
    /// Mentre c'è una lunga esposizione i fotogrammi vanno solo a lei; quello che restituisce si vede nel mirino.
    func lungaPosa(_ f: ((CVPixelBuffer) -> CIImage?)?) { blocco.withLock { lunga = f } }
    func istogramma(_ si: Bool) { blocco.withLock { istogrammaAttivo = si } }

    func arriva(_ b: CVPixelBuffer, zoom: CGFloat) {
        n &+= 1
        let (a, p, h) = blocco.withLock { () -> (Aggancio?, (posa: Posa, specchio: Bool, exif: CGImagePropertyOrientation)?, Bool) in
            ultimoFotogramma = b
            ultimoZoom = zoom
            return (aggancio, posa, istogrammaAttivo)
        }
        let (r, t, f) = blocco.withLock { (look, tela, lunga) }
        func mostra(_ i: CIImage) {
            guard let t else { return }
            var o = Pellicola.Opzioni()
            o.lato = 32
            // I fotogrammi interi sono molto più grandi dello schermo.
            let k = 1700 / max(i.extent.width, i.extent.height)
            let p = k < 1 ? i.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true) : i
            t.chiedi(.init(immagine: r.map { Pellicola.condivisa.rendi(p, $0, dati: DatiScatto(), o) } ?? p, zoom: 1, sposta: .zero, margine: 0, densita: 1))
        }
        if let f {
            if let i = f(b) { mostra(i) }
            return
        }
        if r != nil { mostra(CIImage(cvPixelBuffer: b)) }
        #if targetEnvironment(simulator)
        let ogni = 1        // la fotocamera finta va già piano
        #else
        let ogni = 2
        #endif
        if let a, n % ogni == 0 {
            a.aggiorna(b, zoom: zoom)
            // Nel frattempo il riquadro può essere stato tolto o sostituito.
            if blocco.withLock({ aggancio === a }) { suRiquadro?(a.riquadro, a.perso, a.zoom) }
        }
        if let p, n % 5 == 0 {
            suPosa?(ConfrontoPosa.confronta(p.posa, specchio: p.specchio, ConfrontoPosa.persone(b, p.exif)))
        }
        if h, n % 8 == 0, let v = Self.istogramma(b) { suIstogramma?(v) }
    }

    private static func istogramma(_ b: CVPixelBuffer) -> [Float]? {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        let piani = CVPixelBufferGetPlaneCount(b)
        guard piani > 0, let p = CVPixelBufferGetBaseAddressOfPlane(b, 0) else { return nil }
        let w = CVPixelBufferGetWidthOfPlane(b, 0), h = CVPixelBufferGetHeightOfPlane(b, 0), riga = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
        var c = [Int](repeating: 0, count: 64)
        let q = p.assumingMemoryBound(to: UInt8.self)
        for y in stride(from: 0, to: h, by: 8) {
            for x in stride(from: 0, to: w, by: 8) { c[Int(q[y * riga + x]) >> 2] += 1 }
        }
        let m = Float(c.sorted()[60])       // ignora i picchi isolati
        return c.map { min(1, Float($0) / max(1, m)) }
    }

    /// Immagine dritta, ridotta a ~1280 px, per l'analisi.
    static func dritta(_ b: CVPixelBuffer, _ g: Giro) -> CGImage? {
        var i = CIImage(cvPixelBuffer: b).oriented(g.exif)
        let k = 1280 / max(i.extent.width, i.extent.height)
        if k < 1 { i = i.transformed(by: CGAffineTransform(scaleX: k, y: k)) }
        return Pellicola.condivisa.contesto.createCGImage(i, from: i.extent.integral, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}
