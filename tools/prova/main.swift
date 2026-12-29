// Prova del motore su macOS: genera fogli di controllo e misura aggancio, pose e tempi.
import Foundation
import CoreImage
import CoreGraphics
import CoreText
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
import simd

let cartella = CommandLine.arguments[1], uscita = CommandLine.arguments[2]
try? FileManager.default.createDirectory(atPath: uscita, withIntermediateDirectories: true)
let motore = Pellicola.condivisa

func carica(_ n: String) -> CGImage {
    let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: cartella + "/" + n) as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(s, 0, nil)!
}
func salva(_ i: CGImage, _ n: String, _ q: Double = 0.85) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: uscita + "/" + n) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, i, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary)
    CGImageDestinationFinalize(d)
}
func tela(_ w: Int, _ h: Int) -> CGContext {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: Pellicola.p3, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(gray: 0.08, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return c
}
func griglia(_ celle: [(String, CIImage)], colonne: Int, cella: CGSize, _ nome: String) {
    let righe = (celle.count + colonne - 1) / colonne
    let c = tela(Int(cella.width) * colonne, Int(cella.height) * righe)
    for (i, (t, img)) in celle.enumerated() {
        let x = CGFloat(i % colonne) * cella.width, y = CGFloat(righe - 1 - i / colonne) * cella.height
        let e = img.extent
        guard let cg = motore.contesto.createCGImage(img, from: e, format: .RGBA8, colorSpace: Pellicola.p3) else { print("render fallito", t); continue }
        let k = min((cella.width - 12) / e.width, (cella.height - 34) / e.height)
        let r = CGRect(x: x + (cella.width - e.width * k) / 2, y: y + 28, width: e.width * k, height: e.height * k)
        c.interpolationQuality = .high
        c.draw(cg, in: r)
        Pellicola.scrivi(c, t, font: "HelveticaNeue", corpo: 15, colore: CGColor(gray: 0.9, alpha: 1), x: x + 8, y: y + 8)
    }
    salva(c.makeImage()!, nome)
}

let dati = DatiScatto(data: Date(timeIntervalSince1970: 1798470000), dispositivo: "iPhone", focale: 24, diaframma: 1.78, tempo: 1 / 125.0, iso: 80)

// 1. Cubo: tempi e neutralità
do {
    let t0 = Date()
    for l in Look.tutti { _ = Sviluppo(colore: Colore(), look: l, forza: 1).cubo(40) }
    print(String(format: "cubo 40: %.1f ms l'uno", Date().timeIntervalSince(t0) * 1000 / Double(Look.tutti.count)))
    var c = Colore(); c.calibrazione.rossoTinta = 0.6; c.calibrazione.bluSat = -0.5
    let g = Sviluppo(colore: c, look: Look.tutti[0], forza: 1).applica(RGB(0.5, 0.5, 0.5))
    print("grigio con calibrazione:", g)
    for l in Look.tutti {
        let s = Sviluppo(colore: Colore(), look: l, forza: 1)
        var prima: Float = -1, ok = true
        for i in 0...64 { let v = s.applica(RGB(repeating: Float(i) / 64)); let y = v.x * 0.3 + v.y * 0.6 + v.z * 0.1; if y < prima - 0.002 { ok = false }; prima = y }
        let n = s.applica(RGB(0, 0, 0)), b = s.applica(RGB(1, 1, 1))
        if !ok { print("NON MONOTONO:", l.nome) }
        print(l.nome, "nero", n, "bianco", b)
    }
}

// 1b. Gamma estesa: valori lineari oltre 1 devono rientrare senza tagli
do {
    for (nome, c, tetto) in [("neutra", Colore(), Float(1)), ("tetto 4", Colore(), 4), ("+1 EV", { var c = Colore(); c.esposizione = 1; return c }(), 1), ("caldo, luci -1, tetto 4", { var c = Colore(); c.temperatura = 0.5; c.luci = -1; return c }(), 4)] {
        var r = Ricetta(); r.colore = c
        var o = Pellicola.Opzioni(); o.tetto = tetto
        var riga = "gamma \(nome):"
        for v in [0.002, 0.02, 0.18, 0.5, 1.0, 2.0, 4.0] {
            let i = CIImage(color: CIColor(red: v, green: v, blue: v, colorSpace: Pellicola.lineare)!).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 64))
            var p = [Float](repeating: 0, count: 4)
            p.withUnsafeMutableBytes { motore.contesto.render(motore.rendi(i, r, dati: dati, o), toBitmap: $0.baseAddress!, rowBytes: 16, bounds: CGRect(x: 30, y: 30, width: 1, height: 1), format: .RGBAf, colorSpace: Pellicola.lineare) }
            let atteso = inLineare(Sviluppo(colore: c, look: Look.tutti[0], forza: 1).applica(Base(c, tetto: tetto).applica(RGB(repeating: Float(v)))))
            riga += String(format: " %.3g→%.3f/%.3f/%.3f (%.3f)", v, p[0], p[1], p[2], atteso.y)
        }
        print(riga)
    }
}

