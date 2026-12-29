import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics
import CoreText
import CoreVideo
import ImageIO

/// Costruisce l'immagine finale: geometria → colore → effetti → cornice. Tutto con Core Image, senza kernel compilati.
final class Pellicola {
    static let condivisa = Pellicola()
    static let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
    static let lineare = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!

    let contesto = CIContext(options: [
        .workingColorSpace: Pellicola.lineare,
        .workingFormat: CIFormat.RGBAh,
        .cacheIntermediates: false,
        .name: "ProAICamera",
    ])

    private let lucchetto = NSLock()
    private var cubi: [(chiave: Int, dati: Data)] = []
    private var trame: [String: CGImage] = [:]

    struct Opzioni {
        var tetto: Float = 1            // luce massima della sorgente: oltre 1 per i RAW
        var conCornice = true
        var lato: Int = 40              // lato del cubo LUT
        var soloGeometria = false
        var ignoraRitaglio = false      // mentre si sta ritagliando
        var maschera: CIImage?          // soggetto in bianco, su tutta la foto originale
        var evidenzia = false           // scurisce lo sfondo per far vedere che cosa è stato trovato
    }

    // MARK: Catena completa

    func rendi(_ sorgente: CIImage, _ r: Ricetta, dati: DatiScatto, _ o: Opzioni = Opzioni()) -> CIImage {
        var img = Self.geometria(sorgente, r.geometria, ignoraRitaglio: o.ignoraRitaglio)
        let e = img.extent
        guard e.width > 1, e.height > 1, !o.soloGeometria else { return img }
        let fx = r.effetti
        let lungo = max(e.width, e.height)
        let m = r.zone.attive || o.evidenzia ? o.maschera.map { maschera($0, sorgente.extent, r.geometria, o, e) } : nil
        if let m, r.zone.sfocatura > 0 { img = sfocaSfondo(img, m, Double(r.zone.sfocatura), lungo) }

        if fx.chiarezza != 0 {
            img = img.clampedToExtent()
                .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: lungo * 0.02, kCIInputIntensityKey: Double(fx.chiarezza) * 0.38])
                .cropped(to: e)
        }
        if fx.nitidezza > 0 {
            img = img.clampedToExtent()
                .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: max(0.6, lungo * 0.0006), kCIInputIntensityKey: Double(fx.nitidezza) * 1.1])
                .cropped(to: e)
        }
        if fx.mosso > 0 {
            img = img.clampedToExtent()
                .applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: lungo * 0.03 * Double(fx.mosso), kCIInputAngleKey: Double(fx.mossoAngolo) * .pi / 180])
                .cropped(to: e)
        }
        if fx.alone > 0 { img = alone(img, Double(fx.alone), lungo) }
        if fx.bagliore > 0 { img = bagliore(img, Double(fx.bagliore), lungo) }

        let servono = fx.vignettatura > 0 || fx.infiltrazione > 0 || fx.polvere > 0 || fx.graffi > 0 || fx.grana > 0
        let zone = m != nil && r.zone.toni
        if servono || zone || !Base(r.colore, tetto: o.tetto).neutra || coloreAttivo(r) {
            // Da qui i valori sono "gamma" 0...1: le fusioni somigliano a quelle dei programmi di fotoritocco.
            func sviluppa(_ c: Colore) -> CIImage {
                var q = r
                q.colore = c
                let g = codifica(img, Base(c, tetto: o.tetto))
                return coloreAttivo(q) ? colore(g, q, o) : g
            }
            var g: CIImage
            if let m, zone { g = fondi(sviluppa(r.colore.con(r.zone.soggetto)), sviluppa(r.colore.con(r.zone.sfondo)), m, e) } else { g = sviluppa(r.colore) }
            if fx.infiltrazione > 0 { g = infiltrazione(g, Double(fx.infiltrazione), seme: fx.seme) }
            if fx.vignettatura > 0 { g = vignetta(g, Double(fx.vignettatura)) }
            if fx.grana > 0 { g = grana(g, Double(fx.grana), Double(fx.granaGrossa), seme: fx.seme, lungo: lungo) }
            if fx.polvere > 0 { g = trama(g, "polvere", Double(fx.polvere), seme: fx.seme) }
            if fx.graffi > 0 { g = trama(g, "graffi", Double(fx.graffi), seme: fx.seme) }
            img = g.applyingFilter("CISRGBToneCurveToLinear").cropped(to: e)
        }
        if o.evidenzia, let m { img = fondi(img, tinta(img, 0.22, 0.22, 0.22).cropped(to: e), m, e) }
        if r.timbroData && r.cornice != .bianco { img = timbro(img, dati.data) }
        if o.conCornice && r.cornice != .nessuna {
            // La foto si calcola prima di montarla: la cornice non deve dipendere da come Core Image semplifica la catena.
            if e.width * e.height < 30_000_000, let f = fissa(img) { img = f }
            img = cornice(img, r, dati)
        }
        return img
    }

    /// Calcola l'immagine una volta sola in un buffer sulla GPU: poi zoom e spostamenti non rifanno tutta la catena.
    func fissa(_ img: CIImage) -> CIImage? {
        let e = img.extent.integral
        guard e.width >= 1, e.height >= 1, e.width < 9000, e.height < 9000 else { return nil }
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(e.width), Int(e.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &b)
        guard let b else { return nil }
        contesto.render(img, to: b, bounds: e, colorSpace: Self.p3)
        return CIImage(cvPixelBuffer: b, options: [.colorSpace: Self.p3])
    }

    /// Il "negativo digitale": il RAW decodificato una volta sola in virgola mobile, con tutta la sua gamma.
    func negativo(_ img: CIImage) -> CIImage? {
        let e = img.extent.integral
        guard e.width >= 1, e.height >= 1, e.width < 9000, e.height < 9000 else { return nil }
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(e.width), Int(e.height), kCVPixelFormatType_64RGBAHalf,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &b)
        guard let b else { return nil }
        contesto.render(img, to: b, bounds: e, colorSpace: Self.lineare)
        return CIImage(cvPixelBuffer: b, options: [.colorSpace: Self.lineare])
    }

    /// Luce massima (99,7° percentile) e media: servono a sapere quanta gamma c'è oltre il bianco e se la decodifica è riuscita.
    func misura(_ img: CIImage) -> (tetto: Float, media: Float) {
        let k = 200 / max(img.extent.width, img.extent.height)
        let p = img.transformed(by: CGAffineTransform(scaleX: min(1, k), y: min(1, k)))
        let e = p.extent.integral
        let w = Int(e.width), h = Int(e.height)
        guard w > 0, h > 0, w <= 400, h <= 400 else { return (1, 0) }
        var v = [Float](repeating: 0, count: w * h * 4)
        v.withUnsafeMutableBytes { contesto.render(p, toBitmap: $0.baseAddress!, rowBytes: w * 16, bounds: e, format: .RGBAf, colorSpace: Self.lineare) }
        var m = [Float](), somma: Float = 0
        m.reserveCapacity(w * h)
        for i in 0..<(w * h) {
            let x = max(v[i * 4], v[i * 4 + 1], v[i * 4 + 2])
            guard x.isFinite else { continue }
            m.append(x)
            somma += x
        }
        guard !m.isEmpty else { return (1, 0) }
        m.sort()
        return (min(8, max(1, m[min(m.count - 1, Int(Float(m.count) * 0.997))])), somma / Float(m.count))
    }

    // MARK: Geometria

    static func geometria(_ s: CIImage, _ g: Geometria, ignoraRitaglio: Bool = false) -> CIImage {
        var img = s.transformed(by: CGAffineTransform(translationX: -s.extent.minX, y: -s.extent.minY))
        func riporta() { img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY)) }
        let q = ((g.quarti % 4) + 4) % 4
        if q != 0 {
            img = img.transformed(by: CGAffineTransform(rotationAngle: -.pi / 2 * CGFloat(q)))
            riporta()
        }
        if g.specchio {
            img = img.transformed(by: CGAffineTransform(scaleX: -1, y: 1))
            riporta()
        }
        let w = img.extent.width.rounded(), h = img.extent.height.rounded()
        if g.raddrizza != 0 {
            let a = CGFloat(g.raddrizza) * .pi / 180
            let k = scalaRaddrizza(w, h, a)
            let t = CGAffineTransform(translationX: w / 2, y: h / 2)
                .rotated(by: -a)
                .scaledBy(x: k, y: k)
                .translatedBy(x: -w / 2, y: -h / 2)
            img = img.clampedToExtent().transformed(by: t, highQualityDownsample: false)
        }
        img = img.cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
        if !ignoraRitaglio && g.ritaglio != CGRect(x: 0, y: 0, width: 1, height: 1) {
            let c = g.ritaglio
            var r = CGRect(x: c.minX * w, y: (1 - c.maxY) * h, width: c.width * w, height: c.height * h).integral
            r = r.intersection(CGRect(x: 0, y: 0, width: w, height: h))
            if r.width > 4 && r.height > 4 {
                img = img.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY))
            }
        }
        return img
    }

    /// Quanto ingrandire perché ruotando non si vedano angoli vuoti.
    static func scalaRaddrizza(_ w: CGFloat, _ h: CGFloat, _ a: CGFloat) -> CGFloat {
        cos(abs(a)) + max(w / h, h / w) * sin(abs(a))
    }

    // MARK: Soggetto e sfondo

    /// Porta la maschera sulla foto già ruotata e ritagliata.
    private func maschera(_ m: CIImage, _ originale: CGRect, _ g: Geometria, _ o: Opzioni, _ e: CGRect) -> CIImage {
        let s = m.transformed(by: CGAffineTransform(translationX: -m.extent.minX, y: -m.extent.minY)
            .concatenating(CGAffineTransform(scaleX: originale.width / m.extent.width, y: originale.height / m.extent.height)))
            .clampedToExtent().cropped(to: CGRect(origin: .zero, size: originale.size))
        return Self.geometria(s, g, ignoraRitaglio: o.ignoraRitaglio).clampedToExtent().cropped(to: e)
    }

    private func fondi(_ sopra: CIImage, _ sotto: CIImage, _ m: CIImage, _ e: CGRect) -> CIImage {
        sopra.applyingFilter("CIBlendWithRedMask", parameters: [kCIInputBackgroundImageKey: sotto, kCIInputMaskImageKey: m]).cropped(to: e)
    }

    /// Sfocatura da obiettivo luminoso. Lo sfondo si sfoca senza il soggetto, altrimenti i suoi colori formerebbero un alone tutto attorno.
    private func sfocaSfondo(_ img: CIImage, _ m: CIImage, _ q: Double, _ lungo: CGFloat) -> CIImage {
        let e = img.extent
        let raggio = lungo * 0.030 * CGFloat(q)
        guard raggio > 0.5 else { return img }
        // Uno sfondo molto sfocato non ha dettagli: si calcola in piccolo.
        let k = min(1, 18 / raggio)
        let scala = CGAffineTransform(scaleX: k, y: k)
        let p = k < 1 ? img.transformed(by: scala, highQualityDownsample: true) : img
        let pe = CGRect(x: 0, y: 0, width: (e.width * k).rounded(.down), height: (e.height * k).rounded(.down))
        let mp = (k < 1 ? m.transformed(by: scala, highQualityDownsample: true) : m).clampedToExtent().cropped(to: pe)
        let vuoto = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: pe)
        let soloSfondo = vuoto.applyingFilter("CIBlendWithRedMask", parameters: [kCIInputBackgroundImageKey: p.clampedToExtent().cropped(to: pe), kCIInputMaskImageKey: mp]).cropped(to: pe)
        let sfocato = soloSfondo.clampedToExtent()
            .applyingFilter("CIBokehBlur", parameters: [kCIInputRadiusKey: raggio * k, "inputRingAmount": 0, "inputRingSize": 0.1, "inputSoftness": 0.6])
            .cropped(to: pe)
        // CIColorMatrix divide i colori per l'alfa: resta la media dei soli punti di sfondo.
        let pieno = sfocato.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ]).cropped(to: pe)
        let grande = pieno.clampedToExtent().transformed(by: CGAffineTransform(scaleX: e.width / pe.width, y: e.height / pe.height)).cropped(to: e)
        return fondi(img, grande, m, e)
    }

    // MARK: Colore

    private func coloreAttivo(_ r: Ricetta) -> Bool {
        if r.look != "originale" && r.forzaLook > 0 { return true }
        // Esposizione e bilanciamento sono già nella base.
        var c = r.colore
        c.esposizione = 0
        c.temperatura = 0
        c.verdeMagenta = 0
        return c != Colore()
    }

    /// Luce lineare (anche oltre il bianco) → valori sRGB 0...1, con esposizione, bilanciamento e rientro delle alte luci.
    private func codifica(_ img: CIImage, _ base: Base) -> CIImage {
        let e = img.extent
        let positiva = img.applyingFilter("CIColorClamp", parameters: [
            "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputMaxComponents": CIVector(x: 64, y: 64, z: 64, w: 1),
        ])
        let g = positiva.applyingFilter("CILinearToSRGBToneCurve")
        guard !base.neutra else { return g.cropped(to: e) }
        // Il dominio copre tutto ciò che, dopo i guadagni, resta sotto il bianco.
        let dominio = inGamma(max(1, base.bianco / max(0.05, base.guadagni.min())))
        return g.applyingFilter("CIColorCurves", parameters: [
            "inputCurvesData": base.tabella(1024, dominio: dominio),
            "inputCurvesDomain": CIVector(x: 0, y: CGFloat(dominio)),
            "inputColorSpace": Self.lineare,
        ]).cropped(to: e)
    }

    private func colore(_ img: CIImage, _ r: Ricetta, _ o: Opzioni) -> CIImage {
        var h = Hasher()
        h.combine(r.colore)
        h.combine(r.look)
        h.combine(r.forzaLook)
        h.combine(o.lato)
        let dati = cubo(h.finalize()) { Sviluppo(colore: r.colore, look: Look.trova(r.look), forza: r.forzaLook).cubo(o.lato) }
        return img.applyingFilter("CIColorCube", parameters: ["inputCubeDimension": o.lato, "inputCubeData": dati]).cropped(to: img.extent)
    }

    private func cubo(_ chiave: Int, _ crea: () -> Data) -> Data {
        lucchetto.lock()
        if let c = cubi.first(where: { $0.chiave == chiave }) {
            lucchetto.unlock()
            return c.dati
        }
        lucchetto.unlock()
        let d = crea()
        lucchetto.lock()
        cubi.append((chiave, d))
        if cubi.count > 48 { cubi.removeFirst(cubi.count - 48) }
        lucchetto.unlock()
        return d
    }

    // MARK: Effetti ottici (in luce lineare)

    private func alteLuci(_ img: CIImage, soglia: Double) -> CIImage {
        // max(0, luminanza - soglia) riscalata, in grigio
        let k = 1 / (1 - soglia)
        return img
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.30 * k, y: 0.55 * k, z: 0.15 * k, w: 0),
                "inputGVector": CIVector(x: 0.30 * k, y: 0.55 * k, z: 0.15 * k, w: 0),
                "inputBVector": CIVector(x: 0.30 * k, y: 0.55 * k, z: 0.15 * k, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: -soglia * k, y: -soglia * k, z: -soglia * k, w: 0),
            ])
            .applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 2.2, y: 2.2, z: 2.2, w: 1),
            ])
    }

    private func tinta(_ img: CIImage, _ r: Double, _ g: Double, _ b: Double) -> CIImage {
        img.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
    }

    private func sfoca(_ img: CIImage, _ raggio: Double, _ e: CGRect) -> CIImage {
        img.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: raggio]).cropped(to: e)
    }

    private func somma(_ sopra: CIImage, _ sotto: CIImage) -> CIImage {
        // La somma porta l'alfa a 2 e CIColorMatrix divide i colori per l'alfa: il fattore 2 li rimette a posto.
        // Niente settingAlphaOne: su iOS fa trattare la foto come opaca anche fuori dai bordi e copre le cornici.
        sopra.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: sotto])
            .cropped(to: sotto.extent)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 2, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 2, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 2, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.5),
            ])
            .cropped(to: sotto.extent)
    }

    /// Alone rossastro attorno alle luci forti, come sulla pellicola senza strato antialo.
    private func alone(_ img: CIImage, _ q: Double, _ lungo: CGFloat) -> CIImage {
        let luci = alteLuci(img, soglia: 0.62)
        let largo = tinta(sfoca(luci, lungo * 0.016, img.extent), 0.52 * q, 0.10 * q, 0.02 * q)
        let stretto = tinta(sfoca(luci, lungo * 0.004, img.extent), 0.26 * q, 0.08 * q, 0.02 * q)
        return somma(largo, somma(stretto, img))
    }

    private func bagliore(_ img: CIImage, _ q: Double, _ lungo: CGFloat) -> CIImage {
        let luci = sfoca(alteLuci(img, soglia: 0.45), lungo * 0.03, img.extent)
        let velo = sfoca(img, lungo * 0.02, img.extent)
        let morbida = velo.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: img, kCIInputTimeKey: 1 - 0.35 * q,
        ]).cropped(to: img.extent)
        return somma(tinta(luci, 0.34 * q, 0.31 * q, 0.27 * q), morbida)
    }

    // MARK: Effetti di stampa (valori gamma)

    private func grana(_ img: CIImage, _ q: Double, _ grossa: Double, seme: Int, lungo: CGFloat) -> CIImage {
        let e = img.extent
        let passo = max(0.35, Double(lungo) / 3000 * (0.8 + 1.8 * grossa))
        let sposta = CGAffineTransform(translationX: -CGFloat(seme % 97) * 131, y: -CGFloat(seme % 89) * 97)
        let rumore = CIFilter.randomGenerator().outputImage!
            .transformed(by: sposta.concatenating(CGAffineTransform(scaleX: passo, y: passo)))
            .cropped(to: e.insetBy(dx: -8, dy: -8))
            .settingAlphaOne(in: e.insetBy(dx: -8, dy: -8))
        let raggio = max(0.4, passo * 0.55)
        let k = 0.42 * q * (1 + raggio * 0.6)
        let grigio = rumore
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.5, y: 0.5, z: 0, w: 0),
                "inputGVector": CIVector(x: 0.5, y: 0.5, z: 0, w: 0),
                "inputBVector": CIVector(x: 0.5, y: 0.5, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: raggio])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: k * 2, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: k * 2, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: k * 2, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0.5 - k, y: 0.5 - k, z: 0.5 - k, w: 1),
            ])
            .cropped(to: e)
        return grigio.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: img]).cropped(to: e)
    }

    private func vignetta(_ img: CIImage, _ q: Double) -> CIImage {
        let e = img.extent
        // Gradiente 0 → 1 dal centro all'angolo, incurvato: scurisce piano e senza bordi visibili.
        let f = CIFilter.radialGradient()
        let scala: CGFloat = 1000
        f.center = .zero
        f.radius0 = 0
        f.radius1 = Float(scala * 1.45)
        f.color0 = CIColor(red: 0, green: 0, blue: 0)
        f.color1 = CIColor(red: 1, green: 1, blue: 1)
        let v = 0.80 * q
        let m = f.outputImage!
            .cropped(to: CGRect(x: -scala * 1.1, y: -scala * 1.1, width: scala * 2.2, height: scala * 2.2))
            .applyingFilter("CIGammaAdjust", parameters: ["inputPower": 2.6])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: -v, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: -v, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: -v, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 0),
            ])
            .transformed(by: CGAffineTransform(scaleX: e.width / 2 / scala, y: e.height / 2 / scala)
                .concatenating(CGAffineTransform(translationX: e.midX, y: e.midY)))
            .cropped(to: e)
        return m.applyingFilter("CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: img]).cropped(to: e)
    }

    private func infiltrazione(_ img: CIImage, _ q: Double, seme: Int) -> CIImage {
        let e = img.extent
        var rng = Casuale(seme &* 7919 &+ 3)
        var out = img
        let lati = [CGPoint(x: e.minX, y: e.midY), CGPoint(x: e.maxX, y: e.midY), CGPoint(x: e.midX, y: e.maxY), CGPoint(x: e.midX, y: e.minY)]
        let lungo = max(e.width, e.height)
        for i in 0..<2 {
            let l = Int(rng.numero() * 3.99)
            var c = lati[l]
            if l < 2 { c.y += (rng.numero() - 0.5) * e.height * 0.9 } else { c.x += (rng.numero() - 0.5) * e.width * 0.9 }
            let f = CIFilter.radialGradient()
            f.center = c
            f.radius0 = Float(lungo * 0.02)
            f.radius1 = Float(lungo * (0.35 + 0.35 * rng.numero()))
            let forte = q * (i == 0 ? 0.95 : 0.6)
            f.color0 = CIColor(red: 1.0 * forte, green: (0.42 + 0.25 * rng.numero()) * forte, blue: 0.14 * forte)
            f.color1 = CIColor(red: 0, green: 0, blue: 0)
            out = f.outputImage!.cropped(to: e)
                .applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: e)
        }
        return out
    }

    private func trama(_ img: CIImage, _ tipo: String, _ q: Double, seme: Int) -> CIImage {
        let e = img.extent
        let largo = e.width >= e.height
        let chiave = "\(tipo)-\(seme)-\(largo)-\(Int((max(e.width, e.height) / min(e.width, e.height)) * 20))"
        lucchetto.lock()
        var cg = trame[chiave]
        lucchetto.unlock()
        if cg == nil {
            cg = Self.disegnaTrama(tipo, rapporto: e.width / e.height, seme: seme)
            lucchetto.lock()
            if trame.count > 8 { trame.removeAll() }
            trame[chiave] = cg
            lucchetto.unlock()
        }
        guard let cg else { return img }
        // I valori della trama sono già "gamma": niente conversione di colore.
        let t = CIImage(cgImage: cg, options: [.colorSpace: NSNull()])
        let sopra = t
            .transformed(by: CGAffineTransform(scaleX: e.width / t.extent.width, y: e.height / t.extent.height))
            .transformed(by: CGAffineTransform(translationX: e.minX, y: e.minY))
        return tinta(sopra, q, q, q)
            .applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: img]).cropped(to: e)
    }

    private static func disegnaTrama(_ tipo: String, rapporto: CGFloat, seme: Int) -> CGImage? {
        let lungo: CGFloat = 2200
        let w = rapporto >= 1 ? lungo : lungo * rapporto
        let h = rapporto >= 1 ? lungo / rapporto : lungo
        guard let c = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        c.setFillColor(gray: 0, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        var r = Casuale(seme &* 104729 &+ (tipo == "polvere" ? 11 : 29))
        c.setLineCap(.round)
        if tipo == "polvere" {
            for _ in 0..<150 {
                let p = CGPoint(x: r.numero() * w, y: r.numero() * h)
                let g = pow(r.numero(), 3) * 5 + 0.8
                c.setFillColor(gray: 0.35 + 0.65 * r.numero(), alpha: 0.5 + 0.5 * r.numero())
                c.fillEllipse(in: CGRect(x: p.x, y: p.y, width: g * (0.7 + 0.8 * r.numero()), height: g))
            }
            for _ in 0..<16 {   // peli
                var p = CGPoint(x: r.numero() * w, y: r.numero() * h)
                var a = r.numero() * 2 * .pi
                let giro = (r.numero() - 0.5) * 0.35
                c.setStrokeColor(gray: 0.75, alpha: 0.35 + 0.5 * r.numero())
                c.setLineWidth(1 + r.numero() * 1.4)
                c.move(to: p)
                for _ in 0..<Int(8 + r.numero() * 16) {
                    a += giro + (r.numero() - 0.5) * 0.25
                    p.x += cos(a) * 5
                    p.y += sin(a) * 5
                    c.addLine(to: p)
                }
                c.strokePath()
            }
        } else {
            // I graffi corrono nel verso di scorrimento della pellicola, cioè lungo il lato lungo.
            let orizzontale = w >= h
            for _ in 0..<26 {
                let pos = r.numero() * (orizzontale ? h : w)
                let da = r.numero() * lungo * 0.8
                let quanto = (r.numero() < 0.25 ? 1 : pow(r.numero(), 2) * 0.5 + 0.04) * lungo
                let deriva = (r.numero() - 0.5) * 8
                c.setStrokeColor(gray: 0.6 + 0.4 * r.numero(), alpha: 0.25 + 0.6 * r.numero())
                c.setLineWidth(0.7 + pow(r.numero(), 3) * 2.4)
                let a = orizzontale ? CGPoint(x: da, y: pos) : CGPoint(x: pos, y: da)
                let b = orizzontale ? CGPoint(x: da + quanto, y: pos + deriva) : CGPoint(x: pos + deriva, y: da + quanto)
                c.move(to: a)
                c.addLine(to: b)
                c.strokePath()
            }
        }
        return c.makeImage()
    }

    // MARK: Timbro e cornici

    private func timbro(_ img: CIImage, _ data: Date) -> CIImage {
        let e = img.extent
        let corto = min(e.width, e.height)
        let alto = corto * 0.036
        let d = Calendar.current.dateComponents([.day, .month, .year], from: data)
        let testo = String(format: "%2d %2d '%02d", d.day ?? 1, d.month ?? 1, (d.year ?? 2000) % 100)
        guard let cg = SetteSegmenti.immagine(testo, altezza: max(12, alto.rounded())) else { return img }
        let t = CIImage(cgImage: cg)
        let m = corto * 0.055
        let pos = CGAffineTransform(translationX: e.maxX - m - t.extent.width, y: e.minY + m - t.extent.height * 0.2)
        let cifre = t.transformed(by: pos)
        let luce = cifre.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: alto * 0.22])
        return cifre.composited(over: luce.composited(over: img)).cropped(to: e)
    }

    private func piena(_ r: Double, _ g: Double, _ b: Double, _ rect: CGRect) -> CIImage {
        CIImage(color: CIColor(red: r, green: g, blue: b, colorSpace: Self.p3) ?? .white).cropped(to: rect)
    }

    private func cornice(_ img: CIImage, _ r: Ricetta, _ dati: DatiScatto) -> CIImage {
        let e = img.extent
        let corto = min(e.width, e.height)
        func con(_ sin: CGFloat, _ des: CGFloat, _ su: CGFloat, _ giu: CGFloat, _ colore: (Double, Double, Double)) -> CIImage {
            let tela = CGRect(x: 0, y: 0, width: (e.width + sin + des).rounded(), height: (e.height + su + giu).rounded())
            return img.transformed(by: CGAffineTransform(translationX: sin.rounded(), y: giu.rounded()))
                .composited(over: piena(colore.0, colore.1, colore.2, tela)).cropped(to: tela)
        }
        switch r.cornice {
        case .nessuna:
            return img
        case .semplice:
            let b = corto * 0.045
            return con(b, b, b, b, (1, 1, 1))
        case .bianco:
            let b = corto * 0.065
            var out = con(b, b, b * 1.15, corto * 0.25, (0.975, 0.97, 0.955))
            if r.timbroData {
                let f = DateFormatter()
                f.locale = Locale(identifier: "it_IT")
                f.dateFormat = "d MMMM yyyy"
                out = scritta(out, f.string(from: dati.data), font: "Noteworthy-Light", corpo: corto * 0.052,
                              colore: CGColor(srgbRed: 0.16, green: 0.17, blue: 0.24, alpha: 0.9),
                              in: CGRect(x: b, y: 0, width: e.width, height: corto * 0.25), centrata: true)
            }
            return out
        case .carta:
            let b = corto * 0.10
            var out = con(b, b, b, b, (0.945, 0.925, 0.885))
            let t = out.extent
            // Fibra della carta
            let fibra = CIFilter.randomGenerator().outputImage!
                .transformed(by: CGAffineTransform(scaleX: max(1, corto / 700) * 2.2, y: max(1, corto / 700)))
                .cropped(to: t)
                .settingAlphaOne(in: t)
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0.10, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0.10, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0.10, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: 0.92, y: 0.92, z: 0.92, w: 1),
                ]).cropped(to: t)
            out = fibra.applyingFilter("CIMultiplyBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: t)
            return out
        case .nero:
            let b = corto * 0.05
            let filo = max(1, corto * 0.004)
            let interno = img.transformed(by: CGAffineTransform(translationX: (b + filo).rounded(), y: (b + filo).rounded()))
            let tela = CGRect(x: 0, y: 0, width: (e.width + 2 * (b + filo)).rounded(), height: (e.height + 2 * (b + filo)).rounded())
            let linea = piena(0.93, 0.93, 0.91, interno.extent.insetBy(dx: -filo, dy: -filo))
            return interno.composited(over: linea.composited(over: piena(0.015, 0.015, 0.015, tela))).cropped(to: tela)
        case .negativo:
            return negativo(img, dati)
        case .dati:
            let b = corto * 0.03
            let fascia = corto * 0.17
            var out = con(b, b, b, fascia, (1, 1, 1))
            let nome = dati.dispositivo.isEmpty ? "Pro AI Camera" : dati.dispositivo
            out = scritta(out, nome, font: "HelveticaNeue-Bold", corpo: corto * 0.036, colore: CGColor(gray: 0.06, alpha: 1),
                          in: CGRect(x: b * 1.6, y: fascia * 0.50, width: e.width * 0.8, height: fascia * 0.28), centrata: false)
            let sotto = dati.riga.isEmpty ? "Dati di scatto non disponibili" : dati.riga
            out = scritta(out, sotto, font: "DINAlternate-Bold", corpo: corto * 0.033, colore: CGColor(gray: 0.42, alpha: 1),
                          in: CGRect(x: b * 1.6, y: fascia * 0.20, width: e.width * 0.9, height: fascia * 0.26), centrata: false)
            return out
        }
    }

    private func negativo(_ img: CIImage, _ dati: DatiScatto) -> CIImage {
        let e = img.extent
        // La perforazione segue il lato lungo.
        let orizzontale = e.width >= e.height
        let corto = min(e.width, e.height)
        let banda = (corto * 0.155).rounded(), lato = (corto * 0.045).rounded()
        let tela = orizzontale
            ? CGRect(x: 0, y: 0, width: e.width + 2 * lato, height: e.height + 2 * banda)
            : CGRect(x: 0, y: 0, width: e.width + 2 * banda, height: e.height + 2 * lato)
        // Si disegna la striscia a risoluzione ridotta: sono solo forme piatte.
        let k = min(1, 2400 / max(tela.width, tela.height))
        let W = tela.width * k, H = tela.height * k
        guard let c = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: Self.p3,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return img }
        c.setFillColor(CGColor(srgbRed: 0.055, green: 0.042, blue: 0.036, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: W, height: H))
        let b = banda * k
        let L = orizzontale ? W : H, T = orizzontale ? H : W
        let passo = b * 0.62
        let foroL = passo * 0.52, foroT = b * 0.38
        let quanti = Int((L / passo).rounded())
        let p = L / CGFloat(max(1, quanti))
        c.setFillColor(CGColor(srgbRed: 0.97, green: 0.96, blue: 0.94, alpha: 1))
        for i in 0..<quanti {
            let s = (CGFloat(i) + 0.5) * p - foroL / 2
            for t in [b * 0.20, T - b * 0.20 - foroT] {
                let q = orizzontale ? CGRect(x: s, y: t, width: foroL, height: foroT) : CGRect(x: t, y: s, width: foroT, height: foroL)
                c.addPath(CGPath(roundedRect: q, cornerWidth: foroL * 0.22, cornerHeight: foroL * 0.22, transform: nil))
            }
        }
        c.fillPath()
        // Scritte di bordo
        let d = Calendar.current.dateComponents([.day, .hour, .minute], from: dati.data)
        let n = ((d.day ?? 1) + (d.hour ?? 0) + (d.minute ?? 0)) % 36 + 1
        let arancio = CGColor(srgbRed: 0.98, green: 0.62, blue: 0.20, alpha: 0.92)
        let corpo = b * 0.17
        c.saveGState()
        if !orizzontale {
            c.translateBy(x: W, y: 0)
            c.rotate(by: .pi / 2)
        }
        for (i, testo) in ["PRO AI 400", "\(n)", "\(n)A", "PRO AI 400"].enumerated() {
            Self.scrivi(c, testo, font: "DINAlternate-Bold", corpo: corpo, colore: arancio, x: L * (0.06 + 0.25 * CGFloat(i)), y: T - b * 0.90)
            Self.scrivi(c, i % 2 == 0 ? "\(n)" : "\(n)A", font: "DINAlternate-Bold", corpo: corpo, colore: arancio, x: L * (0.12 + 0.25 * CGFloat(i)), y: b * 0.74)
        }
        c.restoreGState()
        guard let cg = c.makeImage() else { return img }
        let striscia = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: tela.width / CGFloat(cg.width), y: tela.height / CGFloat(cg.height)))
        let foto = img.transformed(by: CGAffineTransform(translationX: orizzontale ? lato : banda, y: orizzontale ? banda : lato))
        return foto.composited(over: striscia).cropped(to: tela)
    }

    private func scritta(_ img: CIImage, _ testo: String, font: String, corpo: CGFloat, colore: CGColor, in r: CGRect, centrata: Bool) -> CIImage {
        guard r.width > 2, r.height > 2,
              let c = CGContext(data: nil, width: Int(r.width), height: Int(r.height), bitsPerComponent: 8, bytesPerRow: 0, space: Self.p3,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return img }
        var k = corpo
        let w = Self.larghezza(testo, font: font, corpo: corpo)
        if w > r.width { k = corpo * r.width / w }
        let x = centrata ? (r.width - min(w, r.width)) / 2 : 0
        Self.scrivi(c, testo, font: font, corpo: k, colore: colore, x: x, y: r.height / 2 - k * 0.34)
        guard let cg = c.makeImage() else { return img }
        return CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: r.minX.rounded(), y: r.minY.rounded()))
            .composited(over: img).cropped(to: img.extent)
    }

    private static func riga(_ testo: String, _ font: String, _ corpo: CGFloat, _ colore: CGColor) -> CTLine {
        let f = CTFontCreateWithName(font as CFString, corpo, nil)
        let a = NSAttributedString(string: testo, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): f,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): colore,
        ])
        return CTLineCreateWithAttributedString(a)
    }
    static func larghezza(_ testo: String, font: String, corpo: CGFloat) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(riga(testo, font, corpo, CGColor(gray: 0, alpha: 1)), nil, nil, nil))
    }
    static func scrivi(_ c: CGContext, _ testo: String, font: String, corpo: CGFloat, colore: CGColor, x: CGFloat, y: CGFloat) {
        c.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(riga(testo, font, corpo, colore), c)
    }
}

