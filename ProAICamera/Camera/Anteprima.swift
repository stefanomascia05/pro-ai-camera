import SwiftUI
import AVFoundation

/// Immagine dal vivo. Converte i tocchi nelle coordinate che servono alla messa a fuoco.
struct Anteprima: UIViewRepresentable {
    let sessione: AVCaptureSession
    var convertitore: (@escaping (CGPoint) -> CGPoint) -> Void

    final class Vista: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var livello: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        override func layoutSubviews() {
            super.layoutSubviews()
            if let c = livello.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        }
    }

    func makeUIView(context: Context) -> Vista {
        let v = Vista()
        v.backgroundColor = .black
        v.livello.session = sessione
        v.livello.videoGravity = .resizeAspect
        convertitore { [weak v] p in v?.livello.captureDevicePointConverted(fromLayerPoint: p) ?? CGPoint(x: 0.5, y: 0.5) }
        return v
    }
    func updateUIView(_ v: Vista, context: Context) {
        if let c = v.livello.connection, c.isVideoRotationAngleSupported(90), c.videoRotationAngle != 90 { c.videoRotationAngle = 90 }
    }
}

/// Tutto ciò che si disegna sopra l'immagine: maschera, griglia, livella, sagoma, riquadro da raggiungere.
struct Mirino: View {
    @Environment(Fotocamera.self) private var cam
    @AppStorage("griglia") private var griglia = Griglia.terzi
    @AppStorage("livella") private var mostraLivella = true
    var area: CGSize
    @Binding var tratto: CGRect?

    private func px(_ r: CGRect) -> CGRect { CGRect(x: r.minX * area.width, y: r.minY * area.height, width: r.width * area.width, height: r.height * area.height) }

    var body: some View {
        let taglio = px(cam.ritaglio)
        ZStack(alignment: .topLeading) {
            // Fuori dall'inquadratura si vede ancora la scena, come in un mirino a telemetro.
            Path { p in
                p.addRect(CGRect(origin: .zero, size: area))
                p.addRect(taglio)
            }
            .fill(Color.black.opacity(0.62), style: FillStyle(eoFill: true))

            if griglia != .nessuna { DisegnoGriglia(tipo: griglia).stroke(.white.opacity(0.26), lineWidth: 0.6).frame(width: taglio.width, height: taglio.height).offset(x: taglio.minX, y: taglio.minY) }

            if let g = cam.guida { SagomaGuida(guida: g, somiglianza: cam.somiglianza, taglio: taglio) }

            if mostraLivella && cam.bersaglio == nil && abs(cam.livella.rollio) > 0.6 && abs(cam.livella.rollio) < 18 {
                LineaLivella(angolo: cam.livella.rollio, giro: cam.livella.giro)
                    .position(x: taglio.midX, y: taglio.midY)
                    .transition(.opacity)
            }

            if let b = cam.bersaglio { Traguardo(riquadro: px(b), taglio: taglio, centrato: cam.centrato, allineato: cam.allineato) }

            if let t = tratto {
                Rectangle().strokeBorder(Tema.ambra, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])).frame(width: t.width, height: t.height).offset(x: t.minX, y: t.minY)
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
        .clipped()
        .allowsHitTesting(false)
    }
}

private struct DisegnoGriglia: Shape {
    var tipo: Griglia
    func path(in r: CGRect) -> Path {
        var p = Path()
        func v(_ x: CGFloat) { p.move(to: CGPoint(x: r.width * x, y: 0)); p.addLine(to: CGPoint(x: r.width * x, y: r.height)) }
        func h(_ y: CGFloat) { p.move(to: CGPoint(x: 0, y: r.height * y)); p.addLine(to: CGPoint(x: r.width, y: r.height * y)) }
        switch tipo {
        case .nessuna: break
        case .terzi: v(1 / 3); v(2 / 3); h(1 / 3); h(2 / 3)
        case .aurea: v(0.382); v(0.618); h(0.382); h(0.618)
        case .centro: v(0.5); h(0.5)
        case .diagonali:
            p.move(to: .zero); p.addLine(to: CGPoint(x: r.width, y: r.height))
            p.move(to: CGPoint(x: r.width, y: 0)); p.addLine(to: CGPoint(x: 0, y: r.height))
        }
        return p
    }
}