let foto = ["gatto.jpg", "caffe.jpg", "razzo.jpg", "palazzo.jpg"]

// 2a. RAW
if CommandLine.arguments.count > 4 {
    let cart = CommandLine.arguments[4]
    for n in ((try? FileManager.default.contentsOfDirectory(atPath: cart)) ?? []).sorted() {
        let u = URL(fileURLWithPath: cart + "/" + n)
        guard let f = CIRAWFilter(imageURL: u) else { print("RAW", n, "CIRAWFilter nil"); continue }
        print("RAW", n, "nativa", f.nativeSize, "uscita", f.outputImage?.extent ?? .null, "orientamento", f.orientation.rawValue, "boost", f.boostAmount, "tono locale", f.isLocalToneMapSupported, f.localToneMapAmount, "EDR", f.extendedDynamicRangeAmount, "esposizione base", f.baselineExposure)
        if let d = try? Data(contentsOf: u) {
            for h in ["com.adobe.raw-image", "public.camera-raw-image"] { print("   dati", h, CIRAWFilter(imageData: d, identifierHint: h)?.nativeSize ?? .zero) }
        }
        if let src = CGImageSourceCreateWithURL(u as CFURL, nil) {
            let i = CGImageSourceCreateImageAtIndex(src, 0, nil)
            print("   ImageIO tipo", CGImageSourceGetType(src) ?? "?" as CFString, "immagini", CGImageSourceGetCount(src), "prima", i?.width ?? 0, i?.height ?? 0, "bit", i?.bitsPerComponent ?? 0)
        }
        for v in CIRAWFilter(imageURL: u)?.supportedDecoderVersions ?? [] { print("   decoder", v.rawValue, terminator: " ") }
        print("")
        let t0 = Date()
        guard let s = Negativo.apri(u, latoMax: 1600) else { print("   Negativo nil:", Negativo.diagnosi); continue }
        print("   aperto", s.immagine.extent, "tetto", s.tetto, "media", motore.misura(s.immagine).media, String(format: "%.0f ms", Date().timeIntervalSince(t0) * 1000))
        var celle: [(String, CIImage)] = []
        for l in Look.tutti {
            var r = Ricetta(); r.look = l.id; r.effetti = l.effetti(da: Effetti())
            var o = Pellicola.Opzioni(); o.tetto = s.tetto
            celle.append((l.nome, motore.fissa(motore.rendi(s.immagine, r, dati: dati, o))!))
        }
        for ev in [Float(-1.5), 1.5, 3] { var r = Ricetta(); r.colore.esposizione = ev; var o = Pellicola.Opzioni(); o.tetto = s.tetto; celle.append(("EV \(ev)", motore.fissa(motore.rendi(s.immagine, r, dati: dati, o))!)) }
        griglia(celle, colonne: 6, cella: CGSize(width: 330, height: 270), "raw-\(n).jpg")
        if let p = Negativo.apri(u, latoMax: nil), let cg = motore.contesto.createCGImage(motore.rendi(p.immagine, Ricetta(), dati: dati), from: p.immagine.extent.integral, format: .RGBA8, colorSpace: Pellicola.p3) { print("   piena risoluzione", cg.width, cg.height) } else { print("   piena risoluzione FALLITA") }
    }
}

// 2. Look
for f in ["gatto.jpg", "palazzo.jpg", "caffe.jpg", "razzo.jpg"] {
    let ci = CIImage(cgImage: carica(f))
    let celle = Look.tutti.map { l -> (String, CIImage) in
        var r = Ricetta(); r.look = l.id; r.effetti = l.effetti(da: Effetti())
        return (l.nome, motore.rendi(ci, r, dati: dati))
    }
    griglia(celle, colonne: 5, cella: CGSize(width: 380, height: 300), "look-\(f)")
}

