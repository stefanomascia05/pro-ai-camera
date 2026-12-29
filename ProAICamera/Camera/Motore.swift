import Foundation
@preconcurrency import AVFoundation
import CoreMedia

struct Obiettivo: Identifiable, Hashable {
    var id: String { etichetta }
    var etichetta: String           // ".5", "1", "2", "5"
    var zoom: CGFloat               // fattore mostrato all'utente
    var tipo: AVCaptureDevice.DeviceType
}

enum FormatoRAW { case nessuno, bayer, proraw }

struct StatoFotocamera {
    var pronta = false
    var obiettivi: [Obiettivo] = []
    var zoomMin: CGFloat = 1
    var zoomMax: CGFloat = 1
    var raw: FormatoRAW = .nessuno
    var haFlash = false
    var isoMin: Float = 25, isoMax: Float = 3200
    var tempoMin: Double = 1 / 8000, tempoMax: Double = 1
    var manuale = false
    var haMacro = false
    var errore: String?
}

struct LetturaEsposizione: Equatable {
    var iso: Float = 100
    var tempo: Double = 1 / 60
    var kelvin: Float = 5500
    var fuoco: Float = 0.5
    var zoom: CGFloat = 1
    var macro = false           // in questo momento sta usando il grandangolo da vicino
    var cercaFuoco = false
}

struct ImpostazioniManuali: Equatable {
    var ev: Float = 0
    var iso: Float?
    var tempo: Double?
    var kelvin: Float?
    var fuoco: Float?
    var tuttoAutomatico: Bool { iso == nil && tempo == nil && kelvin == nil && fuoco == nil }
}

struct FotoScattata: Sendable {
    var elaborata: Data?
    var grezza: Data?
}

/// Tutto ciò che tocca AVFoundation. Le chiamate alla sessione avvengono sempre sulla sua coda.
final class MotoreFotocamera: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate {
    let sessione = AVCaptureSession()
    private let coda = DispatchQueue(label: "proai.sessione", qos: .userInitiated)
    let codaVideo = DispatchQueue(label: "proai.video", qos: .userInteractive)

    private let foto = AVCapturePhotoOutput()
    private let video = AVCaptureVideoDataOutput()
    private var ingresso: AVCaptureDeviceInput?
    private var dispositivo: AVCaptureDevice? { ingresso?.device }
    private let bloccoZoom = NSLock()
    private var perZoom: (AVCaptureDevice, CGFloat)?
    /// Zoom effettivo in questo istante, leggibile da qualsiasi thread.
    var zoomAttuale: CGFloat { bloccoZoom.withLock { perZoom.map { $0.0.videoZoomFactor * $0.1 } ?? 1 } }
    private var rotazione: AVCaptureDevice.RotationCoordinator?
    private var scatti: [Int64: DelegatoScatto] = [:]
    private var serie: Serie?
    private var manuali = ImpostazioniManuali()
    private var orologio: DispatchSourceTimer?
    private var moltiplicatore: CGFloat = 1
    private var rawAttivo = false
    private var altaRisoluzione = false
    private var attiva = false
    private var macroPermessa = true
    private var fuocoBloccato = false

