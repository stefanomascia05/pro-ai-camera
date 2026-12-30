import SwiftUI
import AVKit

struct VistaFotocamera: View {
    @Environment(Fotocamera.self) private var cam
    @Environment(Archivio.self) private var archivio
    @Environment(\.scenePhase) private var fase

    var apriLibreria: () -> Void

    @State private var mostraPose = false
    @State private var mostraImpostazioni = false
    @State private var mostraLook = false
    @GestureState private var pressione: Pressione?
    @State private var fuoco: CGPoint?
    @State private var evTocco: Float = 0
    @State private var evPartenza: Float?
    @State private var zoomPartenza: CGFloat?
    @State private var tratto: CGRect?
    @State private var posaPartenza: GuidaPosa?
    @Namespace private var spazioZoom

    private var giro: Angle { cam.livella.giro.angoloIcone }

    var body: some View {
        GeometryReader { g in
            let alto = min(g.size.width * 4 / 3, g.size.height - 56 - 168)
            VStack(spacing: 0) {
                barraAlta.frame(height: 56)
                anteprima(CGSize(width: alto * 0.75, height: alto))
                    .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
                scatto.frame(height: 88)
                Spacer(minLength: 0)
                Group {
                    if cam.proposte.count > 1 { strisciaProposte.transition(.opacity) } else { barraBassa.transition(.opacity) }
                }
                .frame(height: cam.proposte.count > 1 ? 68 : 56)
                .animation(.snappy(duration: 0.3), value: cam.proposte.count > 1)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.25), value: cam.livella.giro)
        .task { await cam.accendi() }
        .onChange(of: fase) { _, f in
            if f == .active { Task { await cam.accendi() } } else if f == .background {
                if let r = cam.raffica { cam.tieni([r.migliore]) }      // non si perde niente se chiudi senza scegliere
                cam.spegni()
            }
        }
        .onChange(of: cam.livella.giro) { cam.guida = cam.guida }
        .onCameraCaptureEvent { e in
            switch e.phase {
            case .began: cam.premi()
            case .ended: cam.rilascia()
            case .cancelled: cam.rilascia(annulla: true)
            @unknown default: break
            }
        }
        .fullScreenCover(item: Binding(get: { cam.raffica }, set: { if $0 == nil { cam.raffica = nil } })) { SceltaRaffica(raffica: $0) }
        .sheet(isPresented: $mostraPose) { SceltaPosa().presentationDetents([.medium, .large]) }
        .sheet(isPresented: $mostraImpostazioni) { Impostazioni().presentationDetents([.medium, .large]) }
        .onAppear { applicaProva() }
    }

    // MARK: Barra in alto

