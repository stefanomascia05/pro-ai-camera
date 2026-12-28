import Foundation
import simd

/// Il carattere di una pellicola: densità, curve, tinte, viraggi. Gli angoli sono in gradi OKLab.
struct Film: Equatable {
    var caldo: Float = 0
    var magenta: Float = 0
    var mono: RGB?                              // pesi R, G, B in luce lineare
    var densita: Float = 1                      // saturazione sottrattiva: >1 = colori più pieni e più scuri
    var luce: [PuntoCurva] = Curve.retta
    var rosso: [PuntoCurva] = Curve.retta
    var verde: [PuntoCurva] = Curve.retta
    var blu: [PuntoCurva] = Curve.retta
    var bande: [Tinta: SIMD3<Float>] = [:]      // spostamento (gradi), forza, luce
    var saturazione: Float = 0
    var satOmbre: Float = 0.25
    var satLuci: Float = 0.35
    var ombre = SIMD2<Float>(0, 0)              // angolo, forza
    var medi = SIMD2<Float>(0, 0)
    var luci = SIMD2<Float>(0, 0)
    var tettoCroma: Float = 0.17
    var pelle: Float = 0.75
    var cromaPelle: Float = 1.10
    var tintaPelle: Float = 2
}

struct Look: Identifiable, Hashable {
    var id: String
    var nome: String
    var nota: String
    var film: Film?
    var grana: Float = 0
    var alone: Float = 0
    var bagliore: Float = 0
    var vignettatura: Float = 0

    static func == (a: Look, b: Look) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    func effetti(da base: Effetti) -> Effetti {
        var e = base
        e.grana = grana
        e.alone = alone
        e.bagliore = bagliore
        e.vignettatura = vignettatura
        return e
    }

    static func trova(_ id: String) -> Look { tutti.first { $0.id == id } ?? tutti[0] }

