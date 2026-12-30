import SwiftUI
import PhotosUI
import simd
import CoreImage

/// Una regolazione numerica: nome, dove sta nella ricetta, limiti.
struct Regolazione: Identifiable {
    var id: String { nome }
    var nome: String
    var simbolo = "slider.horizontal.3"
    var colore: Color?
    var campo: WritableKeyPath<Ricetta, Float>
    var intervallo: ClosedRange<Double> = -1...1
    var passo = 0.02
    var base = 0.0
    var formato: (Double) -> String = { v in
        let n = Int((v * 100).rounded())
        return n > 0 ? "+\(n)" : (n < 0 ? "−\(-n)" : "0")
    }
    static func intero(_ v: Double) -> String { "\(Int((v * 100).rounded()))" }
}

/// Come nella modifica di Foto: una fila di cerchi, ognuno col suo anello, e sotto il righello.
struct Regolatore: View {
    var m: ModelloEditor
    var voci: [Regolazione]
    @Binding var scelta: String

    var body: some View {
        let v = voci.first { $0.nome == scelta } ?? voci[0]
        VStack(spacing: 6) {
            Text(v.nome).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.75)).contentTransition(.opacity)
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(voci) { r in
                            let valore = Double(m.ricetta[keyPath: r.campo])
                            Button {
                                if scelta == r.nome && abs(valore - r.base) > r.passo / 2 { return }
                                withAnimation(.snappy(duration: 0.25)) { scelta = r.nome; sv.scrollTo(r.nome, anchor: .center) }
                            } label: { Cerchio(r: r, valore: valore, acceso: r.nome == v.nome) }
                                .buttonStyle(Premibile())
                                .accessibilityLabel(r.nome)
                                .accessibilityValue(r.formato(valore))
                                .accessibilityAddTraits(r.nome == v.nome ? .isSelected : [])
                                .id(r.nome)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 3)
                }
            }
            Ghiera(valore: Binding(get: { Double(m.ricetta[keyPath: v.campo]) }, set: { m.ricetta[keyPath: v.campo] = Float($0) }),
                   intervallo: v.intervallo, passo: v.passo, base: v.base, etichetta: v.nome, testo: v.formato, mostraValore: false) { m.registra() }
                .id(v.nome)
                .padding(.horizontal, 24)
        }
    }
}

/// Icona a riposo, numero quando la regolazione è attiva; l'anello mostra quanto è spinta.
private struct Cerchio: View {
    var r: Regolazione
    var valore: Double
    var acceso: Bool

    var body: some View {
        let lato = valore >= r.base ? r.intervallo.upperBound - r.base : r.base - r.intervallo.lowerBound
        let quota = lato > 0 ? min(1, abs(valore - r.base) / lato) : 0
        let toccata = abs(valore - r.base) > r.passo / 2
        ZStack {
            Circle().fill(.white.opacity(acceso ? 0.20 : 0.10))
            if toccata {
                Circle().inset(by: 1.5).trim(from: 0, to: quota)
                    .stroke(Tema.accento, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .scaleEffect(x: valore < r.base ? -1 : 1)
            }
            if acceso && toccata {
                Text(corto).font(.numeri(15)).foregroundStyle(Tema.accento).minimumScaleFactor(0.7).lineLimit(1).padding(.horizontal, 6)
            } else {
                Image(systemName: r.simbolo).font(.system(size: 19, weight: .regular)).foregroundStyle(r.colore ?? (toccata ? Tema.accento : .white))
            }
        }
        .frame(width: 52, height: 52)
        .contentShape(Circle())
    }

    private var corto: String { r.formato(valore).replacingOccurrences(of: " EV", with: "") }
}

struct Etichetta: View {
    var testo: String
    var accesa: Bool
    var azione: () -> Void
    var body: some View {
        Button(action: azione) {
            Text(testo).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                .foregroundStyle(accesa ? .black : .white)
                .padding(.horizontal, 14).frame(height: 32)
                .background(accesa ? AnyShapeStyle(.white) : AnyShapeStyle(Tema.riempimento), in: Capsule())
                .frame(height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(Premibile(scala: 0.95))
        .accessibilityAddTraits(accesa ? .isSelected : [])
    }
}

/// Sottosezioni di una scheda: il selettore di sistema.
struct Sottoschede: View {
    var nomi: [String]
    @Binding var scelta: Int
    var body: some View {
        Picker("Sezione", selection: $scelta) { ForEach(nomi.indices, id: \.self) { Text(nomi[$0]).tag($0) } }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 8)
    }
}

// MARK: Look

struct PannelloLook: View {
    var m: ModelloEditor
    @Environment(MieiLook.self) private var miei
    @State private var chiedeNome = false
    @State private var nome = ""
    @State private var riferimento: PhotosPickerItem?
    @State private var copia = false
    @State private var fallita = false