// 3. Effetti e regolazioni
do {
    let ci = CIImage(cgImage: carica("palazzo.jpg"))
    var celle: [(String, CIImage)] = []
    func prova(_ n: String, _ m: (inout Ricetta) -> Void) { var r = Ricetta(); m(&r); celle.append((n, motore.rendi(ci, r, dati: dati))) }
    prova("originale") { _ in }
    prova("grana 0,6") { $0.effetti.grana = 0.6 }
    prova("grana 1 grossa") { $0.effetti.grana = 1; $0.effetti.granaGrossa = 1 }
    prova("alone 1") { $0.effetti.alone = 1 }
    prova("bagliore 1") { $0.effetti.bagliore = 1 }
    prova("infiltrazione 1") { $0.effetti.infiltrazione = 1 }
    prova("graffi 1") { $0.effetti.graffi = 1 }
    prova("polvere 1") { $0.effetti.polvere = 1 }
    prova("mosso 0,6") { $0.effetti.mosso = 0.6 }
    prova("vignettatura 1") { $0.effetti.vignettatura = 1 }
    prova("nitidezza 1") { $0.effetti.nitidezza = 1 }
    prova("chiarezza 1") { $0.effetti.chiarezza = 1 }
    prova("+1,5 EV") { $0.colore.esposizione = 1.5 }
    prova("-1,5 EV") { $0.colore.esposizione = -1.5 }
    prova("contrasto +1") { $0.colore.contrasto = 1 }
    prova("contrasto -1") { $0.colore.contrasto = -1 }
    prova("luci -1") { $0.colore.luci = -1 }
    prova("ombre +1") { $0.colore.ombre = 1 }
    prova("temperatura +1") { $0.colore.temperatura = 1 }
    prova("temperatura -1") { $0.colore.temperatura = -1 }
    prova("magenta +1") { $0.colore.verdeMagenta = 1 }
    prova("saturazione +1") { $0.colore.saturazione = 1 }
    prova("vividezza +1") { $0.colore.vividezza = 1 }
    prova("verdi -> gialli") { $0.colore.bande[Tinta.verde.rawValue].tinta = -1; $0.colore.bande[Tinta.giallo.rawValue].tinta = -1 }
    prova("raddrizza 8, specchio") { $0.geometria.raddrizza = 8; $0.geometria.specchio = true }
    prova("ritaglio + quarto") { $0.geometria.quarti = 1; $0.geometria.ritaglio = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.5) }
    griglia(celle, colonne: 6, cella: CGSize(width: 330, height: 260), "effetti.jpg")
}

// 4. Cornici
do {
    var celle: [(String, CIImage)] = []
    for f in ["palazzo.jpg", "gatto.jpg"] {
        for c in Cornice.allCases {
            var r = Ricetta(); r.cornice = c; r.timbroData = true; r.look = "meriggio"
            if f == "gatto.jpg" { r.geometria.ritaglio = CGRect(x: 0.2, y: 0, width: 0.5, height: 1) }
            celle.append(("\(c.nome)", motore.rendi(CIImage(cgImage: carica(f)), r, dati: dati)))
        }
        for c in Cornice.allCases {     // senza data, con alone e vignettatura, passando dal buffer come nell'editor
            var r = Ricetta(); r.cornice = c; r.look = "litorale"; r.effetti = Look.trova("litorale").effetti(da: Effetti())
            celle.append(("\(c.nome) senza data", motore.fissa(motore.rendi(CIImage(cgImage: carica(f)), r, dati: dati))!))
        }
    }
    griglia(celle, colonne: 7, cella: CGSize(width: 330, height: 400), "cornici.jpg")
}

