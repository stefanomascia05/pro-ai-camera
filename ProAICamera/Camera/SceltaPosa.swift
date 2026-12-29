import SwiftUI

struct SceltaPosa: View {
    @Environment(Fotocamera.self) private var cam
    @Environment(\.dismiss) private var chiudi
    @State private var categoria = Posa.categorie[0]

    var body: some View {
        NavigationStack {
            ScrollViewReader { sv in
                VStack(spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Posa.categorie, id: \.self) { c in
                                Button {
                                    categoria = c
                                    withAnimation { sv.scrollTo(c, anchor: .top) }
                                } label: {
                                    Text(c).font(.subheadline.weight(.semibold))
                                        .foregroundStyle(categoria == c ? .black : .white)
                                        .padding(.horizontal, 16).frame(height: 36)
                                        .background(categoria == c ? AnyShapeStyle(.white) : AnyShapeStyle(Tema.riempimento), in: Capsule())
                                        .frame(height: 44)
                                }
                                .buttonStyle(Premibile(scala: 0.95))
                                .accessibilityAddTraits(categoria == c ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(Posa.categorie, id: \.self) { c in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(c).font(.title3.weight(.bold))
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                                        ForEach(Posa.tutte.filter { $0.cat == c }) { p in cella(p) }
                                    }
                                }
                                .id(c)
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Pose")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi", systemImage: "xmark") { chiudi() } } }
        }
        .preferredColorScheme(.dark)
    }

    private func cella(_ p: Posa) -> some View {
        let scelta = cam.guida?.posa.id == p.id
        return Button {
            cam.togliRiquadro()
            cam.guida = GuidaPosa(posa: p)
            chiudi()
        } label: {
            VStack(spacing: 8) {
                if let s = SagomePose.condivisa.sagoma(p, false) {
                    Image(decorative: s.immagine, scale: 1).resizable().renderingMode(.template).scaledToFit()
                        .foregroundStyle(scelta ? Tema.accento : .white)
                        .frame(height: 112, alignment: .bottom)
                }
                Text(p.nome).font(.footnote.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
            }
            .padding(.vertical, 12).padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(Premibile(scala: 0.95))
        .accessibilityLabel(p.nome)
        .accessibilityHint(p.nota)
    }
}

struct Impostazioni: View {
    @Environment(\.dismiss) private var chiudi
    @Environment(Fotocamera.self) private var cam
    @AppStorage("griglia") private var griglia = Griglia.terzi
    @AppStorage("livella") private var livella = true
    @AppStorage("zoomAutomatico") private var zoomAutomatico = true
    @AppStorage("scattoAutomatico") private var scattoAutomatico = false
    @AppStorage("salvaInFoto") private var salvaInFoto = true
    @AppStorage("esportaJPEG") private var esportaJPEG = false
    @AppStorage("altaRisoluzione") private var altaRisoluzione = false
    @AppStorage("selfieSpecchiato") private var selfieSpecchiato = false
    @State private var prepara = false
    @State private var condividi: FileCondiviso?

    var body: some View {
        NavigationStack {
            Form {
                Section("Mirino") {
                    Picker(selection: $griglia) { ForEach(Griglia.allCases) { Text($0.nome).tag($0) } } label: { Voce("Griglia", "grid", .gray) }.tint(.secondary)
                    Toggle(isOn: $livella) { Voce("Livella", "level.fill", .orange) }.tint(Tema.verde)
                }
                Section {
                    Toggle(isOn: $zoomAutomatico) { Voce("Zoom automatico sul riquadro", "plus.magnifyingglass", .blue) }.tint(Tema.verde)
                    Toggle(isOn: $scattoAutomatico) { Voce("Scatta quando sei allineato", "camera.shutter.button.fill", .green) }.tint(Tema.verde)
                } header: { Text("Trova lo scatto") } footer: { Text("L'analisi avviene tutta sull'iPhone, anche senza internet.") }
                Section {
                    Toggle(isOn: $altaRisoluzione) { Voce("Massima risoluzione", "square.arrowtriangle.4.outward", .indigo) }.tint(Tema.verde)
                    Toggle(isOn: $selfieSpecchiato) { Voce("Selfie come allo specchio", "person.crop.square", .pink) }.tint(Tema.verde)
                } header: { Text("Scatto") } footer: { Text("La massima risoluzione crea file molto più pesanti.") }
                Section {
                    Toggle(isOn: $salvaInFoto) { Voce("Copia ogni scatto in Foto", "photo.on.rectangle.angled", .teal) }.tint(Tema.verde)
                    Picker(selection: $esportaJPEG) {
                        Text("HEIC").tag(false)
                        Text("JPEG").tag(true)
                    } label: { Voce("Formato dei file", "doc.fill", .brown) }.tint(.secondary)
                } header: { Text("Salvataggio") } footer: { Text("L'originale completo resta sempre nell'app, anche fuori dal ritaglio.") }
                Section {
                    Button { esportaLUT() } label: {
                        HStack {
                            Voce("Esporta i look come LUT", "cube.fill", .purple)
                            Spacer()
                            if prepara { ProgressView() } else { Image(systemName: "square.and.arrow.up").foregroundStyle(.secondary) }
                        }
                    }
                    .disabled(prepara)
                } header: { Text("Video") } footer: { Text("Un file .cube per ogni look, da usare in DaVinci Resolve su immagini Rec.709. Se giri in log, metti il look dopo la conversione in Rec.709.") }
            }
            .navigationTitle("Impostazioni")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi", systemImage: "xmark") { chiudi() } } }
            .onChange(of: altaRisoluzione) { cam.configura() }
        }
        .sheet(item: $condividi) { FoglioCondivisione(file: $0.urls).presentationDetents([.medium, .large]) }
        .preferredColorScheme(.dark)
    }

    private func esportaLUT() {
        prepara = true
        Task {
            let u = await Task.detached(priority: .userInitiated) { () -> [URL] in
                let c = FileManager.default.temporaryDirectory.appendingPathComponent("Look Pro AI Camera", isDirectory: true)
                try? FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
                return Look.tutti.filter { $0.film != nil }.compactMap { l in
                    var r = Ricetta()
                    r.look = l.id
                    let f = c.appendingPathComponent("\(l.nome).cube")
                    return (try? EsportaLUT.cubo(r, nome: l.nome).write(to: f)) == nil ? nil : f
                }
            }.value
            prepara = false
            if !u.isEmpty { condividi = FileCondiviso(urls: u) }
        }
    }
}

/// Riga con l'icona colorata, come nelle Impostazioni dell'iPhone.
private struct Voce: View {
    var titolo: String, simbolo: String, colore: Color
    init(_ t: String, _ s: String, _ c: Color) { titolo = t; simbolo = s; colore = c }
    var body: some View {
        Label {
            Text(titolo)
        } icon: {
            Image(systemName: simbolo).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 29, height: 29).background(colore.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}
