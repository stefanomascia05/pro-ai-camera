import Foundation
import Vision
import CoreML
import CoreImage
import CoreGraphics

/// Guarda l'immagine con Vision (tutto sul telefono) e propone le inquadrature.
enum Occhio {
    struct Esito {
        var scena: Scena
        var inquadrature: [Inquadratura]
        var consigli: [String]
        var esposizione: Double?
    }

    /// `immagine` deve essere già dritta. `rapporto` è larghezza/altezza della foto che si vuole ottenere.
    static func guarda(_ immagine: CGImage, rapporto: CGFloat, beccheggio: Double? = nil, quante: Int = 3) -> Esito {
        let scena = analizza(immagine)
        var c = Compositore.candidati(scena, rapporto: rapporto)
        // Le più promettenti passano anche dal giudizio estetico di Vision.
        let provini = Compositore.migliori(c, quante: 9)
        if let intero = estetica(immagine) {
            for q in provini {
                guard let t = ritaglia(immagine, q.riquadro), let e = estetica(t), let i = c.firstIndex(where: { $0.id == q.id }) else { continue }
                c[i].punti += Double(e - intero) * 0.8
            }
            // Chi non è stato giudicato non deve scavalcare per caso chi ha preso una penalità.
            let giudicati = Set(provini.map(\.id))
            c = c.filter { giudicati.contains($0.id) }
        }
        let scelte = Compositore.migliori(c, quante: quante)
        let consigli = scelte.first.map { Compositore.consigli(scena, scelta: $0, beccheggio: beccheggio) } ?? []
        return Esito(scena: scena, inquadrature: scelte, consigli: consigli, esposizione: Compositore.esposizione(scena))
    }