    var body: some View {
        VStack(spacing: 10) {
            Group {
                if m.ricetta.look != "originale" {
                    Ghiera(valore: Binding(get: { Double(m.ricetta.forzaLook) }, set: { m.ricetta.forzaLook = Float($0) }),
                           intervallo: 0...1, passo: 0.02, base: 1, etichetta: "Intensità del look", testo: Regolazione.intero) { m.registra() }.padding(.horizontal, 24)
                } else {
                    Text("Scegli un look. Tieni premuta la foto per rivedere l'originale.").font(.footnote).foregroundStyle(Tema.spento).multilineTextAlignment(.center).frame(maxWidth: 260)
                }
            }
            .frame(height: 62)
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(Look.tutti) { l in
                            Provino(sorgente: m.piccola, versione: m.versionePiccola, ricetta: provino(l), nome: l.nome, acceso: m.ricetta.look == l.id) { applica(l) }
                                .id(l.id)
                                .accessibilityHint(l.nota)
                            if l.id == "originale" {
                                daFoto
                                if let s = m.ricetta.stile {
                                    Provino(sorgente: m.piccola, versione: m.versionePiccola &+ s.hashValue, ricetta: provinoCopiato, nome: "Copiato", acceso: m.ricetta.look == Ricetta.copiato) {
                                        m.cambia { $0.look = Ricetta.copiato; $0.forzaLook = 1 }
                                    }
                                    .id(Ricetta.copiato)
                                }
                            }
                        }
                        ForEach(miei.tutti) { l in
                            Provino(sorgente: m.piccola, versione: m.versionePiccola, ricetta: l.ricetta, nome: l.nome, acceso: false) { applica(l) }
                                .contextMenu { Button("Elimina look", systemImage: "trash", role: .destructive) { miei.elimina(l.id) } }
                        }
                        Button { nome = ""; chiedeNome = true } label: {
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Tema.riempimento)
                                    .overlay(Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(.white)).frame(width: 66, height: 66)
                                Text("Salva il tuo").font(.system(size: 11, weight: .medium)).foregroundStyle(Tema.spento)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                }
                .onAppear { sv.scrollTo(m.ricetta.look, anchor: .center) }
            }
        }
        .padding(.top, 8)
        .onChange(of: riferimento) { _, r in
            guard let r else { return }
            riferimento = nil
            Task { copiaStile(try? await r.loadTransferable(type: Data.self)) }
        }
        .alert("Non riesco a copiare lo stile", isPresented: $fallita) {} message: { Text("Prova con un'altra foto.") }
        .alert("Salva come look", isPresented: $chiedeNome) {
            TextField("Nome", text: $nome)
            Button("Salva") { miei.aggiungi(nome.isEmpty ? "Il mio look" : nome, m.ricetta) }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Comprende look, luce, colore, effetti e cornice.") }
    }

    /// Prende toni e colori da una foto che ti piace.
    @ViewBuilder private var daFoto: some View {
        let etichetta = VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Tema.riempimento)
                .overlay { if copia { ProgressView().tint(.white) } else { Image(systemName: "photo.badge.plus").font(.system(size: 20, weight: .medium)).foregroundStyle(.white) } }
                .frame(width: 66, height: 66).padding(4)
            Text("Da una foto").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.65)).lineLimit(1).frame(width: 74)
        }
        #if targetEnvironment(simulator)
        if let p = Prova.valore("stile") {
            Button { copiaStile(FileManager.default.contents(atPath: p)) } label: { etichetta }.buttonStyle(.plain).accessibilityLabel("Copia lo stile da una foto")
        } else { sceltaFoto(etichetta) }
        #else
        sceltaFoto(etichetta)
        #endif
    }
    private func sceltaFoto(_ e: some View) -> some View {
        PhotosPicker(selection: $riferimento, matching: .images) { e }.buttonStyle(.plain).disabled(copia).accessibilityLabel("Copia lo stile da una foto")
    }

    private func copiaStile(_ d: Data?) {
        guard let d, let s = m.piccola else { fallita = true; return }
        copia = true
        Task {
            let c = await Task.detached(priority: .userInitiated) { () -> Colore? in
                var o = Pellicola.Opzioni()
                o.tetto = s.tetto
                let neutra = Pellicola.condivisa.rendi(s.immagine, Ricetta(), dati: DatiScatto(), o)
                guard let r = Anteprime.piccola(d, lato: 480),
                      let f = Pellicola.condivisa.contesto.createCGImage(neutra, from: neutra.extent.integral, format: .RGBA8, colorSpace: Pellicola.p3) else { return nil }
                return CopiaStile.colore(da: r, per: f)
            }.value
            copia = false
            guard let c else { fallita = true; return }
            m.cambia { r in
                r.look = Ricetta.copiato
                r.stile = c
                r.forzaLook = 1
                r.effetti = Look.trova("originale").effetti(da: r.effetti)
            }
        }
    }

    private var provinoCopiato: Ricetta {
        var r = Ricetta()
        r.look = Ricetta.copiato
        r.stile = m.ricetta.stile
        r.colore = m.ricetta.colore
        return r
    }

    private func provino(_ l: Look) -> Ricetta {
        var r = Ricetta()
        r.look = l.id
        // Il provino mostra il look sulla foto com'è regolata adesso.
        r.colore = m.ricetta.colore
        return r
    }
    private func applica(_ l: Look) {
        m.cambia { r in
            r.look = l.id
            r.forzaLook = 1
            r.effetti = l.effetti(da: r.effetti)
        }
    }
    private func applica(_ l: MioLook) {
        m.cambia { r in
            let z = r.zone
            r = l.ricetta.applicata(a: r)
            r.zone = z
        }
    }
}

