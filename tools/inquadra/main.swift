// Banco di prova delle inquadrature: per ogni foto di una cartella disegna le idee del compositore.
// La foto fa da scena presa a 0,5×; il centro è quello che si stava inquadrando a 1×.
// uso: inquadra <cartella foto> <cartella uscita>
import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

let argomenti = CommandLine.arguments
let ingresso = URL(fileURLWithPath: argomenti[1]), uscita = URL(fileURLWithPath: argomenti[2])
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func apri(_ u: URL) -> CGImage? {
    guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1280] as CFDictionary)
}
func scrivi(_ c: CGContext, _ t: String, _ x: CGFloat, _ y: CGFloat, _ corpo: CGFloat, _ col: CGColor) {
    let f = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, corpo, nil)
    let l = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, t as CFString, [kCTFontAttributeName: f, kCTForegroundColorAttributeName: col] as CFDictionary)!)
    c.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(l, c)
}
func salva(_ i: CGImage, _ n: String) {
    let d = CGImageDestinationCreateWithURL(uscita.appendingPathComponent(n) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, i, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    CGImageDestinationFinalize(d)
}

let colori = [CGColor(srgbRed: 0.3, green: 1, blue: 0.45, alpha: 1), CGColor(srgbRed: 1, green: 0.8, blue: 0.1, alpha: 1), CGColor(srgbRed: 0.35, green: 0.7, blue: 1, alpha: 1),
              CGColor(srgbRed: 1, green: 0.4, blue: 0.75, alpha: 1), CGColor(srgbRed: 1, green: 0.5, blue: 0.25, alpha: 1)]
let foto = try FileManager.default.contentsOfDirectory(at: ingresso, includingPropertiesForKeys: nil).filter { ["jpg", "jpeg", "png"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
var righe: [CGImage] = [], pagina = 1
let H: CGFloat = 330
func chiudiPagina() {
    guard !righe.isEmpty else { return }
    let c = CGContext(data: nil, width: 1640, height: Int(H + 34) * righe.count, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    for (i, r) in righe.enumerated() { c.draw(r, in: CGRect(x: 0, y: CGFloat(righe.count - 1 - i) * (H + 34), width: 1640, height: H + 34)) }
    salva(c.makeImage()!, String(format: "foglio-%02d.jpg", pagina))
    pagina += 1
    righe = []
}
for u in foto {
    guard let img = apri(u) else { continue }
    let rap = CGFloat(img.width) / CGFloat(img.height)
    var p = Compositore.Ripresa()
    p.rapporto = rap > 1 ? 4 / 3.0 : 0.75
    p.vista = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
    p.zoom = 0.5
    p.lenti = [0.5, 1, 2, 5]
    let t0 = Date()
    let e = Occhio.guarda(img, p)
    let ms = Int(Date().timeIntervalSince(t0) * 1000), s = e.scena
    let c = CGContext(data: nil, width: 1640, height: Int(H + 34), bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(gray: 0.12, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 1640, height: H + 34))
    c.interpolationQuality = .high
    let w = min(H * rap, 440), h = w / rap, y0 = 30 + (H - h) / 2
    c.draw(img, in: CGRect(x: 4, y: y0, width: w, height: h))
    func R(_ r: CGRect) -> CGRect { CGRect(x: 4 + r.minX * w, y: y0 + (1 - r.maxY) * h, width: r.width * w, height: r.height * h) }
    c.setLineWidth(1); c.setStrokeColor(CGColor(gray: 1, alpha: 0.8)); c.setLineDash(phase: 0, lengths: [3, 3])
    c.stroke(R(p.vista))
    c.setLineDash(phase: 0, lengths: [])
    for (i, q) in e.inquadrature.enumerated().reversed() { c.setStrokeColor(colori[i]); c.setLineWidth(i == 0 ? 3 : 2); c.stroke(R(q.riquadro)) }
    let nome = u.deletingPathExtension().lastPathComponent
    scrivi(c, nome + (e.consigli.isEmpty ? "" : ": " + e.consigli.joined(separator: ". ")), 6, H + 20, 12, CGColor(gray: 0.8, alpha: 1))
    var x = w + 14
    for (i, q) in e.inquadrature.enumerated() {
        guard let t = Occhio.ritaglia(img, q.riquadro) else { continue }
        let r = CGFloat(t.width) / CGFloat(t.height), hh = min(H, 226 / r), ww = hh * r
        c.draw(t, in: CGRect(x: x, y: 30 + (H - hh) / 2, width: ww, height: hh))
        c.setFillColor(colori[i]); c.fill(CGRect(x: x, y: 24, width: ww, height: 3))
        scrivi(c, "\(q.titolo) \(Compositore.testoZoom(Compositore.zoom(q.riquadro, p, immagine: s.rapporto))) \(String(format: "%.2f", q.punti))", x, 9, 12, CGColor(gray: 1, alpha: 1))
        x += ww + 8
    }
    righe.append(c.makeImage()!)
    if righe.count == 5 { chiudiPagina() }
    print(nome, "\(ms) ms", "persone", s.persone.map { "\($0.volto == nil ? "nuca" : "viso") \($0.viso.map { String(format: "%.2f", $0.height) } ?? "-") corpo \(String(format: "%.2f", $0.corpo.height)) anche \($0.anche.map { String(format: "%.2f", $0) } ?? "-")" },
          "animali", s.animali.count, "musi", s.musi.count, "sagome", s.sagome.count, "oggetti", s.oggetti.count, "orizzonte", s.orizzonte.map { String(format: "%.2f", $0) } ?? "-",
          "simmetria", s.simmetria.map { String(format: "%.2f@%.2f", $0.forza, $0.x) } ?? "-", s.parole.prefix(5))
    print("    ", e.inquadrature.map { "\($0.taglio.rawValue) \(String(format: "%.2f", $0.punti)) z\(String(format: "%.1f", Compositore.zoom($0.riquadro, p, immagine: s.rapporto)))" }.joined(separator: " | "))
}
chiudiPagina()
