import SwiftUI
import AVKit

struct VistaFotocamera: View {
    @Environment(Fotocamera.self) private var cam
    @Environment(Archivio.self) private var archivio
    @Environment(\.scenePhase) private var fase

    var apriLibreria: () -> Void

    @State private var mostraPose = false
    @State private var mostraImpostazioni = false
    @State private var fuoco: CGPoint?
    @State private var evTocco: Float = 0
    @State private var evPartenza: Float?
    @State private var zoomPartenza: CGFloat?
    @State private var tratto: CGRect?
    @State private var posaPartenza: GuidaPosa?

    private var giro: Angle { cam.livella.giro.angoloIcone }

    var body: some View {
        GeometryReader { g in
            let alto = min(g.size.width * 4 / 3, g.size.height - 52 - 176)
            VStack(spacing: 0) {
                barraAlta.frame(height: 52)
                anteprima(CGSize(width: alto * 0.75, height: alto))
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                strumenti.frame(height: 56)
                Spacer(minLength: 0)
                scatto.frame(height: 92)
                Spacer(minLength: 0)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.25), value: cam.livella.giro)
        .task { await cam.accendi() }
        .onChange(of: fase) { _, f in
            if f == .active { Task { await cam.accendi() } } else if f == .background { cam.spegni() }
        }
        .onChange(of: cam.livella.giro) { cam.guida = cam.guida }
        .onCameraCaptureEvent { e in if e.phase == .ended { cam.scatta() } }
        .sheet(isPresented: $mostraPose) { SceltaPosa().presentationDetents([.medium, .large]) }
        .sheet(isPresented: $mostraImpostazioni) { Impostazioni().presentationDetents([.medium, .large]) }
        .onAppear { applicaProva() }
    }

    // MARK: Barra in alto