private struct Provino: View {
    var sorgente: SorgenteAperta?
    var versione: Int
    var ricetta: Ricetta
    var nome: String
    var acceso: Bool
    var azione: () -> Void
    @State private var immagine: CGImage?

    var body: some View {
        Button(action: azione) {
            VStack(spacing: 3) {
                ZStack {
                    Color(white: 0.14)
                    if let immagine { Image(decorative: immagine, scale: 1).resizable().scaledToFill() }
                }
                .frame(width: 66, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(acceso ? Tema.accento : .clear, lineWidth: 2.5).padding(-4))
                .padding(4)
                Text(nome).font(.system(size: 11, weight: acceso ? .semibold : .medium)).foregroundStyle(acceso ? .white : .white.opacity(0.65)).lineLimit(1).frame(width: 74)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nome)
        .accessibilityAddTraits(acceso ? .isSelected : [])
        .task(id: versione) {
            guard let s = sorgente else { return }
            var r = ricetta
            r.geometria = Geometria()
            r.cornice = .nessuna
            immagine = await FilaProvini.condivisa.fai {
                var o = Pellicola.Opzioni()
                o.lato = 32
                o.tetto = s.tetto
                let i = Pellicola.condivisa.rendi(s.immagine, r, dati: DatiScatto(), o)
                return Pellicola.condivisa.contesto.createCGImage(i, from: i.extent, format: .RGBA8, colorSpace: Pellicola.p3)
            }
        }
    }
}

/// I provini si fanno uno alla volta, così la foto grande non aspetta.
private actor FilaProvini {
    static let condivisa = FilaProvini()
    func fai(_ lavoro: @Sendable () -> CGImage?) -> CGImage? { Task.isCancelled ? nil : lavoro() }
}

// MARK: Luce

struct PannelloLuce: View {
    var m: ModelloEditor
    @State private var parte = 0
    @State private var scelta = "Esposizione"
    @State private var canale = CanaleCurva.luce

    private static let voci: [Regolazione] = [
        Regolazione(nome: "Esposizione", simbolo: "plusminus.circle", campo: \.colore.esposizione, intervallo: -3...3, passo: 0.05, formato: { v in abs(v) < 0.02 ? "0 EV" : (v > 0 ? "+" : "−") + String(format: "%.2f EV", abs(v)).replacingOccurrences(of: ".", with: ",") }),
        Regolazione(nome: "Contrasto", simbolo: "circle.lefthalf.filled", campo: \.colore.contrasto),
        Regolazione(nome: "Alte luci", simbolo: "sun.max", campo: \.colore.luci),
        Regolazione(nome: "Ombre", simbolo: "moon", campo: \.colore.ombre),
        Regolazione(nome: "Bianchi", simbolo: "circle", campo: \.colore.bianchi),
        Regolazione(nome: "Neri", simbolo: "circle.fill", campo: \.colore.neri),
        Regolazione(nome: "Sbiadito", simbolo: "circle.dotted", campo: \.colore.sbiadito, intervallo: 0...1, formato: Regolazione.intero),
        Regolazione(nome: "Chiarezza", simbolo: "triangle.lefthalf.filled", campo: \.effetti.chiarezza),
        Regolazione(nome: "Nitidezza", simbolo: "triangle", campo: \.effetti.nitidezza, intervallo: 0...1, formato: Regolazione.intero),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Sottoschede(nomi: ["Regola", "Curve"], scelta: $parte)
            if parte == 0 { Regolatore(m: m, voci: Self.voci, scelta: $scelta) } else { curve }
            Spacer(minLength: 0)
        }
    }

