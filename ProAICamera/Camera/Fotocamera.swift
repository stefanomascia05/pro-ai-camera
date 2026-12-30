import SwiftUI
import AVFoundation
import CoreImage

enum Formato: String, CaseIterable, Identifiable {
    case tre4 = "3:4", quattro5 = "4:5", due3 = "2:3", uno1 = "1:1", nove16 = "9:16"
    var id: String { rawValue }
    var rapporto: CGFloat {
        switch self {
        case .tre4: return 3 / 4.0
        case .quattro5: return 4 / 5.0
        case .due3: return 2 / 3.0
        case .uno1: return 1
        case .nove16: return 9 / 16.0
        }
    }
}

enum Griglia: String, CaseIterable, Identifiable {
    case nessuna, terzi, aurea, diagonali, centro
    var id: String { rawValue }
    var nome: String { ["nessuna": "Nessuna", "terzi": "Terzi", "aurea": "Sezione aurea", "diagonali": "Diagonali", "centro": "Croce"][rawValue]! }
}

enum ParametroPro: String, CaseIterable, Identifiable {
    case ev, iso, tempo, bianco, fuoco
    var id: String { rawValue }
}

struct GuidaPosa: Equatable {
    var posa: Posa
    var specchio = false
    var scala: CGFloat = 1
    var sposta: CGSize = .zero
}

/// Un look scelto prima di scattare: di serie oppure salvato dall'utente.
struct LookVivo: Identifiable, Equatable {
    var id: String
    var nome: String
    var ricetta: Ricetta

    init(_ l: Look) {
        id = l.id
        nome = l.nome
        ricetta = Ricetta()
        ricetta.look = l.id
        ricetta.effetti = l.effetti(da: Effetti())
    }
    init(_ l: MioLook) {
        id = l.id.uuidString
        nome = l.nome
        ricetta = l.ricetta
    }
    @MainActor static func tutti(_ miei: MieiLook) -> [LookVivo] { Look.tutti.map(LookVivo.init) + miei.tutti.map(LookVivo.init) }

    /// Nel mirino si vedono colore e vignettatura; grana, aloni e cornice si aggiungono allo scatto.
    var perMirino: Ricetta {
        var r = Ricetta()
        r.look = ricetta.look
        r.forzaLook = ricetta.forzaLook
        r.stile = ricetta.stile
        r.colore = ricetta.colore
        r.effetti.vignettatura = ricetta.effetti.vignettatura
        return r
    }
}

struct ScattoRaffica: Identifiable {
    let id = UUID()
    var dati: Data
}

/// Gli scatti di una raffica in attesa che si scelga quali tenere.
struct Raffica: Identifiable {
    let id = UUID()
    var scatti: [ScattoRaffica]
    var migliore: UUID
    var motivo: String
}

/// Acceso finché il dito resta sul pulsante; lo leggono sia l'interfaccia sia la coda della fotocamera.
final class Interruttore: @unchecked Sendable {
    private let l = NSLock()
    private var v = false
    var acceso: Bool {
        get { l.withLock { v } }
        set { l.withLock { v = newValue } }
    }
}

@MainActor @Observable
final class Fotocamera {
    enum Permesso { case daChiedere, negato, dato }

    // Stato generale
    var permesso: Permesso = .daChiedere
    private(set) var stato = StatoFotocamera()
    private(set) var lettura = LetturaEsposizione()
    var frontale = false
    var pro = false
    var raw = false
    var formato: Formato = Formato(rawValue: UserDefaults.standard.string(forKey: "formato") ?? "") ?? .tre4 {
        didSet {
            UserDefaults.standard.set(formato.rawValue, forKey: "formato")
            if formato != oldValue { togliRiquadro() }
        }
    }
    var flash: AVCaptureDevice.FlashMode = .off
    var autoscatto = 0
    private(set) var conto: Int?
    private(set) var staScattando = false
    private(set) var lampo = false
    var obiettivoPro: AVCaptureDevice.DeviceType = .builtInWideAngleCamera
    var manuali = ImpostazioniManuali() { didSet { if manuali != oldValue { motore.imposta(manuali) } } }
    var parametro: ParametroPro = .ev
    private(set) var istogramma: [Float] = []

