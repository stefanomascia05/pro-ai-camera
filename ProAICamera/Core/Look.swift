import Foundation

/// Un look è un blocco di regolazioni `Colore` più gli effetti che gli stanno bene.
struct Look: Identifiable, Hashable {
    var id: String
    var nome: String
    var nota: String
    var colore = Colore()
    var mono: RGB? = nil            // pesi R, G, B per il bianco e nero (in luce lineare)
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

    static let tutti: [Look] = [
        Look(id: "originale", nome: "Originale", nota: "Nessun look"),

        crea("meriggio", "Meriggio", "Caldo e solare, pelle dorata", grana: 0.22, alone: 0.25) { c in
            c.curve.luce = punti((0, 0.035), (0.22, 0.20), (0.5, 0.53), (0.78, 0.83), (1, 0.98))
            c.curve.blu = punti((0, 0.02), (0.5, 0.475), (1, 0.94))
            c.temperatura = 0.10
            c.bande[Tinta.arancio.rawValue] = BandaColore(tinta: 0.08, saturazione: 0.06, luce: 0.12)
            c.bande[Tinta.verde.rawValue] = BandaColore(tinta: -0.35, saturazione: -0.18, luce: 0)
            c.bande[Tinta.giallo.rawValue] = BandaColore(tinta: -0.18, saturazione: 0.05, luce: 0)
            c.bande[Tinta.blu.rawValue] = BandaColore(tinta: -0.20, saturazione: -0.10, luce: 0)
        },
        crea("salina", "Salina", "Chiaro e morbido, colori pastello", grana: 0.16) { c in
            c.curve.luce = punti((0, 0.07), (0.25, 0.31), (0.5, 0.60), (0.75, 0.83), (1, 0.985))
            c.saturazione = -0.12
            c.bande[Tinta.rosso.rawValue] = BandaColore(tinta: 0.10, saturazione: -0.08, luce: 0.18)
            c.bande[Tinta.arancio.rawValue] = BandaColore(tinta: 0, saturazione: -0.06, luce: 0.22)
            c.bande[Tinta.verde.rawValue] = BandaColore(tinta: 0.28, saturazione: -0.28, luce: 0.15)
            c.bande[Tinta.blu.rawValue] = BandaColore(tinta: -0.30, saturazione: -0.12, luce: 0.25)
            c.ruotaOmbre = Ruota(tinta: 0.52, forza: 0.16, luce: 0)
        },
        crea("maestrale", "Maestrale", "Fresco e nitido, blu profondi", grana: 0.14) { c in
            c.curve.luce = punti((0, 0.01), (0.25, 0.215), (0.5, 0.505), (0.75, 0.80), (1, 1))
            c.temperatura = -0.12
            c.bande[Tinta.blu.rawValue] = BandaColore(tinta: -0.12, saturazione: 0.14, luce: -0.28)
            c.bande[Tinta.acqua.rawValue] = BandaColore(tinta: 0.08, saturazione: 0.12, luce: -0.10)
            c.bande[Tinta.arancio.rawValue] = BandaColore(tinta: 0, saturazione: 0.10, luce: 0.06)
            c.ruotaOmbre = Ruota(tinta: 0.66, forza: 0.18, luce: 0)
        },
        crea("macchia", "Macchia", "Verdi oliva e ombre terrose", grana: 0.26, vignettatura: 0.12) { c in
            c.curve.luce = punti((0, 0.045), (0.25, 0.225), (0.5, 0.48), (0.75, 0.75), (1, 0.955))
            c.saturazione = -0.10
            c.bande[Tinta.verde.rawValue] = BandaColore(tinta: -0.55, saturazione: -0.34, luce: -0.18)
            c.bande[Tinta.giallo.rawValue] = BandaColore(tinta: -0.22, saturazione: -0.20, luce: -0.05)
            c.bande[Tinta.blu.rawValue] = BandaColore(tinta: -0.35, saturazione: -0.35, luce: -0.05)
            c.ruotaOmbre = Ruota(tinta: 0.30, forza: 0.18, luce: 0)
            c.ruotaLuci = Ruota(tinta: 0.20, forza: 0.16, luce: 0)
        },
        crea("mirto", "Mirto", "Ombre violette, luci rosate", grana: 0.24, alone: 0.30, bagliore: 0.12) { c in
            c.curve.luce = punti((0, 0.05), (0.25, 0.235), (0.5, 0.515), (0.75, 0.79), (1, 0.97))
            c.ruotaOmbre = Ruota(tinta: 0.80, forza: 0.42, luce: 0)
            c.ruotaLuci = Ruota(tinta: 0.06, forza: 0.22, luce: 0)
            c.bande[Tinta.verde.rawValue] = BandaColore(tinta: 0.15, saturazione: -0.40, luce: -0.05)
            c.bande[Tinta.blu.rawValue] = BandaColore(tinta: 0.30, saturazione: -0.05, luce: 0)
        },
        crea("granito", "Granito", "Cromo sobrio, contrasto duro", grana: 0.20) { c in
            c.curve.luce = punti((0, 0), (0.22, 0.155), (0.5, 0.50), (0.78, 0.845), (1, 1))
            c.saturazione = -0.34
            c.bande[Tinta.rosso.rawValue] = BandaColore(tinta: 0, saturazione: 0.18, luce: -0.10)
            c.ruotaOmbre = Ruota(tinta: 0.62, forza: 0.12, luce: 0)
        },
        crea("bouganville", "Bouganville", "Diapositiva: colori pieni e accesi", grana: 0.10) { c in
            c.curve.luce = punti((0, 0), (0.25, 0.195), (0.5, 0.50), (0.75, 0.81), (1, 1))
            c.saturazione = 0.12
            c.vividezza = 0.30
            c.bande[Tinta.magenta.rawValue] = BandaColore(tinta: 0.05, saturazione: 0.22, luce: -0.05)
            c.bande[Tinta.rosso.rawValue] = BandaColore(tinta: -0.05, saturazione: 0.12, luce: -0.08)
            c.bande[Tinta.blu.rawValue] = BandaColore(tinta: 0.05, saturazione: 0.15, luce: -0.22)
            c.bande[Tinta.arancio.rawValue] = BandaColore(tinta: 0, saturazione: -0.12, luce: 0.05)
        },
        crea("scirocco", "Scirocco", "Foschia calda, neri sbiaditi", grana: 0.34, alone: 0.35, bagliore: 0.22) { c in
            c.curve.luce = punti((0, 0.10), (0.25, 0.285), (0.5, 0.54), (0.75, 0.765), (1, 0.945))
            c.curve.blu = punti((0, 0.05), (0.5, 0.455), (1, 0.88))
            c.temperatura = 0.14
            c.saturazione = -0.14
            c.ruotaOmbre = Ruota(tinta: 0.10, forza: 0.22, luce: 0)
        },
        crea("litorale", "Litorale", "Anni Settanta: gialli e turchesi", grana: 0.32, alone: 0.20, vignettatura: 0.18) { c in
            c.curve.rosso = punti((0, 0.05), (0.5, 0.525), (1, 0.98))
            c.curve.verde = punti((0, 0.045), (0.5, 0.505), (1, 0.955))
            c.curve.blu = punti((0, 0.11), (0.5, 0.47), (1, 0.84))
            c.saturazione = -0.05
            c.bande[Tinta.blu.rawValue] = BandaColore(tinta: -0.60, saturazione: 0.0, luce: 0.05)
            c.bande[Tinta.acqua.rawValue] = BandaColore(tinta: -0.05, saturazione: 0.15, luce: 0)
            c.bande[Tinta.verde.rawValue] = BandaColore(tinta: -0.20, saturazione: -0.15, luce: 0)
        },
        crea("lampara", "Lampara", "Notte: luci calde, ombre verde acqua", grana: 0.30, alone: 0.60, bagliore: 0.18) { c in
            c.curve.luce = punti((0, 0.02), (0.25, 0.215), (0.5, 0.50), (0.75, 0.79), (1, 0.985))
            c.temperatura = -0.10
            c.ruotaOmbre = Ruota(tinta: 0.52, forza: 0.48, luce: 0)
            c.ruotaLuci = Ruota(tinta: 0.13, forza: 0.34, luce: 0)
            c.bande[Tinta.rosso.rawValue] = BandaColore(tinta: 0.10, saturazione: 0.12, luce: 0)
            c.bande[Tinta.verde.rawValue] = BandaColore(tinta: 0.40, saturazione: -0.12, luce: -0.05)
        },
        crea("pellicola-corta", "Sviluppo spinto", "Contrasto alto, argento a vista", grana: 0.50, vignettatura: 0.15) { c in
            c.curve.luce = punti((0, 0), (0.25, 0.16), (0.5, 0.505), (0.75, 0.855), (1, 1))
            c.saturazione = -0.48
            c.ruotaOmbre = Ruota(tinta: 0.50, forza: 0.12, luce: 0)
            c.ruotaLuci = Ruota(tinta: 0.22, forza: 0.12, luce: 0)
        },
        crea("processo-incrociato", "Bagno sbagliato", "Verdi acidi e ombre blu", grana: 0.28, vignettatura: 0.25) { c in
            c.curve.rosso = punti((0, 0), (0.25, 0.16), (0.5, 0.53), (0.75, 0.86), (1, 1))
            c.curve.verde = punti((0, 0), (0.25, 0.22), (0.5, 0.555), (0.75, 0.84), (1, 0.99))
            c.curve.blu = punti((0, 0.15), (0.5, 0.48), (1, 0.80))
            c.saturazione = 0.08
        },
        crea("argento", "Argento", "Bianco e nero classico, tutti i grigi", mono: RGB(0.30, 0.55, 0.15), grana: 0.28) { c in
            c.curve.luce = punti((0, 0.02), (0.25, 0.23), (0.5, 0.515), (0.75, 0.785), (1, 0.985))
        },
        crea("carbone", "Carbone", "Bianco e nero duro, neri pieni", mono: RGB(0.52, 0.40, 0.08), grana: 0.48, vignettatura: 0.18) { c in
            c.curve.luce = punti((0, 0), (0.25, 0.13), (0.5, 0.48), (0.75, 0.86), (1, 1))
        },
        crea("tramontana", "Tramontana", "Bianco e nero con cieli scuri", mono: RGB(0.86, 0.22, -0.08), grana: 0.34) { c in
            c.curve.luce = punti((0, 0.01), (0.25, 0.185), (0.5, 0.49), (0.75, 0.80), (1, 0.99))
        },
        crea("sughero", "Sughero", "Viraggio bruno su carta calda", mono: RGB(0.34, 0.52, 0.14), grana: 0.30, vignettatura: 0.15) { c in
            c.curve.luce = punti((0, 0.05), (0.25, 0.25), (0.5, 0.52), (0.75, 0.77), (1, 0.955))
            c.ruotaOmbre = Ruota(tinta: 0.15, forza: 0.34, luce: 0)
            c.ruotaMedi = Ruota(tinta: 0.18, forza: 0.30, luce: 0)
            c.ruotaLuci = Ruota(tinta: 0.23, forza: 0.22, luce: 0)
        },
        crea("cianotipo", "Cianotipo", "Stampa blu di Prussia", mono: RGB(0.25, 0.60, 0.15), grana: 0.22) { c in
            c.curve.luce = punti((0, 0.10), (0.25, 0.27), (0.5, 0.52), (0.75, 0.79), (1, 0.97))
            c.ruotaOmbre = Ruota(tinta: 0.71, forza: 0.95, luce: 0)
            c.ruotaMedi = Ruota(tinta: 0.70, forza: 0.75, luce: 0)
        },
    ]

    private static func punti(_ p: (Float, Float)...) -> [PuntoCurva] { p.map { PuntoCurva($0.0, $0.1) } }

    private static func crea(_ id: String, _ nome: String, _ nota: String, mono: RGB? = nil,
                             grana: Float = 0, alone: Float = 0, bagliore: Float = 0, vignettatura: Float = 0,
                             _ imposta: (inout Colore) -> Void) -> Look {
        var c = Colore()
        imposta(&c)
        return Look(id: id, nome: nome, nota: nota, colore: c, mono: mono,
                    grana: grana, alone: alone, bagliore: bagliore, vignettatura: vignettatura)
    }
}