    private var curve: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                ForEach(CanaleCurva.allCases) { c in
                    Button { canale = c } label: {
                        Circle().fill(colore(c)).frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(.white, lineWidth: canale == c ? 2 : 0).padding(-4))
                            .frame(width: 44, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Curva \(c.nome)")
                }
            }
            EditorCurva(punti: Binding(get: { m.ricetta.colore.curve[canale] }, set: { m.ricetta.colore.curve[canale] = $0 }), colore: colore(canale)) { m.registra() }
                .id(canale)
                .frame(height: 132)
            Button { m.cambia { $0.colore.curve[canale] = Curve.retta } } label: {
                Image(systemName: "arrow.counterclockwise").foregroundStyle(.white).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Azzera la curva")
        }
        .padding(.horizontal, 10)
    }

    private func colore(_ c: CanaleCurva) -> Color {
        switch c {
        case .luce: return .white
        case .rosso: return Color(red: 1, green: 0.38, blue: 0.35)
        case .verde: return Color(red: 0.36, green: 0.86, blue: 0.45)
        case .blu: return Color(red: 0.42, green: 0.62, blue: 1)
        }
    }
}

struct EditorCurva: View {
    @Binding var punti: [PuntoCurva]
    var colore: Color
    var fine: () -> Void
    @State private var preso: Int?

    var body: some View {
        GeometryReader { g in
            let s = g.size
            Canvas { c, s in
                var gr = Path()
                for i in 1..<4 {
                    let t = CGFloat(i) / 4
                    gr.move(to: CGPoint(x: s.width * t, y: 0)); gr.addLine(to: CGPoint(x: s.width * t, y: s.height))
                    gr.move(to: CGPoint(x: 0, y: s.height * t)); gr.addLine(to: CGPoint(x: s.width, y: s.height * t))
                }
                c.stroke(gr, with: .color(.white.opacity(0.13)), lineWidth: 0.6)
                let t = Tabella(punti)
                var p = Path()
                for i in stride(from: 0, through: Int(s.width), by: 2) {
                    let q = CGPoint(x: CGFloat(i), y: s.height * (1 - CGFloat(t(Float(i) / Float(s.width)))))
                    if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                }
                c.stroke(p, with: .color(colore), lineWidth: 2)
                for (i, k) in punti.enumerated() {
                    let q = CGPoint(x: CGFloat(k.x) * s.width, y: (1 - CGFloat(k.y)) * s.height)
                    let r: CGFloat = preso == i ? 8 : 5
                    c.fill(Path(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r)), with: .color(colore))
                }
            }
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle().inset(by: -12))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in muovi(v, s) }
                .onEnded { v in
                    // Un punto trascinato fuori dal riquadro si elimina.
                    if let i = preso, i > 0, i < punti.count - 1, v.location.y < -26 || v.location.y > s.height + 26 { punti.remove(at: i) }
                    preso = nil
                    fine()
                })
        }
        .accessibilityLabel("Curva")
    }

    private func muovi(_ v: DragGesture.Value, _ s: CGSize) {
        let x = Float(min(1, max(0, v.location.x / s.width))), y = Float(min(1, max(0, 1 - v.location.y / s.height)))
        if preso == nil {
            let vicino = punti.indices.min { a, b in distanza(punti[a], v.startLocation, s) < distanza(punti[b], v.startLocation, s) }
            if let vicino, distanza(punti[vicino], v.startLocation, s) < 26 { preso = vicino } else if punti.count < 9 {
                let i = punti.firstIndex { $0.x > x } ?? punti.count - 1
                guard i > 0 else { return }
                punti.insert(PuntoCurva(x, y), at: i)
                preso = i
            }
        }
        guard let i = preso, punti.indices.contains(i) else { return }
        let minX = i == 0 ? 0 : punti[i - 1].x + 0.02, maxX = i == punti.count - 1 ? 1 : punti[i + 1].x - 0.02
        punti[i] = PuntoCurva(min(maxX, max(minX, x)), y)
    }
    private func distanza(_ p: PuntoCurva, _ q: CGPoint, _ s: CGSize) -> CGFloat { hypot(CGFloat(p.x) * s.width - q.x, (1 - CGFloat(p.y)) * s.height - q.y) }
}

// MARK: Colore

struct PannelloColore: View {
    var m: ModelloEditor
    @State private var parte = 0
    @State private var scelta = "Temperatura"
    @State private var tinta = Tinta.arancio
    @State private var cosa = "Tinta"
    @State private var primario = "Rosso, tinta"