    // Scansione e guida
    private(set) var staGuardando = false
    private(set) var proposte: [Inquadratura] = []      // coordinate dell'immagine dritta al momento della scansione
    private(set) var scelta: Inquadratura?
    private(set) var consigli: [String] = []
    private(set) var evConsigliato: Double?
    private(set) var bersaglio: CGRect?                 // coordinate dell'anteprima, aggiornate a ogni fotogramma
    private(set) var centrato = false
    private(set) var allineato = false
    private(set) var suggerimento = ""
    private(set) var miniature: [UUID: CGImage] = [:]   // come verrebbe ogni proposta
    private(set) var zoomDaFare: CGFloat?               // zoom del riquadro, finché è diverso da quello attuale
    var disegna = false
    var messaggio: String?

    // Fuoco e macro
    private(set) var fuocoBloccato = false
    var macro = UserDefaults.standard.object(forKey: "macro") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(macro, forKey: "macro")
            motore.macro(macro)
        }
    }
    @ObservationIgnored private var fuocoSoggetto: CGPoint?     // posizione del soggetto dentro il riquadro, 0...1

    // Look nel mirino
    var look: LookVivo? {
        didSet {
            guard look != oldValue else { return }
            UserDefaults.standard.set(look?.id, forKey: "lookVivo")
            elaboratore.look(look?.perMirino)
        }
    }

    // Lunga esposizione
    private(set) var lunga = false
    var tipoPosa = LungaPosa.Tipo(rawValue: UserDefaults.standard.string(forKey: "tipoPosa") ?? "") ?? .acqua {
        didSet { UserDefaults.standard.set(tipoPosa.rawValue, forKey: "tipoPosa") }
    }
    var durataPosa = UserDefaults.standard.object(forKey: "durataPosa") as? Int ?? 2 {
        didSet { UserDefaults.standard.set(durataPosa, forKey: "durataPosa") }
    }
    private(set) var avanzamentoPosa: Double?       // 0...1 mentre la posa è in corso
    @ObservationIgnored private let fermaPosa = Interruttore()

    // Raffica
    static let massimoRaffica = 30
    private(set) var contoRaffica: Int?         // scatti fatti finora, nil se non è in corso
    private(set) var valutando = false
    var raffica: Raffica?
    @ObservationIgnored private let dito = Interruttore()
    @ObservationIgnored private var attesa: Task<Void, Never>?

    // Pose
    var guida: GuidaPosa? { didSet { aggiornaGuida() } }
    private(set) var somiglianza: Double?

    let livella = Livella()
    let motore = MotoreFotocamera()
    let elaboratore = Elaboratore()
    @ObservationIgnored var suFoto: ((FotoScattata, Formato) -> Void)?

    @ObservationIgnored private var fotogrammaScansione: CVPixelBuffer?
    @ObservationIgnored private var giroScansione: Giro = .dritto
    @ObservationIgnored private var zoomScansione: CGFloat = 1
    @ObservationIgnored private var zoomPrima: CGFloat?         // com'era prima di allargarsi per guardare
    @ObservationIgnored private var agganciato = false
    @ObservationIgnored private var turno = 0
    @ObservationIgnored private var zoomFinoA = Date.distantPast
    @ObservationIgnored private var allineatoDa: Date?
    @ObservationIgnored private var autoFatto = false
    @ObservationIgnored private var compito: Task<Void, Never>?
    #if targetEnvironment(simulator)
    let finta = FotocameraFinta()
    #endif

    init() {
        motore.suStato = { [weak self] s in
            guard let self else { return }
            self.stato = s
            if s.raw == .nessuno { self.raw = false }
        }
        motore.suLettura = { [weak self] l in if self?.lettura != l { self?.lettura = l } }
        let e = elaboratore
        motore.suFotogramma = { [weak motore] in e.arriva($0, zoom: motore?.zoomAttuale ?? 1) }
        e.suRiquadro = { r, perso, z in Task { @MainActor [weak self] in self?.muovi(r, perso, z) } }
        e.suPosa = { v in Task { @MainActor [weak self] in self?.confrontata(v) } }
        e.suIstogramma = { v in Task { @MainActor [weak self] in self?.istogramma = v } }
        #if targetEnvironment(simulator)
        finta.suFotogramma = { e.arriva($0, zoom: $1) }
        #endif
    }

    // MARK: Avvio

    /// Vero mentre la libreria copre il mirino: la fotocamera resta spenta.
    @ObservationIgnored var coperta = false

    func accendi() async {
        guard !coperta else { return }
        #if targetEnvironment(simulator)
        permesso = .dato
        stato = FotocameraFinta.stato
        finta.avvia()
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: permesso = .dato
        case .notDetermined: permesso = await AVCaptureDevice.requestAccess(for: .video) ? .dato : .negato
        default: permesso = .negato
        }
        guard permesso == .dato else { return }
        motore.macro(macro)
        if !stato.pronta { configura() }
        motore.avvia()
        #endif
        livella.avvia()
    }

    func spegni() {
        fermaPosa.acceso = true
        motore.ferma()
        livella.ferma()
        compito?.cancel()
        conto = nil
        #if targetEnvironment(simulator)
        finta.ferma()
        #endif
    }

    func configura() {
        #if !targetEnvironment(simulator)
        motore.configura(frontale: frontale, pro: pro && !frontale, obiettivo: obiettivoPro, raw: raw && pro,
                         alta: UserDefaults.standard.bool(forKey: "altaRisoluzione"), posa: lunga)
        #endif
        elaboratore.istogramma(pro)
    }

    func giraFotocamera() {
        frontale.toggle()
        fuocoBloccato = false
        lunga = false
        togliRiquadro()
        manuali = ImpostazioniManuali()
        configura()
        aggiornaGuida()
    }

    func impostaLunga(_ si: Bool) {
        guard lunga != si else { return }
        if si {
            if frontale { frontale = false }
            impostaPro(false)
        }
        lunga = si
        togliRiquadro()
        configura()
    }

    func impostaPro(_ si: Bool) {
        guard pro != si else { return }
        if si { lunga = false }
        if si && frontale { frontale = false }
        pro = si
        if !pro { manuali = ImpostazioniManuali() }
        parametro = .ev
        fuocoBloccato = false
        togliRiquadro()
        configura()
        #if targetEnvironment(simulator)
        var s = FotocameraFinta.stato
        s.raw = .proraw
        stato = s
        #endif
    }

    func cambiaRAW() {
        raw.toggle()
        configura()
    }

    func scegli(_ o: Obiettivo) {
        if pro && !frontale {
            guard obiettivoPro != o.tipo else { return }
            obiettivoPro = o.tipo
            togliRiquadro()
            configura()
        } else {
            zoom(o.zoom, dolce: true)
        }
    }

    func zoom(_ z: CGFloat, dolce: Bool = false) {
        let v = min(stato.zoomMax, max(stato.zoomMin, z))
        #if targetEnvironment(simulator)
        finta.zoom(v)
        lettura.zoom = v
        #else
        motore.zoom(v, dolce: dolce)
        if !dolce { lettura.zoom = v }
        #endif
    }

    private var zoomReale: CGFloat {
        #if targetEnvironment(simulator)
        finta.fattore
        #else
        motore.zoomAttuale
        #endif
    }

    func pulisciMessaggio(dopo secondi: Double = 2.4) {
        let m = messaggio
        Task {
            try? await Task.sleep(for: .seconds(secondi))
            if self.messaggio == m { withAnimation { self.messaggio = nil } }
        }
    }

    // MARK: Fuoco

    /// Punto dell'anteprima verticale (0...1) → coordinate del sensore.
    private func versoSensore(_ p: CGPoint) -> CGPoint {
        let x = min(1, max(0, p.x)), y = min(1, max(0, p.y))
        return frontale ? CGPoint(x: y, y: x) : CGPoint(x: y, y: 1 - x)
    }

    func tocca(_ p: CGPoint, blocca: Bool) {
        if manuali.fuoco != nil { manuali.fuoco = nil }     // un tocco riporta all'autofocus
        fuocoBloccato = blocca
        motore.mettiAFuoco(versoSensore(p), blocca: blocca)
        if blocca { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    }
    func sbloccaFuoco() {
        fuocoBloccato = false
        motore.sblocca()
    }

    // MARK: Ritaglio

    /// Zona che finirà nella foto, dentro l'anteprima 3:4.
    var ritaglio: CGRect { Compositore.pieno(rapporto: formato.rapporto, immagine: 0.75) }
    /// Rapporto della foto come la vede chi scatta.
    private func rapportoDritto(_ g: Giro) -> CGFloat { g.orizzontale ? 1 / formato.rapporto : formato.rapporto }

    // MARK: Scansione

    /// Si allarga un momento per vedere anche quello che resta fuori, ragiona su quella vista e poi guida con lo zoom.
    func guarda() {
        guard !staGuardando else { return }
        guard elaboratore.fotogramma != nil else {
            messaggio = "La fotocamera non è ancora pronta."
            pulisciMessaggio()
            return
        }
        togliRiquadro()
        disegna = false
        staGuardando = true
        let turno = self.turno, prima = zoomReale
        let larga = frontale || pro || lunga ? prima : max(stato.zoomMin, prima / 2)
        Task {
            if larga < prima * 0.95 {
                zoom(larga, dolce: true)
                await attendiZoom(larga)
            }
            guard turno == self.turno, let (b, z) = elaboratore.fotogrammaConZoom else { staGuardando = false; return }
            let g = livella.giro, becc = livella.beccheggio
            var p = Compositore.Ripresa()
            p.rapporto = rapportoDritto(g)
            p.zoom = z
            let q = min(1, z / prima)
            p.vista = CGRect(x: (1 - q) / 2, y: (1 - q) / 2, width: q, height: q)
            // In Pro l'obiettivo è uno solo: ci si avvicina a piedi.
            p.zoomMax = pro ? z * 2.2 : (frontale ? min(2, stato.zoomMax) : stato.zoomMax)
            p.lenti = pro || frontale || stato.obiettivi.isEmpty ? [z] : stato.obiettivi.map(\.zoom)
            let ripresa = p
            let trovato = await Task.detached(priority: .userInitiated) { () -> (Occhio.Esito, [UUID: CGImage])? in
                guard let img = Elaboratore.dritta(b, g) else { return nil }
                let e = Occhio.guarda(img, ripresa, beccheggio: becc)
                var m: [UUID: CGImage] = [:]
                for i in e.inquadrature { m[i.id] = Occhio.ritaglia(img, i.riquadro).flatMap { Occhio.piccola($0, lato: 210) } }
                return (e, m)
            }.value
            staGuardando = false
            guard turno == self.turno else { return }
            zoomPrima = prima
            guard let (esito, mini) = trovato, let migliore = esito.inquadrature.first else {
                annulla()
                messaggio = "Qui non trovo un'inquadratura. Prova a spostarti."
                pulisciMessaggio()
                return
            }
            fotogrammaScansione = b
            zoomScansione = z
            giroScansione = g
            proposte = esito.inquadrature
            miniature = mini
            consigli = esito.consigli
            if abs(livella.rollio) > 2.5 && abs(livella.rollio) < 18 { consigli.append("Raddrizza il telefono") }
            evConsigliato = esito.esposizione
            mira(migliore)
        }
    }

    private func attendiZoom(_ z: CGFloat) async {
        #if targetEnvironment(simulator)
        let massimo = 30.0
        #else
        let massimo = 3.0
        #endif
        let fine = Date().addingTimeInterval(massimo)
        while Date() < fine, abs(log2((elaboratore.fotogrammaConZoom?.1 ?? 0.01) / z)) > 0.02 { try? await Task.sleep(for: .milliseconds(30)) }
        // Il passaggio da un obiettivo all'altro e l'esposizione hanno bisogno di un attimo.
        try? await Task.sleep(for: .milliseconds(320))
    }

    /// Toglie le proposte e torna allo zoom di prima.
    func annulla() {
        let z = zoomPrima
        togliRiquadro()
        if let z, abs(log2(z / zoomReale)) > 0.03 { zoom(z, dolce: true) }
    }

    func mira(_ i: Inquadratura) {
        guard let b = fotogrammaScansione else { return }
        let r = i.manuale ? i.riquadro : giroScansione.versoAnteprima(i.riquadro)
        // Tra una proposta e l'altra si continua a seguire la stessa scena: non serve ricominciare.
        var ora: (CGRect, CGFloat)?
        if agganciato { ora = elaboratore.cambia(r) } else if elaboratore.segui(b, r, zoom: zoomScansione) { ora = (r, zoomScansione) }
        guard let ora else {
            annulla()
            messaggio = "Qui c'è poco dettaglio per seguirti. Prova con più luce o un'altra scena."
            pulisciMessaggio(dopo: 3.5)
            return
        }
        agganciato = true
        scelta = i
        autoFatto = false
        fuocoSoggetto = nil
        if !i.manuale, let f = i.fuoco {
            // Mette a fuoco il soggetto trovato, non il centro.
            let p = giroScansione.versoAnteprima(CGRect(origin: f, size: .zero)).origin
            fuocoSoggetto = CGPoint(x: (p.x - r.minX) / r.width, y: (p.y - r.minY) / r.height)
        }
        bersaglio = ora.0
        valuta(ora.0, ora.1)
    }

    /// Riquadro disegnato a mano sull'anteprima (coordinate 0...1); viene portato al rapporto scelto.
    func miraManuale(_ r: CGRect) {
        guard let (b, z) = elaboratore.fotogrammaConZoom else { return }
        let rap = formato.rapporto / 0.75       // larghezza/altezza in coordinate normalizzate
        var w = max(r.width, r.height * rap), h = w / rap
        let k = min(1, ritaglio.width / w)
        w *= k
        h *= k
        guard w > 0.08 else { return }
        let q = CGRect(x: min(1 - w, max(0, r.midX - w / 2)), y: min(1 - h, max(0, r.midY - h / 2)), width: w, height: h)
        togliRiquadro()
        fotogrammaScansione = b
        zoomScansione = z
        zoomPrima = z
        giroScansione = livella.giro
        let i = Inquadratura(riquadro: q, taglio: .stretto, punti: 0, manuale: true)
        proposte = []
        consigli = []
        evConsigliato = nil
        disegna = false
        mira(i)
    }

    func togliRiquadro() {
        elaboratore.lascia()
        bersaglio = nil
        scelta = nil
        proposte = []
        consigli = []
        evConsigliato = nil
        centrato = false
        allineato = false
        suggerimento = ""
        allineatoDa = nil
        autoFatto = false
        fotogrammaScansione = nil
        agganciato = false
        miniature = [:]
        zoomDaFare = nil
        zoomPrima = nil
        turno += 1
    }

    func applicaEV() {
        guard let e = evConsigliato else { return }
        manuali.ev = Float(e)
        evConsigliato = nil
        consigli.removeAll { $0.hasPrefix("Scurisci") || $0.hasPrefix("Schiarisci") }
    }

    private func muovi(_ r: CGRect, _ perso: Int, _ zoom: CGFloat) {
        guard scelta != nil else { return }
        // Se il bersaglio sparisce ci si allarga un po' per ritrovarlo.
        if perso == 10, zoomGuidato, zoomReale > zoomScansione * 1.25 { self.zoom(max(zoomScansione, zoomReale / 1.8), dolce: true) }
        if perso > 34 {
            annulla()
            messaggio = "Ho perso il riquadro. Scansiona di nuovo."
            pulisciMessaggio()
            return
        }
        guard perso == 0 else { return }
        // Un filo di smorzamento toglie il tremolio senza ritardo visibile.
        if let b = bersaglio {
            let k: CGFloat = hypot(r.midX - b.midX, r.midY - b.midY) > 0.02 ? 0.85 : 0.5
            bersaglio = CGRect(x: b.minX + (r.minX - b.minX) * k, y: b.minY + (r.minY - b.minY) * k,
                               width: b.width + (r.width - b.width) * k, height: b.height + (r.height - b.height) * k)
        } else { bersaglio = r }
        valuta(r, zoom)
    }

    private var zoomGuidato: Bool { (UserDefaults.standard.object(forKey: "zoomAutomatico") as? Bool ?? true) && !(pro && !frontale) }

    /// Se manca un soffio allo zoom di un obiettivo si usa quello: la foto è più nitida.
    private func zoomGiusto(_ z: CGFloat) -> CGFloat {
        let v = min(stato.zoomMax, max(stato.zoomMin, z))
        return stato.obiettivi.map(\.zoom).first { abs(log2($0 / v)) < 0.06 } ?? v
    }

    /// Con lo zoom automatico spento lo fa chi scatta, con un tocco.
    func zoomaSulBersaglio() {
        guard let z = zoomDaFare else { return }
        zoomFinoA = Date().addingTimeInterval(Double(abs(log2(z / zoomReale))) / Double(MotoreFotocamera.velocitaZoom) + 0.3)
        zoom(z, dolce: true)
    }

    /// `ora` è lo zoom del fotogramma in cui è stato trovato il riquadro.
    private func valuta(_ r: CGRect, _ ora: CGFloat) {
        let c = ritaglio
        let v = CGVector(dx: (r.midX - c.midX) / c.width, dy: (r.midY - c.midY) / c.height)
        let s = r.width / c.width
        let d = hypot(v.dx, v.dy)
        let eraCentrato = centrato, eraAllineato = allineato
        centrato = d < (eraCentrato ? 0.065 : 0.045)
        let zoomMax = ora >= stato.zoomMax * 0.98, zoomMin = ora <= stato.zoomMin * 1.02
        allineato = centrato && ((0.93...1.07).contains(s) || (s < 0.93 && zoomMax))

        // Lo zoom si muove di nuovo solo quando la corsa è finita e i fotogrammi l'hanno raggiunta.
        let fermo = Date() > zoomFinoA && abs(log2(ora / zoomReale)) < 0.03
        let puoZoomare = zoomGuidato && ((s < 0.95 && !zoomMax) || (s > 1.06 && !zoomMin))
        if fermo {
            let z = zoomGiusto(ora / s)
            zoomDaFare = pro && !frontale || allineato || abs(log2(z / ora)) < 0.10 ? nil : z
        }

        if allineato { suggerimento = "Scatta" } else if centrato {
            if puoZoomare { suggerimento = "Fermo così" } else if zoomDaFare != nil { suggerimento = s < 1 ? "Zooma" : "Allarga" } else { suggerimento = s < 1 ? "Avvicinati" : "Allontanati" }
        } else {
            let u = livella.giro.versoDritto(v)
            suggerimento = abs(u.dx) >= abs(u.dy) ? (u.dx > 0 ? "Più a destra" : "Più a sinistra") : (u.dy > 0 ? "Più in basso" : "Più in alto")
        }

        if puoZoomare && fermo {
            // Si ingrandisce subito fin dove il riquadro resta tutto visibile, poi il resto man mano che lo centri.
            let mezzo = max(abs(r.midX - 0.5) + r.width / 2, abs(r.midY - 0.5) + r.height / 2)
            let k = centrato ? 1 / s : min(1 / s, 0.47 / max(0.01, mezzo))
            if k > 1.14 || k < 0.86 || (centrato && abs(k - 1) > 0.04) {
                let meta = centrato ? zoomGiusto(ora * k) : min(stato.zoomMax, max(stato.zoomMin, ora * k))
                zoomFinoA = Date().addingTimeInterval(Double(abs(log2(meta / ora))) / Double(MotoreFotocamera.velocitaZoom) + 0.3)
                zoom(meta, dolce: true)
            }
        }

        if allineato {
            if !eraAllineato {
                allineatoDa = Date()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                if let f = fuocoSoggetto, !fuocoBloccato, manuali.fuoco == nil {
                    motore.mettiAFuoco(versoSensore(CGPoint(x: r.minX + f.x * r.width, y: r.minY + f.y * r.height)), esposizione: false)
                }
            }
            if UserDefaults.standard.bool(forKey: "scattoAutomatico"), !autoFatto, let da = allineatoDa, Date().timeIntervalSince(da) > 0.45 {
                autoFatto = true
                scatta()
            }
        } else {
            allineatoDa = nil
            if centrato && !eraCentrato { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        }
    }

    // MARK: Pose

    private func aggiornaGuida() {
        elaboratore.guida(guida?.posa, specchio: guida?.specchio ?? false, exif: livella.giro.exif)
        if guida == nil { somiglianza = nil }
    }

    private func confrontata(_ v: Double?) {
        guard guida != nil else { return }
        guard let v else { somiglianza = nil; return }
        let prima = somiglianza ?? v
        let nuovo = prima + (v - prima) * 0.5
        if nuovo >= 0.82 && prima < 0.82 { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        somiglianza = nuovo
    }

    // MARK: Raffica

    /// Il dito scende sul pulsante: se resta giù parte la raffica.
    func premi() {
        guard !dito.acceso, permesso == .dato else { return }
        dito.acceso = true
        guard autoscatto == 0, conto == nil, !lunga, !staScattando, !valutando, raffica == nil else { return }
        attesa = Task {
            try? await Task.sleep(for: .milliseconds(380))
            if !Task.isCancelled, dito.acceso { avviaRaffica() }
        }
    }

    func rilascia(annulla: Bool = false) {
        guard dito.acceso else { return }
        dito.acceso = false
        attesa?.cancel()
        if contoRaffica == nil && !annulla { scatta() }
    }

    private func avviaRaffica() {
        contoRaffica = 0
        staScattando = true
        let dito = self.dito, massimo = Self.massimoRaffica
        var scatti: [ScattoRaffica] = []
        let arriva: @MainActor (Data?) -> Void = { d in
            if let d { scatti.append(ScattoRaffica(dati: d)) } else { self.chiudiRaffica(scatti) }
        }
        let fatto: @MainActor () -> Void = {
            guard let c = self.contoRaffica else { return }
            self.contoRaffica = c + 1
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7)
        }
        #if targetEnvironment(simulator)
        Task {
            for i in 0..<massimo where dito.acceso {
                finta.sposta(CGVector(dx: i % 2 == 0 ? 0.02 : -0.02, dy: 0))
                if let d = finta.foto() { fatto(); arriva(d) }
                try? await Task.sleep(for: .milliseconds(200))
            }
            arriva(nil)
        }
        #else
        motore.raffica(specchia: UserDefaults.standard.bool(forKey: "selfieSpecchiato"), massimo: massimo, continua: { dito.acceso },
                       scattata: { Task { @MainActor in fatto() } }, pronta: { d in Task { @MainActor in arriva(d) } })
        #endif
    }

    private func chiudiRaffica(_ scatti: [ScattoRaffica]) {
        contoRaffica = nil
        staScattando = false
        guard let primo = scatti.first else {
            messaggio = "Raffica non riuscita. Riprova."
            pulisciMessaggio()
            return
        }
        if scatti.count == 1 {
            suFoto?(FotoScattata(elaborata: primo.dati, grezza: nil), formato)
            return
        }
        valutando = true
        Task {
            let voti = await Task.detached(priority: .userInitiated) {
                scatti.map { s in autoreleasepool { Anteprime.piccola(s.dati, lato: 1100).map(Giudice.valuta) ?? Giudice.Voto() } }
            }.value
            let g = Giudice.scegli(voti)
            valutando = false
            raffica = Raffica(scatti: scatti, migliore: scatti[g.indice].id, motivo: g.motivo)
        }
    }

    /// Salva gli scatti scelti, dal più vecchio al più nuovo.
    func tieni(_ ids: Set<UUID>) {
        guard let r = raffica else { return }
        raffica = nil
        for s in r.scatti where ids.contains(s.id) { suFoto?(FotoScattata(elaborata: s.dati, grezza: nil), formato) }
    }

    // MARK: Scatto

    func scatta() {
        if avanzamentoPosa != nil {     // un secondo tocco la chiude prima, tenendo quello che c'è
            fermaPosa.acceso = true
            return
        }
        guard permesso == .dato, !staScattando else { return }
        if conto != nil {       // secondo tocco: annulla l'autoscatto
            compito?.cancel()
            conto = nil
            return
        }
        guard autoscatto > 0 else { scattaOra(); return }
        conto = autoscatto
        compito = Task {
            for s in stride(from: autoscatto, to: 0, by: -1) {
                conto = s
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            conto = nil
            scattaOra()
        }
    }

    /// Somma i fotogrammi per `durataPosa` secondi. Il telefono si tiene in mano: ci pensa l'allineamento.
    private func avviaPosa() {
        staScattando = true
        avanzamentoPosa = 0
        fermaPosa.acceso = false
        togliRiquadro()
        let formato = self.formato, tipo = tipoPosa, durata = Double(durataPosa), exif = livella.giro.exif, ferma = fermaPosa
        let finita: @MainActor (Data?, String?) -> Void = { d, avviso in
            self.elaboratore.lungaPosa(nil)
            self.motore.tieniFermo(false)
            self.staScattando = false
            self.avanzamentoPosa = nil
            if let d {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                self.suFoto?(FotoScattata(elaborata: d, grezza: nil), formato)
            }
            if let avviso { self.messaggio = avviso; self.pulisciMessaggio(dopo: 3.5) }
        }
        motore.tieniFermo(true)
        // Tutto quello che segue gira sulla coda dei fotogrammi, uno alla volta.
        var posa: LungaPosa?, inizio = Date(), chiusa = false
        elaboratore.lungaPosa { b in
            guard !chiusa else { return nil }
            guard let p = posa else {
                posa = LungaPosa(b, tipo: tipo)
                inizio = Date()
                if posa == nil {
                    chiusa = true
                    Task { @MainActor in finita(nil, "Lunga esposizione non riuscita. Riprova.") }
                }
                return nil
            }
            let esito = p.aggiungi(b), passati = Date().timeIntervalSince(inizio)
            if passati >= durata || ferma.acceso || esito == .troppoLontano {
                chiusa = true
                // Troppo pochi fotogrammi non sono una lunga esposizione.
                let buona = p.quanti >= 6
                let d = buona ? p.foto(exif, durata: min(durata, passati)) : nil
                let avviso: String? = !buona ? "Ti sei mosso troppo. Tieni il telefono più fermo e riprova."
                    : (esito == .troppoLontano ? "Ti sei spostato: ho tenuto i primi \(Compositore.numero(passati)) secondi." : nil)
                Task { @MainActor in finita(d, avviso) }
                return p.perMirino()
            }
            Task { @MainActor in if self.avanzamentoPosa != nil { self.avanzamentoPosa = min(1, passati / durata) } }
            return p.quanti % 3 == 0 ? p.perMirino() : nil
        }
    }

    private func scattaOra() {
        if lunga { avviaPosa(); return }
        staScattando = true
        let formato = self.formato
        let finito: @Sendable (FotoScattata) -> Void = { f in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.staScattando = false
                if f.elaborata == nil && f.grezza == nil {
                    self.messaggio = "Scatto non riuscito. Riprova."
                    self.pulisciMessaggio()
                } else {
                    self.suFoto?(f, formato)
                }
            }
        }
        let inizio: @Sendable () -> Void = { Task { @MainActor [weak self] in self?.accendiLampo() } }
        #if targetEnvironment(simulator)
        inizio()
        finito(FotoScattata(elaborata: finta.foto(), grezza: nil))
        #else
        motore.scatta(flash: flash, specchia: UserDefaults.standard.bool(forKey: "selfieSpecchiato"), inizio: inizio, fine: finito)
        #endif
    }

    private func accendiLampo() {
        lampo = true
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            withAnimation(.easeOut(duration: 0.18)) { lampo = false }
        }
    }
}