// 5. Inquadrature
for f in foto {
    let img = carica(f)
    let W = img.width, H = img.height
    let c = tela(W * 3, H)
    for (k, rap) in [CGFloat(0.75), 0.8, 1.5].enumerated() {
        let t0 = Date()
        let e = Occhio.guarda(img, rapporto: rap)
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        c.draw(img, in: CGRect(x: k * W, y: 0, width: W, height: H))
        let col = [CGColor(srgbRed: 0.3, green: 1, blue: 0.5, alpha: 1), CGColor(srgbRed: 1, green: 0.75, blue: 0.2, alpha: 1), CGColor(srgbRed: 0.4, green: 0.7, blue: 1, alpha: 1)]
        for (i, q) in e.inquadrature.enumerated().reversed() {
            let r = q.riquadro
            c.setStrokeColor(col[i]); c.setLineWidth(i == 0 ? 9 : 4)
            c.stroke(CGRect(x: CGFloat(k * W) + r.minX * CGFloat(W), y: (1 - r.maxY) * CGFloat(H), width: r.width * CGFloat(W), height: r.height * CGFloat(H)))
        }
        print(f, rap, ms, "ms", e.inquadrature.map { "\($0.titolo) \(String(format: "%.2f", $0.punti))" }, "consigli", e.consigli)
        if k == 0 {
            let s = e.scena
            print("   volti", s.volti.count, "corpi", s.corpi.count, "animali", s.animali, "musi", s.musi, "sagome", s.sagome, "oggetti", s.oggetti, "attenzione", s.attenzione.count, "mappa", s.mappa?.w ?? 0, "orizzonte", s.orizzonte ?? -1, "incl", s.inclinazione, "luma", s.lumaMedia, "bruciati", s.bruciati, s.parole)
        }
    }
    let mini = tela(W * 3 / 2, H / 2)
    mini.interpolationQuality = .high
    mini.draw(c.makeImage()!, in: CGRect(x: 0, y: 0, width: W * 3 / 2, height: H / 2))
    salva(mini.makeImage()!, "inquadrature-\(f)")
}

// 6. Compositore con persone (scena costruita a mano)
do {
    func persona(_ volto: CGRect, _ corpo: CGRect?, sguardo: CGFloat = 0) -> Scena {
        var s = Scena(); s.volti = [volto]; s.corpi = corpo.map { [$0] } ?? []; s.sguardo = sguardo; return s
    }
    let casi: [(String, Scena)] = [
        ("figura intera", persona(CGRect(x: 0.46, y: 0.22, width: 0.07, height: 0.055), CGRect(x: 0.38, y: 0.18, width: 0.24, height: 0.66))),
        ("busto, guarda a destra", persona(CGRect(x: 0.42, y: 0.3, width: 0.16, height: 0.13), CGRect(x: 0.28, y: 0.24, width: 0.44, height: 0.76), sguardo: 0.8)),
        ("volto grande", persona(CGRect(x: 0.3, y: 0.3, width: 0.36, height: 0.30), nil)),
        ("gruppo", { var s = Scena(); s.volti = [CGRect(x: 0.2, y: 0.35, width: 0.1, height: 0.08), CGRect(x: 0.45, y: 0.33, width: 0.1, height: 0.08), CGRect(x: 0.68, y: 0.36, width: 0.1, height: 0.08)]; s.corpi = [CGRect(x: 0.12, y: 0.32, width: 0.25, height: 0.6), CGRect(x: 0.38, y: 0.3, width: 0.25, height: 0.62), CGRect(x: 0.61, y: 0.33, width: 0.25, height: 0.6)]; return s }()),
    ]
    let c = tela(300 * casi.count, 430)
    for (i, (n, s)) in casi.enumerated() {
        let m = Compositore.migliori(Compositore.candidati(s, rapporto: 0.8), quante: 3)
        let o = CGRect(x: CGFloat(i) * 300 + 6, y: 28, width: 288, height: 384)
        func R(_ r: CGRect) -> CGRect { CGRect(x: o.minX + r.minX * o.width, y: o.minY + (1 - r.maxY) * o.height, width: r.width * o.width, height: r.height * o.height) }
        c.setFillColor(CGColor(gray: 0.2, alpha: 1)); c.fill(o)
        c.setFillColor(CGColor(gray: 0.45, alpha: 1)); s.corpi.forEach { c.fill(R($0)) }
        c.setFillColor(CGColor(gray: 0.85, alpha: 1)); s.volti.forEach { c.fillEllipse(in: R($0)) }
        for (j, q) in m.enumerated().reversed() {
            c.setStrokeColor([CGColor(srgbRed: 0.3, green: 1, blue: 0.5, alpha: 1), CGColor(srgbRed: 1, green: 0.75, blue: 0.2, alpha: 1), CGColor(srgbRed: 0.4, green: 0.7, blue: 1, alpha: 1)][j]); c.setLineWidth(j == 0 ? 4 : 2)
            c.stroke(R(q.riquadro))
        }
        Pellicola.scrivi(c, n, font: "HelveticaNeue", corpo: 14, colore: CGColor(gray: 0.9, alpha: 1), x: o.minX, y: 8)
        print("compositore", n, m.map { "\($0.titolo) \(String(format: "%.2f", $0.punti)) \($0.riquadro)" })
    }
    salva(c.makeImage()!, "compositore.jpg")
}