    private static let voci: [Regolazione] = [
        Regolazione(nome: "Temperatura", simbolo: "thermometer.medium", campo: \.colore.temperatura),
        Regolazione(nome: "Verde o magenta", simbolo: "drop.halffull", campo: \.colore.verdeMagenta),
        Regolazione(nome: "Saturazione", simbolo: "drop.fill", campo: \.colore.saturazione),
        Regolazione(nome: "Vividezza", simbolo: "rainbow", campo: \.colore.vividezza),
    ]
    private static let primari: [Regolazione] = [
        Regolazione(nome: "Rosso, tinta", simbolo: "paintbrush.fill", colore: .red, campo: \.colore.calibrazione.rossoTinta), Regolazione(nome: "Rosso, forza", simbolo: "drop.fill", colore: .red, campo: \.colore.calibrazione.rossoSat),
        Regolazione(nome: "Verde, tinta", simbolo: "paintbrush.fill", colore: .green, campo: \.colore.calibrazione.verdeTinta), Regolazione(nome: "Verde, forza", simbolo: "drop.fill", colore: .green, campo: \.colore.calibrazione.verdeSat),
        Regolazione(nome: "Blu, tinta", simbolo: "paintbrush.fill", colore: .blue, campo: \.colore.calibrazione.bluTinta), Regolazione(nome: "Blu, forza", simbolo: "drop.fill", colore: .blue, campo: \.colore.calibrazione.bluSat),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Sottoschede(nomi: ["Regola", "Tinte", "Ruote", "Primari"], scelta: $parte)
            switch parte {
            case 0: Regolatore(m: m, voci: Self.voci, scelta: $scelta)
            case 1: tinte
            case 2: ruote
            default: Regolatore(m: m, voci: Self.primari, scelta: $primario)
            }
            Spacer(minLength: 0)
        }
    }

    private var tinte: some View {
        let i = tinta.rawValue
        let voci = [Regolazione(nome: "Tinta", campo: \.colore.bande[i].tinta), Regolazione(nome: "Forza", campo: \.colore.bande[i].saturazione), Regolazione(nome: "Luce", campo: \.colore.bande[i].luce)]
        let v = voci.first { $0.nome == cosa } ?? voci[0]
        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Tinta.allCases) { t in
                    Button { withAnimation(.snappy(duration: 0.2)) { tinta = t } } label: {
                        Circle().fill(Self.campione(t)).frame(width: 26, height: 26)
                            .overlay(Circle().strokeBorder(.white, lineWidth: tinta == t ? 2.5 : 0).padding(-5))
                            .overlay(alignment: .bottom) { if !m.ricetta.colore.bande[t.rawValue].neutra { Circle().fill(.white).frame(width: 4, height: 4).offset(y: 12) } }
                            .frame(maxWidth: .infinity, minHeight: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(Premibile())
                    .accessibilityLabel(t.nome)
                    .accessibilityAddTraits(tinta == t ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14)
            HStack(spacing: 12) {
                Menu {
                    Picker("Cosa cambi", selection: $cosa) { ForEach(voci) { Text($0.nome).tag($0.nome) } }
                } label: {
                    HStack(spacing: 5) {
                        Text(v.nome).font(.system(size: 14, weight: .semibold))
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Tema.spento)
                    }
                    .foregroundStyle(.white).frame(width: 82, height: 34).background(Tema.riempimento, in: Capsule()).frame(height: 44)
                }
                .accessibilityLabel("Cosa cambi: \(v.nome)")
                Ghiera(valore: Binding(get: { Double(m.ricetta[keyPath: v.campo]) }, set: { m.ricetta[keyPath: v.campo] = Float($0) }),
                       intervallo: v.intervallo, passo: v.passo, base: 0, etichetta: "\(tinta.nome), \(v.nome)", testo: v.formato) { m.registra() }
                    .id("\(i)\(v.nome)")
            }
            .padding(.horizontal, 20)
        }
    }

    static func campione(_ t: Tinta) -> Color {
        let a = t.gradi * .pi / 180
        let c = inGamma(simd_clamp(OKLab.a(RGB(0.70, 0.16 * cosf(a), 0.16 * sinf(a))), RGB(repeating: 0), RGB(repeating: 1)))
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }

    private var ruote: some View {
        HStack(spacing: 8) {
            RuotaColore(nome: "Ombre", ruota: Binding(get: { m.ricetta.colore.ruotaOmbre }, set: { m.ricetta.colore.ruotaOmbre = $0 })) { m.registra() }
            RuotaColore(nome: "Mezzi toni", ruota: Binding(get: { m.ricetta.colore.ruotaMedi }, set: { m.ricetta.colore.ruotaMedi = $0 })) { m.registra() }
            RuotaColore(nome: "Alte luci", ruota: Binding(get: { m.ricetta.colore.ruotaLuci }, set: { m.ricetta.colore.ruotaLuci = $0 })) { m.registra() }
        }
        .padding(.horizontal, 14)
    }
}

private struct RuotaColore: View {
    var nome: String
    @Binding var ruota: Ruota
    var fine: () -> Void
    @State private var partenza: Float?
    private let lato: CGFloat = 86

