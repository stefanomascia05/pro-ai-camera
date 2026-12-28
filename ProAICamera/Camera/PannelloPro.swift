import SwiftUI

/// Valori manuali: tocchi il parametro, giri la ghiera. "Auto" lo restituisce alla fotocamera.
struct PannelloPro: View {
    @Environment(Fotocamera.self) private var cam
    @Namespace private var spazio

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(ParametroPro.allCases) { p in
                    let scelto = cam.parametro == p
                    Button { withAnimation(.snappy(duration: 0.22)) { cam.parametro = p } } label: {
                        VStack(spacing: 1) {
                            Text(nome(p)).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(scelto ? 1 : 0.65))
                            Text(valore(p)).font(.numeri(14)).foregroundStyle(manuale(p) ? Tema.accento : .white).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background { if scelto { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.16)).matchedGeometryEffect(id: "p", in: spazio) } }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(nome(p)) \(valore(p))")
                    .accessibilityAddTraits(scelto ? .isSelected : [])
                }
            }
            ghiera.frame(height: 54)
        }
        .padding(8)
        .vetro(in: RoundedRectangle(cornerRadius: 26, style: .continuous), tocco: false)
    }

    private func nome(_ p: ParametroPro) -> String {
        switch p {
        case .ev: return "Luce"
        case .iso: return "ISO"
        case .tempo: return "Tempo"
        case .bianco: return "Bianco"
        case .fuoco: return "Fuoco"
        }
    }

    private func manuale(_ p: ParametroPro) -> Bool {
        let m = cam.manuali
        switch p {
        case .ev: return m.ev != 0
        case .iso: return m.iso != nil
        case .tempo: return m.tempo != nil
        case .bianco: return m.kelvin != nil
        case .fuoco: return m.fuoco != nil
        }
    }

    private func valore(_ p: ParametroPro) -> String {
        let l = cam.lettura, m = cam.manuali
        switch p {
        case .ev: return testoEV(Double(m.ev))
        case .iso: return "\(Int((m.iso ?? l.iso).rounded()))"
        case .tempo: return testoTempo(m.tempo ?? l.tempo)
        case .bianco: return "\(Int(((m.kelvin ?? l.kelvin) / 100).rounded()) * 100)K"
        case .fuoco: return m.fuoco.map { testoFuoco(Double($0)) } ?? "Auto"
        }
    }

    private func testoEV(_ v: Double) -> String { abs(v) < 0.05 ? "0" : (v > 0 ? "+" : "−") + Compositore.numero(abs(v)) }
    private func testoTempo(_ s: Double) -> String { s >= 0.4 ? Compositore.numero(s) + " s" : "1/\(Int((1 / max(s, 0.00001)).rounded()))" }
    private func testoFuoco(_ v: Double) -> String { v >= 0.995 ? "∞" : "\(Int((v * 100).rounded()))" }

    @ViewBuilder private var ghiera: some View {
        let s = cam.stato
        switch cam.parametro {
        case .ev:
            Ghiera(valore: Binding(get: { Double(cam.manuali.ev) }, set: { cam.manuali.ev = Float($0) }),
                   intervallo: -3...3, passo: 0.1, base: 0, ognuno: 10, etichetta: "Luce", testo: { testoEV($0) + " EV" })
        case .iso:
            // Scala logaritmica: ogni tacca è un terzo di stop.
            let a = (log2(Double(s.isoMin)) * 3).rounded(.up) / 3, b = (log2(Double(s.isoMax)) * 3).rounded(.down) / 3
            conAuto(cam.manuali.iso == nil, { cam.manuali.iso = nil }) {
                Ghiera(valore: Binding(get: { log2(Double(cam.manuali.iso ?? cam.lettura.iso)) }, set: { cam.manuali.iso = Float(pow(2, $0)) }),
                       intervallo: min(a, b)...max(a, b), passo: 1 / 6, base: nil, ognuno: 6, etichetta: "ISO", testo: { "ISO \(Int(pow(2, $0).rounded()))" })
            }
        case .tempo:
            let a = log2(max(s.tempoMin, 1 / 16000)), b = log2(max(s.tempoMax, 1 / 4))
            conAuto(cam.manuali.tempo == nil, { cam.manuali.tempo = nil }) {
                Ghiera(valore: Binding(get: { log2(max(1 / 16000, cam.manuali.tempo ?? cam.lettura.tempo)) }, set: { cam.manuali.tempo = pow(2, $0) }),
                       intervallo: min(a, b)...max(a, b), passo: 1 / 6, base: nil, ognuno: 6, etichetta: "Tempo", testo: { testoTempo(pow(2, $0)) })
            }
        case .bianco:
            conAuto(cam.manuali.kelvin == nil, { cam.manuali.kelvin = nil }) {
                Ghiera(valore: Binding(get: { Double(cam.manuali.kelvin ?? cam.lettura.kelvin) }, set: { cam.manuali.kelvin = Float($0) }),
                       intervallo: 2500...9000, passo: 100, base: nil, ognuno: 5, etichetta: "Bilanciamento del bianco", testo: { "\(Int($0.rounded())) K" })
            }
        case .fuoco:
            conAuto(cam.manuali.fuoco == nil, { cam.manuali.fuoco = nil }) {
                Ghiera(valore: Binding(get: { Double(cam.manuali.fuoco ?? cam.lettura.fuoco) }, set: { cam.manuali.fuoco = Float($0) }),
                       intervallo: 0...1, passo: 0.01, base: nil, ognuno: 10, etichetta: "Fuoco", testo: { testoFuoco($0) })
            }
        }
    }

    private func conAuto<C: View>(_ automatico: Bool, _ torna: @escaping () -> Void, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 0) {
            c()
            Button(action: torna) {
                Text("Auto").font(.system(size: 13, weight: .semibold)).foregroundStyle(automatico ? .black : .white)
                    .frame(width: 56, height: 34)
                    .background(automatico ? AnyShapeStyle(Tema.accento) : AnyShapeStyle(.white.opacity(0.16)), in: Capsule())
                    .frame(height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(automatico ? .isSelected : [])
        }
        .padding(.trailing, 4)
    }
}

struct Istogramma: View {
    var valori: [Float]
    var body: some View {
        Canvas { c, s in
            guard valori.count > 1 else { return }
            var p = Path()
            p.move(to: CGPoint(x: 0, y: s.height))
            for (i, v) in valori.enumerated() { p.addLine(to: CGPoint(x: s.width * CGFloat(i) / CGFloat(valori.count - 1), y: s.height * (1 - CGFloat(v)))) }
            p.addLine(to: CGPoint(x: s.width, y: s.height))
            p.closeSubpath()
            c.fill(p, with: .color(.white.opacity(0.72)))
        }
        .accessibilityHidden(true)
    }
}
