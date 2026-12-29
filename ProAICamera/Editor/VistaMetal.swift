import SwiftUI
import UIKit
import Metal
import QuartzCore
import CoreImage

/// Disegna la CIImage direttamente sullo schermo, nitida a ogni livello di zoom.
/// Il disegno avviene su una coda sua: righelli e pulsanti restano fluidi anche mentre la scheda grafica sviluppa un RAW.
struct VistaMetal: UIViewRepresentable {
    var immagine: CIImage?
    var zoom: CGFloat = 1
    var sposta: CGSize = .zero
    var margine: CGFloat = 0

    func makeUIView(context: Context) -> TelaMetal { TelaMetal() }

    func updateUIView(_ v: TelaMetal, context: Context) {
        v.mostra(immagine, zoom: zoom, sposta: sposta, margine: margine)
    }
}

final class TelaMetal: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    let disegnatore: Disegnatore
    private var immagine: CIImage?
    private var zoom: CGFloat = 1
    private var sposta: CGSize = .zero
    private var margine: CGFloat = 0
    private var ritorno: NSObjectProtocol?

    /// `dalVivo`: i fotogrammi arrivano direttamente dalla fotocamera e finché non ce n'è uno la tela è trasparente.
    init(dalVivo: Bool = false) {
        disegnatore = Disegnatore(dalVivo: dalVivo)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = !dalVivo
        backgroundColor = dalVivo ? .clear : .black
        let l = layer as! CAMetalLayer
        l.device = disegnatore.dispositivo
        l.pixelFormat = .bgra8Unorm
        l.colorspace = Pellicola.p3
        l.framebufferOnly = false
        l.contentsGravity = .resizeAspect
        disegnatore.strato = l
        ritorno = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, !self.disegnatore.dalVivo { self.chiedi() } }
        }
    }
    required init?(coder: NSCoder) { nil }
    deinit { if let ritorno { NotificationCenter.default.removeObserver(ritorno) } }

    func mostra(_ i: CIImage?, zoom z: CGFloat, sposta s: CGSize, margine m: CGFloat) {
        guard i !== immagine || z != zoom || s != sposta || m != margine else { return }
        immagine = i; zoom = z; sposta = s; margine = m
        chiedi()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let l = layer as! CAMetalLayer
        let scala = max(1, traitCollection.displayScale)
        l.contentsScale = scala
        let d = CGSize(width: (bounds.width * scala).rounded(), height: (bounds.height * scala).rounded())
        if d.width > 0, d.height > 0, d != l.drawableSize {
            l.drawableSize = d
            if !disegnatore.dalVivo { chiedi() }
        }
    }

    private func chiedi() {
        let l = layer as! CAMetalLayer
        guard bounds.width > 0, l.drawableSize.width > 0 else { return }
        disegnatore.chiedi(.init(immagine: immagine, zoom: zoom, sposta: sposta, margine: margine, densita: l.drawableSize.width / bounds.width))
    }
}

/// Tiene solo l'ultima richiesta: se ne arrivano dieci mentre disegna, ne disegna una.
final class Disegnatore: @unchecked Sendable {
    struct Richiesta {
        var immagine: CIImage?
        var zoom: CGFloat, sposta: CGSize, margine: CGFloat, densita: CGFloat
    }

    let dalVivo: Bool
    init(dalVivo: Bool = false) { self.dalVivo = dalVivo }

    let dispositivo = MTLCreateSystemDefaultDevice()
    var strato: CAMetalLayer?
    private let coda = DispatchQueue(label: "disegno", qos: .userInteractive)
    private let serratura = NSLock()
    private var prossima: Richiesta?
    private var attivo = false
    private lazy var comandi = dispositivo?.makeCommandQueue()
    private lazy var contesto: CIContext? = comandi.map {
        CIContext(mtlCommandQueue: $0, options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: !dalVivo,
        ])
    }

    func chiedi(_ r: Richiesta) {
        serratura.lock()
        prossima = r
        let parti = !attivo
        attivo = true
        serratura.unlock()
        if parti { coda.async { self.ciclo() } }
    }

    private func ciclo() {
        var tentativi = 0
        while true {
            serratura.lock()
            let r = prossima
            prossima = nil
            if r == nil { attivo = false }
            serratura.unlock()
            guard let r else { return }
            if autoreleasepool(invoking: { disegna(r) }) { tentativi = 0; continue }
            // Nessun fotogramma libero: riprova, a meno che non sia già arrivata una richiesta più nuova.
            tentativi += 1
            if dalVivo || tentativi > 8 { continue }        // dal vivo arriva subito il prossimo
            serratura.lock()
            if prossima == nil { prossima = r }
            serratura.unlock()
        }
    }

    private func disegna(_ r: Richiesta) -> Bool {
        guard let contesto, let strato, let b = comandi?.makeCommandBuffer(), let d = strato.nextDrawable() else { return false }
        let area = CGRect(x: 0, y: 0, width: d.texture.width, height: d.texture.height)
        var tela = CIImage(color: .black).cropped(to: area)
        if let i = r.immagine, i.extent.width > 0 {
            let m = r.margine * r.densita
            let k = min((area.width - 2 * m) / i.extent.width, (area.height - 2 * m) / i.extent.height) * r.zoom
            let x = (area.width - i.extent.width * k) / 2 + r.sposta.width * r.densita
            let y = (area.height - i.extent.height * k) / 2 - r.sposta.height * r.densita
            let t = CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)
                .concatenating(CGAffineTransform(scaleX: k, y: k))
                .concatenating(CGAffineTransform(translationX: x.rounded(), y: y.rounded()))
            tela = i.transformed(by: t).composited(over: tela).cropped(to: area)
        }
        let dest = CIRenderDestination(width: Int(area.width), height: Int(area.height), pixelFormat: .bgra8Unorm, commandBuffer: b) { d.texture }
        dest.colorSpace = Pellicola.p3
        _ = try? contesto.startTask(toRender: tela, from: area, to: dest, at: .zero)
        b.present(d)
        b.commit()
        return true
    }
}