private struct LineaLivella: View {
    var angolo: Double
    var giro: Giro
    var body: some View {
        HStack(spacing: 54) {
            Capsule().frame(width: 42, height: 1.5)
            Capsule().frame(width: 42, height: 1.5)
        }
        .foregroundStyle(abs(angolo) < 1 ? Tema.verde : Tema.ambra)
        .rotationEffect(.degrees(-angolo) + giro.angoloIcone)
        .shadow(color: .black.opacity(0.5), radius: 2)
    }
}

/// Il gesto è uno solo: porta il punto dentro l'anello.
private struct Traguardo: View {
    var riquadro: CGRect
    var taglio: CGRect
    var centrato: Bool
    var allineato: Bool

    var body: some View {
        let colore = allineato ? Tema.verde : (centrato ? Tema.ambra : Color.white)
        let punto = CGPoint(x: riquadro.midX, y: riquadro.midY)
        let anello = CGPoint(x: taglio.midX, y: taglio.midY)
        ZStack(alignment: .topLeading) {
            // La parte di scena che resterebbe fuori si scurisce appena.
            Path { p in
                p.addRect(taglio)
                p.addRect(riquadro.intersection(taglio))
            }
            .fill(Color.black.opacity(allineato ? 0 : 0.28), style: FillStyle(eoFill: true))

            Angoli(braccio: 26)
                .stroke(colore, style: StrokeStyle(lineWidth: allineato ? 4 : 2.5, lineCap: .round, lineJoin: .round))
                .frame(width: max(1, riquadro.width), height: max(1, riquadro.height))
                .offset(x: riquadro.minX, y: riquadro.minY)

            if !allineato {
                Path { p in
                    let d = hypot(punto.x - anello.x, punto.y - anello.y)
                    guard d > 30 else { return }
                    let ux = (punto.x - anello.x) / d, uy = (punto.y - anello.y) / d
                    p.move(to: CGPoint(x: anello.x + ux * 17, y: anello.y + uy * 17))
                    p.addLine(to: CGPoint(x: punto.x - ux * 9, y: punto.y - uy * 9))
                }
                .stroke(colore.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
            }
            Circle().strokeBorder(colore, lineWidth: 2).frame(width: 30, height: 30).position(anello)
            Circle().fill(colore).frame(width: allineato ? 22 : 11, height: allineato ? 22 : 11).position(allineato ? anello : punto)
        }
        .shadow(color: .black.opacity(0.45), radius: 2)
        .animation(.easeOut(duration: 0.12), value: allineato)
    }
}

/// Sagoma della posa scelta, ferma nel mirino.
private struct SagomaGuida: View {
    var guida: GuidaPosa
    var somiglianza: Double?
    var taglio: CGRect

    var body: some View {
        if let s = SagomePose.condivisa.sagoma(guida.posa, guida.specchio) {
            let busto = guida.posa.taglio == "busto"
            let margine: CGFloat = busto ? 0.10 : 0.05
            let k = min(taglio.width * 0.94 / s.campo.width, taglio.height * (1 - margine * (busto ? 1 : 2)) / s.campo.height) * guida.scala
            let w = s.campo.width * k, h = s.campo.height * k
            let bene = (somiglianza ?? 0) >= 0.82
            Image(decorative: s.immagine, scale: 1)
                .resizable()
                .renderingMode(.template)
                .foregroundStyle(bene ? Tema.verde : .white)
                .opacity(bene ? 0.42 : 0.30)
                .frame(width: w, height: h)
                .position(x: taglio.midX + guida.sposta.width,
                          y: (busto ? taglio.maxY - h / 2 : taglio.maxY - taglio.height * margine - h / 2) + guida.sposta.height)
        }
    }
}

@MainActor
final class SagomePose {
    static let condivisa = SagomePose()
    private var memoria: [String: DisegnoPosa.Sagoma] = [:]
    func sagoma(_ p: Posa, _ specchio: Bool) -> DisegnoPosa.Sagoma? {
        let k = p.id + (specchio ? "-s" : "")
        if let s = memoria[k] { return s }
        let s = DisegnoPosa.sagoma(p, specchio: specchio, puntiPerTesta: 90)
        memoria[k] = s
        return s
    }
}
