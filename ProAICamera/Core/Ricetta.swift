import Foundation
import CoreGraphics

// La "ricetta" è l'insieme delle modifiche: si salva accanto all'originale, che non viene mai toccato.

struct PuntoCurva: Codable, Hashable {
    var x: Float
    var y: Float
    init(_ x: Float, _ y: Float) { self.x = x; self.y = y }
}

enum CanaleCurva: Int, CaseIterable, Codable, Identifiable {
    case luce, rosso, verde, blu
    var id: Int { rawValue }
    var nome: String { ["Luce", "Rosso", "Verde", "Blu"][rawValue] }
}

struct Curve: Codable, Hashable {
    static let retta = [PuntoCurva(0, 0), PuntoCurva(1, 1)]
    var luce = Curve.retta
    var rosso = Curve.retta
    var verde = Curve.retta
    var blu = Curve.retta

    subscript(_ c: CanaleCurva) -> [PuntoCurva] {
        get {
            switch c {
            case .luce: return luce
            case .rosso: return rosso
            case .verde: return verde
            case .blu: return blu
            }
        }
        set {
            switch c {
            case .luce: luce = newValue
            case .rosso: rosso = newValue
            case .verde: verde = newValue
            case .blu: blu = newValue
            }
        }
    }
}

enum Tinta: Int, CaseIterable, Codable, Identifiable {
    case rosso, arancio, giallo, verde, acqua, blu, viola, magenta
    var id: Int { rawValue }
    var nome: String { ["Rosso", "Arancio", "Giallo", "Verde", "Acqua", "Blu", "Viola", "Magenta"][rawValue] }
    /// Angolo della tinta nello spazio OKLab.
    var gradi: Float { [27, 57, 105, 142, 195, 258, 298, 340][rawValue] }
}

struct BandaColore: Codable, Hashable {
    var tinta: Float = 0
    var saturazione: Float = 0
    var luce: Float = 0
    var neutra: Bool { tinta == 0 && saturazione == 0 && luce == 0 }
}

struct Ruota: Codable, Hashable {
    /// Direzione del colore (0...1) e quanto spingerlo (0...1).
    var tinta: Float = 0
    var forza: Float = 0
    var luce: Float = 0
    var neutra: Bool { forza == 0 && luce == 0 }
}

struct Calibrazione: Codable, Hashable {
    var rossoTinta: Float = 0
    var rossoSat: Float = 0
    var verdeTinta: Float = 0
    var verdeSat: Float = 0
    var bluTinta: Float = 0
    var bluSat: Float = 0
    var neutra: Bool { self == Calibrazione() }
}

struct Colore: Codable, Hashable {
    var esposizione: Float = 0      // EV
    var contrasto: Float = 0
    var luci: Float = 0
    var ombre: Float = 0
    var bianchi: Float = 0
    var neri: Float = 0
    var temperatura: Float = 0
    var verdeMagenta: Float = 0
    var saturazione: Float = 0
    var vividezza: Float = 0
    var sbiadito: Float = 0
    var curve = Curve()
    var bande = [BandaColore](repeating: BandaColore(), count: Tinta.allCases.count)
    var ruotaOmbre = Ruota()
    var ruotaMedi = Ruota()
    var ruotaLuci = Ruota()
    var calibrazione = Calibrazione()
}

struct Effetti: Codable, Hashable {
    var grana: Float = 0
    var granaGrossa: Float = 0.35
    var alone: Float = 0
    var bagliore: Float = 0
    var infiltrazione: Float = 0
    var graffi: Float = 0
    var polvere: Float = 0
    var mosso: Float = 0
    var mossoAngolo: Float = 0
    var vignettatura: Float = 0
    var nitidezza: Float = 0
    var chiarezza: Float = 0
    var seme: Int = 1
}

struct Geometria: Codable, Hashable {
    /// Ritaglio normalizzato (0...1, origine in alto a sinistra) sull'immagine già ruotata.
    var ritaglio = CGRect(x: 0, y: 0, width: 1, height: 1)
    var quarti: Int = 0
    var specchio = false
    var raddrizza: Float = 0        // gradi
}

