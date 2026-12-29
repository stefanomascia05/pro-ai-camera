import SwiftUI
import CoreImage
import ImageIO
import Photos
import UniformTypeIdentifiers

struct Foto: Identifiable, Codable, Hashable {
    var id = UUID()
    var creata = Date()
    var file = ""
    var raw = false
    var elaborata: String?          // versione già sviluppata che accompagna un RAW
    var dati = DatiScatto()
    var ricetta = Ricetta()
    var versione = 0                // cresce a ogni modifica, per rinfrescare le miniature
    var preferita = false
    var album: [UUID] = []
}

struct Album: Identifiable, Codable, Hashable {
    var id = UUID()
    var nome = ""
    var creato = Date()
}

/// Le foto vivono nella cartella Documenti dell'app: una cartella per scatto, con originale intatto e ricetta a parte.
@MainActor @Observable
final class Archivio {
    private(set) var foto: [Foto] = []
    private(set) var inArrivo = 0
    @ObservationIgnored private let miniature = NSCache<NSString, UIImage>()

    nonisolated static let radice: URL = {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Foto", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    nonisolated static func cartella(_ id: UUID) -> URL { radice.appendingPathComponent(id.uuidString, isDirectory: true) }
    nonisolated static func originale(_ f: Foto) -> URL { cartella(f.id).appendingPathComponent(f.file) }
    nonisolated static func miniatura(_ id: UUID) -> URL { cartella(id).appendingPathComponent("miniatura.jpg") }

    init() {
        leggi()
        if let d = try? Data(contentsOf: Self.fileAlbum), let a = try? JSONSerialization.jsonObject(with: d) as? [Any] {
            album = a.compactMap { v in (try? JSONSerialization.data(withJSONObject: v)).flatMap { JSONTollerante.leggi(Album.self, da: $0, base: Album()) } }
        }
    }

    // MARK: Album e preferite

    private(set) var album: [Album] = []
    private nonisolated static let fileAlbum = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("album.json")
    private func salvaAlbum() { if let d = try? JSONEncoder().encode(album) { try? d.write(to: Self.fileAlbum, options: .atomic) } }

    /// Cambia solo le informazioni, non l'immagine: la miniatura resta com'è.
    private func annota(_ ids: Set<UUID>, _ m: (inout Foto) -> Void) {
        for i in foto.indices where ids.contains(foto[i].id) {
            m(&foto[i])
            Self.scrivi(foto[i])
        }
    }
    func preferita(_ ids: Set<UUID>, _ si: Bool) { annota(ids) { $0.preferita = si } }
    func metti(_ ids: Set<UUID>, in a: UUID) { annota(ids) { if !$0.album.contains(a) { $0.album.append(a) } } }
    func togli(_ ids: Set<UUID>, da a: UUID) { annota(ids) { $0.album.removeAll { $0 == a } } }

    @discardableResult
    func creaAlbum(_ nome: String) -> Album {
        let n = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = Album(nome: n.isEmpty ? "Nuovo album" : n)
        album.append(a)
        salvaAlbum()
        return a
    }
    func rinomina(_ id: UUID, _ nome: String) {
        let n = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, let i = album.firstIndex(where: { $0.id == id }) else { return }
        album[i].nome = n
        salvaAlbum()
    }
    /// Le foto restano: sparisce solo il raccoglitore.
    func eliminaAlbum(_ id: UUID) {
        togli(Set(foto.filter { $0.album.contains(id) }.map(\.id)), da: id)
        album.removeAll { $0.id == id }
        salvaAlbum()
    }

    private func leggi() {
        let voci = (try? FileManager.default.contentsOfDirectory(at: Self.radice, includingPropertiesForKeys: nil)) ?? []
        foto = voci.compactMap { u in
            guard let d = try? Data(contentsOf: u.appendingPathComponent("foto.json")) else { return nil }
            return JSONTollerante.leggi(Foto.self, da: d, base: Foto())
        }.sorted { $0.creata > $1.creata }
    }

    private nonisolated static func scrivi(_ f: Foto) {
        if let d = try? JSONEncoder().encode(f) { try? d.write(to: cartella(f.id).appendingPathComponent("foto.json"), options: .atomic) }
    }

    /// Aggiunge uno scatto o un'importazione. Restituisce la foto già pronta con la sua miniatura.
    @discardableResult
    func aggiungi(_ principale: Data, estensione: String, raw: Bool, elaborata: Data? = nil, ricetta: Ricetta = Ricetta()) async -> Foto? {
        inArrivo += 1
        defer { inArrivo -= 1 }
        let f = await Task.detached(priority: .userInitiated) { () -> Foto? in
            var f = Foto()
            f.raw = raw
            f.file = "originale." + estensione
            f.ricetta = ricetta
            f.dati = LettoreDati.leggi(principale)
            f.creata = Date()
            do {
                try FileManager.default.createDirectory(at: Self.cartella(f.id), withIntermediateDirectories: true)
                try principale.write(to: Self.originale(f))
                if let elaborata {
                    f.elaborata = "elaborata.heic"
                    try elaborata.write(to: Self.cartella(f.id).appendingPathComponent("elaborata.heic"))
                }
            } catch {
                try? FileManager.default.removeItem(at: Self.cartella(f.id))
                return nil
            }
            Self.scrivi(f)
            Self.creaMiniatura(f)
            return f
        }.value
        if let f { foto.insert(f, at: 0) }
        return f
    }

    func aggiorna(_ f: Foto) async {
        var n = f
        n.versione += 1
        if let i = foto.firstIndex(where: { $0.id == f.id }) {
            // Mentre era aperta nell'editor la foto può essere finita tra le preferite o in un album.
            n = foto[i]
            n.ricetta = f.ricetta
            n.versione += 1
            foto[i] = n
        }
        let pronta = n
        await Task.detached(priority: .userInitiated) {
            Self.scrivi(pronta)
            Self.creaMiniatura(pronta)
        }.value
        miniature.removeObject(forKey: f.id.uuidString as NSString)
        if let i = foto.firstIndex(where: { $0.id == f.id }) { foto[i].versione += 1 }
    }

    /// Quante foto mancano mentre si applicano le stesse modifiche a tutte.
    private(set) var inLavoro: (fatte: Int, totali: Int)?

    /// Stesse modifiche su più foto: ognuna tiene il suo ritaglio.
    func applica(_ r: Ricetta, a ids: [UUID]) async {
        guard inLavoro == nil, !ids.isEmpty else { return }
        inLavoro = (0, ids.count)
        for (i, id) in ids.enumerated() {
            if var f = foto.first(where: { $0.id == id }) {
                f.ricetta = r.applicata(a: f.ricetta)
                await aggiorna(f)
            }
            inLavoro = (i + 1, ids.count)
        }
        inLavoro = nil
    }

    func elimina(_ ids: Set<UUID>) {
        for i in ids {
            try? FileManager.default.removeItem(at: Self.cartella(i))
            miniature.removeObject(forKey: i.uuidString as NSString)
        }
        foto.removeAll { ids.contains($0.id) }
    }

    func miniatura(_ f: Foto) async -> UIImage? {
        let k = f.id.uuidString as NSString
        if let i = miniature.object(forKey: k) { return i }
        let u = Self.miniatura(f.id)
        let img = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            // Se manca (per esempio dopo un salvataggio interrotto) si ricrea.
            if !FileManager.default.fileExists(atPath: u.path) { Self.creaMiniatura(f) }
            return UIImage(contentsOfFile: u.path)?.preparingForDisplay()
        }.value
        if let img { miniature.setObject(img, forKey: k) }
        return img
    }