// 7. Aggancio: finestra 3:4 che si muove e ingrandisce sopra una foto
func buffer(_ img: CGImage, _ r: CGRect) -> CVPixelBuffer {
    var b: CVPixelBuffer?
    CVPixelBufferCreate(nil, 1080, 1440, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &b)
    CVPixelBufferLockBaseAddress(b!, [])
    let c = CGContext(data: CVPixelBufferGetBaseAddress(b!), width: 1080, height: 1440, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b!),
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    let k = 1080 / r.width
    c.interpolationQuality = .high
    c.draw(img, in: CGRect(x: -r.minX * k, y: 1440 - (CGFloat(img.height) - r.minY) * k, width: CGFloat(img.width) * k, height: CGFloat(img.height) * k))
    CVPixelBufferUnlockBaseAddress(b!, [])
    return b!
}
for f in foto {
    let img = carica(f)
    let H = CGFloat(img.height)
    func finestra(_ t: CGFloat) -> CGRect {     // origine in alto a sinistra, pixel della foto
        let h = H * (0.86 - 0.36 * t), w = h * 0.75
        return CGRect(x: 120 + 380 * t, y: H * (0.04 + 0.22 * t), width: w, height: h)
    }
    let bersaglio = CGRect(x: 560, y: H * 0.30, width: H * 0.36, height: H * 0.45)
    func vero(_ v: CGRect) -> CGRect { CGRect(x: (bersaglio.minX - v.minX) / v.width, y: (bersaglio.minY - v.minY) / v.height, width: bersaglio.width / v.width, height: bersaglio.height / v.height) }
    let passi = 45
    guard let a = Aggancio(fotogramma: buffer(img, finestra(0)), riquadro: vero(finestra(0))) else { print("aggancio non creato"); continue }
    var maxErr: CGFloat = 0, falliti = 0, tempo = 0.0, ultimo = ""
    for i in 1...passi {
        let v = finestra(CGFloat(i) / CGFloat(passi)), b = buffer(img, v)
        let t0 = Date()
        if !a.aggiorna(b) { falliti += 1 }
        tempo += Date().timeIntervalSince(t0)
        let q = vero(v), r = a.riquadro
        maxErr = max(maxErr, hypot(q.midX - r.midX, q.midY - r.midY))
        ultimo = String(format: "scala %.3f invece di %.3f, centro %.3f,%.3f invece di %.3f,%.3f", r.width, q.width, r.midX, r.midY, q.midX, q.midY)
    }
    print(String(format: "aggancio %@: errore max %.3f, falliti %d/%d, %.1f ms; %@", f, maxErr, falliti, passi, tempo * 1000 / Double(passi), ultimo))
}

