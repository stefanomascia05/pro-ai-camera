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
        VStack(spacing: 0) {
            testata
            if archivio.foto.isEmpty && archivio.inArrivo == 0 { vuota } else { griglia }
            if scegliendo { azioni }
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { if let messaggio { Avviso(testo: messaggio).padding(.top, 58) } }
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

    private var testata: some View {
        ZStack {
            Text(scegliendo ? (scelte.isEmpty ? "Seleziona" : (scelte.count == 1 ? "1 selezionata" : "\(scelte.count) selezionate")) : "Le tue foto")
                .font(.system(size: 17, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 4) {
                if scegliendo {
                    testo("Annulla") { scegliendo = false; scelte = [] }
                    Spacer()
                } else {
                    Button { chiudi() } label: { Image(systemName: "camera").font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("Torna alla fotocamera")
                    Spacer()
                    PhotosPicker(selection: $daImportare, maxSelectionCount: 30, matching: .images, preferredItemEncoding: .current) {
                        Image(systemName: "plus").font(.system(size: 19, weight: .medium)).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Importa da Foto")
                    if !archivio.foto.isEmpty { testo("Seleziona") { scegliendo = true } }
                }
            }
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .frame(height: 50)
    }

    private func testo(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.system(size: 16)).padding(.horizontal, 6).frame(height: 44).contentShape(Rectangle()) }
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
        .background(Tema.pannello)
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
