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

    /// Quanti ritagli far giudicare al modello estetico: sul telefono costano pochi millisecondi l'uno.
    #if targetEnvironment(simulator)
    static let giudizi = 7
    #else
    static let giudizi = 30
    #endif

    /// `immagine` dev'essere già dritta.
    static func guarda(_ immagine: CGImage, _ p: Compositore.Ripresa, beccheggio: Double? = nil, quante: Int = 5) -> Esito {
        let scena = analizza(immagine)
        var c = Compositore.candidati(scena, p)
        // Le più promettenti, già diverse tra loro, passano dal modello estetico di Vision.
        let provini = Compositore.migliori(c, quante: giudizi, p, minimo: 1.3, finestre: 8)
        let voti = provini.map { q in ritaglia(immagine, q.riquadro).flatMap { estetica($0) }.map(Double.init) }
        let buoni = voti.compactMap { $0 }
        if buoni.count > 2 {
            let media = buoni.reduce(0, +) / Double(buoni.count)
            let scarto = max(0.06, (buoni.map { ($0 - media) * ($0 - media) }.reduce(0, +) / Double(buoni.count)).squareRoot())
            c = zip(provini, voti).map { q, e in
                var n = q
                if let e { n.punti += 0.17 * max(-2, min(2, (e - media) / scarto)) }
                return n
            }
        } else { c = provini }
        let soggetti = !Compositore.interessi(scena, vista: p.vista).isEmpty
        var idee = Compositore.migliori(c, quante: quante, p, finestre: soggetti ? 2 : 3)
        // Meglio qualche alternativa meno forte che non avere scelta.
        if idee.count < 3 { idee = Compositore.migliori(c, quante: 3, p, minimo: 1.6, finestre: 2) }
        let scelte = idee.map { i in
            var n = i
            n.motivo = i.taglio.motivo
            return n
        }
        return Esito(scena: scena, inquadrature: scelte, consigli: Compositore.consigli(scena, p, beccheggio: beccheggio), esposizione: Compositore.esposizione(scena))
    }

    static func piccola(_ i: CGImage, lato: CGFloat) -> CGImage? {
        let k = min(1, lato / CGFloat(max(i.width, i.height))), w = max(1, Int(CGFloat(i.width) * k)), h = max(1, Int(CGFloat(i.height) * k))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage()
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

    static func soloCPU(_ r: VNRequest) {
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
        let scheletri = VNDetectHumanBodyPoseRequest()
        let h = VNImageRequestHandler(cgImage: img)
        // Una per volta: se una richiesta non è disponibile le altre funzionano lo stesso.
        for r in [volti, corpi, animali, oggetti, attenzione, orizzonte, classi, sagome, musi, scheletri] as [VNRequest] {
            #if targetEnvironment(simulator)
            soloCPU(r)
            #endif
            do { try h.perform([r]) } catch { print("Vision:", type(of: r), error.localizedDescription) }
        }
        let unita = CGRect(x: 0, y: 0, width: 1, height: 1)
        let visi = (volti.results ?? []).filter { $0.confidence > 0.5 }.map { (r: gira($0.boundingBox).intersection(unita), yaw: $0.yaw?.doubleValue ?? 0) }
            .filter { !$0.r.isNull && $0.r.height > 0.012 }
        let figure = (corpi.results ?? []).filter { $0.confidence > 0.5 }.map { gira($0.boundingBox).intersection(unita) }.filter { !$0.isNull && $0.height > 0.05 }
        let ritagli = sagome.results?.first.map { sagomeDettagliate($0.instanceMask, s.rapporto) } ?? []
        s.sagome = ritagli.map(\.r)
        s.persone = persone(visi, figure, scheletri.results ?? [])
        s.animali = (animali.results ?? []).map { gira($0.boundingBox).intersection(unita) }.filter { !$0.isNull }
        s.oggetti = (oggetti.results?.first?.salientObjects ?? []).map { gira($0.boundingBox).intersection(unita) }.filter { !$0.isNull && $0.width * $0.height > 0.004 }
        s.musi = (musi.results ?? []).compactMap { muso($0) }
        if let a = attenzione.results?.first {
            s.mappa = mappa(a.pixelBuffer)
        }
        if let o = orizzonte.results?.first {
            s.inclinazione = -Double(o.angle) * 180 / .pi
        }
        s.parole = (classi.results ?? []).filter { $0.confidence > 0.35 }.prefix(12).map(\.identifier)
        completa(&s, ritagli)
        luce(img, &s)
        s.orizzonte = lineaOrizzonte(img, s)
        if let g = grigi(img, lato: 144) {
            s.trama = trama(g)
            s.simmetria = simmetria(g)
        }
        return s
    }

    /// Vision riconosce bene chi guarda in camera e gli animali domestici: per chi è di spalle e per il resto ci aiutano le sagome.
    private static func completa(_ s: inout Scena, _ sagome: [(r: CGRect, testa: CGRect?)]) {
        func nuca(_ t: CGRect) -> CGRect { CGRect(x: t.minX + t.width * 0.10, y: t.minY + t.height * 0.26, width: t.width * 0.80, height: t.height * 0.70) }
        for i in s.persone.indices where s.persone[i].volto == nil {
            let c = s.persone[i].corpo
            if let t = sagome.first(where: { Compositore.iou($0.r, c) > 0.4 })?.testa, abs(t.midX - c.midX) < c.width * 0.28, t.minY < c.minY + c.height * 0.25 {
                s.persone[i].nuca = nuca(t)
            } else if c.height > c.width * s.rapporto * 2.1 {
                // In piedi: la testa è circa un settimo e mezzo dell'altezza.
                let h = c.height / 7.5, w = h * 0.78 / s.rapporto
                s.persone[i].nuca = nuca(CGRect(x: c.midX - w / 2, y: c.minY, width: w, height: h))
            } else {
                // Si vede solo il busto: la testa è alta circa metà delle spalle.
                let h = c.width * s.rapporto * 0.50, w = h * 0.80 / s.rapporto
                if h < c.height * 0.55 { s.persone[i].nuca = nuca(CGRect(x: c.midX - w / 2, y: c.minY, width: w, height: h)) }
            }
        }
        let umane: Set<String> = ["people", "adult", "child", "baby", "teen", "crowd", "clothing", "hat", "headgear", "jacket", "lifejacket"]
        if s.persone.isEmpty, s.animali.isEmpty, !umane.isDisjoint(with: s.parole), !s.parole.contains("animal") {
            for q in sagome where q.r.height > q.r.width * s.rapporto * 0.85 && q.r.height > 0.15 {
                if let t = q.testa { s.persone.append(Persona(volto: nil, nuca: nuca(t), corpo: q.r)) }
            }
        }
        if s.animali.isEmpty, s.persone.isEmpty, s.parole.contains("animal"), let q = sagome.map(\.r).max(by: { $0.width * $0.height < $1.width * $1.height }), q.width * q.height > 0.02 {
            s.animali = [q]
        }
    }

    /// Mette insieme viso, corpo e scheletro della stessa persona.
    private static func persone(_ visi: [(r: CGRect, yaw: Double)], _ corpi: [CGRect], _ scheletri: [VNHumanBodyPoseObservation]) -> [Persona] {
        let unita = CGRect(x: 0, y: 0, width: 1, height: 1)
        struct Ossa { var testa: CGPoint?; var limiti: CGRect; var anche, ginocchia, caviglie: CGFloat? }
        let ossa: [Ossa] = scheletri.compactMap { o in
            guard let p = try? o.recognizedPoints(.all) else { return nil }
            func q(_ n: VNHumanBodyPoseObservation.JointName) -> CGPoint? { p[n].flatMap { $0.confidence > 0.3 ? CGPoint(x: $0.location.x, y: 1 - $0.location.y) : nil } }
            func media(_ a: VNHumanBodyPoseObservation.JointName, _ b: VNHumanBodyPoseObservation.JointName) -> CGFloat? {
                let v = [q(a), q(b)].compactMap { $0?.y }
                return v.isEmpty ? nil : v.reduce(0, +) / CGFloat(v.count)
            }
            let punti = p.values.filter { $0.confidence > 0.3 }.map { CGPoint(x: $0.location.x, y: 1 - $0.location.y) }
            guard punti.count >= 4 else { return nil }
            let l = punti.dropFirst().reduce(CGRect(origin: punti[0], size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            return Ossa(testa: q(.nose) ?? q(.neck), limiti: l, anche: media(.leftHip, .rightHip), ginocchia: media(.leftKnee, .rightKnee), caviglie: media(.leftAnkle, .rightAnkle))
        }
        var liberi = corpi, out: [Persona] = []
        func scheletro(_ r: CGRect) -> Ossa? { ossa.first { o in o.testa.map { r.insetBy(dx: -r.width * 0.3, dy: -r.height * 0.5).contains($0) } ?? false } }
        for v in visi {
            let i = liberi.indices.filter { liberi[$0].insetBy(dx: -v.r.width * 0.3, dy: -v.r.height * 0.6).contains(CGPoint(x: v.r.midX, y: v.r.midY)) }
                .min { abs(liberi[$0].midX - v.r.midX) + abs(liberi[$0].minY - v.r.minY) < abs(liberi[$1].midX - v.r.midX) + abs(liberi[$1].minY - v.r.minY) }
            let o = scheletro(v.r)
            // Senza corpo riconosciuto si stima il busto dal viso.
            var c = i.map { liberi.remove(at: $0) } ?? CGRect(x: v.r.midX - v.r.width * 1.2, y: v.r.minY - v.r.height * 0.35, width: v.r.width * 2.4, height: v.r.height * 3.2)
            if let o { c = c.union(o.limiti.insetBy(dx: -v.r.width * 0.12, dy: -v.r.height * 0.05)) }
            c = c.union(v.r).intersection(unita)
            out.append(Persona(volto: v.r, corpo: c, sguardo: CGFloat(max(-1, min(1, v.yaw / 0.8))), anche: o?.anche, ginocchia: o?.ginocchia, caviglie: o?.caviglie))
        }
        for c in liberi where !out.contains(where: { Compositore.iou($0.corpo, c) > 0.45 }) {
            let o = ossa.first { Compositore.iou($0.limiti, c) > 0.35 }
            out.append(Persona(volto: nil, corpo: c, anche: o?.anche, ginocchia: o?.ginocchia, caviglie: o?.caviglie))
        }
        return out
    }

    /// Dove ci sono dettagli fini: serve a trovare particolari e zone vuote.
    private static func trama(_ g: (w: Int, h: Int, v: [UInt8])) -> Mappa {
        var e = [Float](repeating: 0, count: g.w * g.h)
        for y in 1..<(g.h - 1) {
            for x in 1..<(g.w - 1) {
                let i = y * g.w + x
                let dx = Float(g.v[i + 1]) - Float(g.v[i - 1]), dy = Float(g.v[i + g.w]) - Float(g.v[i - g.w])
                e[i] = min(60, max(0, (dx * dx + dy * dy).squareRoot() - 5))
            }
        }
        return Mappa(w: g.w, h: g.h, valori: e)
    }

    /// Cerca un asse verticale attorno a cui le due metà si somigliano (facciate, strade, riflessi).
    private static func simmetria(_ g: (w: Int, h: Int, v: [UInt8])) -> (x: CGFloat, forza: Double)? {
        // Si confrontano i contorni, non i grigi: la luce di lato non deve ingannare.
        var e = [Float](repeating: 0, count: g.w * g.h)
        for y in 0..<g.h { for x in 1..<(g.w - 1) { e[y * g.w + x] = abs(Float(g.v[y * g.w + x + 1]) - Float(g.v[y * g.w + x - 1])) } }
        // Un filo di sfocatura tollera piccole differenze.
        var f = e
        for y in 1..<(g.h - 1) { for x in 1..<(g.w - 1) { let i = y * g.w + x; f[i] = (e[i] * 2 + e[i - 1] + e[i + 1] + e[i - g.w] + e[i + g.w]) / 6 } }
        var migliore: (CGFloat, Double) = (0.5, 0)
        let mezza = g.w * 28 / 100
        for asse in stride(from: g.w * 30 / 100, through: g.w * 70 / 100, by: 1) {
            let n = min(mezza, min(asse, g.w - 1 - asse))
            guard n > 12 else { continue }
            var a = 0.0, b = 0.0, ab = 0.0, aa = 0.0, bb = 0.0, k = 0.0
            for y in stride(from: 0, to: g.h, by: 2) {
                for d in 1..<n {
                    let p = Double(f[y * g.w + asse - d]), q = Double(f[y * g.w + asse + d])
                    a += p; b += q; ab += p * q; aa += p * p; bb += q * q; k += 1
                }
            }
            let c = (ab - a * b / k) / max(1e-6, ((aa - a * a / k) * (bb - b * b / k)).squareRoot())
            let peso = 1 - 0.25 * abs(Double(asse) / Double(g.w) - 0.5) / 0.2
            if c * peso > migliore.1 { migliore = (CGFloat(asse) / CGFloat(g.w), c * peso) }
        }
        return migliore.1 > 0.3 ? migliore : nil
    }

    /// Rettangoli delle sagome in primo piano: molto più precisi della salienza.
    /// Per ognuna cerca anche la testa: la parte in alto, più stretta, sopra le spalle.
    private static func sagomeDettagliate(_ b: CVPixelBuffer, _ rapporto: CGFloat) -> [(r: CGRect, testa: CGRect?)] {
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(b) == kCVPixelFormatType_OneComponent8, let p = CVPixelBufferGetBaseAddress(b) else { return [] }
        let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), riga = CVPixelBufferGetBytesPerRow(b)
        struct Riga { var x0 = Int.max, x1 = -1, n = 0 }
        var righe: [UInt8: [Riga]] = [:]
        let q = p.assumingMemoryBound(to: UInt8.self)
        for y in 0..<h {
            for x in 0..<w {
                let v = q[y * riga + x]
                guard v != 0 else { continue }
                righe[v, default: [Riga](repeating: Riga(), count: h)][y].n += 1
                righe[v]![y].x0 = min(righe[v]![y].x0, x)
                righe[v]![y].x1 = max(righe[v]![y].x1, x)
            }
        }
        func rett(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> CGRect {
            CGRect(x: CGFloat(x0) / CGFloat(w), y: CGFloat(y0) / CGFloat(h), width: CGFloat(x1 - x0 + 1) / CGFloat(w), height: CGFloat(y1 - y0 + 1) / CGFloat(h))
        }
        return righe.values.compactMap { l in
            // Righe con pochi pixel sono sbavature.
            let massimo = l.map(\.n).max() ?? 0
            let piene = l.indices.filter { l[$0].n > max(1, massimo / 25) }
            guard l.reduce(0, { $0 + $1.n }) > w * h / 250, let y0 = piene.first, let y1 = piene.last else { return nil }
            let r = rett(piene.map { l[$0].x0 }.min()!, y0, piene.map { l[$0].x1 }.max()!, y1)
            var testa: CGRect?
            if let spalle = piene.first(where: { Double(l[$0].n) > 0.70 * Double(massimo) }), spalle - y0 > h / 40, spalle < y0 + (y1 - y0) * 6 / 10 {
                // La parte larga della testa sta nella metà alta di quello che c'è sopra le spalle.
                let zona = piene.filter { $0 < y0 + (spalle - y0) * 6 / 10 }
                if let x0 = zona.map({ l[$0].x0 }).min(), let x1 = zona.map({ l[$0].x1 }).max() {
                    let t = rett(x0, y0, x1, y0 + (spalle - y0) * 85 / 100)
                    let forma = t.height / (t.width * rapporto)
                    if forma > 0.75, forma < 2.2 { testa = t }
                }
            }
            return (r, testa)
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
        let q = s.persone.compactMap(\.volto).max { $0.width < $1.width } ?? s.animali.first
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
