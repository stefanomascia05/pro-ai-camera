import SwiftUI
import MetalKit
import CoreImage

/// Disegna la CIImage direttamente sullo schermo, nitida a ogni livello di zoom.
struct VistaMetal: UIViewRepresentable {
    var immagine: CIImage?
    var zoom: CGFloat = 1
    var sposta: CGSize = .zero
    var margine: CGFloat = 0

    func makeCoordinator() -> Disegnatore { Disegnatore() }

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: context.coordinator.dispositivo)
        v.framebufferOnly = false
        v.isPaused = true
        v.enableSetNeedsDisplay = true
        v.colorPixelFormat = .bgra8Unorm
        (v.layer as? CAMetalLayer)?.colorspace = Pellicola.p3
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        v.isUserInteractionEnabled = false
        v.delegate = context.coordinator
        return v
    }

    func updateUIView(_ v: MTKView, context: Context) {
        let c = context.coordinator
        c.immagine = immagine
        c.zoom = zoom
        c.sposta = sposta
        c.margine = margine
        v.setNeedsDisplay()
    }

    final class Disegnatore: NSObject, MTKViewDelegate {
        let dispositivo = MTLCreateSystemDefaultDevice()
        private lazy var coda = dispositivo?.makeCommandQueue()
        private lazy var contesto: CIContext? = coda.map {
            CIContext(mtlCommandQueue: $0, options: [
                .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
                .workingFormat: CIFormat.RGBAh,
                .cacheIntermediates: true,
            ])
        }
        var immagine: CIImage?
        var zoom: CGFloat = 1
        var sposta: CGSize = .zero
        var margine: CGFloat = 0

        func mtkView(_ v: MTKView, drawableSizeWillChange size: CGSize) { v.setNeedsDisplay() }

        func draw(in v: MTKView) {
            guard let contesto, let b = coda?.makeCommandBuffer(), v.drawableSize.width > 0, let d = v.currentDrawable else { return }
            let area = CGRect(origin: .zero, size: v.drawableSize)
            let densita = v.bounds.width > 0 ? v.drawableSize.width / v.bounds.width : 1
            var tela = CIImage(color: .black).cropped(to: area)
            if let i = immagine, i.extent.width > 0 {
                let m = margine * densita
                let k = min((area.width - 2 * m) / i.extent.width, (area.height - 2 * m) / i.extent.height) * zoom
                let x = (area.width - i.extent.width * k) / 2 + sposta.width * densita
                let y = (area.height - i.extent.height * k) / 2 - sposta.height * densita
                let t = CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)
                    .concatenating(CGAffineTransform(scaleX: k, y: k))
                    .concatenating(CGAffineTransform(translationX: x.rounded(), y: y.rounded()))
                tela = i.transformed(by: t, highQualityDownsample: k < 0.6).composited(over: tela).cropped(to: area)
            }
            let dest = CIRenderDestination(width: Int(area.width), height: Int(area.height), pixelFormat: v.colorPixelFormat, commandBuffer: b) { d.texture }
            dest.colorSpace = Pellicola.p3
            _ = try? contesto.startTask(toRender: tela, from: area, to: dest, at: .zero)
            b.present(d)
            b.commit()
        }
    }
}