    private var barraAlta: some View {
        @Bindable var cam = cam
        return HStack(spacing: 10) {
            if cam.stato.haFlash {
                Button {
                    cam.flash = cam.flash == .off ? .auto : (cam.flash == .auto ? .on : .off)
                } label: {
                    Image(systemName: cam.flash == .off ? "bolt.slash" : (cam.flash == .auto ? "bolt.badge.automatic" : "bolt.fill"))
                        .foregroundStyle(cam.flash == .off ? .white : Tema.ambra)
                        .rotationEffect(giro)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Flash")
                .accessibilityValue(cam.flash == .off ? "Spento" : (cam.flash == .auto ? "Automatico" : "Acceso"))
            }
            Menu {
                Picker("Autoscatto", selection: $cam.autoscatto) {
                    Text("Spento").tag(0)
                    Text("3 secondi").tag(3)
                    Text("10 secondi").tag(10)
                }
            } label: {
                Image(systemName: "timer")
                    .foregroundStyle(cam.autoscatto == 0 ? .white : Tema.ambra)
                    .rotationEffect(giro)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Autoscatto")
            Spacer()
            if cam.pro && cam.stato.raw != .nessuno && !cam.frontale {
                Button { cam.cambiaRAW() } label: {
                    Text(cam.stato.raw == .proraw ? "ProRAW" : "RAW")
                        .font(.din(14))
                        .strikethrough(!cam.raw)
                        .foregroundStyle(cam.raw ? Tema.ambra : Tema.spento)
                        .frame(height: 44)
                }
                .accessibilityLabel("Scatto RAW")
                .accessibilityValue(cam.raw ? "Acceso" : "Spento")
            }
            Menu {
                Picker("Formato", selection: $cam.formato) { ForEach(Formato.allCases) { Text($0.rawValue).tag($0) } }
            } label: {
                Text(cam.formato.rawValue)
                    .font(.din(16))
                    .foregroundStyle(.white)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Formato \(cam.formato.rawValue)")
            Button { mostraImpostazioni = true } label: {
                Image(systemName: "gearshape").foregroundStyle(.white).rotationEffect(giro).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Impostazioni")
        }
        .font(.system(size: 18, weight: .medium))
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    // MARK: Anteprima

    private func anteprima(_ area: CGSize) -> some View {
        ZStack {
            Color(white: 0.06)
            if cam.permesso == .negato {
                senzaPermesso
            } else {
                #if targetEnvironment(simulator)
                if let i = cam.finta.immagine { Image(decorative: i, scale: 1).resizable() }
                #else
                Anteprima(sessione: cam.motore.sessione)
                #endif
                Mirino(area: area, tratto: $tratto)
                if let f = fuoco { segnoFuoco.position(f) }
                if cam.fuocoBloccato && fuoco == nil { bloccato }
                if cam.lampo { Color.black }
                if let c = cam.conto {
                    Text("\(c)").font(.din(120)).foregroundStyle(.white).shadow(color: .black.opacity(0.4), radius: 8).rotationEffect(giro)
                        .contentTransition(.numericText()).animation(.snappy, value: c)
                }
                if cam.staGuardando { Scansione() }
                sovrapposti(area)
            }
        }
        .frame(width: area.width, height: area.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(tocco(area))
        .simultaneousGesture(pizzico)
        .simultaneousGesture(trascina(area))
    }

    private func sovrapposti(_ area: CGSize) -> some View {
        VStack(spacing: 10) {
            if let m = cam.messaggio {
                Avviso(testo: m)
            } else if cam.disegna {
                Avviso(testo: "Trascina per disegnare il riquadro")
            } else if cam.bersaglio != nil && !cam.suggerimento.isEmpty {
                Text(cam.suggerimento)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(cam.allineato ? Color.black : Color.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(cam.allineato ? Tema.verde : Color.black.opacity(0.62), in: Capsule())
                    .rotationEffect(giro)
                    .animation(.none, value: cam.suggerimento)
            } else if cam.guida != nil {
                pillolaPosa
            }
            Spacer()
            if cam.stato.obiettivi.count > 1 && !cam.frontale { selettoreZoom }
            if cam.pro && !cam.frontale { PannelloPro() }
        }
        .padding(.top, 12)
        .padding(.bottom, cam.pro && !cam.frontale ? 0 : 12)
    }

    private var pillolaPosa: some View {
        let s = cam.somiglianza
        return Text(s == nil ? "Metti la persona nella sagoma" : (s! >= 0.82 ? "Posa giusta" : "Posa al \(Int(s! * 100))%"))
            .font(.system(size: 15, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle((s ?? 0) >= 0.82 ? Color.black : Color.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background((s ?? 0) >= 0.82 ? Tema.verde : Color.black.opacity(0.62), in: Capsule())
            .rotationEffect(giro)
    }

    private var selettoreZoom: some View {
        let attuale = cam.lettura.zoom
        let attivo = cam.pro ? cam.stato.obiettivi.last { $0.tipo == cam.obiettivoPro } : cam.stato.obiettivi.last { attuale >= $0.zoom * 0.99 }
        return HStack(spacing: 4) {
            if cam.stato.haMacro && !cam.pro { tastoMacro }
            ForEach(cam.stato.obiettivi) { o in
                let acceso = o == attivo
                Button { cam.scegli(o) } label: {
                    Text(acceso && !cam.pro ? testoZoom(attuale) + "×" : o.etichetta)
                        .font(.din(acceso ? 15 : 13))
                        .monospacedDigit()
                        .foregroundStyle(acceso ? Tema.ambra : .white)
                        .frame(width: acceso ? 46 : 36, height: 36)
                        .background(Color.black.opacity(acceso ? 0.55 : 0.32), in: Capsule())
                        .rotationEffect(giro)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Zoom \(o.etichetta)")
            }
        }
        .animation(.snappy(duration: 0.2), value: attivo)
    }

    /// Ambra quando la macro sta lavorando, barrato quando è spenta.
    private var tastoMacro: some View {
        Button {
            cam.macro.toggle()
            cam.messaggio = cam.macro ? "Macro automatica attiva" : "Macro spenta"
            cam.pulisciMessaggio(dopo: 1.4)
        } label: {
            Image(systemName: cam.macro ? "camera.macro" : "camera.macro.slash")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(cam.macro ? (cam.lettura.macro ? Tema.ambra : .white) : Tema.spento)
                .rotationEffect(giro)
                .frame(width: 36, height: 36)
                .background(Color.black.opacity(0.32), in: Circle())
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Macro automatica")
        .accessibilityValue(cam.macro ? "Attiva" : "Spenta")
    }

    private func testoZoom(_ z: CGFloat) -> String {
        let v = (z * 10).rounded() / 10
        let s = v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v)
        return (s.hasPrefix("0.") ? String(s.dropFirst()) : s).replacingOccurrences(of: ".", with: ",")
    }

    private var segnoFuoco: some View {
        ZStack {
            Angoli(braccio: 12).stroke(Tema.ambra, lineWidth: cam.fuocoBloccato ? 2.5 : 1.5).frame(width: 72, height: 72)
                .opacity(cam.lettura.cercaFuoco ? 0.45 : 1)
            Text(cam.fuocoBloccato ? "Bloccato" : (abs(evTocco) > 0.05 ? (evTocco > 0 ? "+" : "−") + Compositore.numero(Double(abs(evTocco))) + " EV" : "Tocca ancora per bloccare"))
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Tema.ambra).fixedSize()
                .padding(.horizontal, 8).padding(.vertical, 3).background(.black.opacity(0.55), in: Capsule()).offset(y: 54)
        }
        .shadow(color: .black.opacity(0.6), radius: 1.5)
        .animation(.easeInOut(duration: 0.15), value: cam.lettura.cercaFuoco)
        .transition(.opacity)
    }

    private var bloccato: some View {
        VStack {
            Spacer()
            Button { cam.sbloccaFuoco() } label: {
                Label("Fuoco bloccato", systemImage: "lock.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.black)
                    .padding(.horizontal, 12).frame(height: 30).background(Tema.ambra, in: Capsule()).frame(height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Tocca per sbloccare")
        }
        .padding(.bottom, cam.pro ? 190 : 62)
    }

    private var senzaPermesso: some View {
        VStack(spacing: 14) {
            Text("Serve la fotocamera").font(.title3.weight(.semibold))
            Text("Consenti l'accesso in Impostazioni per inquadrare e scattare.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Apri Impostazioni") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                .buttonStyle(.borderedProminent).tint(Tema.ambra).foregroundStyle(.black)
        }
        .padding(30)
    }

    // MARK: Gesti

    private func tocco(_ area: CGSize) -> some Gesture {
        SpatialTapGesture().onEnded { v in
            guard cam.permesso == .dato, !cam.disegna else { return }
            let p = CGPoint(x: v.location.x / area.width, y: v.location.y / area.height)
            // Secondo tocco nello stesso punto: blocca. Se era già bloccato, sblocca.
            if let f = fuoco, hypot(f.x - v.location.x, f.y - v.location.y) < 44 {
                if cam.fuocoBloccato {
                    cam.sbloccaFuoco()
                    withAnimation { fuoco = nil }
                    return
                }
                cam.tocca(CGPoint(x: f.x / area.width, y: f.y / area.height), blocca: true)
            } else {
                cam.tocca(p, blocca: false)
                evTocco = 0
                if !cam.pro { cam.manuali.ev = 0 }
                withAnimation(.easeOut(duration: 0.15)) { fuoco = v.location }
            }
            nascondiFuoco()
        }
    }

    private func nascondiFuoco() {
        let p = fuoco, e = evTocco
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if fuoco == p && evTocco == e && evPartenza == nil { withAnimation { fuoco = nil } }
        }
    }

    private var pizzico: some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if cam.guida != nil, cam.bersaglio == nil {
                    if posaPartenza == nil { posaPartenza = cam.guida }
                    cam.guida?.scala = min(1.8, max(0.35, (posaPartenza?.scala ?? 1) * v.magnification))
                    return
                }
                if zoomPartenza == nil { zoomPartenza = cam.lettura.zoom }
                cam.zoom((zoomPartenza ?? 1) * v.magnification)
            }
            .onEnded { _ in zoomPartenza = nil; posaPartenza = nil }
    }

    private func trascina(_ area: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in
                if cam.disegna {
                    let r = CGRect(x: min(v.startLocation.x, v.location.x), y: min(v.startLocation.y, v.location.y),
                                   width: abs(v.translation.width), height: abs(v.translation.height))
                    tratto = r.intersection(CGRect(origin: .zero, size: area))
                } else if fuoco != nil && !cam.pro {
                    if evPartenza == nil { evPartenza = cam.manuali.ev }
                    let e = min(3, max(-3, (evPartenza ?? 0) - Float(v.translation.height) / 90))
                    evTocco = (e * 10).rounded() / 10
                    cam.manuali.ev = evTocco
                } else if cam.guida != nil && zoomPartenza == nil {
                    if posaPartenza == nil { posaPartenza = cam.guida }
                    let p = posaPartenza?.sposta ?? .zero
                    cam.guida?.sposta = CGSize(width: p.width + v.translation.width, height: p.height + v.translation.height)
                }
            }
            .onEnded { _ in
                if let t = tratto {
                    cam.miraManuale(CGRect(x: t.minX / area.width, y: t.minY / area.height, width: t.width / area.width, height: t.height / area.height))
                    tratto = nil
                }
                evPartenza = nil
                posaPartenza = nil
                if fuoco != nil { nascondiFuoco() }
            }
    }

    // MARK: Strumenti

    @ViewBuilder private var strumenti: some View {
        if cam.scelta != nil {
            proposte
        } else if let g = cam.guida {
            HStack(spacing: 10) {
                PulsanteTondo(simbolo: "xmark", nome: "Togli la posa", giro: giro) { cam.guida = nil }
                Button { mostraPose = true } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(g.posa.nome).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        Text(g.posa.nota).font(.system(size: 12)).foregroundStyle(Tema.spento).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                PulsanteTondo(simbolo: "arrow.left.and.right.righttriangle.left.righttriangle.right", nome: "Specchia la posa", attivo: g.specchio, giro: giro) { cam.guida?.specchio.toggle() }
            }
            .padding(.horizontal, 14)
        } else {
            HStack(spacing: 10) {
                Button { cam.guarda() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "viewfinder").font(.system(size: 17, weight: .semibold))
                        Text(cam.staGuardando ? "Sto guardando" : "Trova lo scatto").font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .contentShape(Capsule())
                    .vetro(in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(cam.staGuardando)
                PulsanteTondo(simbolo: "rectangle.dashed", nome: "Disegna il riquadro", attivo: cam.disegna, giro: giro) { cam.disegna.toggle() }
                PulsanteTondo(simbolo: "figure.stand", nome: "Pose", giro: giro) { mostraPose = true }
                if !cam.frontale {
                    Button { cam.cambiaPro() } label: {
                        Text("Pro")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(cam.pro ? .black : .white)
                            .frame(width: 52, height: 44)
                            .contentShape(Capsule())
                            .vetro(in: Capsule(), attivo: cam.pro)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Controlli Pro")
                    .accessibilityAddTraits(cam.pro ? .isSelected : [])
                }
            }
        }
    }

    private var proposte: some View {
        HStack(spacing: 10) {
            PulsanteTondo(simbolo: "xmark", nome: "Togli il riquadro", giro: giro) { cam.togliRiquadro() }
            VStack(alignment: .leading, spacing: 2) {
                Text(cam.scelta?.titolo ?? "").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                if let c = cam.consigli.first {
                    if cam.evConsigliato != nil && (c.hasPrefix("Scurisci") || c.hasPrefix("Schiarisci")) {
                        Button { cam.applicaEV() } label: { Text(c).underline() }.buttonStyle(.plain).foregroundStyle(Tema.ambra)
                    } else {
                        Text(c).foregroundStyle(Tema.spento).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, alignment: .leading)
            if cam.proposte.count > 1 {
                HStack(spacing: 6) {
                    ForEach(Array(cam.proposte.enumerated()), id: \.element.id) { i, p in
                        Button { cam.mira(p) } label: { MiniRiquadro(p: p, acceso: cam.scelta?.id == p.id, orizzontale: cam.livella.giro.orizzontale) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Proposta \(i + 1): \(p.titolo)")
                    }
                }
            }
        }
        .padding(.horizontal, 14)
    }

    // MARK: Scatto

    private var scatto: some View {
        HStack {
            Button(action: apriLibreria) {
                MiniaturaUltima(foto: archivio.foto.first, inArrivo: archivio.inArrivo > 0).rotationEffect(giro)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Le tue foto")
            Button { cam.scatta() } label: { Otturatore(allineato: cam.allineato, occupato: cam.staScattando, conto: cam.conto != nil) }
                .buttonStyle(.plain)
                .accessibilityLabel(cam.conto != nil ? "Annulla autoscatto" : "Scatta")
            PulsanteTondo(simbolo: "arrow.triangle.2.circlepath", nome: "Cambia fotocamera", lato: 50, giro: giro) { cam.giraFotocamera() }
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 10)
    }

    private func applicaProva() {
        #if targetEnvironment(simulator)
        guard let p = Prova.valore("prova") else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            switch p {
            case "guarda", "allinea":
                cam.guarda()
                guard p == "allinea" else { return }
                // Muove la scena finché il punto entra nell'anello, come farebbe una persona.
                for _ in 0..<220 {
                    try? await Task.sleep(for: .milliseconds(90))
                    guard let b = cam.bersaglio, !cam.allineato else { continue }
                    let c = cam.ritaglio
                    cam.finta.sposta(CGVector(dx: (b.midX - c.midX) * 0.12, dy: (b.midY - c.midY) * 0.12))
                }
            case "posa": cam.guida = Posa.tutte.first { $0.id == (Prova.valore("posa") ?? "fianco") }.map { GuidaPosa(posa: $0) }
            case "pose": mostraPose = true
            case "fuoco": fuoco = CGPoint(x: 150, y: 260)
            case "pro": cam.cambiaPro()
            case "impostazioni": mostraImpostazioni = true
            default: break
            }
        }
        #endif
    }
}

private struct Scansione: View {
    @Environment(\.accessibilityReduceMotion) private var fermo
    @State private var su = false
    var body: some View {
        GeometryReader { g in
            Rectangle()
                .fill(LinearGradient(colors: [.clear, .white.opacity(0.22), .white.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                .frame(height: 70)
                .offset(y: su ? g.size.height - 70 : -70)
                .opacity(fermo ? 0 : 1)
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: false)) { su = true } }
        .allowsHitTesting(false)
    }
}

private struct MiniRiquadro: View {
    var p: Inquadratura
    var acceso: Bool
    var orizzontale: Bool
    var body: some View {
        let w: CGFloat = orizzontale ? 36 : 27, h: CGFloat = orizzontale ? 27 : 36
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.14))
            RoundedRectangle(cornerRadius: 1.5)
                .stroke(acceso ? Tema.ambra : .white.opacity(0.8), lineWidth: 1.5)
                .frame(width: max(4, p.riquadro.width * w), height: max(4, p.riquadro.height * h))
                .offset(x: p.riquadro.minX * w, y: p.riquadro.minY * h)
        }
        .frame(width: w, height: h)
        .frame(width: 40, height: 44)
        .contentShape(Rectangle())
    }
}

struct Otturatore: View {
    var allineato: Bool
    var occupato: Bool
    var conto: Bool
    var body: some View {
        ZStack {
            Circle().strokeBorder(allineato ? Tema.verde : .white, lineWidth: 4).frame(width: 78, height: 78)
            if conto {
                RoundedRectangle(cornerRadius: 6).fill(.white).frame(width: 28, height: 28)
            } else {
                Circle().fill(allineato ? Tema.verde : .white).frame(width: occupato ? 54 : 64, height: occupato ? 54 : 64)
            }
        }
        .shadow(color: allineato ? Tema.verde.opacity(0.8) : .clear, radius: 16)
        .animation(.easeOut(duration: 0.15), value: allineato)
        .animation(.easeOut(duration: 0.1), value: occupato)
        .contentShape(Circle())
    }
}

struct MiniaturaUltima: View {
    @Environment(Archivio.self) private var archivio
    var foto: Foto?
    var inArrivo: Bool
    @State private var immagine: UIImage?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.16))
            if let immagine, foto != nil {
                Image(uiImage: immagine).resizable().scaledToFill()
            } else {
                Image(systemName: "photo.on.rectangle").font(.system(size: 18)).foregroundStyle(Tema.spento)
            }
            if inArrivo { ProgressView().tint(.white) }
        }
        .frame(width: 50, height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.35), lineWidth: 1))
        .contentShape(Rectangle())
        .task(id: foto.map { "\($0.id)-\($0.versione)" }) {
            if let foto { immagine = await archivio.miniatura(foto) } else { immagine = nil }
        }
    }
}