enum Cornice: String, Codable, CaseIterable, Identifiable {
    case nessuna, semplice, bianco, carta, nero, negativo, dati
    var id: String { rawValue }
    var nome: String {
        switch self {
        case .nessuna: return "Nessuna"
        case .semplice: return "Semplice"
        case .bianco: return "Bianca"
        case .carta: return "Carta"
        case .nero: return "Nera"
        case .negativo: return "Negativo"
        case .dati: return "Dati"
        }
    }
}

/// Regolazioni che valgono solo per una parte della foto: si sommano a quelle generali.
struct Zona: Codable, Hashable {
    var luce: Float = 0             // EV
    var contrasto: Float = 0
    var temperatura: Float = 0
    var saturazione: Float = 0
    var neutra: Bool { self == Zona() }
}

/// Soggetto e sfondo regolati separatamente.
struct Zone: Codable, Hashable {
    var soggetto = Zona()
    var sfondo = Zona()
    var sfocatura: Float = 0
    var attive: Bool { self != Zone() }
    var toni: Bool { !soggetto.neutra || !sfondo.neutra }
}

extension Colore {
    func con(_ z: Zona) -> Colore {
        var c = self
        c.esposizione += z.luce
        c.contrasto = min(1.2, max(-1, c.contrasto + z.contrasto))
        c.temperatura = min(1.2, max(-1.2, c.temperatura + z.temperatura))
        c.saturazione = max(-1, c.saturazione + z.saturazione)
        return c
    }
}

struct Ricetta: Codable, Hashable {
    static let copiato = "copiato"
    var look: String = "originale"
    var forzaLook: Float = 1
    /// Stile ricavato da una foto di riferimento: vale quando `look` è "copiato".
    var stile: Colore?
    var colore = Colore()
    var effetti = Effetti()
    var geometria = Geometria()
    var zone = Zone()
    var cornice: Cornice = .nessuna
    var timbroData = false
    /// Per gli scatti RAW: usa la versione già sviluppata dall'iPhone invece del RAW.
    var usaElaborata = false

    /// Quello che si trasferisce da una foto all'altra: ritaglio e sorgente restano quelli della foto.
    func applicata(a foto: Ricetta) -> Ricetta {
        var r = self
        r.geometria = foto.geometria
        r.usaElaborata = foto.usaElaborata
        r.effetti.seme = foto.effetti.seme
        return r
    }
}

struct DatiScatto: Codable, Hashable {
    var data = Date()
    var dispositivo = ""
    var focale: Double = 0          // equivalente 35 mm
    var diaframma: Double = 0
    var tempo: Double = 0           // secondi
    var iso: Double = 0

    var tempoTesto: String {
        guard tempo > 0 else { return "" }
        return tempo >= 0.4 ? String(format: "%.1f s", tempo).replacingOccurrences(of: ".", with: ",") : "1/\(Int((1 / tempo).rounded()))"
    }
    var diaframmaTesto: String {
        diaframma > 0 ? "f/" + String(format: "%.1f", diaframma).replacingOccurrences(of: ".", with: ",") : ""
    }
    var riga: String {
        var parti: [String] = []
        if focale > 0 { parti.append("\(Int(focale.rounded())) mm") }
        if !diaframmaTesto.isEmpty { parti.append(diaframmaTesto) }
        if !tempoTesto.isEmpty { parti.append(tempoTesto) }
        if iso > 0 { parti.append("ISO \(Int(iso.rounded()))") }
        return parti.joined(separator: "   ")
    }
}

/// Legge un JSON anche se è stato scritto da una versione precedente: i campi mancanti prendono il valore di default.
enum JSONTollerante {
    static func leggi<T: Codable>(_ tipo: T.Type, da data: Data, base: T) -> T? {
        guard let salvato = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let datiBase = try? JSONEncoder().encode(base),
              let oggettoBase = try? JSONSerialization.jsonObject(with: datiBase, options: [.fragmentsAllowed]),
              let unito = try? JSONSerialization.data(withJSONObject: unisci(oggettoBase, salvato), options: [.fragmentsAllowed])
        else { return nil }
        return try? JSONDecoder().decode(T.self, from: unito)
    }

    private static func unisci(_ a: Any, _ b: Any) -> Any {
        guard let da = a as? [String: Any], let db = b as? [String: Any] else { return b }
        var r = da
        for (k, v) in db { r[k] = da[k].map { unisci($0, v) } ?? v }
        return r
    }
}
