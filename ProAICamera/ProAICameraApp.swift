import SwiftUI

@main
struct ProAICameraApp: App {
    @State private var cam = Fotocamera()
    @State private var archivio = Archivio()
    @State private var mieiLook = MieiLook()

    init() {
        UserDefaults.standard.register(defaults: ["salvaInFoto": true, "zoomAutomatico": true, "livella": true])
    }

    var body: some Scene {
        WindowGroup {
            Radice()
                .environment(cam)
                .environment(archivio)
                .environment(mieiLook)
                .preferredColorScheme(.dark)
                .tint(.white)     // icone e menu bianchi come nelle app di sistema; il giallo solo dove qualcosa è attivo
        }
    }
}

struct Radice: View {
    @Environment(Fotocamera.self) private var cam
    @Environment(Archivio.self) private var archivio
    @Environment(MieiLook.self) private var mieiLook
    @State private var libreria = false

    var body: some View {
        VistaFotocamera { libreria = true }
            .statusBarHidden()
            .fullScreenCover(isPresented: $libreria, onDismiss: {
                cam.coperta = false
                Task { await cam.accendi() }
            }) { Libreria() }
            .onChange(of: libreria) { _, aperta in if aperta { cam.coperta = true; cam.spegni() } }
            .onAppear {
                cam.suFoto = { f, formato in ricevi(f, formato) }
                if let id = UserDefaults.standard.string(forKey: "lookVivo") { cam.look = LookVivo.tutti(mieiLook).first { $0.id == id } }
                #if targetEnvironment(simulator)
                prove()
                #endif
            }
    }

    private func ricevi(_ f: FotoScattata, _ formato: Formato) {
        var r = cam.look?.ricetta ?? Ricetta()
        r.geometria = Geometria()
        r.zone = Zone()
        r.usaElaborata = false
        // Il ritaglio si calcola sulla foto vera: vale anche se il telefono era quasi piatto.
        if let d = LettoreDati.dimensioni(f.grezza ?? f.elaborata ?? Data()), d.width > 0, d.height > 0 {
            let largo = d.width > d.height
            let taglio = Compositore.pieno(rapporto: largo ? 1 / formato.rapporto : formato.rapporto, immagine: d.width / d.height)
            if taglio.width < 0.995 || taglio.height < 0.995 { r.geometria.ritaglio = taglio }
        }
        r.effetti.seme = Int.random(in: 1...9999)
        Task {
            let nuova: Foto?
            if let g = f.grezza {
                nuova = await archivio.aggiungi(g, estensione: "dng", raw: true, elaborata: f.elaborata, ricetta: r)
            } else if let e = f.elaborata {
                nuova = await archivio.aggiungi(e, estensione: "heic", raw: false, ricetta: r)
            } else { nuova = nil }
            guard let nuova else {
                cam.messaggio = "Non riesco a salvare. Controlla lo spazio libero."
                cam.pulisciMessaggio()
                return
            }
            if UserDefaults.standard.bool(forKey: "salvaInFoto") {
                do { try await Esportazione.inFoto(nuova) } catch {
                    cam.messaggio = error.localizedDescription
                    cam.pulisciMessaggio(dopo: 4)
                }
            }
        }
    }

    #if targetEnvironment(simulator)
    private func prove() {
        guard let c = Prova.valore("importa") else { return }
        if Prova.valore("svuota") != nil { archivio.elimina(Set(archivio.foto.map(\.id))) }
        Task {
            if archivio.foto.isEmpty {
                for (i, u) in ((try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: c), includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }).enumerated() {
                    guard let d = try? Data(contentsOf: u) else { continue }
                    var r = Ricetta()
                    let raw = ["dng", "nef"].contains(u.pathExtension.lowercased())
                    let look = raw ? "originale" : ["meriggio", "carbone", "litorale", "lampara", "gallura"][i % 5]
                    r.look = look
                    r.effetti = Look.trova(look).effetti(da: r.effetti)
                    if i % 3 == 1 && !raw { r.cornice = .bianco; r.timbroData = true }
                    if i % 3 == 2 && !raw { r.cornice = .negativo }
                    await archivio.aggiungi(d, estensione: u.pathExtension, raw: raw, ricetta: r)
                }
            }
            if let n = Prova.valore("album") { archivio.metti(Set(archivio.foto.prefix(2).map(\.id)), in: archivio.creaAlbum(n).id) }
            libreria = true
        }
    }
    #endif
}
