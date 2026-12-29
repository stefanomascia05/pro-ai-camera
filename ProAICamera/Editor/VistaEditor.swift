import SwiftUI
import CoreImage

enum Scheda: String, CaseIterable, Identifiable {
    case look, luce, colore, soggetto, effetti, ritaglio, cornice
    var id: String { rawValue }
    var nome: String { ["look": "Look", "luce": "Luce", "colore": "Colore", "soggetto": "Soggetto", "effetti": "Effetti", "ritaglio": "Ritaglio", "cornice": "Cornice"][rawValue]! }
    var simbolo: String {
        ["look": "camera.filters", "luce": "sun.max", "colore": "paintpalette", "soggetto": "person.and.background.dotted", "effetti": "sparkles", "ritaglio": "crop.rotate", "cornice": "photo.artframe"][rawValue]!
    }
}

struct VistaEditor: View {
    @Environment(Archivio.self) private var archivio
    @Environment(\.dismiss) private var chiudi
    @State private var m: ModelloEditor
    @State private var scheda: Scheda = .look
    @State private var zoom: CGFloat = 1
    @State private var zoomPartenza: CGFloat?
    @State private var sposta: CGSize = .zero
    @State private var spostaPartenza: CGSize?
    @State private var messaggio: String?
    @State private var occupato = false
    @State private var condividi: FileCondiviso?
    @State private var chiedeElimina = false
    @State private var chiedeSalva = false
    @Namespace private var spazio
    @State private var rapporto: RapportoRitaglio = .libero
    @State private var chiusura = false

    static var appunti: Ricetta?

    /// Altre foto selezionate che riceveranno le stesse modifiche.
    private let altre: [UUID]
    @State private var chiedeTutte = false
    @State private var preparaLUT = false

    init(foto: Foto, insieme altre: [UUID] = []) {
        _m = State(initialValue: ModelloEditor(foto))
        self.altre = altre
    }

