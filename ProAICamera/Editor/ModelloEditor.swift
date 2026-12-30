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
    @ObservationIgnored private var elaborata: SorgenteAperta?
    @ObservationIgnored private var raw: SorgenteAperta?
    @ObservationIgnored private var lavoro = false
    @ObservationIgnored private var ancora = false
    /// Copia ridotta per i provini dei look, con la stessa gamma della sorgente in uso.
    private(set) var piccola: SorgenteAperta?
    private(set) var versionePiccola = 0
    enum StatoRAW { case assente, sviluppo, pronto, fallito }
    private(set) var statoRAW = StatoRAW.assente

    enum StatoSoggetto { case daCercare, cerco, trovato, assente }
    private(set) var statoSoggetto = StatoSoggetto.daCercare
    @ObservationIgnored private var maschera: CIImage?
    /// Mostra per un attimo che cosa è stato riconosciuto come soggetto.
    var evidenzia = false { didSet { if evidenzia != oldValue { programma() } } }

    private var sorgente: SorgenteAperta? { ricetta.usaElaborata ? (elaborata ?? raw) : (raw ?? elaborata) }

    var puoAnnullare: Bool { !passato.isEmpty }
    var puoRipetere: Bool { !futuro.isEmpty }
    var modificata: Bool { ricetta != foto.ricetta }

    init(_ f: Foto) {
        foto = f
        ricetta = f.ricetta
        registrata = f.ricetta
    }

    func apri() async {
        guard elaborata == nil, raw == nil else { return }
        let f = foto
        if f.raw { statoRAW = .sviluppo }
        // Prima compare la versione pronta, poi il RAW prende il suo posto.
        elaborata = await Task.detached(priority: .userInitiated) { Sorgente.sviluppata(f, latoMax: 2400) }.value
        if elaborata != nil {
            programma()
            if !f.raw { await rimpicciolisci() }
        }
        if f.raw {
            raw = await Task.detached(priority: .userInitiated) { Negativo.apri(Archivio.originale(f), latoMax: 2400) }.value
            statoRAW = raw == nil ? .fallito : .pronto
            programma()
            await rimpicciolisci()
        }
        if elaborata == nil && raw == nil { errore = "Non riesco ad aprire questa foto." }
        if ricetta.zone.attive { await cercaSoggetto() }
    }

    private func rimpicciolisci() async {
        guard let s = sorgente else { return }
        piccola = await Task.detached(priority: .userInitiated) { () -> SorgenteAperta? in
            let k = min(1, 260 / max(s.immagine.extent.width, s.immagine.extent.height))
            return Pellicola.condivisa.negativo(s.immagine.transformed(by: CGAffineTransform(scaleX: k, y: k))).map { SorgenteAperta(immagine: $0, tetto: s.tetto, daRaw: s.daRaw) }
        }.value
        versionePiccola += 1
    }

    func cambiaSorgente() {
        cambia { $0.usaElaborata.toggle() }
        let serve = statoSoggetto != .daCercare
        statoSoggetto = .daCercare
        maschera = nil
        Task {
            await rimpicciolisci()
            if serve || ricetta.zone.attive { await cercaSoggetto() }
        }
    }

    func cercaSoggetto(mostra: Bool = false) async {
        // Mentre il RAW si sviluppa la sorgente sta per cambiare: si aspetta quella definitiva.
        while statoRAW == .sviluppo && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(150)) }
        guard statoSoggetto == .daCercare, let s = sorgente else { return }
        statoSoggetto = .cerco
        let f = foto
        let m = await Task.detached(priority: .userInitiated) { Separatore.maschera(f, s) }.value
        guard sorgente?.daRaw == s.daRaw else { statoSoggetto = .daCercare; return await cercaSoggetto(mostra: mostra) }
        maschera = m
        statoSoggetto = m == nil ? .assente : .trovato
        programma()
        guard mostra, m != nil else { return }
        evidenzia = true
        try? await Task.sleep(for: .seconds(1.1))
        evidenzia = false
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
        guard let s = sorgente else { return }
        if lavoro { ancora = true; return }
        lavoro = true
        let d = foto.dati, taglia = ritagliando, m = maschera, luce = evidenzia
        var r = ricetta
        if confronto {
            r = Ricetta()
            r.geometria = ricetta.geometria
        }
        let finale = r
        Task.detached(priority: .userInitiated) {
            var o = Pellicola.Opzioni()
            o.tetto = s.tetto
            o.ignoraRitaglio = taglia
            o.conCornice = !taglia
            o.maschera = m
            o.evidenzia = luce
            let img = Pellicola.condivisa.fissa(Pellicola.condivisa.rendi(s.immagine, finale, dati: d, o))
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
    func trovaRitagli(_ rapporto: CGFloat?) async -> [Inquadratura] {
        guard let base = (elaborata ?? raw)?.immagine else { return [] }
        let g = ricetta.geometria
        return await Task.detached(priority: .userInitiated) { () -> [Inquadratura] in
            let i = Pellicola.geometria(base, g, ignoraRitaglio: true)
            let k = min(1, 1280 / max(i.extent.width, i.extent.height))
            let p = i.transformed(by: CGAffineTransform(scaleX: k, y: k))
            guard let cg = Pellicola.condivisa.contesto.createCGImage(p, from: p.extent.integral, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else { return [] }
            var p = Compositore.Ripresa()
            p.rapporto = rapporto ?? CGFloat(cg.width) / CGFloat(cg.height)
            p.zoomMax = 3.5         // oltre si perde troppa risoluzione
            return Occhio.guarda(cg, p).inquadrature
        }.value
    }
}