    private static let colori: [Color] = (0...12).map { i in
        let a = Float(i) / 12 * 2 * .pi
        let c = inGamma(simd_clamp(OKLab.a(RGB(0.72, 0.15 * cosf(a), 0.15 * sinf(a))), RGB(repeating: 0), RGB(repeating: 1)))
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().fill(AngularGradient(colors: Self.colori, center: .center))
                Circle().fill(RadialGradient(colors: [Color(white: 0.5), Color(white: 0.5).opacity(0)], center: .center, startRadius: 0, endRadius: lato / 2))
                let a = Double(ruota.tinta) * 2 * .pi, r = Double(ruota.forza) * Double(lato) / 2
                Circle().fill(.white).frame(width: 14, height: 14).shadow(radius: 2).offset(x: cos(a) * r, y: sin(a) * r)
            }
            .frame(width: lato, height: lato)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let x = v.location.x - lato / 2, y = v.location.y - lato / 2
                    let f = min(1, hypot(x, y) / (lato / 2))
                    ruota.forza = f < 0.08 ? 0 : Float(f)
                    var t = atan2(y, x) / (2 * .pi)
                    if t < 0 { t += 1 }
                    ruota.tinta = Float(t)
                }
                .onEnded { _ in fine() })
            .accessibilityLabel("Colore \(nome)")
            // Luminosità della zona: si trascina in orizzontale sul nome.
            Text(ruota.luce == 0 ? nome : "Luce \(ruota.luce > 0 ? "+" : "−")\(Int(abs(ruota.luce) * 100))")
                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                .foregroundStyle(ruota.neutra ? Tema.spento : Tema.accento)
                .frame(maxWidth: .infinity, minHeight: 34).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 4)
                    .onChanged { v in
                        if partenza == nil { partenza = ruota.luce }
                        ruota.luce = min(1, max(-1, ((partenza ?? 0) + Float(v.translation.width) / 120)))
                        if abs(ruota.luce) < 0.04 { ruota.luce = 0 }
                    }
                    .onEnded { _ in partenza = nil; fine() })
                .onTapGesture(count: 2) { ruota = Ruota(); fine() }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: Soggetto e sfondo

struct PannelloSoggetto: View {
    var m: ModelloEditor
    @State private var parte = 0
    @State private var sceltaSfondo = "Sfocatura"
    @State private var sceltaSoggetto = "Luce"

    private static let ev: (Double) -> String = { v in abs(v) < 0.02 ? "0 EV" : (v > 0 ? "+" : "−") + String(format: "%.2f EV", abs(v)).replacingOccurrences(of: ".", with: ",") }
    private static func toni(_ z: WritableKeyPath<Ricetta, Zona>) -> [Regolazione] {
        [
            Regolazione(nome: "Luce", simbolo: "plusminus.circle", campo: z.appending(path: \.luce), intervallo: -3...3, passo: 0.05, formato: ev),
            Regolazione(nome: "Contrasto", simbolo: "circle.lefthalf.filled", campo: z.appending(path: \.contrasto)),
            Regolazione(nome: "Temperatura", simbolo: "thermometer.medium", campo: z.appending(path: \.temperatura)),
            Regolazione(nome: "Saturazione", simbolo: "drop.fill", campo: z.appending(path: \.saturazione)),
        ]
    }
    private static let sfondo = [Regolazione(nome: "Sfocatura", simbolo: "camera.aperture", campo: \.zone.sfocatura, intervallo: 0...1, formato: Regolazione.intero)] + toni(\.zone.sfondo)
    private static let soggetto = toni(\.zone.soggetto)