    var body: some View {
        VStack(spacing: 0) {
            barra
            area
            pannello
                .frame(height: 172)
                .frame(maxWidth: .infinity)
            schede
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
        .task { await m.apri() }
        .onChange(of: m.statoRAW) { _, s in if s == .fallito { avvisa("Il RAW non si apre: uso la versione dell'iPhone. (\(Negativo.diagnosi))", 8) } }
        .onChange(of: scheda) { _, s in
            m.ritagliando = s == .ritaglio
            withAnimation(.snappy) { zoom = 1; sposta = .zero }
        }
        .sheet(item: $condividi) { f in FoglioCondivisione(file: f.urls).presentationDetents([.medium, .large]) }
        .confirmationDialog("Applicare a tutte?", isPresented: $chiedeTutte, titleVisibility: .visible) {
            Button("Applica a \(altre.count + 1) foto") { esci(confermato: true) }
        } message: {
            let n = giaModificate
            Text(n == 1 ? "Una delle altre foto ha già delle modifiche: verranno sostituite. Il ritaglio resta il suo." : "\(n) delle altre foto hanno già delle modifiche: verranno sostituite. Ritagli esclusi.")
        }
        .confirmationDialog("Eliminare questa foto dall'app?", isPresented: $chiedeElimina, titleVisibility: .visible) {
            Button("Elimina", role: .destructive) {
                archivio.elimina([m.foto.id])
                chiudi()
            }
        } message: { Text("L'originale e le modifiche non si possono recuperare. Le copie già in Foto restano.") }
        .confirmationDialog("Vuoi salvare le modifiche?", isPresented: $chiedeSalva, titleVisibility: .visible) {
            Button("Salva modifiche") { esci() }
            Button("Elimina modifiche", role: .destructive) { chiudi() }
            Button("Continua a modificare", role: .cancel) {}
        }
        .onAppear {
            #if targetEnvironment(simulator)
            if let s = Prova.valore("scheda").flatMap(Scheda.init(rawValue:)) { scheda = s }
            #endif
        }
    }

    // MARK: Barra in alto

    private var barra: some View {
        GruppoVetro {
            HStack(spacing: 10) {
                PulsanteTondo(simbolo: "xmark", nome: "Chiudi") {
                    m.registra()
                    if m.modificata { chiedeSalva = true } else { chiudi() }
                }
                HStack(spacing: 0) {
                    icona("arrow.uturn.backward", "Annulla", attiva: m.puoAnnullare) { m.annulla() }
                    icona("arrow.uturn.forward", "Ripeti", attiva: m.puoRipetere) { m.ripeti() }
                }
                .padding(.horizontal, 3)
                .vetro(in: Capsule())
                Spacer()
                HStack(spacing: 0) {
                    Menu {
                        Button("Salva in Foto", systemImage: "square.and.arrow.down") { salvaInFoto() }
                        Button("Condividi", systemImage: "square.and.arrow.up") { condividiFile() }
                    } label: {
                        Group { if occupato { ProgressView().tint(.white) } else { Image(systemName: "square.and.arrow.up").offset(y: -1) } }
                            .font(.system(size: 17, weight: .medium)).foregroundStyle(.white).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .disabled(occupato)
                    .accessibilityLabel("Esporta")
                    Menu {
                        if let f = archivio.foto.first(where: { $0.id == m.foto.id }) {
                            Button(f.preferita ? "Togli dalle preferite" : "Aggiungi alle preferite", systemImage: f.preferita ? "heart.slash" : "heart") { archivio.preferita([f.id], !f.preferita) }
                        }
                        Button("Copia modifiche", systemImage: "doc.on.doc") { Self.appunti = m.ricetta; avvisa("Modifiche copiate") }
                        Button("Incolla modifiche", systemImage: "doc.on.clipboard") { incolla() }.disabled(Self.appunti == nil)
                        Button("Esporta look come LUT", systemImage: "cube") { condividiLUT() }.disabled(preparaLUT)
                        Button("Torna all'originale", systemImage: "arrow.counterclockwise") { m.cambia { $0 = Ricetta() } }
                        Divider()
                        Button("Elimina foto", systemImage: "trash", role: .destructive) { chiedeElimina = true }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 17, weight: .medium)).foregroundStyle(.white).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Altro")
                }
                .padding(.horizontal, 3)
                .vetro(in: Capsule())
                PulsanteTondo(simbolo: "checkmark", nome: altre.isEmpty ? "Salva e chiudi" : "Applica a tutte", attivo: true) { esci() }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .frame(height: 56)
    }

    private func icona(_ s: String, _ n: String, attiva: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(attiva ? 1 : 0.3)).frame(width: 42, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!attiva).accessibilityLabel(n)
    }

    /// Dice su quali dati stai lavorando; un tocco passa dal RAW alla versione dell'iPhone e viceversa.
    private var sorgenteRAW: some View {
        let raw = m.statoRAW == .sviluppo || (m.statoRAW == .pronto && !m.ricetta.usaElaborata)
        return Button { if m.statoRAW == .pronto { m.cambiaSorgente() } } label: {
            HStack(spacing: 6) {
                if m.statoRAW == .sviluppo { ProgressView().controlSize(.mini).tint(.white) } else if raw { Circle().fill(Tema.accento).frame(width: 7, height: 7) }
                Text(raw ? "RAW" : "HEIC").font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 13).frame(height: 32)
            .vetro(in: Capsule())
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(raw ? "Stai modificando il RAW" : "Stai modificando la versione dell'iPhone")
        .accessibilityHint("Tocca per cambiare")
    }

    // MARK: Immagine

    private var area: some View {
        GeometryReader { g in
            ZStack {
                VistaMetal(immagine: m.resa, zoom: zoom, sposta: sposta, margine: m.ritagliando ? 26 : 6)
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel("Foto in modifica")
                if m.resa == nil && m.errore == nil { ProgressView().tint(.white) }
                if let e = m.errore { Text(e).foregroundStyle(.secondary) }
                if m.ritagliando, m.resa != nil {
                    RiquadroRitaglio(ritaglio: Binding(get: { m.ricetta.geometria.ritaglio }, set: { m.ricetta.geometria.ritaglio = $0 }),
                                     immagine: m.dimensione, area: g.size, margine: 26, rapporto: rapporto.valore(m.dimensione)) { m.registra() }
                }
                if !altre.isEmpty && messaggio == nil {
                    Text("Vale per \(altre.count + 1) foto").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 32).vetro(in: Capsule(), tocco: false)
                        .frame(maxHeight: .infinity, alignment: .top).padding(.top, 6)
                }
                if m.statoRAW != .assente && !m.ritagliando { sorgenteRAW.padding(.leading, 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
                if let messaggio { VStack { Avviso(testo: messaggio); Spacer() }.padding(.top, 10) }
            }
            .contentShape(Rectangle())
            .gesture(MagnifyGesture()
                .onChanged { v in
                    guard !m.ritagliando else { return }
                    if zoomPartenza == nil { zoomPartenza = zoom }
                    zoom = min(8, max(1, (zoomPartenza ?? 1) * v.magnification))
                }
                .onEnded { _ in zoomPartenza = nil; if zoom <= 1.02 { withAnimation(.snappy) { zoom = 1; sposta = .zero } } })
            .simultaneousGesture(DragGesture(minimumDistance: 6)
                .onChanged { v in
                    guard !m.ritagliando, zoom > 1 else { return }
                    if spostaPartenza == nil { spostaPartenza = sposta }
                    let p = spostaPartenza ?? .zero
                    let lx = g.size.width * (zoom - 1) / 2, ly = g.size.height * (zoom - 1) / 2
                    sposta = CGSize(width: min(lx, max(-lx, p.width + v.translation.width)), height: min(ly, max(-ly, p.height + v.translation.height)))
                }
                .onEnded { _ in spostaPartenza = nil })
            // Tieni premuto per rivedere l'originale.
            .onLongPressGesture(minimumDuration: 0.18, maximumDistance: 8, perform: { if !m.ritagliando { m.confronto = true } }, onPressingChanged: { giu in if !giu { m.confronto = false } })
        }
        .clipped()
    }

    // MARK: Pannelli

    @ViewBuilder private var pannello: some View {
        switch scheda {
        case .look: PannelloLook(m: m)
        case .luce: PannelloLuce(m: m)
        case .colore: PannelloColore(m: m)
        case .soggetto: PannelloSoggetto(m: m)
        case .effetti: PannelloEffetti(m: m)
        case .ritaglio: PannelloRitaglio(m: m, rapporto: $rapporto) { avvisa($0) }
        case .cornice: PannelloCornice(m: m)
        }
    }

    private var schede: some View {
        HStack(spacing: 0) {
            ForEach(Scheda.allCases) { s in
                let accesa = scheda == s
                Button { withAnimation(.snappy(duration: 0.28)) { scheda = s } } label: {
                    VStack(spacing: 2) {
                        Image(systemName: s.simbolo).font(.system(size: 18, weight: .medium)).symbolVariant(accesa ? .fill : .none).frame(height: 23)
                        Text(s.nome).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(accesa ? Tema.accento : .white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background { if accesa { Capsule().fill(.white.opacity(0.16)).matchedGeometryEffect(id: "scheda", in: spazio) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.nome)
                .accessibilityAddTraits(accesa ? .isSelected : [])
            }
        }
        .padding(4)
        .vetro(in: Capsule())
        .padding(.horizontal, 14)
        .padding(.top, 6)
    }

    // MARK: Azioni

    private var giaModificate: Int {
        archivio.foto.filter { f in
            var r = f.ricetta, vuota = Ricetta()
            r.geometria = Geometria()
            r.usaElaborata = false
            vuota.effetti.seme = r.effetti.seme
            return altre.contains(f.id) && r != vuota
        }.count
    }

    private func esci(confermato: Bool = false) {
        guard !chiusura else { return }
        m.registra()
        if !altre.isEmpty && !confermato && giaModificate > 0 {
            chiedeTutte = true
            return
        }
        chiusura = true
        if !altre.isEmpty {
            let r = m.ricetta, a = altre
            Task { await archivio.applica(r, a: a) }
        }
        if m.modificata {
            let f = m.daSalvare()
            Task { await archivio.aggiorna(f) }
        }
        chiudi()
    }

    private func incolla() {
        guard let a = Self.appunti else { return }
        m.cambia { r in
            r = a.applicata(a: r)
        }
        if m.ricetta.zone.attive { Task { await m.cercaSoggetto() } }
    }

    /// Look, intensità, luce e colore in un file per i programmi video. Grana, aloni e zone non possono starci.
    private func condividiLUT() {
        m.registra()
        preparaLUT = true
        let r = m.ricetta, nome = r.look == "originale" ? "Pro AI Camera" : (r.look == Ricetta.copiato ? "Stile copiato" : Look.trova(r.look).nome)
        Task {
            let u = await Task.detached(priority: .userInitiated) { () -> URL? in
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(nome).cube")
                return (try? EsportaLUT.cubo(r, nome: nome).write(to: u)) == nil ? nil : u
            }.value
            preparaLUT = false
            if let u { condividi = FileCondiviso(url: u) } else { avvisa("Non riesco a creare il file.") }
        }
    }

    private func avvisa(_ t: String, _ secondi: Double = 1.8) {
        withAnimation { messaggio = t }
        #if targetEnvironment(simulator)
        let secondi = Prova.valore("importa") == nil ? secondi : 15     // le prove leggono lo schermo con calma
        #endif
        Task {
            try? await Task.sleep(for: .seconds(secondi))
            if messaggio == t { withAnimation { messaggio = nil } }
        }
    }

    private func esporta(_ fai: @escaping (Foto) async throws -> Void) {
        m.registra()
        occupato = true
        let f = m.daSalvare()
        Task {
            do { try await fai(f) } catch { avvisa(error.localizedDescription, 4) }
            occupato = false
        }
    }
    private func salvaInFoto() { esporta { f in try await Esportazione.inFoto(f); avvisa("Salvata in Foto") } }
    private func condividiFile() { esporta { f in condividi = FileCondiviso(url: try await Esportazione.file(f)) } }
}

struct FileCondiviso: Identifiable {
    let id = UUID()
    var urls: [URL]
    init(url: URL) { urls = [url] }
    init(urls: [URL]) { self.urls = urls }
}

struct FoglioCondivisione: UIViewControllerRepresentable {
    var file: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: file, applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

// MARK: Ritaglio

enum RapportoRitaglio: String, CaseIterable, Identifiable {
    case libero = "Libero", originale = "Originale", quattro5 = "4:5", tre4 = "3:4", due3 = "2:3", nove16 = "9:16", uno1 = "1:1", sedici9 = "16:9", tre2 = "3:2", quattro3 = "4:3"
    var id: String { rawValue }
    /// Larghezza / altezza in pixel; nil = libero.
    func valore(_ d: CGSize) -> CGFloat? {
        switch self {
        case .libero: return nil
        case .originale: return d.width / max(1, d.height)
        case .quattro5: return 4 / 5.0
        case .tre4: return 3 / 4.0
        case .due3: return 2 / 3.0
        case .nove16: return 9 / 16.0
        case .uno1: return 1
        case .sedici9: return 16 / 9.0
        case .tre2: return 3 / 2.0
        case .quattro3: return 4 / 3.0
        }
    }
}

struct RiquadroRitaglio: View {
    @Binding var ritaglio: CGRect
    var immagine: CGSize
    var area: CGSize
    var margine: CGFloat
    var rapporto: CGFloat?
    var fine: () -> Void
    @State private var partenza: CGRect?

    private var foto: CGRect {
        let k = min((area.width - 2 * margine) / immagine.width, (area.height - 2 * margine) / immagine.height)
        let w = immagine.width * k, h = immagine.height * k
        return CGRect(x: (area.width - w) / 2, y: (area.height - h) / 2, width: w, height: h)
    }

    var body: some View {
        let f = foto
        let r = CGRect(x: f.minX + ritaglio.minX * f.width, y: f.minY + ritaglio.minY * f.height, width: ritaglio.width * f.width, height: ritaglio.height * f.height)
        ZStack(alignment: .topLeading) {
            Path { p in p.addRect(CGRect(origin: .zero, size: area)); p.addRect(r) }
                .fill(Color.black.opacity(0.6), style: FillStyle(eoFill: true)).allowsHitTesting(false)
            Path { p in
                for t in [1 / 3.0, 2 / 3.0] as [CGFloat] {
                    p.move(to: CGPoint(x: r.minX + r.width * t, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + r.width * t, y: r.maxY))
                    p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * t)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * t))
                }
            }.stroke(.white.opacity(0.35), lineWidth: 0.6).allowsHitTesting(false)
            Rectangle().strokeBorder(.white.opacity(0.9), lineWidth: 1).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY).allowsHitTesting(false)
            Angoli(braccio: 24).stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .square, lineJoin: .miter)).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY).allowsHitTesting(false)
            // Sposta
            Color.clear.contentShape(Rectangle()).frame(width: max(1, r.width - 44), height: max(1, r.height - 44)).offset(x: r.minX + 22, y: r.minY + 22)
                .gesture(DragGesture().onChanged { v in
                    let p = partenza ?? ritaglio
                    partenza = p
                    ritaglio.origin.x = min(1 - p.width, max(0, p.minX + v.translation.width / f.width))
                    ritaglio.origin.y = min(1 - p.height, max(0, p.minY + v.translation.height / f.height))
                }.onEnded { _ in partenza = nil; fine() })
            // Angoli e lati
            ForEach(Array(maniglie.enumerated()), id: \.offset) { _, m in
                Color.clear.contentShape(Rectangle())
                    .frame(width: m.0 == 0 ? max(20, r.width - 88) : 44, height: m.1 == 0 ? max(20, r.height - 88) : 44)
                    .position(x: r.midX + CGFloat(m.0) * r.width / 2, y: r.midY + CGFloat(m.1) * r.height / 2)
                    .gesture(DragGesture().onChanged { v in tira(m.0, m.1, v.translation, f) }.onEnded { _ in partenza = nil; fine() })
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
    }

    private var maniglie: [(Int, Int)] { rapporto == nil ? [(0, -1), (0, 1), (-1, 0), (1, 0), (-1, -1), (1, -1), (-1, 1), (1, 1)] : [(-1, -1), (1, -1), (-1, 1), (1, 1)] }

    private func tira(_ sx: Int, _ sy: Int, _ t: CGSize, _ f: CGRect) {
        let p = partenza ?? ritaglio
        if partenza == nil { partenza = p }
        let minimo: CGFloat = 0.08
        var x0 = p.minX, x1 = p.maxX, y0 = p.minY, y1 = p.maxY
        let dx = t.width / f.width, dy = t.height / f.height
        if sx < 0 { x0 = min(x1 - minimo, max(0, x0 + dx)) } else if sx > 0 { x1 = max(x0 + minimo, min(1, x1 + dx)) }
        if sy < 0 { y0 = min(y1 - minimo, max(0, y0 + dy)) } else if sy > 0 { y1 = max(y0 + minimo, min(1, y1 + dy)) }
        if let rapporto {
            // Con il rapporto bloccato comanda il lato che si è mosso di più, senza uscire dalla foto.
            let q = rapporto * immagine.height / immagine.width
            var w = max(x1 - x0, (y1 - y0) * q)
            let maxW = min(sx < 0 ? p.maxX : 1 - p.minX, (sy < 0 ? p.maxY : 1 - p.minY) * q)
            w = min(maxW, max(minimo, w))
            let h = w / q
            if sx < 0 { x0 = p.maxX - w; x1 = p.maxX } else { x0 = p.minX; x1 = p.minX + w }
            if sy < 0 { y0 = p.maxY - h; y1 = p.maxY } else { y0 = p.minY; y1 = p.minY + h }
        }
        ritaglio = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
}
