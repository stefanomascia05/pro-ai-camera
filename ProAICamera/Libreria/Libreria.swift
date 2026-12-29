import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct Libreria: View {
    @Environment(Archivio.self) private var archivio
    @Environment(\.dismiss) private var chiudi
    @State private var scegliendo = false
    @State private var scelte: Set<UUID> = []
    @State private var aperta: Foto?
    @State private var insieme: [UUID] = []         // le altre foto che ricevono le stesse modifiche
    @State private var daImportare: [PhotosPickerItem] = []
    @State private var chiedeElimina = false
    @State private var occupato = false
    @State private var messaggio: String?
    @State private var posizione = ScrollPosition(edge: .top)
    @State private var scorsa = false

    var body: some View {
        NavigationStack {
            grigliaFerma
            .navigationTitle(scegliendo ? (scelte.isEmpty ? "Seleziona" : (scelte.count == 1 ? "1 selezionata" : "\(scelte.count) selezionate")) : "Le tue foto")
            .toolbarTitleDisplayMode(.inline)
            .toolbar { barra }
            .overlay(alignment: .top) {
                if let l = archivio.inLavoro { Avviso(testo: "Applico le modifiche: \(l.fatte) di \(l.totali)").padding(.top, 8) }
            }
            .animation(.snappy, value: archivio.inLavoro == nil)
            .overlay(alignment: .top) { if let messaggio { Avviso(testo: messaggio).padding(.top, 8) } }
        }
        .onChange(of: daImportare) { _, v in if !v.isEmpty { importa(v) } }
        .fullScreenCover(item: $aperta) { f in VistaEditor(foto: f, insieme: insieme) }
        .onChange(of: aperta) { _, a in if a == nil { insieme = [] } }
        .confirmationDialog(scelte.count == 1 ? "Eliminare questa foto dall'app?" : "Eliminare \(scelte.count) foto dall'app?", isPresented: $chiedeElimina, titleVisibility: .visible) {
            Button("Elimina", role: .destructive) {
                archivio.elimina(scelte)
                scelte = []
                scegliendo = false
            }
        } message: { Text("Originali e modifiche non si possono recuperare. Le copie già in Foto restano.") }
        .onAppear {
            #if targetEnvironment(simulator)
            if Prova.valore("scheda") != nil { aperta = archivio.foto.dropFirst(Int(Prova.valore("indice") ?? "0") ?? 0).first }
            #endif
        }
    }

    @ToolbarContentBuilder private var barra: some ToolbarContent {
        if scegliendo {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { scegliendo = false; scelte = [] } }
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Salva in Foto", systemImage: "square.and.arrow.down") { salva() }.disabled(scelte.isEmpty || occupato)
                Spacer()
                if occupato { ProgressView() } else {
                    Button("Modifica insieme", systemImage: "slider.horizontal.3") { modificaInsieme() }.disabled(scelte.isEmpty || archivio.inLavoro != nil)
                }
                Spacer()
                Button("Elimina", systemImage: "trash", role: .destructive) { chiedeElimina = true }.disabled(scelte.isEmpty || occupato)
            }
        } else {
            ToolbarItem(placement: .cancellationAction) { Button("Torna alla fotocamera", systemImage: "xmark") { chiudi() } }
            ToolbarItemGroup(placement: .primaryAction) {
                PhotosPicker(selection: $daImportare, maxSelectionCount: 30, matching: .images, preferredItemEncoding: .current) { Label("Importa da Foto", systemImage: "plus") }
                if !archivio.foto.isEmpty { Button("Seleziona") { scelte = []; scegliendo = true } }
            }
        }
    }

    private var nessuna: Bool { archivio.foto.isEmpty && archivio.inArrivo == 0 }

    /// All'apertura la barra può arrivare dopo la griglia e coprirne la prima fila: finché non scorri tu, resta in cima.
    private var grigliaFerma: some View {
        griglia
            .scrollPosition($posizione)
            .onScrollPhaseChange { _, f in if f != .idle { scorsa = true } }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                if !scorsa && y > 0.5 { posizione.scrollTo(edge: .top) }
            }
            .overlay { if nessuna { vuota } }      // per ultima: anche lei contiene uno scorrimento
    }

    private var griglia: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                ForEach(0..<archivio.inArrivo, id: \.self) { _ in
                    Color(white: 0.1).aspectRatio(1, contentMode: .fit).overlay(ProgressView().tint(.white))
                }
                ForEach(archivio.foto) { f in
                    Button { tocca(f) } label: { Casella(foto: f, scelta: scegliendo ? scelte.contains(f.id) : nil) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Foto del \(f.dati.data.formatted(date: .long, time: .shortened))")
                        .accessibilityAddTraits(scelte.contains(f.id) ? .isSelected : [])
                        .accessibilityIdentifier("foto")
                        .contextMenu {
                            if !scegliendo {
                                Button("Modifica", systemImage: "slider.horizontal.3") { aperta = f }
                                Button("Salva in Foto", systemImage: "square.and.arrow.down") { scelte = [f.id]; salva() }
                                Button("Elimina", systemImage: "trash", role: .destructive) { scelte = [f.id]; chiedeElimina = true }
                            }
                        }
                }
            }
        }
    }

    private var vuota: some View {
        ContentUnavailableView {
            Label("Ancora nessuna foto", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text("Scatta con la fotocamera o importa una foto da modificare.")
        } actions: {
            PhotosPicker("Importa da Foto", selection: $daImportare, maxSelectionCount: 30, matching: .images, preferredItemEncoding: .current)
                .buttonStyle(.borderedProminent).tint(Tema.accento).buttonBorderShape(.capsule).foregroundStyle(.black)
        }
    }

    private func tocca(_ f: Foto) {
        if scegliendo {
            if scelte.contains(f.id) { scelte.remove(f.id) } else { scelte.insert(f.id) }
        } else { aperta = f }
    }

    /// Apre la prima foto scelta: quello che ci fai vale per tutte.
    private func modificaInsieme() {
        let f = archivio.foto.filter { scelte.contains($0.id) }
        guard let prima = f.first else { return }
        insieme = f.dropFirst().map(\.id)
        scegliendo = false
        scelte = []
        aperta = prima
    }

    private func importa(_ v: [PhotosPickerItem]) {
        daImportare = []
        Task {
            var fallite = 0
            for i in v {
                guard let d = try? await i.loadTransferable(type: Data.self), let s = CGImageSourceCreateWithData(d as CFData, nil),
                      let t = (CGImageSourceGetType(s) as String?).flatMap({ UTType($0) }) else { fallite += 1; continue }
                var r = Ricetta()
                r.effetti.seme = Int.random(in: 1...9999)
                if await archivio.aggiungi(d, estensione: t.preferredFilenameExtension ?? "jpg", raw: t.conforms(to: .rawImage), ricetta: r) == nil { fallite += 1 }
            }
            if fallite > 0 { avvisa(fallite == 1 ? "Una foto non si è aperta" : "\(fallite) foto non si sono aperte") }
        }
    }

    private func salva() {
        let f = archivio.foto.filter { scelte.contains($0.id) }
        occupato = true
        Task {
            do {
                for i in f { try await Esportazione.inFoto(i) }
                avvisa(f.count == 1 ? "Salvata in Foto" : "\(f.count) foto salvate in Foto")
                scegliendo = false
                scelte = []
            } catch { avvisa(error.localizedDescription) }
            occupato = false
        }
    }

    private func avvisa(_ t: String) {
        withAnimation { messaggio = t }
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if messaggio == t { withAnimation { messaggio = nil } }
        }
    }
}

private struct Casella: View {
    @Environment(Archivio.self) private var archivio
    var foto: Foto
    var scelta: Bool?
    @State private var immagine: UIImage?

    var body: some View {
        Color(white: 0.09)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                // Le foto con cornice si vedono intere, le altre riempiono la casella.
                if let immagine {
                    if foto.ricetta.cornice == .nessuna { Image(uiImage: immagine).resizable().scaledToFill() } else { Image(uiImage: immagine).resizable().scaledToFit().padding(7) }
                }
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                if foto.raw { Text("RAW").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3).background(.black.opacity(0.5), in: Capsule()).padding(6) }
            }
            .overlay(alignment: .bottomTrailing) {
                if let scelta {
                    Image(systemName: scelta ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(.white, scelta ? Color.blue : .clear).shadow(radius: 2).padding(6)
                }
            }
            .opacity(scelta == true ? 0.75 : 1)
            .contentShape(Rectangle())
            .task(id: "\(foto.id)-\(foto.versione)") { immagine = await archivio.miniatura(foto) }
    }
}