    var suFotogramma: ((CVPixelBuffer) -> Void)?
    var suStato: ((StatoFotocamera) -> Void)?
    var suLettura: ((LetturaEsposizione) -> Void)?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: sessione, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.coda.async { if self.attiva && !self.sessione.isRunning { self.sessione.startRunning() } }
        }
        // Dopo un tocco il fuoco resta bloccato; quando la scena cambia torna automatico.
        NotificationCenter.default.addObserver(forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.coda.async { self?.fuocoContinuo() }
        }
    }

    // MARK: Accensione

    func avvia() {
        coda.async {
            self.attiva = true
            if self.ingresso != nil && !self.sessione.isRunning { self.sessione.startRunning() }
            self.avviaOrologio()
        }
    }

    func ferma() {
        coda.async {
            self.attiva = false
            self.orologio?.cancel()
            self.orologio = nil
            if self.sessione.isRunning { self.sessione.stopRunning() }
        }
    }

    // MARK: Configurazione

    /// In automatico si usa la fotocamera "virtuale" (cambia obiettivo da sola); in Pro il singolo obiettivo,
    /// l'unico che accetta tempi, ISO e fuoco manuali.
    func configura(frontale: Bool, pro: Bool, obiettivo: AVCaptureDevice.DeviceType?, raw: Bool, alta: Bool, posa: Bool = false) {
        coda.async {
            self.rawAttivo = raw
            self.altaRisoluzione = alta
            var stato = StatoFotocamera()
            guard let d = Self.scegli(frontale: frontale, pro: pro, obiettivo: obiettivo) else {
                stato.errore = "Nessuna fotocamera disponibile."
                self.manda(stato)
                return
            }
            let s = self.sessione
            s.beginConfiguration()
            if s.canSetSessionPreset(.photo) { s.sessionPreset = .photo }
            if self.dispositivo != d {
                if let vecchio = self.ingresso { s.removeInput(vecchio) }
                self.ingresso = nil
                guard let nuovo = try? AVCaptureDeviceInput(device: d), s.canAddInput(nuovo) else {
                    s.commitConfiguration()
                    stato.errore = "Non riesco ad aprire la fotocamera."
                    self.manda(stato)
                    return
                }
                s.addInput(nuovo)
                self.ingresso = nuovo
                self.rotazione = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: nil)
            }
            if !s.outputs.contains(self.foto), s.canAddOutput(self.foto) {
                s.addOutput(self.foto)
                self.foto.maxPhotoQualityPrioritization = .quality
            }
            if !s.outputs.contains(self.video), s.canAddOutput(self.video) {
                self.video.alwaysDiscardsLateVideoFrames = true
                self.video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
                self.video.setSampleBufferDelegate(self, queue: self.codaVideo)
                s.addOutput(self.video)
                self.video.automaticallyConfiguresOutputBufferDimensions = false
                self.video.deliversPreviewSizedOutputBuffers = true
            }
            // Per la lunga esposizione servono i fotogrammi interi, non quelli grandi quanto lo schermo.
            if self.video.deliversPreviewSizedOutputBuffers == posa { self.video.deliversPreviewSizedOutputBuffers = !posa }
            if let c = self.video.connection(with: .video) {
                if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
                if c.isVideoMirroringSupported {
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = frontale
                }
            }
            s.commitConfiguration()

            // Dimensioni e ProRAW dipendono dal formato attivo, che è definitivo solo dopo la conferma qui sopra.
            s.beginConfiguration()
            self.foto.isAppleProRAWEnabled = raw && self.foto.isAppleProRAWSupported
            if let max = d.activeFormat.supportedMaxPhotoDimensions.max(by: { $0.width < $1.width }),
               let min = d.activeFormat.supportedMaxPhotoDimensions.min(by: { $0.width < $1.width }) {
                self.foto.maxPhotoDimensions = alta ? max : min
            }
            // Scatti ravvicinati senza aspettare che il precedente sia pronto (dove il telefono lo permette).
            if self.foto.isResponsiveCaptureSupported { self.foto.isResponsiveCaptureEnabled = !self.foto.isAppleProRAWEnabled }
            s.commitConfiguration()

            self.moltiplicatore = d.displayVideoZoomFactorMultiplier
            self.bloccoZoom.withLock { self.perZoom = (d, self.moltiplicatore) }
            if self.attiva && !s.isRunning { s.startRunning() }

            stato.pronta = true
            stato.obiettivi = Self.obiettivi(frontale: frontale, pro: pro)
            stato.zoomMin = d.minAvailableVideoZoomFactor * self.moltiplicatore
            stato.zoomMax = min(d.maxAvailableVideoZoomFactor * self.moltiplicatore, pro ? 15 : 15)
            stato.raw = self.formatoRAW().tipo
            stato.haFlash = d.hasFlash
            stato.isoMin = d.activeFormat.minISO
            stato.isoMax = d.activeFormat.maxISO
            stato.tempoMin = d.activeFormat.minExposureDuration.seconds
            stato.tempoMax = d.activeFormat.maxExposureDuration.seconds
            stato.manuale = d.isExposureModeSupported(.custom)
            if !pro && !frontale { self.zoomSubito(1) }
            stato.haMacro = !pro && !frontale && d.supportedFallbackPrimaryConstituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
            self.applicaMacro()
            self.fuocoBloccato = false
            self.applicaManuali(prima: nil)
            self.fuocoContinuo()
            self.manda(stato)
        }
    }

    private func manda(_ s: StatoFotocamera) { DispatchQueue.main.async { self.suStato?(s) } }

    private static func scegli(frontale: Bool, pro: Bool, obiettivo: AVCaptureDevice.DeviceType?) -> AVCaptureDevice? {
        if frontale { return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) }
        if pro {
            return obiettivo.flatMap { AVCaptureDevice.default($0, for: .video, position: .back) }
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
        for t in [AVCaptureDevice.DeviceType.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera] {
            if let d = AVCaptureDevice.default(t, for: .video, position: .back) { return d }
        }
        return nil
    }

    private static func obiettivi(frontale: Bool, pro: Bool) -> [Obiettivo] {
        if frontale { return [Obiettivo(etichetta: "1", zoom: 1, tipo: .builtInWideAngleCamera)] }
        var r: [Obiettivo] = []
        if AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) != nil {
            r.append(Obiettivo(etichetta: ",5", zoom: 0.5, tipo: .builtInUltraWideCamera))
        }
        r.append(Obiettivo(etichetta: "1", zoom: 1, tipo: .builtInWideAngleCamera))
        // Lo zoom del teleobiettivo si ricava dai punti di passaggio della fotocamera virtuale.
        var tele: CGFloat?
        for t in [AVCaptureDevice.DeviceType.builtInTripleCamera, .builtInDualCamera] {
            if let d = AVCaptureDevice.default(t, for: .video, position: .back), let u = d.virtualDeviceSwitchOverVideoZoomFactors.last {
                tele = CGFloat(truncating: u) * d.displayVideoZoomFactorMultiplier
                break
            }
        }
        if !pro && (tele ?? 9) > 2.4 { r.append(Obiettivo(etichetta: "2", zoom: 2, tipo: .builtInWideAngleCamera)) }
        if let tele {
            let testo = tele.rounded() == tele ? "\(Int(tele))" : String(format: "%.1f", tele).replacingOccurrences(of: ".", with: ",")
            r.append(Obiettivo(etichetta: testo, zoom: tele, tipo: .builtInTelephotoCamera))
        }
        return r
    }

    // MARK: Zoom, fuoco, esposizione

    private func limita(_ z: CGFloat, _ d: AVCaptureDevice) -> CGFloat {
        min(d.maxAvailableVideoZoomFactor, max(d.minAvailableVideoZoomFactor, z / moltiplicatore))
    }

    private func zoomSubito(_ mostrato: CGFloat) {
        guard let d = dispositivo, (try? d.lockForConfiguration()) != nil else { return }
        d.cancelVideoZoomRamp()
        d.videoZoomFactor = limita(mostrato, d)
        d.unlockForConfiguration()
    }

    static let velocitaZoom: Float = 2.2        // raddoppi al secondo

    func zoom(_ mostrato: CGFloat, dolce: Bool) {
        coda.async {
            guard let d = self.dispositivo, (try? d.lockForConfiguration()) != nil else { return }
            let f = self.limita(mostrato, d)
            if dolce { d.ramp(toVideoZoomFactor: f, withRate: Self.velocitaZoom) } else {
                if d.isRampingVideoZoom { d.cancelVideoZoomRamp() }
                d.videoZoomFactor = f
            }
            d.unlockForConfiguration()
        }
    }

    /// Con la macro spenta la fotocamera non passa da sola al grandangolo quando ti avvicini.
    func macro(_ si: Bool) {
        coda.async {
            self.macroPermessa = si
            self.applicaMacro()
        }
    }

    private func applicaMacro() {
        guard let d = dispositivo, d.isVirtualDevice, (try? d.lockForConfiguration()) != nil else { return }
        let tutte = d.supportedFallbackPrimaryConstituentDevices
        d.fallbackPrimaryConstituentDevices = macroPermessa ? tutte : tutte.filter { $0.deviceType != .builtInUltraWideCamera }
        d.unlockForConfiguration()
    }

    /// `punto` è nelle coordinate del dispositivo (0...1). Mette a fuoco una volta e resta lì finché la scena non cambia,
    /// oppure finché non lo sblocchi se `blocca` è vero.
    func mettiAFuoco(_ punto: CGPoint, blocca: Bool = false, esposizione: Bool = true) {
        coda.async {
            guard let d = self.dispositivo, (try? d.lockForConfiguration()) != nil else { return }
            defer { d.unlockForConfiguration() }
            self.fuocoBloccato = blocca
            if self.manuali.fuoco == nil {
                if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = punto }
                if d.isFocusModeSupported(.autoFocus) { d.focusMode = .autoFocus }
            }
            if esposizione, self.manuali.iso == nil, self.manuali.tempo == nil {
                if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = punto }
                let modo: AVCaptureDevice.ExposureMode = blocca ? .autoExpose : .continuousAutoExposure
                if d.isExposureModeSupported(modo) { d.exposureMode = modo }
            }
            d.isSubjectAreaChangeMonitoringEnabled = !blocca
        }
    }

    /// Durante la lunga esposizione luce, colore e fuoco non devono cambiare.
    func tieniFermo(_ si: Bool) {
        coda.async {
            guard let d = self.dispositivo, (try? d.lockForConfiguration()) != nil else { return }
            if si {
                if d.isExposureModeSupported(.locked) { d.exposureMode = .locked }
                if d.isWhiteBalanceModeSupported(.locked) { d.whiteBalanceMode = .locked }
                if d.isFocusModeSupported(.locked) { d.focusMode = .locked }
            } else if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                d.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            d.unlockForConfiguration()
            if !si { self.fuocoContinuo() }
        }
    }

    func sblocca() {
        coda.async {
            self.fuocoBloccato = false
            self.fuocoContinuo()
        }
    }

    /// Fuoco ed esposizione tornano a seguire la scena.
    private func fuocoContinuo() {
        guard !fuocoBloccato, let d = dispositivo, (try? d.lockForConfiguration()) != nil else { return }
        defer { d.unlockForConfiguration() }
        let centro = CGPoint(x: 0.5, y: 0.5)
        if manuali.fuoco == nil, d.isFocusModeSupported(.continuousAutoFocus) {
            if d.isAutoFocusRangeRestrictionSupported { d.autoFocusRangeRestriction = .none }
            if d.isSmoothAutoFocusSupported { d.isSmoothAutoFocusEnabled = false }
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = centro }
            d.focusMode = .continuousAutoFocus
        }
        if manuali.iso == nil, manuali.tempo == nil, d.isExposureModeSupported(.continuousAutoExposure) {
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = centro }
            d.exposureMode = .continuousAutoExposure
        }
        d.isSubjectAreaChangeMonitoringEnabled = false
    }

    func imposta(_ m: ImpostazioniManuali) {
        coda.async {
            let prima = self.manuali
            self.manuali = m
            self.applicaManuali(prima: prima)
        }
    }

    /// Tocca solo ciò che è cambiato: girare l'ISO non deve far ripartire il fuoco.
    private func applicaManuali(prima: ImpostazioniManuali?) {
        guard let d = dispositivo, (try? d.lockForConfiguration()) != nil else { return }
        defer { d.unlockForConfiguration() }
        let m = manuali
        if prima?.ev != m.ev {
            d.setExposureTargetBias(min(d.maxExposureTargetBias, max(d.minExposureTargetBias, m.ev)), completionHandler: nil)
        }
        if prima == nil || prima?.iso != m.iso || prima?.tempo != m.tempo {
            if (m.iso != nil || m.tempo != nil) && d.isExposureModeSupported(.custom) {
                d.setExposureModeCustom(duration: durata(m.tempo ?? d.exposureDuration.seconds, d), iso: iso(m.iso ?? d.iso, d), completionHandler: nil)
            } else if d.isExposureModeSupported(.continuousAutoExposure) {
                d.exposureMode = .continuousAutoExposure
            }
        }
        if prima == nil || prima?.kelvin != m.kelvin {
            if let k = m.kelvin, d.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
                var g = d.deviceWhiteBalanceGains(for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: k, tint: 0))
                let max = d.maxWhiteBalanceGain
                g.redGain = Swift.min(max, Swift.max(1, g.redGain))
                g.greenGain = Swift.min(max, Swift.max(1, g.greenGain))
                g.blueGain = Swift.min(max, Swift.max(1, g.blueGain))
                d.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
            } else if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                d.whiteBalanceMode = .continuousAutoWhiteBalance
            }
        }
        if prima?.fuoco != m.fuoco {
            if let f = m.fuoco, d.isLockingFocusWithCustomLensPositionSupported {
                d.setFocusModeLocked(lensPosition: min(1, max(0, f)), completionHandler: nil)
            } else if d.isFocusModeSupported(.continuousAutoFocus) {
                d.focusMode = .continuousAutoFocus
            }
        }
    }

    private func durata(_ s: Double, _ d: AVCaptureDevice) -> CMTime {
        let a = d.activeFormat.minExposureDuration, b = d.activeFormat.maxExposureDuration
        let t = CMTime(seconds: s, preferredTimescale: 1_000_000_000)
        return CMTimeMaximum(a, CMTimeMinimum(b, t))
    }
    private func iso(_ v: Float, _ d: AVCaptureDevice) -> Float { min(d.activeFormat.maxISO, max(d.activeFormat.minISO, v)) }

    /// Quattro volte al secondo: legge i valori e, se è bloccato solo il tempo o solo l'ISO, regola l'altro.
    private func avviaOrologio() {
        guard orologio == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: coda)
        t.schedule(deadline: .now() + 0.25, repeating: 0.25)
        t.setEventHandler { [weak self] in
            guard let self, let d = self.dispositivo else { return }
            let m = self.manuali
            if d.exposureMode == .custom, (m.iso == nil) != (m.tempo == nil), !d.isAdjustingExposure {
                let scarto = d.exposureTargetOffset
                if abs(scarto) > 0.12, scarto.isFinite, (try? d.lockForConfiguration()) != nil {
                    let k = powf(2, -scarto * 0.7)
                    let nuovoISO = m.iso ?? d.iso * k
                    let nuovoTempo = m.tempo ?? d.exposureDuration.seconds * Double(k)
                    d.setExposureModeCustom(duration: self.durata(nuovoTempo, d), iso: self.iso(nuovoISO, d), completionHandler: nil)
                    d.unlockForConfiguration()
                }
            }
            var l = LetturaEsposizione()
            l.iso = d.iso
            l.tempo = d.exposureDuration.seconds
            l.fuoco = d.lensPosition
            l.zoom = d.videoZoomFactor * self.moltiplicatore
            l.macro = d.isVirtualDevice && l.zoom > 0.98 && d.activePrimaryConstituent?.deviceType == .builtInUltraWideCamera
            l.cercaFuoco = d.isAdjustingFocus
            let g = d.deviceWhiteBalanceGains
            let mx = d.maxWhiteBalanceGain
            if g.redGain >= 1, g.greenGain >= 1, g.blueGain >= 1, g.redGain <= mx, g.greenGain <= mx, g.blueGain <= mx {
                l.kelvin = d.temperatureAndTintValues(for: g).temperature
            }
            DispatchQueue.main.async { self.suLettura?(l) }
        }
        t.resume()
        orologio = t
    }

    // MARK: Scatto

    private func formatoRAW() -> (tipo: FormatoRAW, valore: OSType?) {
        let f = foto.availableRawPhotoPixelFormatTypes
        if foto.isAppleProRAWSupported && !foto.isAppleProRAWEnabled { return (.proraw, nil) }
        if foto.isAppleProRAWEnabled, let p = f.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }) { return (.proraw, p) }
        if let b = f.first(where: { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }) { return (.bayer, b) }
        return (.nessuno, nil)
    }

    private func orienta(_ c: AVCaptureConnection, _ d: AVCaptureDevice, _ specchia: Bool) {
        if let r = rotazione {
            let a = r.videoRotationAngleForHorizonLevelCapture
            if c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
        }
        if c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = specchia && d.position == .front
        }
    }

    /// Una raffica in corso: quanti scatti sono partiti, quanti devono ancora arrivare.
    private struct Serie {
        var partiti = 0, attesi = 0
        var occupata = false            // la fotocamera sta esponendo
        let massimo: Int
        let continua: @Sendable () -> Bool
        let scattata: @Sendable () -> Void
        let pronta: @Sendable (Data?) -> Void
    }

    /// Scatta di seguito finché `continua` è vero. `pronta(nil)` arriva una volta sola, quando non c'è più niente da aspettare.
    func raffica(specchia: Bool, massimo: Int, continua: @escaping @Sendable () -> Bool,
                 scattata: @escaping @Sendable () -> Void, pronta: @escaping @Sendable (Data?) -> Void) {
        coda.async {
            guard self.serie == nil, self.sessione.isRunning, let d = self.dispositivo, let c = self.foto.connection(with: .video), c.isEnabled, c.isActive else {
                pronta(nil)
                return
            }
            self.orienta(c, d, specchia)
            self.serie = Serie(massimo: massimo, continua: continua, scattata: scattata, pronta: pronta)
            self.prossimo()
        }
    }

    private func prossimo() {
        guard let s = serie else { return }
        guard s.partiti < s.massimo, s.partiti == 0 || s.continua(), sessione.isRunning, attiva else {
            if s.attesi == 0 {
                serie = nil
                s.pronta(nil)
            }
            return
        }
        // Mai più di tre foto in lavorazione: di più riempirebbe la memoria.
        guard !s.occupata, s.attesi < 3 else { return }
        serie?.occupata = true
        serie?.partiti += 1
        serie?.attesi += 1
        let p = AVCapturePhotoSettings(format: [AVVideoCodecKey: foto.availablePhotoCodecTypes.contains(.hevc) ? AVVideoCodecType.hevc : AVVideoCodecType.jpeg])
        p.photoQualityPrioritization = .speed
        if let m = dispositivo?.activeFormat.supportedMaxPhotoDimensions.min(by: { $0.width < $1.width }) { p.maxPhotoDimensions = m }
        if foto.isShutterSoundSuppressionSupported { p.isShutterSoundSuppressionEnabled = true }
        let id = p.uniqueID
        let del = DelegatoScatto(inizio: {}, catturata: { [weak self] in
            s.scattata()
            self?.coda.async { self?.serie?.occupata = false; self?.prossimo() }
        }) { [weak self] f in
            if let e = f.elaborata { s.pronta(e) }
            self?.coda.async {
                self?.scatti[id] = nil
                self?.serie?.occupata = false
                self?.serie?.attesi -= 1
                self?.prossimo()
            }
        }
        scatti[id] = del
        foto.capturePhoto(with: p, delegate: del)
    }

    func scatta(flash: AVCaptureDevice.FlashMode, specchia: Bool, inizio: @escaping @Sendable () -> Void, fine: @escaping @Sendable (FotoScattata) -> Void) {
        coda.async {
            guard self.sessione.isRunning, let d = self.dispositivo, let c = self.foto.connection(with: .video), c.isEnabled, c.isActive else {
                fine(FotoScattata())
                return
            }
            self.orienta(c, d, specchia)
            let hevc = self.foto.availablePhotoCodecTypes.contains(.hevc)
            let formato = [AVVideoCodecKey: hevc ? AVVideoCodecType.hevc : AVVideoCodecType.jpeg]
            var s = AVCapturePhotoSettings(format: formato)
            var bayer = false
            if self.rawAttivo {
                let r = self.formatoRAW()
                if let v = r.valore {
                    bayer = r.tipo == .bayer
                    if bayer && d.videoZoomFactor != 1 {
                        // Il RAW "Bayer" non ammette zoom digitale.
                        self.zoomSubito(self.moltiplicatore)
                    }
                    s = AVCapturePhotoSettings(rawPixelFormatType: v, processedFormat: formato)
                }
            }
            if bayer {
                s.photoQualityPrioritization = .speed
            } else {
                s.maxPhotoDimensions = self.foto.maxPhotoDimensions
                s.photoQualityPrioritization = .quality
            }
            if d.hasFlash, d.isFlashAvailable, self.foto.supportedFlashModes.contains(flash) { s.flashMode = flash }
            let id = s.uniqueID
            let del = DelegatoScatto(inizio: inizio) { [weak self] f in
                fine(f)
                self?.coda.async { self?.scatti[id] = nil }
            }
            self.scatti[id] = del
            self.foto.capturePhoto(with: s, delegate: del)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput b: CMSampleBuffer, from connection: AVCaptureConnection) {
        if let p = CMSampleBufferGetImageBuffer(b) { suFotogramma?(p) }
    }
}