    private nonisolated static func creaMiniatura(_ f: Foto) {
        guard let s = Sorgente.apri(f, latoMax: 900) else { return }
        var o = Pellicola.Opzioni()
        o.tetto = s.tetto
        if f.ricetta.zone.attive { o.maschera = Separatore.maschera(f, s) }
        let img = Pellicola.condivisa.rendi(s.immagine, f.ricetta, dati: f.dati, o)
        let k = min(1, 640 / max(img.extent.width, img.extent.height))
        let p = img.transformed(by: CGAffineTransform(scaleX: k, y: k))
        if let d = Pellicola.condivisa.contesto.jpegRepresentation(of: p, colorSpace: Pellicola.p3, options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.85]) {
            try? d.write(to: miniatura(f.id), options: .atomic)
        }
    }
}

extension Separatore {
    /// La maschera della foto: letta se c'è già, altrimenti calcolata e salvata. RAW e versione dell'iPhone hanno
    /// geometrie leggermente diverse, quindi ognuno ha la sua.
    static func maschera(_ f: Foto, _ s: SorgenteAperta) -> CIImage? {
        let u = Archivio.cartella(f.id).appendingPathComponent(s.daRaw ? "soggetto-raw.png" : "soggetto.png")
        if let m = leggi(u) { return m }
        var img = s.immagine.transformed(by: CGAffineTransform(translationX: -s.immagine.extent.minX, y: -s.immagine.extent.minY))
        let k = min(1, 2048 / max(img.extent.width, img.extent.height))
        if k < 1 { img = img.transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true) }
        var o = Pellicola.Opzioni()
        o.tetto = s.tetto
        let vista = Pellicola.condivisa.rendi(img, Ricetta(), dati: f.dati, o)
        guard let cg = Pellicola.condivisa.contesto.createCGImage(vista, from: vista.extent.integral, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!),
              let m = calcola(cg) else { return nil }
        scrivi(m, u)
        return valori(m)
    }
}