/// Numeri casuali ripetibili: lo stesso seme dà sempre gli stessi graffi.
struct Casuale {
    private var s: UInt64
    init(_ seme: Int) { s = UInt64(bitPattern: Int64(seme)) &* 0x9E3779B97F4A7C15 &+ 0x1234567 }
    mutating func numero() -> CGFloat {
        s ^= s << 13
        s ^= s >> 7
        s ^= s << 17
        return CGFloat(s % 1_000_003) / 1_000_003
    }
}

/// Cifre a sette segmenti come quelle dei dorsi datario.
enum SetteSegmenti {
    private static let mappa: [Character: [Int]] = [
        "0": [0, 1, 2, 3, 4, 5], "1": [1, 2], "2": [0, 1, 6, 4, 3], "3": [0, 1, 6, 2, 3], "4": [5, 6, 1, 2],
        "5": [0, 5, 6, 2, 3], "6": [0, 5, 4, 3, 2, 6], "7": [0, 1, 2], "8": [0, 1, 2, 3, 4, 5, 6], "9": [6, 5, 0, 1, 2, 3],
    ]

    static func immagine(_ testo: String, altezza h: CGFloat) -> CGImage? {
        let w = h * 0.56, sp = h * 0.22, s = h * 0.13
        let larghi = testo.map { c -> CGFloat in c == "'" ? w * 0.35 : w }
        let tot = larghi.reduce(0, +) + sp * CGFloat(max(0, testo.count - 1))
        let m = h * 0.2
        guard let c = CGContext(data: nil, width: Int(tot + 2 * m), height: Int(h + 2 * m), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: m, y: m)
        c.setFillColor(CGColor(srgbRed: 1, green: 0.50, blue: 0.13, alpha: 0.96))
        var x: CGFloat = 0
        for (i, ch) in testo.enumerated() {
            if ch == "'" {
                c.fill(CGRect(x: x + w * 0.1, y: h * 0.72, width: s, height: h * 0.26))
            } else if let seg = mappa[ch] {
                let g = s * 0.18, m2 = h / 2
                for k in seg {
                    let p = CGMutablePath()
                    func oriz(_ y: CGFloat) {
                        p.addLines(between: [CGPoint(x: x + g + s / 2, y: y), CGPoint(x: x + g + s, y: y + s / 2), CGPoint(x: x + w - g - s, y: y + s / 2),
                                             CGPoint(x: x + w - g - s / 2, y: y), CGPoint(x: x + w - g - s, y: y - s / 2), CGPoint(x: x + g + s, y: y - s / 2)])
                    }
                    func vert(_ cx: CGFloat, _ y0: CGFloat, _ y1: CGFloat) {
                        p.addLines(between: [CGPoint(x: cx, y: y0 + g), CGPoint(x: cx + s / 2, y: y0 + g + s / 2), CGPoint(x: cx + s / 2, y: y1 - g - s / 2),
                                             CGPoint(x: cx, y: y1 - g), CGPoint(x: cx - s / 2, y: y1 - g - s / 2), CGPoint(x: cx - s / 2, y: y0 + g + s / 2)])
                    }
                    switch k {
                    case 0: oriz(h - s / 2)
                    case 1: vert(x + w - s / 2, m2, h - s / 2)
                    case 2: vert(x + w - s / 2, s / 2, m2)
                    case 3: oriz(s / 2)
                    case 4: vert(x + s / 2, s / 2, m2)
                    case 5: vert(x + s / 2, m2, h - s / 2)
                    default: oriz(m2)
                    }
                    p.closeSubpath()
                    c.addPath(p)
                }
                c.fillPath()
            }
            x += larghi[i] + sp
        }
        return c.makeImage()
    }
}