    // I valori nascono dal prototipo descritto in CLAUDE.md: si ritoccano guardando i fogli di "Prova motore".
    static let tutti: [Look] = [
        Look(id: "originale", nome: "Originale", nota: "Nessun look"),
        crea("gallura", "Gallura", "Negativo moderno, equilibrato: il look per tutti i giorni", grana: 0.16, alone: 0.18) { f in
            f.caldo = 0.035
            f.densita = 1.16
            f.luce = [.init(0, 0.018), .init(0.12, 0.092), .init(0.3, 0.285), .init(0.5, 0.525), .init(0.72, 0.775), .init(0.88, 0.915), .init(1, 0.985)]
            f.satLuci = 0.35
            f.bande = [.verde: SIMD3(-14, -0.16, -0.06), .giallo: SIMD3(-7, -0.04, 0.02), .acqua: SIMD3(8, -0.12, 0), .blu: SIMD3(-9, -0.05, -0.05), .arancio: SIMD3(1, 0.02, 0.05), .rosso: SIMD3(5, 0.02, -0.02), .magenta: SIMD3(0, -0.08, 0)]
            f.ombre = SIMD2(215, 0.1)
            f.luci = SIMD2(78, 0.1)
        },
        crea("meriggio", "Meriggio", "Caldo e solare, incarnati dorati", grana: 0.2, alone: 0.28) { f in
            f.caldo = 0.11
            f.densita = 1.2
            f.luce = [.init(0, 0.03), .init(0.12, 0.105), .init(0.3, 0.3), .init(0.5, 0.545), .init(0.72, 0.795), .init(0.88, 0.925), .init(1, 0.985)]
            f.bande = [.verde: SIMD3(-26, -0.2, -0.05), .giallo: SIMD3(-13, 0.02, 0.03), .acqua: SIMD3(14, -0.22, 0.02), .blu: SIMD3(-20, -0.2, 0.05), .arancio: SIMD3(3, 0.05, 0.08), .rosso: SIMD3(9, 0.02, 0.02)]
            f.ombre = SIMD2(40, 0.08)
            f.luci = SIMD2(82, 0.22)
        },
        crea("ambra", "Ambra", "Ora d'oro, luci che brillano", grana: 0.24, alone: 0.45, bagliore: 0.14) { f in
            f.caldo = 0.2
            f.densita = 1.26
            f.luce = [.init(0, 0.025), .init(0.12, 0.085), .init(0.3, 0.262), .init(0.5, 0.505), .init(0.72, 0.765), .init(0.88, 0.905), .init(1, 0.975)]
            f.bande = [.verde: SIMD3(-40, -0.28, -0.1), .giallo: SIMD3(-20, 0.06, 0), .acqua: SIMD3(26, -0.4, 0), .blu: SIMD3(-30, -0.42, -0.02), .arancio: SIMD3(2, 0.08, 0.05), .rosso: SIMD3(12, 0.04, 0)]
            f.ombre = SIMD2(25, 0.16)
            f.medi = SIMD2(65, 0.1)
            f.luci = SIMD2(85, 0.38)
        },
        crea("corallo", "Corallo", "Toni pesca, chiaro e delicato", grana: 0.14, alone: 0.22, bagliore: 0.12) { f in
            f.caldo = 0.05
            f.magenta = 0.05
            f.densita = 1.08
            f.luce = [.init(0, 0.045), .init(0.12, 0.135), .init(0.3, 0.345), .init(0.5, 0.59), .init(0.72, 0.825), .init(0.88, 0.94), .init(1, 0.99)]
            f.bande = [.verde: SIMD3(16, -0.34, 0.08), .giallo: SIMD3(-14, -0.18, 0.06), .acqua: SIMD3(6, -0.2, 0.1), .blu: SIMD3(-6, -0.16, 0.12), .arancio: SIMD3(-4, -0.02, 0.14), .rosso: SIMD3(-3, 0.02, 0.1), .magenta: SIMD3(6, 0.05, 0.05)]
            f.ombre = SIMD2(350, 0.1)
            f.luci = SIMD2(45, 0.16)
        },
        crea("salina", "Salina", "Luminoso e arioso, colori pastello", grana: 0.12, bagliore: 0.06) { f in
            f.caldo = -0.02
            f.densita = 0.94
            f.luce = [.init(0, 0.06), .init(0.12, 0.165), .init(0.3, 0.385), .init(0.5, 0.625), .init(0.72, 0.845), .init(0.88, 0.95), .init(1, 0.99)]
            f.bande = [.verde: SIMD3(20, -0.38, 0.22), .giallo: SIMD3(-6, -0.24, 0.12), .acqua: SIMD3(-4, -0.1, 0.18), .blu: SIMD3(-14, -0.14, 0.26), .arancio: SIMD3(0, -0.1, 0.18), .rosso: SIMD3(8, -0.12, 0.16), .magenta: SIMD3(0, -0.18, 0.12)]
            f.ombre = SIMD2(205, 0.24)
            f.luci = SIMD2(70, 0.06)
        },
        crea("maestrale", "Maestrale", "Fresco e nitido, blu profondi", grana: 0.1) { f in
            f.caldo = -0.1
            f.densita = 1.22
            f.luce = [.init(0, 0.008), .init(0.12, 0.068), .init(0.3, 0.258), .init(0.5, 0.515), .init(0.72, 0.79), .init(0.88, 0.93), .init(1, 1)]
            f.bande = [.verde: SIMD3(8, -0.18, -0.12), .giallo: SIMD3(-4, -0.1, 0.02), .acqua: SIMD3(6, 0.06, -0.14), .blu: SIMD3(-7, -0.02, -0.22), .arancio: SIMD3(0, 0.08, 0.06), .rosso: SIMD3(2, 0.05, -0.04)]
            f.ombre = SIMD2(245, 0.17)
            f.luci = SIMD2(215, 0.05)
        },
        crea("tirreno", "Tirreno", "Cinema: ombre blu petrolio, pelle calda", grana: 0.18, alone: 0.25) { f in
            f.caldo = 0.02
            f.densita = 1.24
            f.luce = [.init(0, 0.02), .init(0.12, 0.08), .init(0.3, 0.255), .init(0.5, 0.505), .init(0.72, 0.785), .init(0.88, 0.925), .init(1, 0.985)]
            f.bande = [.verde: SIMD3(30, -0.36, -0.14), .giallo: SIMD3(-16, -0.08, 0), .acqua: SIMD3(4, 0.04, -0.1), .blu: SIMD3(-24, -0.04, -0.12), .viola: SIMD3(-24, -0.25, -0.05), .arancio: SIMD3(2, 0.12, 0.05), .rosso: SIMD3(12, 0.06, 0), .magenta: SIMD3(-10, -0.3, 0)]
            f.ombre = SIMD2(218, 0.36)
            f.medi = SIMD2(60, 0.05)
            f.luci = SIMD2(72, 0.24)
        },
        crea("macchia", "Macchia", "Verdi oliva, atmosfera terrosa", grana: 0.26, vignettatura: 0.16) { f in
            f.caldo = 0.045
            f.densita = 1.18
            f.luce = [.init(0, 0.038), .init(0.12, 0.098), .init(0.3, 0.262), .init(0.5, 0.478), .init(0.72, 0.735), .init(0.88, 0.88), .init(1, 0.955)]
            f.bande = [.verde: SIMD3(-24, -0.36, -0.16), .giallo: SIMD3(-13, -0.24, -0.04), .acqua: SIMD3(-30, -0.45, -0.06), .blu: SIMD3(-18, -0.34, -0.08), .arancio: SIMD3(3, -0.03, 0.02), .rosso: SIMD3(8, -0.06, -0.04), .magenta: SIMD3(0, -0.3, 0), .viola: SIMD3(0, -0.35, 0)]
            f.ombre = SIMD2(125, 0.13)
            f.luci = SIMD2(88, 0.17)
        },
        crea("ginepro", "Ginepro", "Verde freddo, morbido, da film", grana: 0.28, vignettatura: 0.18) { f in
            f.caldo = -0.03
            f.densita = 1.1
            f.luce = [.init(0, 0.05), .init(0.12, 0.118), .init(0.3, 0.29), .init(0.5, 0.52), .init(0.72, 0.765), .init(0.88, 0.895), .init(1, 0.96)]
            f.saturazione = -0.12
            f.bande = [.verde: SIMD3(14, -0.22, -0.16), .giallo: SIMD3(-8, -0.3, -0.02), .acqua: SIMD3(-6, -0.12, -0.08), .blu: SIMD3(-18, -0.2, -0.1), .arancio: SIMD3(2, 0.04, 0.04), .rosso: SIMD3(8, -0.02, -0.02)]
            f.ombre = SIMD2(182, 0.26)
            f.luci = SIMD2(92, 0.12)
        },
        crea("mirto", "Mirto", "Ombre violette, luci rosate", grana: 0.22, alone: 0.35, bagliore: 0.12) { f in
            f.caldo = 0.02
            f.magenta = 0.05
            f.densita = 1.16
            f.luce = [.init(0, 0.042), .init(0.12, 0.108), .init(0.3, 0.285), .init(0.5, 0.52), .init(0.72, 0.78), .init(0.88, 0.91), .init(1, 0.972)]
            f.bande = [.verde: SIMD3(12, -0.48, -0.06), .giallo: SIMD3(-18, -0.3, 0.04), .acqua: SIMD3(24, -0.3, -0.04), .blu: SIMD3(8, -0.12, -0.06), .viola: SIMD3(2, -0.05, -0.05), .arancio: SIMD3(-5, 0.02, 0.06), .rosso: SIMD3(-5, 0.05, 0), .magenta: SIMD3(-4, 0.08, 0)]
            f.ombre = SIMD2(298, 0.32)
            f.medi = SIMD2(340, 0.05)
            f.luci = SIMD2(50, 0.22)
        },
        crea("bouganville", "Bouganville", "Diapositiva: colori pieni e netti", grana: 0.08) { f in
            f.caldo = 0.02
            f.densita = 1.32
            f.luce = [.init(0, 0), .init(0.12, 0.066), .init(0.3, 0.262), .init(0.5, 0.53), .init(0.72, 0.8), .init(0.88, 0.935), .init(1, 1)]
            f.satOmbre = 0.1
            f.satLuci = 0.2
            f.tettoCroma = 0.215
            f.bande = [.verde: SIMD3(4, -0.02, -0.1), .giallo: SIMD3(-3, 0.04, 0.03), .blu: SIMD3(4, 0.04, -0.12), .acqua: SIMD3(5, 0.06, -0.06), .arancio: SIMD3(0, -0.08, 0.06), .magenta: SIMD3(3, 0.1, -0.02), .rosso: SIMD3(-1, 0.06, -0.04)]
            f.ombre = SIMD2(265, 0.07)
        },
        crea("scirocco", "Scirocco", "Foschia calda, neri sbiaditi", grana: 0.3, alone: 0.35, bagliore: 0.24) { f in
            f.caldo = 0.12
            f.densita = 1.02
            f.luce = [.init(0, 0.075), .init(0.12, 0.165), .init(0.3, 0.355), .init(0.5, 0.59), .init(0.72, 0.805), .init(0.88, 0.905), .init(1, 0.96)]
            f.saturazione = -0.05
            f.bande = [.verde: SIMD3(-28, -0.26, 0.04), .giallo: SIMD3(-10, -0.1, 0.04), .acqua: SIMD3(16, -0.28, 0.06), .blu: SIMD3(-22, -0.28, 0.08), .arancio: SIMD3(2, 0, 0.06), .rosso: SIMD3(8, -0.05, 0.05)]
            f.ombre = SIMD2(35, 0.24)
            f.luci = SIMD2(84, 0.26)
        },
        crea("litorale", "Litorale", "Anni Settanta, carta ingiallita", grana: 0.3, alone: 0.24, vignettatura: 0.16) { f in
            f.caldo = 0.04
            f.densita = 1.1
            f.luce = [.init(0, 0.05), .init(0.12, 0.13), .init(0.3, 0.315), .init(0.5, 0.545), .init(0.72, 0.78), .init(0.88, 0.895), .init(1, 0.955)]
            f.rosso = [.init(0, 0.02), .init(0.5, 0.515), .init(1, 0.985)]
            f.verde = [.init(0, 0.01), .init(0.5, 0.505), .init(1, 0.97)]
            f.blu = [.init(0, 0.075), .init(0.5, 0.475), .init(1, 0.865)]
            f.bande = [.verde: SIMD3(-16, -0.2, 0), .giallo: SIMD3(-8, 0.02, 0.02), .acqua: SIMD3(-6, 0.1, 0.02), .blu: SIMD3(-24, -0.1, 0.04), .viola: SIMD3(-14, -0.2, 0), .arancio: SIMD3(-2, 0.06, 0.04), .rosso: SIMD3(4, 0.08, 0)]
            f.ombre = SIMD2(250, 0.06)
            f.luci = SIMD2(95, 0.1)
        },
        crea("lampara", "Lampara", "Notte: luci calde, alone rosso, ombre blu", grana: 0.28, alone: 0.75, bagliore: 0.18) { f in
            f.caldo = -0.07
            f.densita = 1.22
            f.luce = [.init(0, 0.012), .init(0.12, 0.08), .init(0.3, 0.268), .init(0.5, 0.515), .init(0.72, 0.785), .init(0.88, 0.922), .init(1, 0.985)]
            f.bande = [.verde: SIMD3(34, -0.2, -0.1), .giallo: SIMD3(-14, 0.02, 0.02), .acqua: SIMD3(0, 0.06, -0.1), .blu: SIMD3(-20, 0, -0.1), .arancio: SIMD3(-2, 0.1, 0.04), .rosso: SIMD3(-2, 0.14, 0), .magenta: SIMD3(-12, -0.05, 0)]
            f.ombre = SIMD2(208, 0.44)
            f.luci = SIMD2(66, 0.3)
        },
        crea("asfalto", "Asfalto", "Città: freddo e trattenuto", grana: 0.3, vignettatura: 0.14) { f in
            f.caldo = -0.06
            f.densita = 1.14
            f.luce = [.init(0, 0.03), .init(0.12, 0.088), .init(0.3, 0.258), .init(0.5, 0.495), .init(0.72, 0.765), .init(0.88, 0.905), .init(1, 0.975)]
            f.saturazione = -0.42
            f.bande = [.arancio: SIMD3(2, 0.22, 0.05), .rosso: SIMD3(3, 0.28, -0.05), .blu: SIMD3(-10, 0.1, -0.1), .verde: SIMD3(20, -0.3, -0.08)]
            f.ombre = SIMD2(248, 0.22)
            f.luci = SIMD2(230, 0.05)
        },
        crea("granito", "Granito", "Argento trattenuto: duro e poco saturo", grana: 0.34) { f in
            f.densita = 1.3
            f.luce = [.init(0, 0), .init(0.12, 0.046), .init(0.3, 0.205), .init(0.5, 0.485), .init(0.72, 0.805), .init(0.88, 0.945), .init(1, 1)]
            f.saturazione = -0.45
            f.bande = [.arancio: SIMD3(0, 0.08, 0.08), .rosso: SIMD3(0, 0.1, -0.06)]
            f.ombre = SIMD2(230, 0.08)
            f.luci = SIMD2(90, 0.06)
        },
        crea("pellicola-corta", "Spinto", "Contrasto alto e grana a vista", grana: 0.55, alone: 0.35, vignettatura: 0.2) { f in
            f.caldo = 0.03
            f.densita = 1.34
            f.luce = [.init(0, 0.004), .init(0.12, 0.04), .init(0.3, 0.19), .init(0.5, 0.48), .init(0.72, 0.825), .init(0.88, 0.955), .init(1, 0.995)]
            f.saturazione = -0.16
            f.bande = [.verde: SIMD3(-10, -0.25, -0.12), .blu: SIMD3(-12, -0.1, -0.15), .arancio: SIMD3(0, 0.06, 0.06)]
            f.ombre = SIMD2(200, 0.12)
            f.luci = SIMD2(80, 0.14)
        },
        crea("processo-incrociato", "Incrociato", "Bagno sbagliato: luci gialle, ombre blu", grana: 0.26, vignettatura: 0.22) { f in
            f.densita = 1.18
            f.luce = [.init(0, 0.005), .init(0.12, 0.075), .init(0.3, 0.285), .init(0.5, 0.545), .init(0.72, 0.8), .init(0.88, 0.925), .init(1, 0.99)]
            f.rosso = [.init(0, 0), .init(0.25, 0.19), .init(0.5, 0.53), .init(0.75, 0.85), .init(1, 1)]
            f.verde = [.init(0, 0), .init(0.25, 0.235), .init(0.5, 0.545), .init(0.75, 0.815), .init(1, 0.985)]
            f.blu = [.init(0, 0.115), .init(0.5, 0.485), .init(1, 0.83)]
            f.bande = [.verde: SIMD3(-10, 0.02, 0), .arancio: SIMD3(0, -0.04, 0.05)]
            f.ombre = SIMD2(262, 0.12)
        },
        crea("argento", "Argento", "Bianco e nero classico, tutti i grigi", grana: 0.26) { f in
            f.mono = RGB(0.3, 0.55, 0.15)
            f.luce = [.init(0, 0.018), .init(0.12, 0.098), .init(0.3, 0.3), .init(0.5, 0.535), .init(0.72, 0.785), .init(0.88, 0.915), .init(1, 0.985)]
            f.ombre = SIMD2(260, 0.03)
            f.luci = SIMD2(85, 0.05)
        },
        crea("carbone", "Carbone", "Bianco e nero duro, neri pieni", grana: 0.5, vignettatura: 0.2) { f in
            f.mono = RGB(0.48, 0.42, 0.1)
            f.luce = [.init(0, 0), .init(0.12, 0.034), .init(0.3, 0.18), .init(0.5, 0.485), .init(0.72, 0.825), .init(0.88, 0.95), .init(1, 1)]
        },
        crea("tramontana", "Tramontana", "Filtro rosso: cieli scuri", grana: 0.34) { f in
            f.mono = RGB(0.88, 0.24, -0.12)
            f.luce = [.init(0, 0.004), .init(0.12, 0.062), .init(0.3, 0.232), .init(0.5, 0.505), .init(0.72, 0.805), .init(0.88, 0.935), .init(1, 0.99)]
            f.ombre = SIMD2(255, 0.05)
        },
        crea("perla", "Perla", "Bianco e nero chiaro e morbido", grana: 0.18, bagliore: 0.16) { f in
            f.mono = RGB(0.4, 0.48, 0.12)
            f.luce = [.init(0, 0.055), .init(0.12, 0.175), .init(0.3, 0.415), .init(0.5, 0.665), .init(0.72, 0.865), .init(0.88, 0.955), .init(1, 0.99)]
            f.ombre = SIMD2(70, 0.05)
            f.luci = SIMD2(80, 0.06)
        },
        crea("sughero", "Sughero", "Viraggio bruno su carta calda", grana: 0.28, vignettatura: 0.16) { f in
            f.mono = RGB(0.34, 0.52, 0.14)
            f.luce = [.init(0, 0.045), .init(0.12, 0.12), .init(0.3, 0.3), .init(0.5, 0.525), .init(0.72, 0.765), .init(0.88, 0.885), .init(1, 0.955)]
            f.ombre = SIMD2(48, 0.3)
            f.medi = SIMD2(65, 0.26)
            f.luci = SIMD2(84, 0.24)
        },
        crea("cianotipo", "Cianotipo", "Stampa blu di Prussia", grana: 0.2) { f in
            f.mono = RGB(0.25, 0.6, 0.15)
            f.luce = [.init(0, 0.09), .init(0.12, 0.15), .init(0.3, 0.305), .init(0.5, 0.535), .init(0.72, 0.79), .init(0.88, 0.915), .init(1, 0.975)]
            f.ombre = SIMD2(254, 0.95)
            f.medi = SIMD2(248, 0.72)
            f.luci = SIMD2(230, 0.1)
        },
    ]

    private static func crea(_ id: String, _ nome: String, _ nota: String,
                             grana: Float = 0, alone: Float = 0, bagliore: Float = 0, vignettatura: Float = 0,
                             _ imposta: (inout Film) -> Void) -> Look {
        var f = Film()
        imposta(&f)
        return Look(id: id, nome: nome, nota: nota, film: f, grana: grana, alone: alone, bagliore: bagliore, vignettatura: vignettatura)
    }
}
