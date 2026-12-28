import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct Libreria: View {
    @Environment(Archivio.self) private var archivio
    @Environment(\.dismiss) private var chiudi
    @State private var scegliendo = false
    @State private var scelte: Set<UUID> = []
    @State private var aperta: Foto?
    @State private var daImportare: [PhotosPickerItem] = []
    @State private var chiedeElimina = false
    @State private var occupato = false
    @State private var messaggio: String?

    var body: some View {
        NavigationStack {
            Group {
                if archivio.foto.isEmpty && archivio.inArrivo == 0 { vuota } else { griglia }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(scegliendo ? (scelte.isEmpty ? "Seleziona" : "\(scelte.count) selezionate") : "Le tue foto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { barra }
            .safeAreaInset(edge: .bottom) { if scegliendo { azioni } }
            .overlay(alignment: .top) { if let messaggio { Avviso(testo: messaggio).padding(.top, 8) } }
        }
        .onChange(of: daImportare) { _, v in if !v.isEmpty { importa(v) } }
        .fullScreenCover(item: $aperta) { VistaEditor(foto: $0) }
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
        ToolbarItem(placement: .cancellationAction) {
            if scegliendo {
                Button("Annulla") { scegliendo = false; scelte = [] }
            } else {
                Button { chiudi() } label: { Label("Fotocamera", systemImage: "camera") }
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if !scegliendo {
                PhotosPicker(selection: $daImportare, maxSelectionCount: 30, matching: .images, preferredItemEncoding: .current) { Label("Importa", systemImage: "plus") }
                if !archivio.foto.isEmpty { Button("Seleziona") { scegliendo = true } }
            }
        }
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
                }
            }
        }
    }

    private var vuota: some View {
        VStack(spacing: 14) {
            Text("Ancora nessuna foto").font(.title3.weight(.semibold))
            Text("Scatta con la fotocamera o importa una foto da modificare.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            PhotosPicker(selection: $daImportare, maxSelectionCount: 30, matching: .images, preferredItemEncoding: .current) {
                Text("Importa da Foto").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 20).frame(height: 44).background(.white, in: Capsule())
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var azioni: some View {
        HStack {
            Button { salva() } label: { Label(occupato ? "Salvataggio" : "Salva in Foto", systemImage: "square.and.arrow.down").frame(height: 44) }
                .disabled(scelte.isEmpty || occupato)
            Spacer()
            Button(role: .destructive) { chiedeElimina = true } label: { Label("Elimina", systemImage: "trash").frame(height: 44) }
                .disabled(scelte.isEmpty || occupato)
        }
        .font(.system(size: 16, weight: .medium))
        .padding(.horizontal, 22)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func tocca(_ f: Foto) {
        if scegliendo {
            if scelte.contains(f.id) { scelte.remove(f.id) } else { scelte.insert(f.id) }
        } else { aperta = f }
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
                if foto.raw { Text("RAW").font(.din(10)).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2).background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 3)).padding(5) }
            }
            .overlay(alignment: .bottomTrailing) {
                if let scelta {
                    Image(systemName: scelta ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(scelta ? .black : .white, Tema.ambra).shadow(radius: 2).padding(6)
                }
            }
            .opacity(scelta == true ? 0.75 : 1)
            .contentShape(Rectangle())
            .task(id: "\(foto.id)-\(foto.versione)") { immagine = await archivio.miniatura(foto) }
    }
}