    var body: some View {
        Group {
            switch m.statoSoggetto {
            case .trovato:
                VStack(spacing: 0) {
                    Sottoschede(nomi: ["Sfondo", "Soggetto"], scelta: $parte)
                    if parte == 0 { Regolatore(m: m, voci: Self.sfondo, scelta: $sceltaSfondo) } else { Regolatore(m: m, voci: Self.soggetto, scelta: $sceltaSoggetto) }
                }
            case .assente:
                VStack(spacing: 8) {
                    Image(systemName: "person.and.background.dotted").font(.system(size: 26)).foregroundStyle(Tema.spento)
                    Text("Qui non trovo un soggetto da separare dallo sfondo.").font(.footnote).foregroundStyle(Tema.spento).multilineTextAlignment(.center).frame(maxWidth: 260)
                }
                .frame(maxHeight: .infinity)
            default:
                VStack(spacing: 10) {
                    ProgressView().tint(.white)
                    Text("Cerco il soggetto…").font(.footnote).foregroundStyle(Tema.spento)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .task { await m.cercaSoggetto(mostra: true) }
    }
}

// MARK: Effetti

struct PannelloEffetti: View {
    var m: ModelloEditor
    @State private var scelta = "Grana"

    private static func voce(_ n: String, _ s: String, _ c: WritableKeyPath<Ricetta, Float>, base: Double = 0) -> Regolazione {
        Regolazione(nome: n, simbolo: s, campo: c, intervallo: 0...1, base: base, formato: Regolazione.intero)
    }
    private static let voci: [Regolazione] = [
        voce("Grana", "circle.hexagongrid.fill", \.effetti.grana), voce("Misura grana", "circle.grid.2x2.fill", \.effetti.granaGrossa, base: 0.35), voce("Alone", "sun.haze.fill", \.effetti.alone), voce("Bagliore", "light.max", \.effetti.bagliore),
        voce("Luce infiltrata", "sun.horizon.fill", \.effetti.infiltrazione), voce("Polvere", "aqi.medium", \.effetti.polvere), voce("Graffi", "scribble", \.effetti.graffi),
        voce("Vignettatura", "smallcircle.filled.circle", \.effetti.vignettatura), voce("Mosso", "wind", \.effetti.mosso),
        Regolazione(nome: "Verso del mosso", simbolo: "angle", campo: \.effetti.mossoAngolo, intervallo: -90...90, passo: 2, formato: { "\(Int($0.rounded()))°".replacingOccurrences(of: "-", with: "−") }),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Regolatore(m: m, voci: Self.voci, scelta: $scelta).padding(.top, 10)
            if ["Luce infiltrata", "Polvere", "Graffi"].contains(scelta) {
                Button { m.cambia { $0.effetti.seme = Int.random(in: 1...9999) } } label: {
                    Label("Cambia disposizione", systemImage: "shuffle").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 30).background(Tema.riempimento, in: Capsule()).frame(height: 36)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: Ritaglio

struct PannelloRitaglio: View {
    var m: ModelloEditor
    @Binding var rapporto: RapportoRitaglio
    var avvisa: (String) -> Void
    @State private var cerca = false
    @State private var trovati: [Inquadratura] = []
    @State private var trovatiPer: CGFloat = 0
    @State private var giroTrovati = 0

    var body: some View {
        VStack(spacing: 6) {
            Ghiera(valore: Binding(get: { Double(m.ricetta.geometria.raddrizza) }, set: { m.ricetta.geometria.raddrizza = Float($0) }),
                   intervallo: -30...30, passo: 0.5, base: 0, ognuno: 10, etichetta: "Raddrizza",
                   testo: { String(format: "%.1f°", $0).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: "-", with: "−") }) { m.registra() }
                .padding(.horizontal, 24)
                .padding(.top, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(RapportoRitaglio.allCases) { r in Etichetta(testo: r.rawValue, accesa: rapporto == r) { scegli(r) } } }.padding(.horizontal, 16)
            }
            HStack(spacing: 10) {
                Button { trova() } label: {
                    HStack(spacing: 8) {
                        if cerca { ProgressView().tint(.white).controlSize(.small) } else { Image(systemName: "viewfinder") }
                        Text("Trova l'inquadratura")
                    }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 16).frame(height: 40).background(Tema.riempimento, in: Capsule())
                }
                .buttonStyle(Premibile(scala: 0.95)).disabled(cerca)
                pulsante("rotate.right", "Ruota") { ruota() }
                pulsante("arrow.left.and.right.righttriangle.left.righttriangle.right", "Specchia") { specchia() }
                pulsante("arrow.counterclockwise", "Azzera") { rapporto = .libero; m.cambia { $0.geometria = Geometria() } }
            }
            .frame(height: 44)
        }
    }

    private func pulsante(_ s: String, _ n: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Image(systemName: s).font(.system(size: 16, weight: .medium)).foregroundStyle(.white).frame(width: 40, height: 40).background(Tema.riempimento, in: Circle()).contentShape(Circle()) }
            .buttonStyle(Premibile()).accessibilityLabel(n)
    }

    private func scegli(_ r: RapportoRitaglio) {
        rapporto = r
        guard let v = r.valore(m.dimensione) else { return }
        let q = v * m.dimensione.height / m.dimensione.width        // in coordinate normalizzate
        let c = m.ricetta.geometria.ritaglio
        // Stessa area circa, stesso centro, dentro la foto.
        var w = (c.width * c.height * q).squareRoot()
        w = min(w, 1, q)
        let h = w / q
        m.cambia { $0.geometria.ritaglio = CGRect(x: min(1 - w, max(0, c.midX - w / 2)), y: min(1 - h, max(0, c.midY - h / 2)), width: w, height: h) }
    }

    private func ruota() {
        rapporto = .libero
        m.cambia { r in
            let c = r.geometria.ritaglio
            r.geometria.quarti = (r.geometria.quarti + (r.geometria.specchio ? 3 : 1)) % 4
            r.geometria.ritaglio = CGRect(x: 1 - c.maxY, y: c.minX, width: c.height, height: c.width)
        }
    }
    private func specchia() {
        m.cambia { r in
            r.geometria.specchio.toggle()
            r.geometria.raddrizza = -r.geometria.raddrizza
            r.geometria.ritaglio.origin.x = 1 - r.geometria.ritaglio.maxX
        }
    }
    private func trova() {
        cerca = true
        let v = rapporto.valore(m.dimensione) ?? (m.ricetta.geometria.ritaglio.width * m.dimensione.width) / (m.ricetta.geometria.ritaglio.height * m.dimensione.height)
        Task {
            // Toccando ancora si passa alla proposta successiva.
            let r = m.ricetta.geometria.ritaglio
            if let n = trovati.firstIndex(where: { Compositore.iou($0.riquadro, r) > 0.99 }), abs(trovatiPer - v) < 0.001 { giroTrovati = (n + 1) % trovati.count } else {
                trovati = await m.trovaRitagli(v)
                trovatiPer = v
                giroTrovati = 0
            }
            if trovati.indices.contains(giroTrovati) {
                let i = trovati[giroTrovati]
                m.cambia { $0.geometria.ritaglio = i.riquadro }
                avvisa(trovati.count > 1 ? "\(i.titolo), \(giroTrovati + 1) di \(trovati.count)" : i.titolo)
            } else { avvisa("Non trovo un ritaglio migliore") }
            cerca = false
        }
    }
}

// MARK: Cornice

struct PannelloCornice: View {
    var m: ModelloEditor
    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Cornice.allCases) { c in
                        let accesa = m.ricetta.cornice == c
                        Button { m.cambia { $0.cornice = c } } label: {
                            VStack(spacing: 6) {
                                IconaCornice(tipo: c).frame(width: 56, height: 66)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(accesa ? Tema.accento : .clear, lineWidth: 2.5).padding(-4))
                                Text(c.nome).font(.system(size: 11, weight: accesa ? .semibold : .medium)).foregroundStyle(accesa ? .white : .white.opacity(0.65))
                            }
                            .padding(.vertical, 5)
                        }
                        .buttonStyle(Premibile(scala: 0.95))
                        .accessibilityLabel("Cornice \(c.nome)")
                        .accessibilityAddTraits(accesa ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 20)
            }
            Toggle(isOn: Binding(get: { m.ricetta.timbroData }, set: { v in m.cambia { $0.timbroData = v } })) {
                Text(m.ricetta.cornice == .bianco ? "Data scritta sul bordo" : "Data stampata sulla foto").font(.system(size: 16)).foregroundStyle(.white)
            }
            .tint(Tema.verde)
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
    }
}