    private var barraAlta: some View {
        @Bindable var cam = cam
        return GruppoVetro {
            HStack(spacing: 10) {
                if cam.stato.haFlash {
                    PulsanteTondo(simbolo: cam.flash == .off ? "bolt.slash.fill" : (cam.flash == .auto ? "bolt.badge.automatic.fill" : "bolt.fill"),
                                  nome: "Flash", attivo: cam.flash == .on, giro: giro) {
                        cam.flash = cam.flash == .off ? .auto : (cam.flash == .auto ? .on : .off)
                    }
                    .accessibilityValue(cam.flash == .off ? "Spento" : (cam.flash == .auto ? "Automatico" : "Acceso"))
                }
                Spacer()
                if cam.pro && cam.stato.raw != .nessuno && !cam.frontale {
                    Button { cam.cambiaRAW() } label: {
                        Text(cam.stato.raw == .proraw ? "ProRAW" : "RAW")
                            .font(.system(size: 14, weight: .semibold))
                            .strikethrough(!cam.raw, color: .white.opacity(0.7))
                            .foregroundStyle(cam.raw ? .black : .white)
                            .padding(.horizontal, 14).frame(height: 44)
                            .contentShape(Capsule())
                            .vetro(in: Capsule(), attivo: cam.raw)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Scatto RAW")
                    .accessibilityValue(cam.raw ? "Acceso" : "Spento")
                }
                HStack(spacing: 0) {
                    Menu {
                        Picker("Autoscatto", selection: $cam.autoscatto) {
                            Label("Spento", systemImage: "timer").tag(0)
                            Text("3 secondi").tag(3)
                            Text("10 secondi").tag(10)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "timer").font(.system(size: 17, weight: .medium))
                            if cam.autoscatto > 0 { Text("\(cam.autoscatto)").font(.numeri(14)) }
                        }
                        .foregroundStyle(cam.autoscatto == 0 ? .white : Tema.accento)
                        .rotationEffect(giro)
                        .frame(minWidth: 46, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Autoscatto")
                    Menu {
                        Picker("Formato", selection: $cam.formato) { ForEach(Formato.allCases) { Text($0.rawValue).tag($0) } }
                    } label: {
                        Text(cam.formato.rawValue)
                            .font(.numeri(15))
                            .foregroundStyle(cam.formato == .tre4 ? .white : Tema.accento)
                            .rotationEffect(giro)
                            .frame(minWidth: 46, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Formato \(cam.formato.rawValue)")
                }
                .padding(.horizontal, 4)
                .vetro(in: Capsule())
                PulsanteTondo(simbolo: "gearshape", nome: "Impostazioni", giro: giro) { mostraImpostazioni = true }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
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
                if cam.look != nil || cam.lunga { MirinoLook(elaboratore: cam.elaboratore).id(cam.frontale) }
                Mirino(area: area, tratto: $tratto)
                if let f = fuoco { segnoFuoco.position(f) }
                if cam.fuocoBloccato && fuoco == nil { bloccato }
                if cam.lampo { Color.black }
                if let c = cam.conto {
                    Text("\(c)").font(.system(size: 130, weight: .thin)).monospacedDigit().foregroundStyle(.white).shadow(color: .black.opacity(0.4), radius: 8).rotationEffect(giro)
                        .contentTransition(.numericText()).animation(.snappy, value: c)
                }
                if let c = cam.contoRaffica {
                    Text("\(c)").font(.system(size: 96, weight: .light)).monospacedDigit().foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 8).rotationEffect(giro)
                        .accessibilityLabel("\(c) scatti")
                }
                if cam.staGuardando { Scansione() }
                sovrapposti(area)
            }
        }
        .frame(width: area.width, height: area.height)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(Rectangle())
        .gesture(tocco(area))
        .simultaneousGesture(pizzico)
        .simultaneousGesture(trascina(area))
    }

    private func sovrapposti(_ area: CGSize) -> some View {
        VStack(spacing: 10) {
            ZStack(alignment: .top) {
                if cam.pro && !cam.frontale && !cam.istogramma.isEmpty {
                    Istogramma(valori: cam.istogramma).frame(width: 74, height: 28).padding(8)
                        .vetro(in: RoundedRectangle(cornerRadius: 14, style: .continuous), tocco: false)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                indicazione
            }
            Spacer()
            GruppoVetro(spazio: 8) {
                VStack(spacing: 10) {
                    if cam.scelta == nil { rigaZoom }
                    if cam.scelta != nil { pannelloProposte } else if mostraLook { StrisciaLook() } else if cam.lunga { pannelloLunga } else if cam.guida != nil { pannelloPosa } else if cam.pro && !cam.frontale { PannelloPro() }
                }
            }
        }
        .padding(10)
        .allowsHitTesting(cam.avanzamentoPosa == nil)
        .animation(.snappy(duration: 0.3), value: cam.scelta?.id)
        .animation(.snappy(duration: 0.3), value: cam.guida?.posa.id)
        .animation(.snappy(duration: 0.3), value: cam.pro)
        .animation(.snappy(duration: 0.3), value: mostraLook)
        .animation(.snappy(duration: 0.3), value: cam.lunga)
        .animation(.snappy(duration: 0.25), value: cam.messaggio)
    }

    @ViewBuilder private var indicazione: some View {
        if let m = cam.messaggio {
            Avviso(testo: m)
        } else if cam.valutando {
            Avviso(testo: "Scelgo la migliore…")
        } else if cam.avanzamentoPosa != nil {
            Avviso(testo: "Tieni fermo il telefono")
        } else if cam.disegna {
            Avviso(testo: "Trascina un dito per disegnare il riquadro")
        } else if cam.bersaglio != nil && !cam.suggerimento.isEmpty {
            pillola(cam.suggerimento, giusto: cam.allineato, zoom: cam.zoomDaFare)
        } else if cam.guida != nil {
            let s = cam.somiglianza ?? 0
            pillola(cam.somiglianza == nil ? "Metti la persona nella sagoma" : (s >= 0.82 ? "Posa giusta" : "Posa al \(Int(s * 100))%"), giusto: s >= 0.82)
        }
    }

    private func pillola(_ t: String, giusto: Bool, zoom: CGFloat? = nil) -> some View {
        HStack(spacing: 10) {
            Text(t).fixedSize()
            if let zoom {
                // Lo zoom da raggiungere si vede sempre; se quello automatico è spento, un tocco lo fa.
                Button { cam.zoomaSulBersaglio() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: zoom > cam.lettura.zoom ? "plus.magnifyingglass" : "minus.magnifyingglass").font(.system(size: 14, weight: .semibold))
                        Text(Compositore.testoZoom(zoom)).fixedSize()
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 11).frame(height: 30)
                    .background(Tema.accento, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Zooma a \(Compositore.testoZoom(zoom))")
            }
        }
        .font(.system(size: 17, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(giusto ? Color.black : Color.white)
        .padding(.leading, 20).padding(.trailing, zoom == nil ? 20 : 6)
        .frame(height: 42)
        .background { if giusto { Capsule().fill(Tema.verde) } }
        .vetro(in: Capsule(), tocco: false)
        .rotationEffect(giro)
        .animation(.none, value: t)
    }

    // MARK: Zoom

    private var rigaZoom: some View {
        ZStack {
            if cam.stato.obiettivi.count > 1 && !cam.frontale { selettoreZoom }
            if cam.stato.haMacro && !cam.pro && !cam.frontale { tastoMacro.frame(maxWidth: .infinity, alignment: .leading) }
            tastoLook.frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// Giallo quando nel mirino c'è un look.
    private var tastoLook: some View {
        Button { mostraLook.toggle() } label: {
            Image(systemName: "camera.filters")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(mostraLook ? .black : (cam.look != nil ? Tema.accento : .white))
                .rotationEffect(giro)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .vetro(in: Circle(), attivo: mostraLook)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Look dal vivo")
        .accessibilityValue(cam.look?.nome ?? "Nessuno")
    }

    private var selettoreZoom: some View {
        let attuale = cam.lettura.zoom
        let attivo = cam.pro ? cam.stato.obiettivi.last { $0.tipo == cam.obiettivoPro } : cam.stato.obiettivi.last { attuale >= $0.zoom * 0.99 }
        return HStack(spacing: 0) {
            ForEach(cam.stato.obiettivi) { o in
                let acceso = o == attivo
                Button { cam.scegli(o) } label: {
                    Text(acceso ? (cam.pro ? o.etichetta : testoZoom(attuale)) + "×" : o.etichetta)
                        .font(.numeri(acceso ? 14 : 13))
                        .foregroundStyle(acceso ? Tema.accento : .white)
                        .rotationEffect(giro)
                        .frame(width: acceso ? 44 : 38, height: 36)
                        .background { if acceso { Capsule().fill(.black.opacity(0.35)).matchedGeometryEffect(id: "zoom", in: spazioZoom) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Zoom \(o.etichetta)")
                .accessibilityAddTraits(acceso ? .isSelected : [])
            }
        }
        .padding(4)
        .vetro(in: Capsule())
        .animation(.snappy(duration: 0.25), value: attivo)
    }

    /// Giallo quando la macro sta lavorando, barrato quando è spenta.
    private var tastoMacro: some View {
        Button {
            cam.macro.toggle()
            cam.messaggio = cam.macro ? "Macro automatica attiva" : "Macro spenta"
            cam.pulisciMessaggio(dopo: 1.4)
        } label: {
            Image(systemName: cam.macro ? "camera.macro" : "camera.macro.slash")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(cam.macro && cam.lettura.macro ? Tema.accento : .white)
                .contentTransition(.symbolEffect(.replace))
                .rotationEffect(giro)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .vetro(in: Circle())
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
        let ev = CGFloat(cam.pro ? 0 : evTocco)
        return ZStack {
            // Quadrato con le quattro tacche e il sole da trascinare per la luce.
            Path { p in
                p.addRect(CGRect(x: 0, y: 0, width: 76, height: 76))
                for (a, b) in [((38, 0), (38, 6)), ((38, 70), (38, 76)), ((0, 38), (6, 38)), ((70, 38), (76, 38))] as [((CGFloat, CGFloat), (CGFloat, CGFloat))] {
                    p.move(to: CGPoint(x: a.0, y: a.1)); p.addLine(to: CGPoint(x: b.0, y: b.1))
                }
            }
            .stroke(Tema.accento, lineWidth: cam.fuocoBloccato ? 2 : 1)
            .frame(width: 76, height: 76)
            .opacity(cam.lettura.cercaFuoco ? 0.45 : 1)
            if !cam.pro {
                Image(systemName: "sun.max.fill").font(.system(size: 19)).foregroundStyle(Tema.accento).offset(x: 56, y: -ev * 18)
            }
            Text(cam.fuocoBloccato ? "Bloccato" : (abs(evTocco) > 0.05 ? (evTocco > 0 ? "+" : "−") + Compositore.numero(Double(abs(evTocco))) + " EV" : "Tocca ancora per bloccare"))
                .font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(Tema.accento).fixedSize()
                .padding(.horizontal, 10).padding(.vertical, 4).background(.black.opacity(0.65), in: Capsule()).offset(y: 60)
        }
        .animation(.easeInOut(duration: 0.15), value: cam.lettura.cercaFuoco)
        .transition(.scale(scale: 1.35).combined(with: .opacity))
    }

    private var bloccato: some View {
        VStack {
            Button { cam.sbloccaFuoco() } label: {
                Label("Fuoco bloccato", systemImage: "lock.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.black)
                    .padding(.horizontal, 14).frame(height: 34).background(Tema.accento, in: Capsule()).frame(height: 44)
            }
            .buttonStyle(Premibile())
            .accessibilityHint("Tocca per sbloccare")
            Spacer()
        }
        .padding(.top, 56)
    }

    private var senzaPermesso: some View {
        ContentUnavailableView {
            Label("Serve la fotocamera", systemImage: "camera.fill")
        } description: {
            Text("Consenti l'accesso in Impostazioni per inquadrare e scattare.")
        } actions: {
            Button("Apri Impostazioni") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                .buttonStyle(.borderedProminent).tint(Tema.accento).buttonBorderShape(.capsule).foregroundStyle(.black)
        }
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

    // MARK: Pannelli sopra la foto

    private var pannelloPosa: some View {
        let g = cam.guida
        return HStack(spacing: 6) {
            iconaPannello("xmark", "Togli la posa") { cam.guida = nil }
            Button { mostraPose = true } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(g?.posa.nome ?? "").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    Text(g?.posa.nota ?? "").font(.system(size: 13)).foregroundStyle(.white.opacity(0.75)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            iconaPannello("arrow.left.and.right.righttriangle.left.righttriangle.right.fill", "Specchia la posa", accesa: g?.specchio ?? false) { cam.guida?.specchio.toggle() }
        }
        .padding(6)
        .frame(minHeight: 60)
        .vetro(in: RoundedRectangle(cornerRadius: 26, style: .continuous), tocco: false)
    }

    private var pannelloLunga: some View {
        @Bindable var cam = cam
        return VStack(spacing: 8) {
            Picker("Che cosa", selection: $cam.tipoPosa) { ForEach(LungaPosa.Tipo.allCases) { Text($0.nome).tag($0) } }.pickerStyle(.segmented)
            Picker("Durata", selection: $cam.durataPosa) { ForEach([1, 2, 4, 8], id: \.self) { Text("\($0) s").tag($0) } }.pickerStyle(.segmented)
            Text(cam.tipoPosa == .acqua ? "Per cascate, mare, nuvole e folla." : "Per fari, luna park e scie di luce al buio.")
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
        }
        .padding(12)
        .vetro(in: RoundedRectangle(cornerRadius: 26, style: .continuous), tocco: false)
        .opacity(cam.avanzamentoPosa == nil ? 1 : 0)
        .disabled(cam.avanzamentoPosa != nil)
    }

    private var pannelloProposte: some View {
        HStack(alignment: .top, spacing: 6) {
            iconaPannello("xmark", "Togli il riquadro") { cam.annulla() }
            VStack(alignment: .leading, spacing: 2) {
                Text(cam.scelta?.titolo ?? "").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
                if let m = cam.scelta?.motivo, !m.isEmpty { Text(m).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true) }
                if let c = cam.consigli.first, !cam.centrato {
                    if cam.evConsigliato != nil && (c.hasPrefix("Scurisci") || c.hasPrefix("Schiarisci")) {
                        Button { cam.applicaEV() } label: { Label(c, systemImage: "sun.max").fontWeight(.medium) }.buttonStyle(.plain).foregroundStyle(Tema.accento)
                    } else {
                        Label(c, systemImage: "lightbulb").foregroundStyle(Tema.accento).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .font(.system(size: 13))
            .labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.trailing, 10)
        }
        .padding(6)
        .vetro(in: RoundedRectangle(cornerRadius: 26, style: .continuous), tocco: false)
    }

    /// Come verrebbe ogni proposta, con lo zoom che serve. Prende il posto delle modalità finché scegli.
    private var strisciaProposte: some View {
        HStack(spacing: 4) {
            Button(action: apriLibreria) { MiniaturaUltima(foto: archivio.foto.first, inArrivo: archivio.inArrivo > 0).rotationEffect(giro) }
                .buttonStyle(Premibile())
                .accessibilityLabel("Le tue foto")
            Spacer(minLength: 2)
            ForEach(Array(cam.proposte.enumerated()), id: \.element.id) { i, p in
                let accesa = cam.scelta?.id == p.id
                Button { cam.mira(p) } label: {
                    Group {
                        if let m = cam.miniature[p.id] { Image(decorative: m, scale: 1).resizable().scaledToFit() } else { Color.white.opacity(0.14).aspectRatio(0.75, contentMode: .fit) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(accesa ? Tema.accento : .white.opacity(0.25), lineWidth: accesa ? 2.5 : 0.5) }
                    .overlay(alignment: .bottom) {
                        Text(Compositore.testoZoom(p.zoom)).font(.system(size: 11, weight: .bold)).monospacedDigit()
                            .foregroundStyle(accesa ? .black : .white)
                            .padding(.horizontal, 6).frame(height: 17)
                            .background(accesa ? AnyShapeStyle(Tema.accento) : AnyShapeStyle(.black.opacity(0.6)), in: Capsule())
                            .padding(.bottom, 4)
                    }
                    .frame(maxWidth: 62).frame(height: 68)
                    .rotationEffect(giro)
                    .contentShape(Rectangle())
                }
                .buttonStyle(Premibile())
                .accessibilityLabel("Proposta \(i + 1): \(p.titolo), \(Compositore.testoZoom(p.zoom))")
                .accessibilityAddTraits(accesa ? .isSelected : [])
            }
        }
        .padding(.horizontal, 20)
    }

    private func iconaPannello(_ s: String, _ n: String, accesa: Bool = false, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 15, weight: .semibold)).foregroundStyle(accesa ? .black : .white)
                .frame(width: 36, height: 36).background(accesa ? AnyShapeStyle(Tema.accento) : AnyShapeStyle(.white.opacity(0.16)), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(Premibile())
        .accessibilityLabel(n)
        .accessibilityAddTraits(accesa ? .isSelected : [])
    }

    // MARK: Scatto

    private var scatto: some View {
        HStack(spacing: 0) {
            capsula(cam.staGuardando ? nil : "viewfinder", "Trova", "Trova lo scatto") { cam.guarda() }
                .disabled(cam.staGuardando || cam.avanzamentoPosa != nil)
                .frame(maxWidth: .infinity)
            Otturatore(allineato: cam.allineato, conto: cam.conto != nil || cam.avanzamentoPosa != nil, avanzamento: cam.avanzamentoPosa)
                .environment(\.premuto, pressione != nil || (cam.staScattando && cam.avanzamentoPosa == nil))
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($pressione) { v, p, _ in p = Pressione(fuori: hypot(v.translation.width, v.translation.height) > 90) })
                .onChange(of: pressione) { prima, ora in
                    if prima == nil, ora != nil { cam.premi() } else if ora == nil, let prima { cam.rilascia(annulla: prima.fuori) }
                }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(cam.conto != nil ? "Annulla autoscatto" : (cam.avanzamentoPosa != nil ? "Termina la posa" : "Scatta"))
                .accessibilityHint("Tieni premuto per la raffica")
                .accessibilityAction { cam.scatta() }
            capsula("rectangle.dashed", "Riquadro", "Disegna il riquadro", attiva: cam.disegna) { cam.disegna.toggle() }
                .disabled(cam.avanzamentoPosa != nil)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 8)
    }

    private func capsula(_ simbolo: String?, _ testo: String, _ nome: String, attiva: Bool = false, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            HStack(spacing: 7) {
                if let simbolo { Image(systemName: simbolo).font(.system(size: 16, weight: .semibold)).foregroundStyle(attiva ? .black : Tema.accento) } else { ProgressView().controlSize(.small).tint(.white) }
                Text(testo).font(.system(size: 15, weight: .semibold)).foregroundStyle(attiva ? .black : .white)
            }
            .padding(.horizontal, 15)
            .frame(height: 44)
            .contentShape(Capsule())
            .vetro(in: Capsule(), attivo: attiva)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nome)
        .accessibilityAddTraits(attiva ? .isSelected : [])
    }

    // MARK: Barra in basso

    private struct Pressione: Equatable { var fuori = false }

    private enum Modo: Hashable { case pose, foto, lunga, pro }

    private var modo: Binding<Modo> {
        Binding(get: { cam.pro ? .pro : cam.lunga ? .lunga : (cam.guida != nil || mostraPose ? .pose : .foto) }, set: { n in
            switch n {
            case .foto:
                cam.guida = nil
                cam.impostaPro(false)
                cam.impostaLunga(false)
            case .lunga:
                cam.guida = nil
                cam.impostaLunga(true)
            case .pro:
                cam.guida = nil
                cam.impostaPro(true)
            case .pose:
                cam.impostaPro(false)
                cam.impostaLunga(false)
                mostraPose = true
            }
        })
    }

    private var barraBassa: some View {
        GruppoVetro {
            HStack {
                Button(action: apriLibreria) {
                    MiniaturaUltima(foto: archivio.foto.first, inArrivo: archivio.inArrivo > 0).rotationEffect(giro)
                }
                .buttonStyle(Premibile())
                .accessibilityLabel("Le tue foto")
                Spacer()
                Segmenti(voci: cam.frontale ? [(Modo.pose, "Pose"), (.foto, "Foto")] : [(Modo.pose, "Pose"), (.foto, "Foto"), (.lunga, "Lunga"), (.pro, "Pro")], scelta: modo, stretta: true)
                    .disabled(cam.avanzamentoPosa != nil)
                Spacer()
                PulsanteTondo(simbolo: "arrow.triangle.2.circlepath", nome: "Cambia fotocamera", lato: 48, giro: giro) { cam.giraFotocamera() }
            }
        }
        .padding(.horizontal, 20)
    }

    private func applicaProva() {
        #if targetEnvironment(simulator)
        guard let p = Prova.valore("prova") else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            switch p {
            case "guarda", "allinea":
                while cam.elaboratore.fotogramma == nil { try? await Task.sleep(for: .milliseconds(300)) }
                cam.guarda()
                guard p == "allinea" else { return }
                // Muove la scena finché il punto entra nell'anello, come farebbe una persona.
                var visto: CGRect?
                for _ in 0..<3000 {
                    try? await Task.sleep(for: .milliseconds(60))
                    guard let b = cam.bersaglio, b != visto, !cam.allineato else { continue }
                    visto = b
                    let c = cam.ritaglio
                    cam.finta.sposta(CGVector(dx: (b.midX - c.midX) * 0.22, dy: (b.midY - c.midY) * 0.22))
                }
            case "posa": cam.guida = Posa.tutte.first { $0.id == (Prova.valore("posa") ?? "fianco") }.map { GuidaPosa(posa: $0) }
            case "pose": mostraPose = true
            case "fuoco": fuoco = CGPoint(x: 150, y: 260)
            case "pro": cam.impostaPro(true)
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

struct Otturatore: View {
    var allineato: Bool
    var conto: Bool
    var avanzamento: Double?
    @Environment(\.premuto) private var premuto
    var body: some View {
        ZStack {
            Circle().strokeBorder(allineato ? Tema.verde : .white.opacity(avanzamento == nil ? 1 : 0.3), lineWidth: 4).frame(width: 78, height: 78)
            if let avanzamento {
                Circle().trim(from: 0, to: avanzamento).stroke(Tema.accento, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)).frame(width: 74, height: 74)
                    .animation(.linear(duration: 0.15), value: avanzamento)
            }
            RoundedRectangle(cornerRadius: conto ? 8 : 33, style: .continuous)
                .fill(allineato ? Tema.verde : .white)
                .frame(width: conto ? 30 : 66, height: conto ? 30 : 66)
                .scaleEffect(premuto ? 0.88 : 1)
        }
        .shadow(color: allineato ? Tema.verde.opacity(0.7) : .clear, radius: 14)
        .animation(.snappy(duration: 0.2), value: allineato)
        .animation(.snappy(duration: 0.2), value: conto)
        .animation(.snappy(duration: 0.15), value: premuto)
        .contentShape(Circle())
    }
}

private struct ChiavePremuto: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Come sull'iPhone: il cerchio interno si stringe, l'anello resta fermo.
    var premuto: Bool {
        get { self[ChiavePremuto.self] }
        set { self[ChiavePremuto.self] = newValue }
    }
}

struct MiniaturaUltima: View {
    @Environment(Archivio.self) private var archivio
    var foto: Foto?
    var inArrivo: Bool
    @State private var immagine: UIImage?
    var body: some View {
        ZStack {
            if let immagine, foto != nil {
                Image(uiImage: immagine).resizable().scaledToFill().frame(width: 44, height: 44).clipShape(Circle())
            } else {
                Image(systemName: "photo.on.rectangle").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
            }
            if inArrivo { ProgressView().tint(.white) }
        }
        .frame(width: 48, height: 48)
        .contentShape(Circle())
        .vetro(in: Circle())
        .task(id: foto.map { "\($0.id)-\($0.versione)" }) {
            if let foto { immagine = await archivio.miniatura(foto) } else { immagine = nil }
        }
    }
}
