import SwiftUI

// Interfaccia di sistema: caratteri SF, giallo e verde di iOS, vetro per i comandi che stanno sopra la foto.
// L'unico elemento proprio dell'app è il mirino: cornicetta, punto e anello.
enum Tema {
    static let accento = Color(uiColor: .systemYellow)
    static let verde = Color(uiColor: .systemGreen)
    static let spento = Color.white.opacity(0.6)
    static let riempimento = Color.white.opacity(0.12)
}

extension Font {
    /// Numeri che non ballano mentre cambiano.
    static func numeri(_ corpo: CGFloat) -> Font { .system(size: corpo, weight: .semibold).monospacedDigit() }
}

extension View {
    /// Liquid Glass su iOS 26, materiale scuro su iOS 18.
    @ViewBuilder func vetro<S: Shape>(in forma: S, attivo: Bool = false, tocco: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            // Un velo scuro: sopra un cielo chiaro il vetro diventa bianco e le scritte bianche sparirebbero.
            self.glassEffect(.regular.tint(attivo ? Tema.accento : .black.opacity(0.32)).interactive(tocco), in: forma)
        } else {
            self.background(forma.fill(attivo ? AnyShapeStyle(Tema.accento) : AnyShapeStyle(.ultraThinMaterial)))
        }
    }
}

/// Elementi di vetro vicini si fondono tra loro come nelle barre di sistema.
struct GruppoVetro<C: View>: View {
    var spazio: CGFloat = 10
    @ViewBuilder var contenuto: () -> C
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spazio) { contenuto() }
        } else {
            contenuto()
        }
    }
}

/// Si abbassa appena sotto il dito.
struct Premibile: ButtonStyle {
    var scala: CGFloat = 0.92
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? scala : 1).animation(.snappy(duration: 0.18), value: c.isPressed)
    }
}

struct PulsanteTondo: View {
    var simbolo: String
    var nome: String
    var attivo = false
    var lato: CGFloat = 44
    var giro: Angle = .zero
    var azione: () -> Void

    var body: some View {
        Button(action: azione) {
            Image(systemName: simbolo)
                .font(.system(size: lato * 0.40, weight: .medium))
                .foregroundStyle(attivo ? Color.black : Color.white)
                .contentTransition(.symbolEffect(.replace))
                .rotationEffect(giro)
                .frame(width: lato, height: lato)
                .contentShape(Circle())
                .vetro(in: Circle(), attivo: attivo)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nome)
        .accessibilityAddTraits(attivo ? .isSelected : [])
    }
}

/// Scelta tra poche voci con la pastiglia che scorre, in una capsula di vetro.
struct Segmenti<T: Hashable>: View {
    var voci: [(valore: T, nome: String)]
    @Binding var scelta: T
    var stretta = false
    @Namespace private var spazio