// 8. Pose: sagome e verifica degli angoli
do {
    let u = URL(fileURLWithPath: CommandLine.arguments[3])
    let pose = try! JSONDecoder().decode([Posa].self, from: Data(contentsOf: u))
    print(pose.count, "pose")
    let col = 10, cw: CGFloat = 170, ch: CGFloat = 250
    let c = tela(col * Int(cw), (pose.count + col - 1) / col * Int(ch))
    let righe = (pose.count + col - 1) / col
    var trovate = 0
    for (i, p) in pose.enumerated() {
        guard let s = DisegnoPosa.sagoma(p) else { continue }
        let x = CGFloat(i % col) * cw, y = CGFloat(righe - 1 - i / col) * ch
        let k = min((cw - 16) / s.campo.width, (ch - 40) / s.campo.height, 24)
        c.draw(s.immagine, in: CGRect(x: x + (cw - s.campo.width * k) / 2, y: y + 28, width: s.campo.width * k, height: s.campo.height * k))
        Pellicola.scrivi(c, p.nome, font: "HelveticaNeue", corpo: 12, colore: CGColor(gray: 0.8, alpha: 1), x: x + 6, y: y + 8)
        // Le giunture della sagoma, passate al confronto, devono riconoscere proprio quella posa.
        if p.taglio == "intera", p.figure.count == 1 {
            let o = Scheletro(p.figure[0])
            func q(_ a: String, _ s: String) -> [String: CGPoint] {
                ["dS": o[a + "Sh"], "dG": o[a + "El"], "dP": o[a + "Wr"], "dA": o[a + "Hip"], "dK": o[a + "Kn"], "dC": o[a + "An"],
                 "sS": o[s + "Sh"], "sG": o[s + "El"], "sP": o[s + "Wr"], "sA": o[s + "Hip"], "sK": o[s + "Kn"], "sC": o[s + "An"]]
            }
            for (nome, punti) in [("fronte", q("a", "b")), ("spalle", q("b", "a"))] {
                let r = ConfrontoPosa.angoli(punti)!
                let v = ConfrontoPosa.confronta(p, specchio: false, [(angoli: r.0, x: r.1)])!
                if v < 0.97 { print("ATTENZIONE posa", p.nome, nome, v, r.0) } else { trovate += 1 }
                let altre = pose.filter { $0.id != p.id && $0.figure.count == 1 && $0.taglio == "intera" }.map { ($0.nome, ConfrontoPosa.confronta($0, specchio: false, [(angoli: r.0, x: r.1)])!) }.max { $0.1 < $1.1 }!
                if nome == "fronte" { print("posa \(p.nome) \(Int(v * 100))%, la più simile: \(altre.0) \(Int(altre.1 * 100))%") }
            }
        }
    }
    print("confronti riusciti:", trovate)
    salva(c.makeImage()!, "pose.jpg")
}

// 9. Soggetto e sfondo, giudice della raffica, LUT
do {
    var celle: [(String, CIImage)] = []
    for f in ["gatto.jpg", "caffe.jpg", "palazzo.jpg"] {
        let cg = carica(f), ci = CIImage(cgImage: cg)
        let t0 = Date()
        let vera = Separatore.calcola(cg)
        print("soggetto \(f): \(vera == nil ? "non trovato, uso l'ovale" : "trovato \(vera!.width)x\(vera!.height)")", String(format: "%.0f ms", Date().timeIntervalSince(t0) * 1000))
        guard let g = vera ?? Separatore.prova(cg.width, cg.height) else { continue }
        let u = URL(fileURLWithPath: uscita + "/maschera-prova.png")
        Separatore.scrivi(g, u)
        guard let m = Separatore.leggi(u) else { print("ERRORE: la maschera non si rilegge"); continue }
        try? FileManager.default.removeItem(at: u)
        func prova(_ n: String, evidenzia: Bool = false, _ c: (inout Ricetta) -> Void) {
            var r = Ricetta(); c(&r)
            var o = Pellicola.Opzioni(); o.maschera = m; o.evidenzia = evidenzia
            celle.append((n, motore.fissa(motore.rendi(ci, r, dati: dati, o))!))
        }
        prova("maschera \(f)", evidenzia: true) { _ in }
        prova("sfocatura 0,3") { $0.zone.sfocatura = 0.3 }
        prova("sfocatura 1") { $0.zone.sfocatura = 1 }
        prova("sfondo -1,5 EV") { $0.zone.sfondo.luce = -1.5 }
        prova("sfondo b/n, look ambra") { $0.look = "ambra"; $0.zone.sfondo.saturazione = -1 }
        prova("soggetto +0,7, sfondo freddo") { $0.zone.soggetto.luce = 0.7; $0.zone.sfondo.temperatura = -0.6 }
        prova("ruotata e ritagliata") { $0.zone.sfondo.saturazione = -1; $0.zone.sfocatura = 0.7; $0.geometria.quarti = 1; $0.geometria.specchio = true; $0.geometria.raddrizza = 6; $0.geometria.ritaglio = CGRect(x: 0.1, y: 0.15, width: 0.75, height: 0.7) }
        prova("tutto con cornice") { $0.look = "litorale"; $0.effetti = Look.trova("litorale").effetti(da: Effetti()); $0.zone.sfocatura = 0.8; $0.zone.sfondo.luce = -0.5; $0.cornice = .bianco }
    }
    griglia(celle, colonne: 4, cella: CGSize(width: 460, height: 380), "soggetto.jpg")

    // Tra uno scatto nitido e due sfocati deve vincere quello nitido.
    let ci = CIImage(cgImage: carica("gatto.jpg"))
    let serie = [3.0, 0.0, 1.5].map { s -> CGImage in
        let i = s == 0 ? ci : ci.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: s]).cropped(to: ci.extent)
        return motore.contesto.createCGImage(i, from: ci.extent, format: .RGBA8, colorSpace: Pellicola.p3)!
    }
    let voti = serie.map(Giudice.valuta), g = Giudice.scegli(voti)
    print("raffica:", voti.map { String(format: "%.2f", $0.nitidezza) }, "scelta", g.indice, g.motivo, g.indice == 1 ? "ok" : "ERRORE")

    // LUT: neutra = identità; con un look = stesso risultato della foto.
    func leggi(_ d: Data) -> [RGB] {
        String(decoding: d, as: UTF8.self).split(separator: "\n").compactMap { r in
            let n = r.split(separator: " ").compactMap { Float($0) }
            return n.count == 3 && !r.hasPrefix("DOMAIN") ? RGB(n[0], n[1], n[2]) : nil
        }
    }
    let t1 = Date()
    let neutra = leggi(EsportaLUT.cubo(Ricetta(), nome: "Neutra"))
    var peggio: Float = 0
    for (i, v) in neutra.enumerated() { peggio = max(peggio, simd_reduce_max(simd_abs(v - RGB(Float(i % 33), Float(i / 33 % 33), Float(i / 1089)) / 32))) }
    print("LUT neutra: righe \(neutra.count), scarto massimo \(peggio)", neutra.count == 35937 && peggio < 0.004 ? "ok" : "ERRORE")
    var r = Ricetta(); r.look = "gallura"
    let d = EsportaLUT.cubo(r, nome: "Gallura")
    try? d.write(to: URL(fileURLWithPath: uscita + "/gallura.cube"))
    let v = leggi(d), ig = 16 * 33 * 33 + 20 * 33 + 24
    let atteso = EsportaLUT.applica(RGB(24, 20, 16) / 32, Sviluppo(colore: r.colore, look: Look.trova("gallura"), forza: 1), Base(r.colore, tetto: 1))
    print("LUT gallura:", v[ig], "atteso", atteso, String(format: "%.0f ms per due", Date().timeIntervalSince(t1) * 1000), simd_distance(v[ig], atteso) < 0.0001 ? "ok" : "ERRORE")
}

