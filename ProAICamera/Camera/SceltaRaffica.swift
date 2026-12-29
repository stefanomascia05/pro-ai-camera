import SwiftUI
import CoreImage

/// Dopo la raffica: la migliore è già scelta, le altre si aggiungono con un tocco.
struct SceltaRaffica: View {
    @Environment(Fotocamera.self) private var cam
    var raffica: Raffica
    @State private var mostrata: UUID
    @State private var scelte: Set<UUID>
    @State private var piccole: [UUID: CGImage] = [:]
    @State private var chiedeScarto = false

    init(raffica: Raffica) {
        self.raffica = raffica
        _mostrata = State(initialValue: raffica.migliore)
        _scelte = State(initialValue: [raffica.migliore])
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TabView(selection: $mostrata) {
                    ForEach(raffica.scatti) { s in
                        Pagina(scatto: s, look: cam.look?.ricetta, scelta: scelte.contains(s.id)) { cambia(s.id) }.tag(s.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                nota.frame(height: 24)
                striscia
            }
            .padding(.bottom, 8)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("\(raffica.scatti.count) scatti")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Scarta la raffica", systemImage: "xmark") { chiedeScarto = true } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(scelte.count == 1 ? "Tieni 1 foto" : "Tieni \(scelte.count) foto") { cam.tieni(scelte) }.disabled(scelte.isEmpty)
                }
            }
            .confirmationDialog("Scartare tutta la raffica?", isPresented: $chiedeScarto, titleVisibility: .visible) {
                Button("Scarta \(raffica.scatti.count) scatti", role: .destructive) { cam.tieni([]) }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            let look = cam.look?.perMirino
            for s in raffica.scatti { piccole[s.id] = await Pagina.apri(s.dati, look, lato: 220) }
        }
    }

    private func cambia(_ id: UUID) {
        if scelte.contains(id) { scelte.remove(id) } else { scelte.insert(id) }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    @ViewBuilder private var nota: some View {
        if mostrata == raffica.migliore {
            HStack(spacing: 6) {
                Image(systemName: "star.fill").foregroundStyle(Tema.accento)
                Text(raffica.motivo.isEmpty ? "La migliore" : "La migliore: \(raffica.motivo)")
            }
            .font(.subheadline)
        } else { Color.clear }
    }

    private var striscia: some View {
        ScrollViewReader { sv in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(raffica.scatti.enumerated()), id: \.element.id) { i, s in
                        Button { withAnimation(.snappy) { mostrata = s.id } } label: {
                            ZStack(alignment: .bottomTrailing) {
                                Color.white.opacity(0.1)
                                if let c = piccole[s.id] { Image(decorative: c, scale: 1).resizable().scaledToFill().frame(width: 46, height: 60) }
                                if scelte.contains(s.id) {
                                    Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundStyle(.white, .blue).padding(3)
                                }
                            }
                            .frame(width: 46, height: 60)
                            .overlay(alignment: .topLeading) { if s.id == raffica.migliore { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Tema.accento).shadow(radius: 2).padding(4) } }
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(mostrata == s.id ? .white : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Scatto \(i + 1)")
                        .accessibilityValue(scelte.contains(s.id) ? "Scelto" : "")
                        .id(s.id)
                    }
                }
                .padding(.horizontal, 16)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .frame(height: 60)
            .onAppear { sv.scrollTo(raffica.migliore, anchor: .center) }
            .onChange(of: mostrata) { _, m in withAnimation { sv.scrollTo(m, anchor: .center) } }
        }
    }
}

private struct Pagina: View {
    var scatto: ScattoRaffica
    var look: Ricetta?
    var scelta: Bool
    var azione: () -> Void
    @State private var immagine: CGImage?

    var body: some View {
        ZStack {
            if let immagine {
                Image(decorative: immagine, scale: 1).resizable().scaledToFit()
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: scelta ? "checkmark.circle.fill" : "circle").font(.system(size: 28, weight: .medium))
                            .foregroundStyle(.white, scelta ? Color.blue : .clear).shadow(radius: 3).padding(12)
                    }
                    .onTapGesture(perform: azione)
            } else { ProgressView().tint(.white) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement()
        .accessibilityAddTraits(scelta ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel("Scatto in grande")
        .accessibilityHint("Tocca per tenerlo o toglierlo")
        .accessibilityAction { azione() }
        .task { immagine = await Self.apri(scatto.dati, look, lato: 1500) }
        .onDisappear { immagine = nil }     // trenta foto grandi insieme peserebbero troppo
    }

    static func apri(_ d: Data, _ r: Ricetta?, lato: CGFloat) async -> CGImage? {
        await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let c = Anteprime.piccola(d, lato: lato) else { return nil }
            guard let r else { return c }
            let i = Pellicola.condivisa.rendi(CIImage(cgImage: c), r, dati: DatiScatto())
            return Pellicola.condivisa.contesto.createCGImage(i, from: i.extent, format: .RGBA8, colorSpace: Pellicola.p3)
        }.value
    }
}
