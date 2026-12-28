import SwiftUI
import CoreImage

@MainActor @Observable
final class ModelloEditor {
    private(set) var foto: Foto
    var ricetta: Ricetta { didSet { if ricetta != oldValue { programma() } } }
    private(set) var resa: CIImage?
    private(set) var dimensione = CGSize(width: 3, height: 4)     // dell'immagine mostrata
    private(set) var errore: String?
    var confronto = false { didSet { if confronto != oldValue { programma() } } }
    var ritagliando = false { didSet { if ritagliando != oldValue { programma() } } }

    private var passato: [Ricetta] = []
    private var futuro: [Ricetta] = []
    @ObservationIgnored private var registrata: Ricetta
    @ObservationIgnored private var sorgente: CIImage?
    @ObservationIgnored private var raw: CIRAWFilter?
    @ObservationIgnored private var lavoro = false
    @ObservationIgnored private var ancora = false
    private(set) var piccola: CIImage?       // per le miniature dei look

    var puoAnnullare: Bool { !passato.isEmpty }
    var puoRipetere: Bool { !futuro.isEmpty }
    var modificata: Bool { ricetta != foto.ricetta }

    init(_ f: Foto) {
        foto = f
        ricetta = f.ricetta
        registrata = f.ricetta
    }

    func apri() async {
        guard sorgente == nil, raw == nil else { return }
        let f = foto
        let r = await Task.detached(priority: .userInitiated) { () -> (CIImage?, CIRAWFilter?, CIImage?) in
            let p = Sorgente.apri(f, latoMax: 260, usaElaborata: f.elaborata != nil)?.immagine
            if f.raw, let r = CIRAWFilter(imageURL: Archivio.originale(f)) {
                let n = max(r.nativeSize.width, r.nativeSize.height)
                if n > 0 { r.scaleFactor = Float(min(1, 2200 / n)) }
                if r.outputImage != nil { return (nil, r, p) }
            }
            return (Sorgente.apri(f, latoMax: 2400)?.immagine, nil, p)
        }.value
        sorgente = r.0
        raw = r.1
        piccola = r.2
        if sorgente == nil && raw == nil { errore = "Non riesco ad aprire questa foto." }
        programma()
    }

    // MARK: Cronologia

    /// Da chiamare a fine gesto: una sola voce per ogni regolazione, non una per ogni tacca.
    func registra() {
        guard ricetta != registrata else { return }
        passato.append(registrata)
        if passato.count > 80 { passato.removeFirst() }
        futuro.removeAll()
        registrata = ricetta
    }
    func annulla() {
        guard let p = passato.popLast() else { return }
        futuro.append(ricetta)
        registrata = p
        ricetta = p
    }
    func ripeti() {
        guard let p = futuro.popLast() else { return }
        passato.append(ricetta)
        registrata = p
        ricetta = p
    }
    func cambia(_ m: (inout Ricetta) -> Void) {
        var r = ricetta
        m(&r)
        ricetta = r
        registra()
    }

    func daSalvare() -> Foto {
        var f = foto
        f.ricetta = ricetta
        return f
    }
    func salvata() { foto.ricetta = ricetta }

    // MARK: Resa

    /// Una resa alla volta; se nel frattempo cambia qualcosa si rifà solo l'ultima.
    private func programma() {
        guard sorgente != nil || raw != nil else { return }
        if lavoro { ancora = true; return }
        lavoro = true
        let r = ricetta, d = foto.dati, base = sorgente, filtro = raw, prima = confronto, taglia = ritagliando
        Task.detached(priority: .userInitiated) {
            var o = Pellicola.Opzioni()
            o.esposizioneGiaFatta = filtro != nil
            o.soloGeometria = prima
            o.ignoraRitaglio = taglia
            o.conCornice = !taglia && !prima
            var s = base
            if let filtro {
                filtro.exposure = prima ? 0 : r.colore.esposizione
                s = filtro.outputImage.map { $0.transformed(by: CGAffineTransform(translationX: -$0.extent.minX, y: -$0.extent.minY)) }
            }
            let img = s.flatMap { Pellicola.condivisa.fissa(Pellicola.condivisa.rendi($0, r, dati: d, o)) }
            await MainActor.run {
                if let img {
                    self.resa = img
                    self.dimensione = img.extent.size
                }
                self.lavoro = false
                if self.ancora { self.ancora = false; self.programma() }
            }
        }
    }

    /// Cerca il ritaglio migliore dentro la foto già scattata.
    func trovaRitaglio(_ rapporto: CGFloat?) async -> Inquadratura? {
        let base = sorgente ?? piccola
        guard let base else { return nil }
        let g = ricetta.geometria
        return await Task.detached(priority: .userInitiated) { () -> Inquadratura? in
            let i = Pellicola.geometria(base, g, ignoraRitaglio: true)
            let k = min(1, 1280 / max(i.extent.width, i.extent.height))
            let p = i.transformed(by: CGAffineTransform(scaleX: k, y: k))
            guard let cg = Pellicola.condivisa.contesto.createCGImage(p, from: p.extent.integral, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else { return nil }
            return Occhio.guarda(cg, rapporto: rapporto ?? CGFloat(cg.width) / CGFloat(cg.height)).inquadrature.first
        }.value
    }
}