/// Apre l'originale (RAW o già sviluppato), alla risoluzione che serve.
enum Sorgente {
    typealias Aperta = SorgenteAperta

    static func apri(_ f: Foto, latoMax: CGFloat?) -> Aperta? {
        if f.raw && !f.ricetta.usaElaborata, let r = Negativo.apri(Archivio.originale(f), latoMax: latoMax) { return r }
        return sviluppata(f, latoMax: latoMax)
    }

    /// Versione pronta: quella dell'iPhone se accompagna un RAW, altrimenti l'originale. Come ultima risorsa l'anteprima dentro il RAW.
    static func sviluppata(_ f: Foto, latoMax: CGFloat?) -> Aperta? {
        if f.raw, let e = f.elaborata, let a = leggi(Archivio.cartella(f.id).appendingPathComponent(e), latoMax) { return a }
        return leggi(Archivio.originale(f), f.raw ? (latoMax ?? 6000) : latoMax)
    }

    private static func leggi(_ u: URL, _ latoMax: CGFloat?) -> Aperta? {
        if let latoMax {
            guard let s = CGImageSourceCreateWithURL(u as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(s, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: latoMax,
                      kCGImageSourceShouldCacheImmediately: true,
                  ] as CFDictionary) else { return nil }
            return Aperta(immagine: CIImage(cgImage: cg))
        }
        return CIImage(contentsOf: u, options: [.applyOrientationProperty: true]).map { Aperta(immagine: $0) }
    }
}

enum Anteprime {
    /// Copia ridotta e già dritta di una foto che sta ancora in memoria.
    static func piccola(_ d: Data, lato: CGFloat) -> CGImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: lato,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}

enum LettoreDati {
    /// Larghezza e altezza dell'immagine dritta.
    static func dimensioni(_ d: Data) -> CGSize? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else { return nil }
        let o = (p[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return o >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    static func leggi(_ d: Data) -> DatiScatto {
        var r = DatiScatto()
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return r }
        let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        r.dispositivo = tiff[kCGImagePropertyTIFFModel] as? String ?? ""
        r.focale = (exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.doubleValue ?? 0
        r.diaframma = (exif[kCGImagePropertyExifFNumber] as? NSNumber)?.doubleValue ?? 0
        r.tempo = (exif[kCGImagePropertyExifExposureTime] as? NSNumber)?.doubleValue ?? 0
        r.iso = ((exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first)?.doubleValue ?? 0
        if let t = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy:MM:dd HH:mm:ss"
            if let g = f.date(from: t) { r.data = g }
        }
        return r
    }

    static func proprieta(_ u: URL) -> [CFString: Any] {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return [:] }
        var r: [CFString: Any] = [:]
        if let e = p[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            var e = e
            e[kCGImagePropertyExifPixelXDimension] = nil
            e[kCGImagePropertyExifPixelYDimension] = nil
            r[kCGImagePropertyExifDictionary] = e
        }
        if let t = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            var t = t
            t[kCGImagePropertyTIFFOrientation] = nil
            t[kCGImagePropertyTIFFSoftware] = "Pro AI Camera"
            r[kCGImagePropertyTIFFDictionary] = t
        }
        if let g = p[kCGImagePropertyGPSDictionary] { r[kCGImagePropertyGPSDictionary] = g }
        return r
    }
}