// 10. Lunga esposizione: mano che trema, acqua che scorre
do {
    let base = CIImage(cgImage: carica("palazzo.jpg"))
    let W: CGFloat = 1080, H: CGFloat = 1440
    let k = H / base.extent.height * 1.12
    let grande = base.transformed(by: CGAffineTransform(scaleX: k, y: k)).transformed(by: CGAffineTransform(translationX: -(base.extent.width * k - W) * 0.30, y: -(base.extent.height * k - H) / 2))
    func fotogramma(_ i: Int, mosso: Bool = true) -> CVPixelBuffer {
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(W), Int(H), kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &b)
        let f = Double(i), dx = sin(f * 0.31) * 9 + sin(f * 0.11) * 14, dy = cos(f * 0.27) * 8 - 8 + sin(f * 0.07) * 10, a = sin(f * 0.13) * 0.006
        let t = CGAffineTransform(translationX: -W / 2, y: -H / 2).concatenating(CGAffineTransform(rotationAngle: mosso && i > 0 ? a : 0)).concatenating(CGAffineTransform(translationX: W / 2 + (mosso && i > 0 ? dx : 0), y: H / 2 + (mosso && i > 0 ? dy : 0)))
        // Strisce che scorrono sull'acqua e una luce che attraversa la scena.
        let onde = CIFilter(name: "CIStripesGenerator", parameters: ["inputWidth": 24, "inputSharpness": 0.4, "inputCenter": CIVector(x: f * 11, y: 0), "inputColor0": CIColor(red: 0.85, green: 0.9, blue: 1, alpha: 0.6), "inputColor1": CIColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 0.6)])!.outputImage!
            .cropped(to: CGRect(x: W * 0.62, y: H * 0.36, width: W * 0.5, height: H * 0.12))
        let luce = CIFilter(name: "CIRadialGradient", parameters: ["inputCenter": CIVector(x: 60 + f * 22, y: H * 0.86), "inputRadius0": 9, "inputRadius1": 16, "inputColor0": CIColor(red: 1, green: 0.85, blue: 0.5), "inputColor1": CIColor(red: 1, green: 0.85, blue: 0.5, alpha: 0)])!.outputImage!.cropped(to: CGRect(x: 0, y: H * 0.8, width: W, height: H * 0.12))
        let scena = luce.composited(over: onde.composited(over: grande.clampedToExtent().applyingFilter("CIExposureAdjust", parameters: ["inputEV": -1.0]))).transformed(by: t)
        motore.contesto.render(scena, to: b!, bounds: CGRect(x: 0, y: 0, width: W, height: H), colorSpace: Pellicola.p3)
        return b!
    }
    var celle: [(String, CIImage)] = [("un fotogramma", CIImage(cvPixelBuffer: fotogramma(0)))]
    func cg(_ i: CIImage) -> CGImage { motore.contesto.createCGImage(i, from: i.extent, format: .RGBA8, colorSpace: Pellicola.p3)! }
    let zona = CGRect(x: 0.05, y: 0.15, width: 0.45, height: 0.6)
    let uno = Giudice.nitidezza(cg(celle[0].1), zona)
    for tipo in LungaPosa.Tipo.allCases {
        guard let p = LungaPosa(fotogramma(0), tipo: tipo) else { print("ERRORE posa: non parte"); continue }
        let t0 = Date()
        var esiti: [String: Int] = [:]
        for i in 1..<45 { esiti["\(p.aggiungi(fotogramma(i)))", default: 0] += 1 }
        let ms = Date().timeIntervalSince(t0) * 1000 / 44
        let finale = p.foto(.up, durata: 1.5).flatMap { CIImage(data: $0) }
        guard let finale else { print("ERRORE posa: niente file"); continue }
        let n = Giudice.nitidezza(cg(finale), zona)
        print("posa \(tipo.rawValue): \(esiti)", String(format: "nitidezza della parte ferma %.2f contro %.2f di un fotogramma, %.0f ms a fotogramma", n, uno, ms), finale.extent, n > uno * 0.8 ? "ok" : "ERRORE")
        celle.append(("posa \(tipo.nome)", finale))
    }
    var somma: CIImage?
    for i in 0..<12 { let f = CIImage(cvPixelBuffer: fotogramma(i * 3)); somma = somma.map { $0.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: f, kCIInputTimeKey: 1 / Double(i + 1)]) } ?? f }
    celle.append(("senza allineamento", somma!))
    griglia(celle, colonne: 4, cella: CGSize(width: 480, height: 660), "posa.jpg")
}