    var body: some View {
        HStack(spacing: 0) {
            ForEach(voci, id: \.valore) { v in
                let accesa = v.valore == scelta
                Button { scelta = v.valore } label: {
                    Text(v.nome)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(accesa ? Tema.accento : .white)
                        .padding(.horizontal, stretta ? 12 : 17)
                        .frame(height: 40)
                        .background { if accesa { Capsule().fill(.white.opacity(0.16)).matchedGeometryEffect(id: "pastiglia", in: spazio) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(accesa ? .isSelected : [])
            }
        }
        .padding(4)
        .vetro(in: Capsule())
        .animation(.snappy(duration: 0.28), value: scelta)
    }
}

/// Il righello che si trascina, come quello per raddrizzare in Foto. Vale per tutti i valori numerici.
struct Ghiera: View {
    @Binding var valore: Double
    var intervallo: ClosedRange<Double>
    var passo: Double
    var base: Double?                           // valore neutro, se esiste
    var ognuno: Int = 5                         // una tacca lunga ogni N
    var etichetta: String
    var testo: (Double) -> String
    var mostraValore = true
    var fine: () -> Void = {}

    @State private var partenza: Double?
    private let punti: CGFloat = 8

    var body: some View {
        VStack(spacing: 4) {
            if mostraValore {
                Text(testo(valore))
                    .font(.numeri(17))
                    .foregroundStyle(neutro(valore) ? Color.white : Tema.accento)
                    .contentTransition(.numericText())
                    .onTapGesture(count: 2) { azzera() }
            }
            Canvas { c, area in
                let meta = area.width / 2
                let n0 = Int((intervallo.lowerBound / passo).rounded()), n1 = Int((intervallo.upperBound / passo).rounded())
                let centro = valore / passo
                for i in n0...n1 {
                    let x = meta + (CGFloat(i) - CGFloat(centro)) * punti
                    guard x > -2, x < area.width + 2 else { continue }
                    let lunga = i % ognuno == 0
                    let nullo = base != nil && neutro(Double(i) * passo)
                    let sfuma = 1 - pow(abs(x - meta) / meta, 2)
                    let h: CGFloat = 12
                    let r = CGRect(x: x - 0.5, y: area.height / 2 - h / 2, width: 1, height: h)
                    c.fill(Path(roundedRect: r, cornerRadius: 0.5), with: .color(.white.opacity((lunga ? 0.95 : 0.38) * sfuma)))
                    if nullo { c.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: 0, width: 5, height: 5)), with: .color(.white.opacity(sfuma))) }
                }
                c.fill(Path(roundedRect: CGRect(x: meta - 1, y: area.height / 2 - 11, width: 2, height: 22), cornerRadius: 1), with: .color(Tema.accento))
            }
            .frame(height: 32)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { g in
                    let p = partenza ?? valore
                    if partenza == nil { partenza = valore }
                    var v = p - Double(g.translation.width / punti) * passo
                    v = min(intervallo.upperBound, max(intervallo.lowerBound, (v / passo).rounded() * passo))
                    // Piccola calamita sul valore neutro
                    if let base, abs(v - base) < passo * 0.6 { v = base }
                    if v != valore { valore = v }
                }
                .onEnded { _ in partenza = nil; fine() }
        )
        .sensoryFeedback(trigger: valore) { _, nuovo in
            base != nil && neutro(nuovo) ? .impact(weight: .medium) : .selection
        }
        .accessibilityElement()
        .accessibilityLabel(etichetta)
        .accessibilityValue(testo(valore))
        .accessibilityIdentifier("ghiera")
        .accessibilityAdjustableAction { d in
            let s = d == .increment ? passo : -passo
            valore = min(intervallo.upperBound, max(intervallo.lowerBound, valore + s))
            fine()
        }
    }

    private func neutro(_ v: Double) -> Bool { base.map { abs(v - $0) < passo / 2 } ?? true }

    private func azzera() {
        guard let base else { return }
        withAnimation(.snappy) { valore = min(intervallo.upperBound, max(intervallo.lowerBound, base)) }
        fine()
    }
}

/// Angoli arrotondati di un riquadro.
struct Angoli: Shape {
    var braccio: CGFloat = 22
    var raggio: CGFloat = 0
    func path(in r: CGRect) -> Path {
        let b = min(braccio, min(r.width, r.height) * 0.3), k = min(raggio, b)
        var p = Path()
        for (x, y, dx, dy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0), (r.maxX, r.maxY, -1.0, -1.0), (r.minX, r.maxY, 1.0, -1.0)] {
            p.move(to: CGPoint(x: x + b * dx, y: y))
            p.addLine(to: CGPoint(x: x + k * dx, y: y))
            p.addQuadCurve(to: CGPoint(x: x, y: y + k * dy), control: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x, y: y + b * dy))
        }
        return p
    }
}

struct Avviso: View {
    var testo: String
    var body: some View {
        Text(testo)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .vetro(in: RoundedRectangle(cornerRadius: 22, style: .continuous), tocco: false)
            .padding(.horizontal, 20)
            .transition(.scale(scale: 0.9).combined(with: .opacity))
    }
}