private final class DelegatoScatto: NSObject, AVCapturePhotoCaptureDelegate {
    private let inizio: @Sendable () -> Void
    private let catturata: @Sendable () -> Void
    private let fine: @Sendable (FotoScattata) -> Void
    private var f = FotoScattata()

    init(inizio: @escaping @Sendable () -> Void, catturata: @escaping @Sendable () -> Void = {}, fine: @escaping @Sendable (FotoScattata) -> Void) {
        self.inizio = inizio
        self.catturata = catturata
        self.fine = fine
    }
    func photoOutput(_ o: AVCapturePhotoOutput, willCapturePhotoFor r: AVCaptureResolvedPhotoSettings) { inizio() }
    func photoOutput(_ o: AVCapturePhotoOutput, didCapturePhotoFor r: AVCaptureResolvedPhotoSettings) { catturata() }
    func photoOutput(_ o: AVCapturePhotoOutput, didFinishProcessingPhoto p: AVCapturePhoto, error: Error?) {
        guard error == nil else { return }
        if p.isRawPhoto { f.grezza = p.fileDataRepresentation() } else { f.elaborata = p.fileDataRepresentation() }
    }
    func photoOutput(_ o: AVCapturePhotoOutput, didFinishCaptureFor r: AVCaptureResolvedPhotoSettings, error: Error?) { fine(f) }
}