enum Esportazione {
    enum Errore: LocalizedError {
        case apertura, scrittura, permesso
        var errorDescription: String? {
            switch self {
            case .apertura: return "Non riesco ad aprire l'originale."
            case .scrittura: return "Non riesco a creare il file. Controlla lo spazio libero."
            case .permesso: return "Consenti l'accesso a Foto in Impostazioni › Pro AI Camera."
            }
        }
    }

    /// Crea il file finale a piena risoluzione nella cartella temporanea.
    static func file(_ f: Foto) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            guard let s = Sorgente.apri(f, latoMax: nil) else { throw Errore.apertura }
            var o = Pellicola.Opzioni()
            o.tetto = s.tetto
            o.lato = 64
            if f.ricetta.zone.attive { o.maschera = Separatore.maschera(f, s) }
            let img = Pellicola.condivisa.rendi(s.immagine, f.ricetta, dati: f.dati, o)
            let jpeg = UserDefaults.standard.bool(forKey: "esportaJPEG")
            let formato = DateFormatter()
            formato.dateFormat = "yyyyMMdd-HHmmss"
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("ProAI-\(formato.string(from: f.dati.data)).\(jpeg ? "jpg" : "heic")")
            try? FileManager.default.removeItem(at: u)
            guard let cg = Pellicola.condivisa.contesto.createCGImage(img, from: img.extent.integral, format: .RGBA8, colorSpace: Pellicola.p3),
                  let d = CGImageDestinationCreateWithURL(u as CFURL, (jpeg ? UTType.jpeg : UTType.heic).identifier as CFString, 1, nil) else { throw Errore.scrittura }
            var p = LettoreDati.proprieta(Archivio.originale(f))
            p[kCGImageDestinationLossyCompressionQuality] = jpeg ? 0.95 : 0.92
            CGImageDestinationAddImage(d, cg, p as CFDictionary)
            guard CGImageDestinationFinalize(d) else { throw Errore.scrittura }
            return u
        }.value
    }

    static func inFoto(_ f: Foto) async throws {
        let stato = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard stato == .authorized || stato == .limited else { throw Errore.permesso }
        let u = try await file(f)
        try await PHPhotoLibrary.shared().performChanges {
            let r = PHAssetCreationRequest.forAsset()
            r.addResource(with: .photo, fileURL: u, options: nil)
            r.creationDate = f.dati.data
        }
        try? FileManager.default.removeItem(at: u)
    }
}

/// Look creati dall'utente.
struct MioLook: Codable, Identifiable, Hashable {
    var id = UUID()
    var nome = ""
    var ricetta = Ricetta()
}

@MainActor @Observable
final class MieiLook {
    private(set) var tutti: [MioLook] = []
    @ObservationIgnored private let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("look.json")

    init() {
        if let d = try? Data(contentsOf: file), let a = try? JSONSerialization.jsonObject(with: d) as? [Any] {
            tutti = a.compactMap { v in
                (try? JSONSerialization.data(withJSONObject: v)).flatMap { JSONTollerante.leggi(MioLook.self, da: $0, base: MioLook()) }
            }
        }
    }
    func aggiungi(_ nome: String, _ r: Ricetta) {
        var pulita = r
        pulita.geometria = Geometria()
        pulita.zone = Zone()
        pulita.usaElaborata = false
        tutti.append(MioLook(nome: nome, ricetta: pulita))
        salva()
    }
    func elimina(_ id: UUID) {
        tutti.removeAll { $0.id == id }
        salva()
    }
    private func salva() { if let d = try? JSONEncoder().encode(tutti) { try? d.write(to: file, options: .atomic) } }
}
