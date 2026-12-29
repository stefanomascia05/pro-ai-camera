import SwiftUI
import CoreImage

/// Copre l'anteprima con gli stessi fotogrammi già sviluppati col look scelto.
struct MirinoLook: UIViewRepresentable {
    let elaboratore: Elaboratore

    func makeCoordinator() -> Elaboratore { elaboratore }
    func makeUIView(context: Context) -> TelaMetal {
        let t = TelaMetal(dalVivo: true)
        elaboratore.disegna(su: t.disegnatore)
        return t
    }
    func updateUIView(_ v: TelaMetal, context: Context) {}
    static func dismantleUIView(_ v: TelaMetal, coordinator: Elaboratore) { coordinator.smetti(v.disegnatore) }
}

/// I look provati sulla scena che hai davanti.
struct StrisciaLook: View {
    @Environment(Fotocamera.self) private var cam
    @Environment(MieiLook.self) private var miei
    @State private var provini: [String: CGImage] = [:]

    var body: some View {
        let tutti = LookVivo.tutti(miei)
        let scelto = cam.look?.id ?? "originale"
        ScrollViewReader { sv in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(tutti) { l in
                        let acceso = l.id == scelto
                        Button {
                            cam.look = l.id == "originale" ? nil : l
                            withAnimation(.snappy) { sv.scrollTo(l.id, anchor: .center) }
                        } label: {
                            VStack(spacing: 5) {
                                ZStack {
                                    Color.white.opacity(0.12)
                                    if let i = provini[l.id] { Image(decorative: i, scale: 1).resizable().scaledToFill() }
                                }
                                .frame(width: 54, height: 54)
                                .rotationEffect(cam.livella.giro.angoloIcone)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(acceso ? Tema.accento : .clear, lineWidth: 2).padding(-3))
                                Text(l.id == "originale" ? "Nessuno" : l.nome).font(.system(size: 11, weight: acceso ? .semibold : .medium))
                                    .foregroundStyle(acceso ? .white : .white.opacity(0.7)).lineLimit(1)
                            }
                            .frame(width: 66)
                        }
                        .buttonStyle(Premibile(scala: 0.95))
                        .accessibilityLabel(l.id == "originale" ? "Nessun look" : l.nome)
                        .accessibilityAddTraits(acceso ? .isSelected : [])
                        .id(l.id)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .onAppear { sv.scrollTo(scelto, anchor: .center) }
        }
        .frame(height: 94)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .vetro(in: RoundedRectangle(cornerRadius: 26, style: .continuous), tocco: false)
        .task {
            // Finché la striscia è aperta i provini seguono la scena.
            while !Task.isCancelled {
                if let b = cam.elaboratore.fotogramma {
                    let nuovi = await Task.detached(priority: .utility) { Self.sviluppa(CIImage(cvPixelBuffer: b), tutti) }.value
                    provini = nuovi
                }
                try? await Task.sleep(for: .milliseconds(1200))
            }
        }
    }

    private nonisolated static func sviluppa(_ i: CIImage, _ look: [LookVivo]) -> [String: CGImage] {
        let e = i.extent, l = min(e.width, e.height), k = 150 / l
        let q = i.cropped(to: CGRect(x: e.midX - l / 2, y: e.midY - l / 2, width: l, height: l))
        let p = q.transformed(by: CGAffineTransform(translationX: -q.extent.minX, y: -q.extent.minY)).transformed(by: CGAffineTransform(scaleX: k, y: k), highQualityDownsample: true)
        guard let base = Pellicola.condivisa.fissa(p) else { return [:] }
        var o = Pellicola.Opzioni()
        o.lato = 32
        var r: [String: CGImage] = [:]
        for l in look {
            let v = Pellicola.condivisa.rendi(base, l.perMirino, dati: DatiScatto(), o)
            r[l.id] = Pellicola.condivisa.contesto.createCGImage(v, from: base.extent, format: .RGBA8, colorSpace: Pellicola.p3)
        }
        return r
    }
}