    static func ritaglia(_ img: CGImage, _ r: CGRect) -> CGImage? {
        let w = CGFloat(img.width), h = CGFloat(img.height)
        return img.cropping(to: CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h).integral)
    }

    static func estetica(_ img: CGImage) -> Float? {
        let r = VNCalculateImageAestheticsScoresRequest()
        #if targetEnvironment(simulator)
        soloCPU(r)
        #endif
        try? VNImageRequestHandler(cgImage: img).perform([r])
        return r.results?.first?.overallScore
    }

    private static func soloCPU(_ r: VNRequest) {
        if let stadi = try? r.supportedComputeStageDevices {
            for (stadio, dispositivi) in stadi {
                if let cpu = dispositivi.first(where: { if case .cpu = $0 { return true } else { return false } }) {
                    r.setComputeDevice(cpu, for: stadio)
                }
            }
        }
    }

    static func gira(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height) }

    static func analizza(_ img: CGImage) -> Scena {
        var s = Scena()
        s.rapporto = CGFloat(img.width) / CGFloat(img.height)
        let volti = VNDetectFaceRectanglesRequest()
        let corpi = VNDetectHumanRectanglesRequest()
        corpi.upperBodyOnly = false
        let animali = VNRecognizeAnimalsRequest()
        let oggetti = VNGenerateObjectnessBasedSaliencyImageRequest()
        let attenzione = VNGenerateAttentionBasedSaliencyImageRequest()
        let orizzonte = VNDetectHorizonRequest()
        let classi = VNClassifyImageRequest()
        let sagome = VNGenerateForegroundInstanceMaskRequest()
        let musi = VNDetectAnimalBodyPoseRequest()
        let h = VNImageRequestHandler(cgImage: img)
        // Una per volta: se una richiesta non è disponibile le altre funzionano lo stesso.
        for r in [volti, corpi, animali, oggetti, attenzione, orizzonte, classi, sagome, musi] as [VNRequest] {
            #if targetEnvironment(simulator)
            soloCPU(r)
            #endif
            do { try h.perform([r]) } catch { print("Vision:", type(of: r), error.localizedDescription) }
        }
        let unita = CGRect(x: 0, y: 0, width: 1, height: 1)
        s.volti = (volti.results ?? []).filter { $0.confidence > 0.5 }.map { gira($0.boundingBox).intersection(unita) }.filter { !$0.isNull && $0.height > 0.02 }
        if let v = volti.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }), let yaw = v.yaw?.doubleValue {
            s.sguardo = CGFloat(max(-1, min(1, yaw / 0.8)))
        }
        s.corpi = (corpi.results ?? []).filter { $0.confidence > 0.5 }.map { gira($0.boundingBox).intersection(unita) }.filter { !$0.isNull && $0.height > 0.05 }
        s.animali = (animali.results ?? []).map { gira($0.boundingBox).intersection(unita) }.filter { !$0.isNull }
        s.oggetti = (oggetti.results?.first?.salientObjects ?? []).map { gira($0.boundingBox).intersection(unita) }.filter { !$0.isNull && $0.width * $0.height > 0.004 }
        if let m = sagome.results?.first { s.sagome = riquadri(m.instanceMask) }
        s.musi = (musi.results ?? []).compactMap { muso($0) }
        if let a = attenzione.results?.first {
            s.attenzione = (a.salientObjects ?? []).map { gira($0.boundingBox) }
            s.mappa = mappa(a.pixelBuffer)
        }
        if let o = orizzonte.results?.first {
            s.inclinazione = -Double(o.angle) * 180 / .pi
        }
        s.parole = (classi.results ?? []).filter { $0.confidence > 0.35 }.prefix(8).map(\.identifier)
        luce(img, &s)
        s.orizzonte = lineaOrizzonte(img, s)
        return s
    }

    /// Rettangoli delle sagome in primo piano: molto più precisi della salienza.
    private static func riquadri(_ b: CVPixelBuffer) -> [CGRect] {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(b) == kCVPixelFormatType_OneComponent8, let p = CVPixelBufferGetBaseAddress(b) else { return [] }
        let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), riga = CVPixelBufferGetBytesPerRow(b)
        var lim: [UInt8: (x0: Int, y0: Int, x1: Int, y1: Int, n: Int)] = [:]
        let q = p.assumingMemoryBound(to: UInt8.self)
        for y in 0..<h {
            for x in 0..<w {
                let v = q[y * riga + x]
                guard v != 0 else { continue }
                var l = lim[v] ?? (x, y, x, y, 0)
                l.x0 = min(l.x0, x); l.x1 = max(l.x1, x); l.y0 = min(l.y0, y); l.y1 = max(l.y1, y); l.n += 1
                lim[v] = l
            }
        }
        return lim.values.filter { $0.n > w * h / 250 }.map {
            CGRect(x: CGFloat($0.x0) / CGFloat(w), y: CGFloat($0.y0) / CGFloat(h), width: CGFloat($0.x1 - $0.x0 + 1) / CGFloat(w), height: CGFloat($0.y1 - $0.y0 + 1) / CGFloat(h))
        }
    }

    private static func muso(_ o: VNAnimalBodyPoseObservation) -> CGRect? {
        guard let p = try? o.recognizedPoints(.head) else { return nil }
        let q = p.values.filter { $0.confidence > 0.3 }.map(\.location)
        guard q.count >= 3 else { return nil }
        var r = CGRect(origin: q[0], size: .zero)
        for k in q.dropFirst() { r = r.union(CGRect(origin: k, size: .zero)) }
        guard r.width > 0.02, r.height > 0.02 else { return nil }
        return gira(r.insetBy(dx: -r.width * 0.18, dy: -r.height * 0.12)).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    private static func mappa(_ b: CVPixelBuffer) -> Mappa? {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard let p = CVPixelBufferGetBaseAddress(b) else { return nil }
        let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), riga = CVPixelBufferGetBytesPerRow(b)
        guard CVPixelBufferGetPixelFormatType(b) == kCVPixelFormatType_OneComponent32Float else { return nil }
        var v = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            let r = p.advanced(by: y * riga).assumingMemoryBound(to: Float.self)
            for x in 0..<w { v[y * w + x] = r[x] }
        }
        return Mappa(w: w, h: h, valori: v)
    }

    /// Miniatura in grigio, origine in alto a sinistra.
    static func grigi(_ img: CGImage, lato: Int) -> (w: Int, h: Int, v: [UInt8])? {
        let k = CGFloat(lato) / CGFloat(max(img.width, img.height))
        let w = max(8, Int(CGFloat(img.width) * k)), h = max(8, Int(CGFloat(img.height) * k))
        var v = [UInt8](repeating: 0, count: w * h)
        let ok = v.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? (w, h, v) : nil
    }

    private static func luce(_ img: CGImage, _ s: inout Scena) {
        guard let g = grigi(img, lato: 160) else { return }
        s.lumaMedia = Double(g.v.reduce(0) { $0 + Int($1) }) / Double(g.v.count) / 255
        s.bruciati = Double(g.v.reduce(0) { $0 + ($1 > 249 ? 1 : 0) }) / Double(g.v.count)
        let q = s.volti.max { $0.width < $1.width } ?? s.animali.first
        if let q {
            var somma = 0, n = 0
            for y in Int(q.minY * CGFloat(g.h))..<max(Int(q.minY * CGFloat(g.h)) + 1, Int(q.maxY * CGFloat(g.h))) where y < g.h {
                for x in Int(q.minX * CGFloat(g.w))..<max(Int(q.minX * CGFloat(g.w)) + 1, Int(q.maxX * CGFloat(g.w))) where x < g.w {
                    somma += Int(g.v[y * g.w + x])
                    n += 1
                }
            }
            if n > 0 { s.lumaSoggetto = Double(somma) / Double(n) / 255 }
        }
    }

    /// Cerca una riga orizzontale lunga e netta (mare, prato, tetti) confrontando le fasce sopra e sotto.
    private static func lineaOrizzonte(_ img: CGImage, _ s: Scena) -> CGFloat? {
        guard let g = grigi(img, lato: 128), g.h > 40 else { return nil }
        var migliore = (forza: 0.0, y: 0)
        let k = 3
        for y in (g.h / 8)..<(g.h * 7 / 8) {
            var concordi = 0, somma = 0.0
            for x in 0..<g.w {
                var su = 0, giu = 0
                for j in 1...k {
                    su += Int(g.v[(y - j) * g.w + x])
                    giu += Int(g.v[(y + j - 1) * g.w + x])
                }
                let d = Double(su - giu) / Double(k)
                somma += d
                if abs(d) > 9 { concordi += d > 0 ? 1 : -1 }
            }
            let coerenza = abs(Double(concordi)) / Double(g.w)
            let forza = coerenza * min(1, abs(somma) / Double(g.w) / 24)
            if forza > migliore.forza { migliore = (forza, y) }
        }
        let aperto = s.parole.contains { ["sky", "ocean", "water_body", "beach", "horizon", "land", "mountain", "shore", "outdoor", "sunset_sunrise", "desert", "hill"].contains($0) }
        guard migliore.forza > (aperto ? 0.38 : 0.62) else { return nil }
        return CGFloat(migliore.y) / CGFloat(g.h)
    }
}