// 11. Copia dello stile: il riferimento è una foto con un look noto, il risultato va su una foto diversa
do {
    var celle: [(String, CIImage)] = []
    for (rif, look, su) in [("palazzo.jpg", "ambra", "gatto.jpg"), ("caffe.jpg", "carbone", "palazzo.jpg"), ("razzo.jpg", "", "palazzo.jpg"), ("palazzo.jpg", "litorale", "caffe.jpg"), ("caffe.jpg", "", "gatto.jpg"), ("gatto.jpg", "gallura", "razzo.jpg")] {
        var r = Ricetta(); r.look = look.isEmpty ? "originale" : look
        let a = motore.fissa(motore.rendi(CIImage(cgImage: carica(rif)), r, dati: dati))!
        let foto = carica(su), t0 = Date()
        guard let c = CopiaStile.colore(da: motore.contesto.createCGImage(a, from: a.extent, format: .RGBA8, colorSpace: Pellicola.p3)!, per: foto) else { print("ERRORE stile"); continue }
        print("stile da \(rif) \(look): saturazione", c.saturazione, "ombre", c.ruotaOmbre.forza, "medi", c.ruotaMedi.forza, "luci", c.ruotaLuci.forza, "curva", c.curve.luce.map { String(format: "%.2f:%.2f", $0.x, $0.y) }.joined(separator: " "), String(format: "%.0f ms", Date().timeIntervalSince(t0) * 1000))
        var q = Ricetta(); q.look = Ricetta.copiato; q.stile = c
        celle.append(("riferimento \(rif) \(look)", a))
        celle.append(("originale", CIImage(cgImage: foto)))
        celle.append(("stile copiato", motore.fissa(motore.rendi(CIImage(cgImage: foto), q, dati: dati))!))
    }
    griglia(celle, colonne: 6, cella: CGSize(width: 380, height: 300), "stile.jpg")
}
