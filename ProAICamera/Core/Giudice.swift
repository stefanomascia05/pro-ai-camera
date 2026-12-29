import Foundation
import Vision
import CoreImage
import CoreGraphics

/// Sceglie lo scatto migliore di una raffica: nitidezza, espressione, occhi aperti.
enum Giudice {
    struct Voto {
        var nitidezza: Double = 0
        var volto: Double?              // 0...1, giudizio di Vision su luce, posa e nitidezza del viso
        var occhiChiusi = 0
        var sorrisi = 0
        var volti = 0
    }

    static func valuta(_ img: CGImage) -> Voto {
        var v = Voto()
        let r = VNDetectFaceCaptureQualityRequest()
        #if targetEnvironment(simulator)
        Occhio.soloCPU(r)
        #endif
        try? VNImageRequestHandler(cgImage: img).perform([r])
        let visi = (r.results ?? []).filter { $0.boundingBox.width > 0.04 }
        let q = visi.compactMap { $0.faceCaptureQuality.map(Double.init) }
        // Conta il viso peggiore: in un gruppo basta uno venuto male.
        if !q.isEmpty { v.volto = 0.5 * q.min()! + 0.5 * q.reduce(0, +) / Double(q.count) }
        v.volti = visi.count
        if !visi.isEmpty, let d = CIDetector(ofType: CIDetectorTypeFace, context: Pellicola.condivisa.contesto, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh, CIDetectorMinFeatureSize: 0.05]) {
            for f in d.features(in: CIImage(cgImage: img), options: [CIDetectorEyeBlink: true, CIDetectorSmile: true]) {
                guard let f = f as? CIFaceFeature else { continue }
                if f.leftEyeClosed && f.rightEyeClosed { v.occhiChiusi += 1 }
                if f.hasSmile { v.sorrisi += 1 }
            }
        }
        // Con dei visi si guarda la nitidezza lì, altrimenti nella parte centrale.
        let zona = visi.isEmpty ? CGRect(x: 0.15, y: 0.15, width: 0.7, height: 0.7)
            : visi.map { Occhio.gira($0.boundingBox) }.reduce(CGRect.null) { $0.union($1) }
        v.nitidezza = nitidezza(img, zona)
        return v
    }

    /// Energia dei bordi fini. Serve solo a confrontare scatti della stessa scena.
    static func nitidezza(_ img: CGImage, _ zona: CGRect) -> Double {
        let r = CGRect(x: zona.minX * CGFloat(img.width), y: zona.minY * CGFloat(img.height), width: zona.width * CGFloat(img.width), height: zona.height * CGFloat(img.height)).integral
        guard let t = img.cropping(to: r) else { return 0 }
        let k = min(1, 720 / CGFloat(max(t.width, t.height)))
        let w = Int(CGFloat(t.width) * k), h = Int(CGFloat(t.height) * k)
        guard w > 8, h > 8 else { return 0 }
        var v = [UInt8](repeating: 0, count: w * h)
        let fatto = v.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .medium
            c.draw(t, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard fatto else { return 0 }
        var somma = 0.0
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                let l = 4 * Int(v[i]) - Int(v[i - 1]) - Int(v[i + 1]) - Int(v[i - w]) - Int(v[i + w])
                somma += Double(l * l)
            }
        }
        return (somma / Double((w - 2) * (h - 2))).squareRoot()
    }

    /// Indice del migliore e il perché, in parole.
    static func scegli(_ voti: [Voto]) -> (indice: Int, motivo: String) {
        guard voti.count > 1 else { return (0, "") }
        let maxN = max(0.001, voti.map(\.nitidezza).max()!)
        let conVisi = voti.contains { $0.volto != nil }
        func punti(_ v: Voto) -> Double {
            let n = pow(v.nitidezza / maxN, 1.5)
            guard conVisi else { return n }
            // Se in uno scatto il viso non si riconosce più, qualcosa è andato storto.
            return 0.40 * n + 0.60 * (v.volto ?? 0) - 0.45 * Double(v.occhiChiusi) / Double(max(1, v.volti)) + 0.10 * Double(v.sorrisi) / Double(max(1, v.volti))
        }
        let p = voti.map(punti)
        let i = p.indices.max { p[$0] < p[$1] }!
        let m = voti[i]
        var perche: [String] = []
        if m.volti > 0 {
            if m.occhiChiusi == 0 && voti.contains(where: { $0.occhiChiusi > 0 }) { perche.append("occhi aperti") }
            if m.sorrisi > 0 && voti.contains(where: { $0.sorrisi < m.sorrisi }) { perche.append("sorriso") }
            if perche.isEmpty { perche.append("il viso è venuto meglio") }
        }
        if m.nitidezza > maxN * 0.97 { perche.append("la più nitida") }
        return (i, perche.joined(separator: ", "))
    }
}
