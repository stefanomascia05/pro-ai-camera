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
                                    Text(c).font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(categoria == c ? .black : .white)
                                        .padding(.horizontal, 14).frame(height: 36)
                                        .background(categoria == c ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.12)), in: Capsule())
                                        .frame(height: 44)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(Posa.categorie, id: \.self) { c in
                                VStack(alignment: .leading, spacing: 10) {
                                    Text(c).font(.headline)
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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { chiudi() } } }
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
                        .foregroundStyle(scelta ? Tema.ambra : .white.opacity(0.9))
                        .frame(height: 112, alignment: .bottom)
                }
                Text(p.nome).font(.system(size: 13, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
            }
            .padding(.vertical, 12).padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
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

    var body: some View {
        NavigationStack {
            Form {
                Section("Mirino") {
                    Picker("Griglia", selection: $griglia) { ForEach(Griglia.allCases) { Text($0.nome).tag($0) } }
                    Toggle("Livella", isOn: $livella)
                }
                Section {
                    Toggle("Zoom da solo verso il riquadro", isOn: $zoomAutomatico)
                    Toggle("Scatta da solo quando sei allineato", isOn: $scattoAutomatico)
                } header: { Text("Trova lo scatto") } footer: { Text("L'analisi avviene tutta sull'iPhone. Nessuna foto viene inviata online.") }
                Section {
                    Toggle("Massima risoluzione", isOn: $altaRisoluzione)
                    Toggle("Selfie come allo specchio", isOn: $selfieSpecchiato)
                } header: { Text("Scatto") } footer: { Text("La massima risoluzione crea file molto più pesanti.") }
                Section {
                    Toggle("Copia ogni scatto in Foto", isOn: $salvaInFoto)
                    Picker("Formato dei file", selection: $esportaJPEG) {
                        Text("HEIC").tag(false)
                        Text("JPEG").tag(true)
                    }
                } header: { Text("Salvataggio") } footer: { Text("L'originale completo resta sempre nell'app, anche fuori dal ritaglio.") }
            }
            .navigationTitle("Impostazioni")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fine") { chiudi() } } }
            .onChange(of: altaRisoluzione) { cam.configura() }
        }
        .tint(Tema.ambra)
        .preferredColorScheme(.dark)
    }
}
