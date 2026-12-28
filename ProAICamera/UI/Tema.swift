import SwiftUI

// Il linguaggio visivo viene dai mirini: linee bianche sottili, numeri incisi come sugli obiettivi (DIN)
// e LED per dire "quasi" (ambra) e "ci sei" (verde). Tutto il resto resta neutro per non sporcare la foto.
enum Tema {
    static let ambra = Color(red: 1.0, green: 0.70, blue: 0.14)
    static let verde = Color(red: 0.33, green: 0.90, blue: 0.55)
    static let linea = Color.white.opacity(0.92)
    static let spento = Color.white.opacity(0.55)
    static let pannello = Color(white: 0.105)
}

extension Font {
    static func din(_ corpo: CGFloat) -> Font { .custom("DINAlternate-Bold", fixedSize: corpo) }
}

extension View {
    /// Vetro su iOS 26, materiale scuro su iOS 18.
    @ViewBuilder func vetro<S: Shape>(in forma: S, attivo: Bool = false, tocco: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(attivo ? .regular.tint(Tema.ambra).interactive(tocco) : .regular.interactive(tocco), in: forma)
        } else {
            self.background(forma.fill(attivo ? AnyShapeStyle(Tema.ambra) : AnyShapeStyle(.ultraThinMaterial)))
        }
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
                .font(.system(size: lato * 0.39, weight: .medium))
                .foregroundStyle(attivo ? Color.black : Color.white)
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

/// La ghiera: un righello che si trascina come l'anello di un obiettivo. È l'unico controllo per tutti i valori numerici.
struct Ghiera: View {
    @Binding var valore: Double
    var intervallo: ClosedRange<Double>
    var passo: Double
    var base: Double?                           // valore neutro, se esiste
    var ognuno: Int = 5                         // una tacca lunga ogni N
    var etichetta: String
    var testo: (Double) -> String
    var fine: () -> Void = {}

    @State private var partenza: Double?
    private let punti: CGFloat = 9

    var body: some View {
        VStack(spacing: 6) {
            Text(testo(valore))
                .font(.din(20))
                .monospacedDigit()
                .foregroundStyle(neutro(valore) ? Color.white : Tema.ambra)
                .contentTransition(.numericText())
                .onTapGesture(count: 2) { azzera() }
            Canvas { c, area in
                let meta = area.width / 2
                let n0 = Int((intervallo.lowerBound / passo).rounded()), n1 = Int((intervallo.upperBound / passo).rounded())
                let centro = valore / passo
                for i in n0...n1 {
                    let x = meta + (CGFloat(i) - CGFloat(centro)) * punti
                    guard x > -2, x < area.width + 2 else { continue }
                    let lunga = i % ognuno == 0
                    let nullo = base != nil && neutro(Double(i) * passo)
                    let h: CGFloat = nullo ? 20 : (lunga ? 15 : 9)
                    let sfuma = 1 - pow(abs(x - meta) / meta, 2)
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: area.height / 2 - h / 2))
                    p.addLine(to: CGPoint(x: x, y: area.height / 2 + h / 2))
                    c.stroke(p, with: .color(.white.opacity((nullo ? 1 : lunga ? 0.7 : 0.35) * sfuma)), lineWidth: nullo ? 2 : 1)
                }
                var m = Path()
                m.addRoundedRect(in: CGRect(x: meta - 1.25, y: area.height / 2 - 14, width: 2.5, height: 28), cornerSize: CGSize(width: 1.25, height: 1.25))
                c.fill(m, with: .color(Tema.ambra))
            }
            .frame(height: 30)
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
        .sensoryFeedback(trigger: valore) { vecchio, nuovo in
            base != nil && neutro(nuovo) ? .impact(weight: .medium) : .selection
        }
        .accessibilityElement()
        .accessibilityLabel(etichetta)
        .accessibilityValue(testo(valore))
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

/// Angoli di un riquadro, come le cornicette luminose dei mirini a telemetro.
struct Angoli: Shape {
    var braccio: CGFloat = 22
    func path(in r: CGRect) -> Path {
        let b = min(braccio, min(r.width, r.height) * 0.3)
        var p = Path()
        for (x, y, dx, dy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0), (r.maxX, r.maxY, -1.0, -1.0), (r.minX, r.maxY, 1.0, -1.0)] {
            p.move(to: CGPoint(x: x + b * dx, y: y))
            p.addLine(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x, y: y + b * dy))
        }
        return p
    }
}

struct Avviso: View {
    var testo: String
    var body: some View {
        Text(testo)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.72), in: Capsule())
            .transition(.opacity)
    }
}