private struct IconaCornice: View {
    var tipo: Cornice
    var body: some View {
        let foto = LinearGradient(colors: [Color(red: 0.55, green: 0.70, blue: 0.82), Color(red: 0.86, green: 0.78, blue: 0.64), Color(red: 0.40, green: 0.46, blue: 0.40)], startPoint: .top, endPoint: .bottom)
        ZStack {
            switch tipo {
            case .nessuna: Rectangle().fill(foto)
            case .semplice: Rectangle().fill(.white); Rectangle().fill(foto).padding(4)
            case .bianco: Rectangle().fill(Color(red: 0.975, green: 0.97, blue: 0.955)); Rectangle().fill(foto).padding(EdgeInsets(top: 5, leading: 5, bottom: 17, trailing: 5))
            case .carta: Rectangle().fill(Color(red: 0.90, green: 0.875, blue: 0.82)); Rectangle().fill(foto).padding(8)
            case .nero: Rectangle().fill(Color(white: 0.03)); Rectangle().fill(.white).padding(5); Rectangle().fill(foto).padding(6)
            case .negativo:
                Rectangle().fill(Color(red: 0.12, green: 0.09, blue: 0.08))
                Rectangle().fill(foto).padding(.horizontal, 11).padding(.vertical, 3)
                HStack { fori; Spacer(); fori }.padding(.horizontal, 3)
            case .dati:
                Rectangle().fill(.white)
                Rectangle().fill(foto).padding(EdgeInsets(top: 3, leading: 3, bottom: 16, trailing: 3))
                VStack(alignment: .leading, spacing: 2) { Spacer(); Capsule().fill(.black).frame(width: 22, height: 2.5); Capsule().fill(.gray).frame(width: 32, height: 2) }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(5)
            }
        }
    }
    private var fori: some View { VStack(spacing: 5) { ForEach(0..<7, id: \.self) { _ in RoundedRectangle(cornerRadius: 1).fill(.white.opacity(0.9)).frame(width: 5, height: 4) } } }
}
