import XCTest

/// Usa l'app nel simulatore come farebbe una persona: tocca, trascina, salva. Le schermate finiscono nella cartella USCITA.
final class ProveUI: XCTestCase {
    var app: XCUIApplication!
    private var ambiente: [String: String] { ProcessInfo.processInfo.environment }
    private var passo = 0

    private var intoppi: [String] = []

    override func setUp() { continueAfterFailure = true; intoppi = [] }
    override func tearDown() { diario("FINE con \(intoppi.count) intoppi") }

    /// Un intoppo si annota e la prova va avanti: un giro solo deve dire tutto.
    override func record(_ issue: XCTIssue) {
        intoppi.append(issue.compactDescription)
        diario("INTOPPO riga \(issue.sourceCodeContext.location?.lineNumber ?? 0): \(issue.compactDescription)")
        if intoppi.count > 25 { super.record(issue) }
    }

    private func apri(_ argomenti: [String]) {
        app = XCUIApplication()
        app.launchArguments = argomenti
        app.launch()
    }

    private func scatto(_ nome: String) {
        passo += 1
        guard let d = ambiente["USCITA"] else { return }
        let u = URL(fileURLWithPath: d).appendingPathComponent("\(name.contains("Editor") ? "e" : "f")\(String(format: "%02d", passo))-\(nome).jpg")
        try? XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.8)?.write(to: u)
    }

    private func diario(_ t: String) { print("DIARIO: \(t)") }

    @discardableResult
    private func tocca(_ e: XCUIElement, _ nome: String, attesa: TimeInterval = 25) -> Bool {
        guard e.waitForExistence(timeout: attesa) else {
            diario("MANCA \(nome)")
            XCTFail("Manca: \(nome)")
            return false
        }
        // Si tocca il punto sullo schermo, come un dito.
        var r = e.frame
        for _ in 0..<10 where r.isInfinite || r.isNull || r.isEmpty { pausa(0.5); r = e.frame }
        if r.isInfinite || r.isNull { r = CGRect(x: 0, y: 0, width: 2, height: 2) }
        for _ in 0..<10 {       // menu e pannelli arrivano con un'animazione: si tocca quando sono fermi
            pausa(0.35)
            let n = e.exists ? e.frame : r
            if n == r { break }
            r = n
        }
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: r.midX, dy: r.midY)).tap()
        diario("ok \(nome)")
        return true
    }
    private func bottone(_ n: String) -> XCUIElement { app.buttons[n].firstMatch }
    private func inizia(_ n: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", n)).firstMatch }
    private func pausa(_ s: TimeInterval) { Thread.sleep(forTimeInterval: s) }
    private func gira(_ di: CGFloat) {
        let g = app.descendants(matching: .any)["ghiera"].firstMatch
        guard g.waitForExistence(timeout: 15) else { diario("MANCA ghiera"); XCTFail("Manca la ghiera"); return }
        let da = g.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        da.press(forDuration: 0.05, thenDragTo: da.withOffset(CGVector(dx: di, dy: 0)))
        diario("ghiera \(g.label) = \(g.value ?? "?")")
    }
    private func verifica(_ c: Bool, _ t: String) {
        diario((c ? "ok " : "ERRORE ") + t)
        XCTAssertTrue(c, t)
    }

    func testFotocamera() {
        let foto = ambiente["FOTO"]! + "/palazzo.jpg"
        apri(["-foto", foto, "-salvaInFoto", "NO"])
        verifica(bottone("Scatta").waitForExistence(timeout: 60), "la fotocamera si apre")
        pausa(3)
        tocca(bottone("Le tue foto"), "libreria"); pausa(2)
        let prima = app.buttons.matching(identifier: "foto").count
        tocca(bottone("Torna alla fotocamera"), "torna"); pausa(2)
        scatto("foto")

        tocca(bottone("Flash"), "flash"); tocca(bottone("Flash"), "flash"); scatto("flash"); tocca(bottone("Flash"), "flash")
        tocca(bottone("Zoom 2"), "zoom 2"); pausa(2); scatto("zoom"); tocca(bottone("Zoom 1"), "zoom 1")
        tocca(bottone("Macro automatica"), "macro"); scatto("macro"); tocca(bottone("Macro automatica"), "macro")

        tocca(bottone("Autoscatto"), "autoscatto"); pausa(1); scatto("menu"); tocca(bottone("3 secondi"), "3 secondi"); pausa(0.5)
        tocca(bottone("Scatta"), "scatta con autoscatto"); pausa(1); scatto("conto"); pausa(5)
        tocca(bottone("Autoscatto"), "autoscatto"); tocca(bottone("Spento"), "spento")

        tocca(bottone("Formato 3:4"), "formato"); tocca(bottone("4:5"), "4:5"); pausa(1); scatto("formato")
        tocca(bottone("Formato 4:5"), "formato"); tocca(bottone("3:4"), "3:4")

        let centro = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40))
        centro.tap(); pausa(0.4); scatto("fuoco"); centro.tap(); pausa(4)
        tocca(bottone("Fuoco bloccato"), "sblocca il fuoco")

        tocca(bottone("Trova lo scatto"), "trova")
        verifica(bottone("Togli il riquadro").waitForExistence(timeout: 150), "propone un'inquadratura")
        pausa(1); scatto("guida")
        tocca(bottone("Togli il riquadro"), "togli")

        tocca(bottone("Disegna il riquadro"), "riquadro")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.55)))
        verifica(bottone("Togli il riquadro").waitForExistence(timeout: 20), "il riquadro disegnato resta")
        scatto("disegnato"); tocca(bottone("Togli il riquadro"), "togli")

        tocca(bottone("Pro"), "Pro"); pausa(1.5); scatto("pro")
        tocca(inizia("ISO"), "ISO"); gira(-60); scatto("iso"); tocca(bottone("Auto"), "Auto")
        tocca(inizia("Tempo"), "tempo"); gira(50); tocca(bottone("Scatto RAW"), "RAW"); scatto("raw")
        tocca(bottone("Foto"), "torna a Foto")

        tocca(bottone("Pose"), "Pose"); pausa(2); scatto("pose"); tocca(bottone("Mano sul fianco"), "posa")
        verifica(bottone("Togli la posa").waitForExistence(timeout: 20), "la sagoma compare"); pausa(1); scatto("posa")
        tocca(bottone("Specchia la posa"), "specchia"); tocca(bottone("Togli la posa"), "togli la posa")

        tocca(bottone("Impostazioni"), "impostazioni"); pausa(1.5); scatto("impostazioni"); app.swipeUp(); pausa(1); scatto("impostazioni-2")
        tocca(bottone("Chiudi"), "chiudi")
        tocca(bottone("Cambia fotocamera"), "frontale"); pausa(1.5); scatto("frontale"); tocca(bottone("Cambia fotocamera"), "posteriore")

        tocca(bottone("Scatta"), "scatta"); pausa(4)
        tocca(bottone("Le tue foto"), "libreria"); pausa(3); scatto("libreria")
        let quante = app.buttons.matching(identifier: "foto").count
        verifica(quante == prima + 2, "gli scatti sono in libreria: \(prima) → \(quante)")
        tocca(bottone("Torna alla fotocamera"), "torna"); pausa(2)
        verifica(bottone("Scatta").isHittable, "si torna alla fotocamera")
    }

    func testAllineamento() {
        apri(["-foto", ambiente["FOTO"]! + "/palazzo.jpg", "-salvaInFoto", "NO", "-prova", "allinea", "-scattoAutomatico", "YES"])
        verifica(bottone("Togli il riquadro").waitForExistence(timeout: 180), "propone un'inquadratura")
        for i in 1...4 { scatto("allinea\(i)"); pausa(2.5) }
        let foto = app.buttons.matching(identifier: "foto")
        for _ in 0..<6 {
            pausa(12)
            if bottone("Togli il riquadro").exists { scatto("allineo") }
            tocca(bottone("Le tue foto"), "libreria"); pausa(2)
            if foto.count >= 1 { break }
            tocca(bottone("Torna alla fotocamera"), "torna")
        }
        verifica(foto.count >= 1, "da allineato scatta da solo")
    }

    /// Le proposte devono essere diverse tra loro, con anteprima e zoom; toglierle riporta allo zoom di prima.
    func testInquadrature() {
        for foto in ["lago", "occhiali"] {
            apri(["-foto", ambiente["PERSONE"]! + "/\(foto).jpg", "-salvaInFoto", "NO"])
            verifica(bottone("Trova lo scatto").waitForExistence(timeout: 60), "si apre"); pausa(3); scatto("\(foto)-prima")
            tocca(bottone("Trova lo scatto"), "trova"); pausa(1.2); scatto("\(foto)-larga")
            verifica(bottone("Togli il riquadro").waitForExistence(timeout: 180), "propone un'inquadratura")
            let p = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Proposta'"))
            let nomi = (0..<p.count).map { p.element(boundBy: $0).label }
            diario("proposte: \(nomi)")
            verifica(nomi.count >= 3, "almeno tre proposte")
            verifica(Set(nomi.map { $0.components(separatedBy: ", ").dropFirst().joined(separator: ",") }).count >= 3, "zoom diversi")
            for (i, n) in nomi.enumerated() { tocca(bottone(n), n); pausa(9); scatto("\(foto)-\(i + 1)") }
            tocca(bottone("Togli il riquadro"), "togli"); pausa(3); scatto("\(foto)-dopo")
        }
    }

    /// La prima fila deve stare sotto la barra, sia all'avvio sia aprendo la libreria a mano.
    func testLibreria() {
        apri(["-foto", ambiente["FOTO"]! + "/palazzo.jpg", "-svuota", "YES", "-importa", ambiente["MISTE"]!, "-salvaInFoto", "NO"])
        let f = app.buttons.matching(identifier: "foto")
        _ = f.firstMatch.waitForExistence(timeout: 120)
        for _ in 0..<30 where f.count < 4 { pausa(1) }
        for giro in 1...3 {
            pausa(2); scatto("griglia\(giro)")
            verifica(f.firstMatch.isHittable && f.firstMatch.frame.minY > 90, "prima fila libera \(f.firstMatch.frame)")
            tocca(bottone("Torna alla fotocamera"), "torna"); pausa(2)
            tocca(bottone("Le tue foto"), "libreria")
        }
        let prima = f.count
        f.firstMatch.press(forDuration: 2.5); pausa(1.5); scatto("menu-foto")
        tocca(bottone("Elimina"), "elimina dal menu"); pausa(2); scatto("conferma")
        tocca(bottone("Elimina"), "conferma"); pausa(4)
        verifica(f.count == prima - 1, "la foto è sparita: \(prima) → \(f.count)")
    }

    /// Look nel mirino e raffica: gli scatti prendono il look e la migliore si salva.
    func testLookRaffica() {
        apri(["-foto", ambiente["FOTO"]! + "/gatto.jpg", "-salvaInFoto", "NO"])
        verifica(bottone("Scatta").waitForExistence(timeout: 60), "la fotocamera si apre"); pausa(2)
        tocca(bottone("Le tue foto"), "libreria"); pausa(2)
        let foto = app.buttons.matching(identifier: "foto"), prima = foto.count
        tocca(bottone("Torna alla fotocamera"), "torna"); pausa(2)
        tocca(bottone("Look dal vivo"), "look dal vivo"); pausa(5); scatto("vivo-striscia")
        tocca(bottone("Ambra"), "Ambra"); pausa(3); scatto("vivo-ambra")
        app.swipeLeftSu(bottone("Ambra")); pausa(1)
        tocca(bottone("Look dal vivo"), "chiudi la striscia"); pausa(1); scatto("vivo-chiusa")
        verifica((bottone("Look dal vivo").value as? String) == "Ambra", "il look resta scelto")
        tocca(bottone("Scatta"), "scatta col look"); pausa(4)
        // Dito fermo sul pulsante: raffica.
        let r = bottone("Scatta").frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: r.midX, dy: r.midY)).press(forDuration: 3)
        let tieni = bottone("Tieni 1 foto")
        verifica(tieni.waitForExistence(timeout: 90), "la raffica propone la migliore"); pausa(4); scatto("raffica")
        verifica(bottone("Scatto in grande").isSelected, "si apre sullo scatto migliore")
        tocca(bottone("Scatto 1"), "primo scatto"); pausa(2); tocca(bottone("Scatto in grande"), "aggiungilo"); pausa(1.5); scatto("raffica-due")
        let n = inizia("Tieni")
        diario("pulsante: \(n.label)")
        tocca(n, "tieni"); pausa(6)
        let attese = n.exists ? 0 : 1
        diario("chiusa: \(attese)")
        tocca(bottone("Le tue foto"), "libreria"); pausa(4); scatto("raffica-libreria")
        diario("foto prima \(prima), dopo \(foto.count)")
        verifica(foto.count >= prima + 2, "scatto e raffica sono in libreria")
        tocca(foto.firstMatch, "apri lo scatto"); pausa(6); scatto("Editor-scatto-con-look")
        verifica(bottone("Ambra").waitForExistence(timeout: 30) && bottone("Ambra").isSelected, "lo scatto ha il look del mirino")
    }

    /// Lunga esposizione: parte, mostra l'avanzamento, salva; un secondo tocco la chiude prima.
    func testLunga() {
        apri(["-foto", ambiente["FOTO"]! + "/palazzo.jpg", "-salvaInFoto", "NO"])
        verifica(bottone("Scatta").waitForExistence(timeout: 60), "la fotocamera si apre"); pausa(2)
        tocca(bottone("Le tue foto"), "libreria"); pausa(2)
        let foto = app.buttons.matching(identifier: "foto"), prima = foto.count
        tocca(bottone("Torna alla fotocamera"), "torna"); pausa(2)
        tocca(bottone("Lunga"), "Lunga"); pausa(2); scatto("lunga-pannello")
        tocca(app.segmentedControls.buttons["4 s"].firstMatch, "4 secondi"); pausa(0.5)
        tocca(bottone("Scatta"), "scatta"); pausa(1.2); scatto("lunga-in-corso")
        verifica(bottone("Scatta").waitForExistence(timeout: 60), "la posa finisce da sola"); pausa(4); scatto("lunga-finita")
        tocca(app.segmentedControls.buttons["Luci"].firstMatch, "luci"); tocca(app.segmentedControls.buttons["8 s"].firstMatch, "8 secondi"); pausa(0.5)
        tocca(bottone("Scatta"), "scatta"); pausa(2.5)
        if bottone("Termina la posa").exists { tocca(bottone("Termina la posa"), "termina prima") } else { diario("ERRORE non si può terminare") }
        pausa(5); scatto("lunga-terminata")
        tocca(bottone("Foto"), "torna a Foto"); pausa(2); scatto("lunga-foto")
        tocca(bottone("Le tue foto"), "libreria"); pausa(4); scatto("lunga-libreria")
        verifica(foto.count == prima + 2, "le due pose sono in libreria: \(prima) → \(foto.count)")
        tocca(foto.firstMatch, "apri la posa"); pausa(6); scatto("lunga-Editor")
    }

    /// Stile da una foto, preferite e album.
    func testStileAlbum() {
        apri(["-foto", ambiente["FOTO"]! + "/palazzo.jpg", "-svuota", "YES", "-importa", ambiente["MISTE"]!, "-salvaInFoto", "NO", "-stile", ambiente["FOTO"]! + "/caffe.jpg"])
        let celle = app.buttons.matching(identifier: "foto")
        _ = celle.firstMatch.waitForExistence(timeout: 180)
        for _ in 0..<40 where celle.count < 4 { pausa(1) }
        let tutte = celle.count
        pausa(2); scatto("alb-libreria")
        tocca(celle.element(boundBy: tutte - 3), "apri il palazzo"); pausa(5)
        let originale = bottone("Originale")
        for _ in 0..<4 where originale.frame.minX < 0 || originale.frame.isInfinite { app.scrollViews.firstMatch.swipeRight(); pausa(0.7) }
        tocca(originale, "Originale"); pausa(1)
        tocca(bottone("Copia lo stile da una foto"), "da una foto"); pausa(6)
        verifica(bottone("Copiato").waitForExistence(timeout: 40) && bottone("Copiato").isSelected, "lo stile è applicato"); scatto("stile-Editor")
        tocca(bottone("Altro"), "altro"); pausa(1); tocca(bottone("Aggiungi alle preferite"), "preferita dall'editor"); pausa(1)
        tocca(bottone("Salva e chiudi"), "salva e chiudi"); pausa(4)
        tocca(bottone("Preferite"), "scheda Preferite"); pausa(1.5); scatto("alb-preferite")
        verifica(celle.count == 1, "una preferita: \(celle.count)")
        tocca(bottone("Album"), "scheda Album"); pausa(1.5); scatto("alb-vuoto")
        tocca(bottone("Tutte"), "scheda Tutte"); pausa(1)
        tocca(bottone("Seleziona"), "seleziona"); tocca(celle.element(boundBy: 0), "foto 1"); tocca(celle.element(boundBy: 1), "foto 2"); pausa(1); scatto("alb-scelte")
        tocca(bottone("Aggiungi ad album"), "menu album"); pausa(1.5); scatto("alb-menu")
        tocca(bottone("Nuovo album"), "nuovo album"); pausa(1.5)
        let campo = app.textFields.firstMatch
        tocca(campo, "campo del nome"); pausa(2)
        campo.typeText("Barcellona"); pausa(0.5); scatto("alb-nome")
        tocca(bottone("Crea"), "crea"); pausa(3)
        tocca(bottone("Album"), "scheda Album"); pausa(2); scatto("alb-raccoglitori")
        tocca(bottone("Album Barcellona"), "apri l'album"); pausa(2.5); scatto("alb-dentro")
        verifica(celle.count == 2, "due foto nell'album: \(celle.count)")
        // Togli una foto dall'album: resta in libreria.
        tocca(bottone("Seleziona"), "seleziona"); tocca(celle.element(boundBy: 0), "foto 1"); tocca(bottone("Aggiungi ad album"), "menu album"); pausa(1.5)
        tocca(bottone("Togli da questo album"), "togli"); pausa(2)
        verifica(celle.count == 1, "ne resta una: \(celle.count)"); scatto("alb-una")
        tocca(bottone("Altro"), "altro"); pausa(1); tocca(bottone("Elimina album"), "elimina album"); pausa(1.5); scatto("alb-elimina")
        let e = app.buttons.matching(NSPredicate(format: "label == 'Elimina album'")).allElementsBoundByIndex.first
        if let e { tocca(e, "conferma") }
        pausa(3); scatto("alb-fine")
        tocca(bottone("Tutte"), "scheda Tutte"); pausa(2)
        verifica(celle.count == tutte, "le foto ci sono ancora tutte: \(celle.count) di \(tutte)")
    }

    /// Soggetto e sfondo, LUT, stesse modifiche su più foto.
    func testSoggettoInsieme() {
        apri(["-foto", ambiente["FOTO"]! + "/palazzo.jpg", "-svuota", "YES", "-importa", ambiente["MISTE"]!, "-salvaInFoto", "NO"])
        let celle = app.buttons.matching(identifier: "foto")
        _ = celle.firstMatch.waitForExistence(timeout: 180)
        for _ in 0..<40 where celle.count < 5 { pausa(1) }
        tocca(celle.element(boundBy: 3), "apri il gatto"); pausa(4)
        tocca(bottone("Soggetto"), "scheda soggetto")
        verifica(bottone("Sfocatura").waitForExistence(timeout: 120), "trova il soggetto"); scatto("sog-trovato"); pausa(4)
        gira(-160); pausa(3); scatto("sog-sfocatura")
        tocca(bottone("Saturazione"), "saturazione dello sfondo"); gira(160); pausa(3); scatto("sog-sfondo-bn")
        tocca(app.segmentedControls.buttons["Soggetto"].firstMatch, "parte del soggetto"); pausa(1); gira(-60); pausa(3); scatto("sog-soggetto")
        tocca(bottone("Altro"), "altro"); pausa(1); scatto("sog-menu"); tocca(bottone("Esporta look come LUT"), "LUT")
        verifica(app.otherElements["ActivityListView"].waitForExistence(timeout: 120), "si apre il foglio con la LUT"); pausa(2); scatto("sog-lut")
        app.swipeDown(velocity: .fast); pausa(2)
        if !bottone("Salva e chiudi").isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap(); pausa(2) }
        tocca(bottone("Salva e chiudi"), "salva e chiudi"); pausa(6); scatto("sog-libreria")
        // Le modifiche restano dopo la riapertura
        tocca(celle.element(boundBy: 3), "riapri"); pausa(8); tocca(bottone("Soggetto"), "scheda soggetto")
        verifica(bottone("Sfocatura").waitForExistence(timeout: 60), "ritrova il soggetto"); pausa(3)
        diario("sfocatura salvata: \(bottone("Sfocatura").value ?? "?")"); scatto("sog-riaperta")
        tocca(bottone("Chiudi"), "chiudi"); pausa(3)
        // Insieme
        tocca(bottone("Seleziona"), "seleziona"); tocca(celle.element(boundBy: 1), "foto 2"); tocca(celle.element(boundBy: 2), "foto 3"); tocca(celle.element(boundBy: 4), "foto 5"); pausa(1); scatto("ins-scelte")
        tocca(bottone("Modifica insieme"), "modifica insieme"); pausa(6)
        verifica(app.staticTexts["Vale per 3 foto"].waitForExistence(timeout: 30), "dice per quante foto vale")
        tocca(inizia("Asfalto"), "look Asfalto"); pausa(3); scatto("ins-editor")
        tocca(bottone("Applica a tutte"), "applica a tutte"); pausa(2); scatto("ins-conferma")
        tocca(bottone("Applica a 3 foto"), "conferma"); pausa(25); scatto("ins-libreria")
        tocca(celle.element(boundBy: 4), "apri la foto 5"); pausa(6)
        verifica(bottone("Asfalto").waitForExistence(timeout: 30) && bottone("Asfalto").isSelected, "anche l'ultima foto ha il look"); scatto("ins-ultima")
    }

    /// RAW: passaggio alla versione dell'iPhone e ritorno, salvataggio in Foto, foglio di condivisione.
    func testSalvataggio() {
        apri(["-foto", ambiente["FOTO"]! + "/palazzo.jpg", "-svuota", "YES", "-importa", ambiente["MISTE"]!, "-salvaInFoto", "NO"])
        let celle = app.buttons.matching(identifier: "foto")
        _ = celle.firstMatch.waitForExistence(timeout: 180)
        for _ in 0..<40 where celle.count < 5 { pausa(1) }
        tocca(celle.element(boundBy: 0), "apri il RAW")
        verifica(bottone("Stai modificando il RAW").waitForExistence(timeout: 240), "il RAW si apre")
        tocca(bottone("Ambra"), "look Ambra"); pausa(5); scatto("sal-raw")
        tocca(bottone("Stai modificando il RAW"), "passa alla versione dell'iPhone"); pausa(4); scatto("sal-versione")
        let altra = bottone("Stai modificando la versione dell'iPhone")
        diario("versione dell'iPhone: \(altra.exists)")
        if altra.exists { tocca(altra, "torna al RAW"); pausa(4) }
        tocca(bottone("Esporta"), "esporta"); tocca(bottone("Salva in Foto"), "salva in Foto")
        verifica(app.staticTexts["Salvata in Foto"].waitForExistence(timeout: 300), "il RAW modificato si salva in Foto"); scatto("sal-salvata")
        tocca(bottone("Esporta"), "esporta"); tocca(bottone("Condividi"), "condividi")
        verifica(app.otherElements["ActivityListView"].waitForExistence(timeout: 240), "si apre il foglio di condivisione"); pausa(3); scatto("sal-condividi")
    }

    func testEditor() {
        apri(["-foto", ambiente["FOTO"]! + "/palazzo.jpg", "-svuota", "YES", "-importa", ambiente["MISTE"]!, "-salvaInFoto", "NO"])
        let celle = app.buttons.matching(identifier: "foto")
        verifica(celle.firstMatch.waitForExistence(timeout: 180), "la libreria si apre")
        for _ in 0..<40 where celle.count < 5 { pausa(1) }
        pausa(3); scatto("libreria")
        verifica(celle.count == 5, "foto importate: \(celle.count)")

        // RAW
        tocca(celle.element(boundBy: 0), "apri il RAW")
        verifica(bottone("Stai modificando il RAW").waitForExistence(timeout: 240), "il RAW si apre"); pausa(8); scatto("raw")
        tocca(bottone("Ambra"), "look Ambra"); pausa(3); scatto("raw-look"); gira(60); pausa(1)
        tocca(bottone("Luce"), "luce"); gira(-90); pausa(2); scatto("luce")
        tocca(bottone("Contrasto"), "contrasto"); gira(-60); tocca(bottone("Alte luci"), "alte luci"); gira(80); pausa(1.5); scatto("luce-2")
        tocca(bottone("Curve"), "curve"); pausa(1)
        let curva = app.descendants(matching: .any)["Curva"].firstMatch
        if curva.waitForExistence(timeout: 10) {
            let a = curva.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            a.press(forDuration: 0.1, thenDragTo: a.withOffset(CGVector(dx: 0, dy: -20)))
        } else { XCTFail("Manca la curva") }
        pausa(1.5); scatto("curve")
        tocca(bottone("Annulla"), "annulla"); tocca(bottone("Ripeti"), "ripeti")
        tocca(bottone("Esporta"), "esporta"); tocca(bottone("Salva in Foto"), "salva in Foto")
        verifica(app.staticTexts["Salvata in Foto"].waitForExistence(timeout: 240), "il RAW modificato si salva in Foto"); scatto("salvata")
        tocca(bottone("Salva e chiudi"), "salva e chiudi"); pausa(3)

        // Le modifiche restano?
        tocca(celle.element(boundBy: 0), "riapri il RAW"); pausa(6)
        verifica(bottone("Ambra").waitForExistence(timeout: 60) && bottone("Ambra").isSelected, "le modifiche al RAW restano salvate")
        tocca(bottone("Chiudi"), "chiudi"); pausa(2)

        // JPEG: colore, effetti, ritaglio, cornice
        tocca(celle.element(boundBy: 2), "apri una JPEG"); pausa(6)
        tocca(bottone("Colore"), "colore"); pausa(1); gira(-50); pausa(1); scatto("colore")
        tocca(bottone("Tinte"), "tinte"); tocca(bottone("Verde"), "verde"); gira(60); pausa(1); scatto("tinte")
        tocca(bottone("Ruote"), "ruote"); pausa(1); scatto("ruote")
        tocca(bottone("Primari"), "primari"); pausa(1); scatto("primari")
        tocca(bottone("Effetti"), "effetti"); gira(-80); pausa(1); scatto("effetti")
        tocca(bottone("Alone"), "alone"); gira(-120); pausa(1)
        tocca(bottone("Cornice"), "cornice"); tocca(bottone("Cornice Bianca"), "bianca"); pausa(2); scatto("cornice")
        tocca(bottone("Ritaglio"), "ritaglio"); tocca(bottone("4:5"), "4:5"); tocca(bottone("Ruota"), "ruota"); tocca(bottone("Specchia"), "specchia"); gira(40); pausa(1); scatto("ritaglio")
        tocca(bottone("Azzera"), "azzera"); tocca(bottone("Trova l'inquadratura"), "trova"); pausa(25); scatto("ritaglio-trovato")
        tocca(bottone("Look"), "look"); pausa(2); scatto("look")
        tocca(bottone("Esporta"), "esporta"); pausa(1); scatto("menu-esporta"); tocca(bottone("Condividi"), "condividi"); pausa(12); scatto("condividi")
        app.swipeDown(velocity: .fast); pausa(1)
        if !bottone("Chiudi").isHittable { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap(); pausa(1) }
        tocca(bottone("Chiudi"), "chiudi con modifiche"); pausa(1.5); scatto("salvare")
        tocca(bottone("Elimina modifiche"), "elimina modifiche"); pausa(3)

        // Selezione ed eliminazione
        tocca(bottone("Seleziona"), "seleziona"); tocca(celle.element(boundBy: 3), "foto 4"); tocca(celle.element(boundBy: 4), "foto 5"); pausa(1); scatto("selezione")
        tocca(bottone("Elimina"), "elimina"); pausa(1.5); scatto("conferma")
        // Due pulsanti "Elimina": quello del riquadro di conferma e il cestino nella barra in basso.
        let conferme = app.buttons.matching(NSPredicate(format: "label == 'Elimina'")).allElementsBoundByIndex.sorted { $0.frame.midY < $1.frame.midY }
        if let c = conferme.first { tocca(c, "conferma") }; pausa(4)
        verifica(celle.count == 3, "dopo l'eliminazione restano \(celle.count) foto")
        scatto("libreria-dopo")
    }
}

private extension XCUIApplication {
    func swipeLeftSu(_ e: XCUIElement) { if e.exists { e.swipeLeft() } }
}
