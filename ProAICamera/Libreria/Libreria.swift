import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct Libreria: View {
    private enum Vista: Hashable { case tutte, preferite, album }

    @Environment(Archivio.self) private var archivio
    @Environment(\.dismiss) private var chiudi
    @State private var vista = Vista.tutte
    @State private var percorso: [UUID] = []
    @State private var scegliendo = false
    @State private var scelte: Set<UUID> = []
    @State private var aperta: Foto?
    @State private var insieme: [UUID] = []         // le altre foto che ricevono le stesse modifiche
    @State private var daImportare: [PhotosPickerItem] = []
    @State private var chiedeElimina = false
    @State private var occupato = false
    @State private var messaggio: String?
    @State private var chiedeAlbum = false
    @State private var perAlbum: Set<UUID> = []     // foto da mettere nell'album che sta per nascere
    @State private var chiedeNome = false
    @State private var chiedeEliminaAlbum = false
    @State private var chiedeEliminaAlbum2 = false
    @State private var nome = ""

    var body: some View {
        NavigationStack(path: $percorso) {
            Group {
                switch vista {
                case .tutte: pagina(archivio.foto, "Le tue foto", nil)
                case .preferite: pagina(archivio.foto.filter(\.preferita), "Preferite", nil)
                case .album: raccoglitori
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !scegliendo {
                    Segmenti(voci: [(Vista.tutte, "Tutte"), (.preferite, "Preferite"), (.album, "Album")], scelta: $vista).padding(.bottom, 6)
                }
            }
            .navigationDestination(for: UUID.self) { id in
                pagina(archivio.foto.filter { $0.album.contains(id) }, archivio.album.first { $0.id == id }?.nome ?? "", id)
            }
        }
        .onChange(of: daImportare) { _, v in if !v.isEmpty { importa(v) } }
        .onChange(of: percorso) { finisci() }
        .onChange(of: vista) { finisci() }
        .fullScreenCover(item: $aperta) { f in VistaEditor(foto: f, insieme: insieme) }
        .onChange(of: aperta) { _, a in if a == nil { insieme = [] } }
        .confirmationDialog(scelte.count == 1 ? "Eliminare questa foto dall'app?" : "Eliminare \(scelte.count) foto dall'app?", isPresented: $chiedeElimina, titleVisibility: .visible) {
            Button("Elimina", role: .destructive) {
                archivio.elimina(scelte)
                finisci()
            }
        } message: { Text("Originali e modifiche non si possono recuperare. Le copie già in Foto restano.") }
        .confirmationDialog("Eliminare l'album?", isPresented: $chiedeEliminaAlbum, titleVisibility: .visible) {
            Button("Elimina album", role: .destructive) { eliminaAlbum() }
        } message: { Text("Le foto restano nella libreria.") }
        .alert("Eliminare l'album?", isPresented: $chiedeEliminaAlbum2) {
            Button("Elimina album", role: .destructive) { eliminaAlbum() }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Le foto restano nella libreria.") }
        .alert("Nuovo album", isPresented: $chiedeAlbum) {
            TextField("Nome", text: $nome)
            Button("Crea") {
                let a = archivio.creaAlbum(nome)
                if !perAlbum.isEmpty {
                    archivio.metti(perAlbum, in: a.id)
                    avvisa("Aggiunte a \(a.nome)")
                }
                finisci()
            }
            Button("Annulla", role: .cancel) {}
        }
        .alert("Rinomina album", isPresented: $chiedeNome) {
            TextField("Nome", text: $nome)
            Button("Salva") { if let a = percorso.last { archivio.rinomina(a, nome) } }
            Button("Annulla", role: .cancel) {}
        }
        .onAppear {
            #if targetEnvironment(simulator)
            if Prova.valore("scheda") != nil { aperta = archivio.foto.dropFirst(Int(Prova.valore("indice") ?? "0") ?? 0).first }
            #endif
        }
    }

    private func eliminaAlbum() {
        guard let a = percorso.last else { return }
        percorso = []
        archivio.eliminaAlbum(a)
    }

    private func finisci() {
        scegliendo = false
        scelte = []
    }

    // MARK: Pagine

    private func pagina(_ elenco: [Foto], _ titolo: String, _ album: UUID?) -> some View {
        let inArrivo = album == nil && vista == .tutte ? archivio.inArrivo : 0
        return GrigliaFerma(vuota: elenco.isEmpty && inArrivo == 0) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                ForEach(0..<inArrivo, id: \.self) { _ in
                    Color(white: 0.1).aspectRatio(1, contentMode: .fit).overlay(ProgressView().tint(.white))
                }
                ForEach(elenco) { f in
                    Button { tocca(f) } label: { Casella(foto: f, scelta: scegliendo ? scelte.contains(f.id) : nil) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Foto del \(f.dati.data.formatted(date: .long, time: .shortened))")
                        .accessibilityValue(f.preferita ? "Preferita" : "")
                        .accessibilityAddTraits(scelte.contains(f.id) ? .isSelected : [])
                        .accessibilityIdentifier("foto")
                        .contextMenu { if !scegliendo { menu(f, album) } }
                }
            }
        } nessuna: { vuota(album) }
        .navigationTitle(scegliendo ? (scelte.isEmpty ? "Seleziona" : (scelte.count == 1 ? "1 selezionata" : "\(scelte.count) selezionate")) : titolo)
        .toolbarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(scegliendo)
        .toolbar { barra(elenco, album) }
        .overlay(alignment: .top) { avvisi }
    }

    private var raccoglitori: some View {
        GrigliaFerma(vuota: archivio.album.isEmpty) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2), spacing: 18) {
                ForEach(archivio.album) { a in
                    let f = archivio.foto.filter { $0.album.contains(a.id) }
                    Button { percorso.append(a.id) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Group {
                                if let prima = f.first { Casella(foto: prima, scelta: nil, segni: false) } else {
                                    Color(white: 0.12).aspectRatio(1, contentMode: .fit).overlay(Image(systemName: "photo.on.rectangle.angled").font(.title).foregroundStyle(Tema.spento))
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            Text(a.nome).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                            Text("\(f.count)").font(.subheadline).foregroundStyle(Tema.spento)
                        }
                    }
                    .buttonStyle(Premibile(scala: 0.97))
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Album \(a.nome)")
                    .accessibilityValue("\(f.count) foto")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        } nessuna: {
            ContentUnavailableView {
                Label("Nessun album", systemImage: "rectangle.stack")
            } description: {
                Text("Raccogli le foto di un viaggio, di una persona, di un lavoro.")
            } actions: {
                Button("Crea un album") { nuovoAlbum([]) }.buttonStyle(.borderedProminent).tint(Tema.accento).buttonBorderShape(.capsule).foregroundStyle(.black)
            }
        }
        .navigationTitle("Album")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Torna alla fotocamera", systemImage: "xmark") { chiudi() } }
            ToolbarItem(placement: .primaryAction) { Button("Nuovo album", systemImage: "plus") { nuovoAlbum([]) } }
        }
        .overlay(alignment: .top) { avvisi }
    }

    @ViewBuilder private var avvisi: some View {
        if let l = archivio.inLavoro { Avviso(testo: "Applico le modifiche: \(l.fatte) di \(l.totali)").padding(.top, 8) } else if let messaggio { Avviso(testo: messaggio).padding(.top, 8) }
    }

    @ViewBuilder private func vuota(_ album: UUID?) -> some View {
        if album != nil {
            ContentUnavailableView("Album vuoto", systemImage: "rectangle.stack", description: Text("In Tutte tocca Seleziona, scegli le foto e aggiungile a questo album."))
        } else if vista == .preferite {
            ContentUnavailableView("Nessuna preferita", systemImage: "heart", description: Text("Tieni premuta una foto e tocca il cuore."))
        } else {
            ContentUnavailableView {
                Label("Ancora nessuna foto", systemImage: "photo.on.rectangle.angled")
            } description: {
                Text("Scatta con la fotocamera o importa una foto da modificare.")
            } actions: {
                PhotosPicker("Importa da Foto", selection: $daImportare, maxSelectionCount: 30, matching: .images, preferredItemEncoding: .current)
                    .buttonStyle(.borderedProminent).tint(Tema.accento).buttonBorderShape(.capsule).foregroundStyle(.black)
            }
        }
    }

    // MARK: Comandi

    @ToolbarContentBuilder private func barra(_ elenco: [Foto], _ album: UUID?) -> some ToolbarContent {
        if scegliendo {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { finisci() } }
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Salva in Foto", systemImage: "square.and.arrow.down") { salva() }.disabled(scelte.isEmpty || occupato)
                Spacer()
                let tutte = !scelte.isEmpty && elenco.filter { scelte.contains($0.id) }.allSatisfy(\.preferita)
                Button(tutte ? "Togli dalle preferite" : "Aggiungi alle preferite", systemImage: tutte ? "heart.fill" : "heart") {
                    archivio.preferita(scelte, !tutte)
                    finisci()
                }
                .disabled(scelte.isEmpty)
                if occupato { ProgressView() } else {
                    Button("Modifica insieme", systemImage: "slider.horizontal.3") { modificaInsieme() }.disabled(scelte.isEmpty || archivio.inLavoro != nil)
                }
                Menu { scegliAlbum(scelte, album) } label: { Label("Aggiungi ad album", systemImage: "rectangle.stack.badge.plus") }.disabled(scelte.isEmpty)
                Spacer()
                Button("Elimina", systemImage: "trash", role: .destructive) { chiedeElimina = true }.disabled(scelte.isEmpty || occupato)
            }
        } else {
            if album == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Torna alla fotocamera", systemImage: "xmark") { chiudi() } }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if album != nil {
                    Menu("Altro", systemImage: "ellipsis") {
                        Button("Rinomina", systemImage: "pencil") {
                            nome = archivio.album.first { $0.id == album }?.nome ?? ""
                            chiedeNome = true
                        }
                        Button("Elimina album", systemImage: "trash", role: .destructive) {
                            #if targetEnvironment(simulator)
                            if Prova.valore("variante") == "A" { chiedeEliminaAlbum = true; return }
                            #endif
                            chiedeEliminaAlbum2 = true
                        }
                    }
                } else if vista == .tutte {
                    PhotosPicker(selection: $daImportare, maxSelectionCount: 30, matching: .images, preferredItemEncoding: .current) { Label("Importa da Foto", systemImage: "plus") }
                }
                if !elenco.isEmpty { Button("Seleziona") { scelte = []; scegliendo = true } }
            }
        }
    }

    @ViewBuilder private func menu(_ f: Foto, _ album: UUID?) -> some View {
        Button("Modifica", systemImage: "slider.horizontal.3") { aperta = f }
        Button(f.preferita ? "Togli dalle preferite" : "Preferita", systemImage: f.preferita ? "heart.slash" : "heart") { archivio.preferita([f.id], !f.preferita) }
        Menu("Album", systemImage: "rectangle.stack.badge.plus") { scegliAlbum([f.id], album) }
        Button("Salva in Foto", systemImage: "square.and.arrow.down") { scelte = [f.id]; salva() }
        Button("Elimina", systemImage: "trash", role: .destructive) { scelte = [f.id]; chiedeElimina = true }
    }

    @ViewBuilder private func scegliAlbum(_ ids: Set<UUID>, _ qui: UUID?) -> some View {
        ForEach(archivio.album.filter { $0.id != qui }) { a in
            Button(a.nome, systemImage: "rectangle.stack") {
                archivio.metti(ids, in: a.id)
                avvisa(ids.count == 1 ? "Aggiunta a \(a.nome)" : "Aggiunte a \(a.nome)")
                finisci()
            }
        }
        Button("Nuovo album", systemImage: "plus") { nuovoAlbum(ids) }
        if let qui {
            Divider()
            Button("Togli da questo album", systemImage: "rectangle.stack.badge.minus") {
                archivio.togli(ids, da: qui)
                finisci()
            }
        }
    }

    private func nuovoAlbum(_ ids: Set<UUID>) {
        perAlbum = ids
        nome = ""
        chiedeAlbum = true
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
        finisci()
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
                finisci()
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

/// All'apertura la barra può arrivare dopo la griglia e coprirne la prima fila: finché non scorri tu, resta in cima.
private struct GrigliaFerma<C: View, V: View>: View {
    var vuota: Bool
    @ViewBuilder var contenuto: () -> C
    @ViewBuilder var nessuna: () -> V
    @State private var posizione = ScrollPosition(edge: .top)
    @State private var scorsa = false

    var body: some View {
        ScrollView { contenuto() }
            .scrollPosition($posizione)
            .onScrollPhaseChange { _, f in if f != .idle { scorsa = true } }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                if !scorsa && y > 0.5 { posizione.scrollTo(edge: .top) }
            }
            .overlay { if vuota { nessuna() } }      // per ultima: anche lei contiene uno scorrimento
    }
}

private struct Casella: View {
    @Environment(Archivio.self) private var archivio
    var foto: Foto
    var scelta: Bool?
    var segni = true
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
                if foto.raw && segni { Text("RAW").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3).background(.black.opacity(0.5), in: Capsule()).padding(6) }
            }
            .overlay(alignment: .bottomLeading) {
                if foto.preferita && segni { Image(systemName: "heart.fill").font(.system(size: 13)).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 2).padding(7) }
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
