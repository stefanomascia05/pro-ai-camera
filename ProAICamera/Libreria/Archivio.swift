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

    init() { leggi() }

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
        if let i = foto.firstIndex(where: { $0.id == f.id }) { n.versione = foto[i].versione + 1; foto[i] = n }
        let pronta = n
        await Task.detached(priority: .userInitiated) {
            Self.scrivi(pronta)
            Self.creaMiniatura(pronta)
        }.value
        miniature.removeObject(forKey: f.id.uuidString as NSString)
        if let i = foto.firstIndex(where: { $0.id == f.id }) { foto[i].versione += 1 }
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
        let img = await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: u.path)?.preparingForDisplay() }.value
        if let img { miniature.setObject(img, forKey: k) }
        return img
    }

    private nonisolated static func creaMiniatura(_ f: Foto) {
        guard let s = Sorgente.apri(f, latoMax: 900) else { return }
        var o = Pellicola.Opzioni()
        o.esposizioneGiaFatta = s.esposizioneGiaFatta
        let img = Pellicola.condivisa.rendi(s.immagine, f.ricetta, dati: f.dati, o)
        let k = min(1, 640 / max(img.extent.width, img.extent.height))
        let p = img.transformed(by: CGAffineTransform(scaleX: k, y: k))
        if let d = Pellicola.condivisa.contesto.jpegRepresentation(of: p, colorSpace: Pellicola.p3, options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.85]) {
            try? d.write(to: miniatura(f.id), options: .atomic)
        }
    }
}

/// Apre l'originale (RAW o già sviluppato), alla risoluzione che serve.
enum Sorgente {
    struct Aperta {
        var immagine: CIImage
        var esposizioneGiaFatta: Bool
    }

    static func apri(_ f: Foto, latoMax: CGFloat?, usaElaborata: Bool = false) -> Aperta? {
        let u = usaElaborata && f.elaborata != nil ? Archivio.cartella(f.id).appendingPathComponent(f.elaborata!) : Archivio.originale(f)
        if f.raw && !usaElaborata, let r = CIRAWFilter(imageURL: u) {
            r.exposure = f.ricetta.colore.esposizione
            if let latoMax {
                let n = max(r.nativeSize.width, r.nativeSize.height)
                if n > 0 { r.scaleFactor = Float(min(1, latoMax / n)) }
            }
            if let i = r.outputImage {
                return Aperta(immagine: i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)), esposizioneGiaFatta: true)
            }
        }
        if let latoMax {
            guard let s = CGImageSourceCreateWithURL(u as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(s, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: latoMax,
                      kCGImageSourceShouldCacheImmediately: true,
                  ] as CFDictionary) else { return nil }
            return Aperta(immagine: CIImage(cgImage: cg), esposizioneGiaFatta: false)
        }
        guard let i = CIImage(contentsOf: u, options: [.applyOrientationProperty: true]) else { return nil }
        return Aperta(immagine: i, esposizioneGiaFatta: false)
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
            o.esposizioneGiaFatta = s.esposizioneGiaFatta
            o.lato = 48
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
        tutti.append(MioLook(nome: nome, ricetta: pulita))
        salva()
    }
    func elimina(_ id: UUID) {
        tutti.removeAll { $0.id == id }
        salva()
    }
    private func salva() { if let d = try? JSONEncoder().encode(tutti) { try? d.write(to: file, options: .atomic) } }
}
