# Pro AI Camera: note per chi continua il lavoro

- Rispondi in italiano, breve e semplice: il proprietario non è un programmatore. Vuole ogni volta un `.ipa` pronto, che firma e installa da solo sull'iPhone.
- **Repository pubblico**: niente dati personali, chiavi o password nel codice.
- Bundle ID `com.stefanomascia.proaicamera`, nome visualizzato `Pro AI Camera`: non cambiarli, altrimenti l'app installata perde le foto.
- A ogni consegna aumenta `MARKETING_VERSION` e `CURRENT_PROJECT_VERSION` in `project.yml`.
- iOS 18 minimo. Le API di iOS 26 (Liquid Glass) solo tramite `.vetro(in:)` in `UI/Tema.swift`.
- Nome, icona, look e cornici sono originali. Non copiare nomi, grafica o risorse di altre app o marchi di pellicole.

## Dati dell'utente
`Documents/Foto/<uuid>/` contiene `originale.*`, `foto.json` (con la `Ricetta`) e `miniatura.jpg`. `soggetto.png` e `soggetto-raw.png` sono le maschere del soggetto: si possono cancellare, si ricalcolano. I look salvati stanno in `Documents/look.json`, gli album in `Documents/album.json` (ogni foto elenca i suoi in `foto.json`). Si leggono con `JSONTollerante`: i campi nuovi devono avere un valore di default nella struct; quelli esistenti non vanno rinominati.

## Build e prove
- Push su `main` → workflow `Build IPA`: `.ipa` nel ramo `builds` (controlla `BUILD.txt`), workflow `Prove nel simulatore`: `tools/prove-ui/ProveUI.swift` usa l'app con tocchi veri (fotocamera, allineamento, libreria, editor) e pubblica `diario.txt` e schermate nei rami `prova-app-camera`, `prova-app-libreria`, `prova-app-editor`. Nel diario cerca `ERRORE`, `MANCA`, `INTOPPO`.
- Modifiche a `Core` → workflow `Prova motore`: fogli di look, effetti, cornici, errore dell'aggancio e pose nel ramo `prova-motore`.
- I runner `macos-26-intel` partono subito ma sono lenti (editor ~20 minuti). I `macos-26` sono molto più veloci, ma a volte restano in coda: si avviano a mano con l'input `runner` e scrivono nei rami con `-arm` in fondo.
- Nel simulatore non c'è fotocamera: `FotocameraFinta` usa una foto. Fotocamera vera, RAW, zoom tra obiettivi e livella si provano solo su iPhone.

## Aspetto
- Stile delle app Apple su iOS 26: pannelli in `.vetro(in:)`, `PulsanteTondo`, `Segmenti`, controlli di sistema. Tinta generale bianca; `Tema.accento` (giallo) solo per ciò che è attivo, `Tema.verde` per allineato e interruttori.
- Nella libreria la griglia resta in cima finché l'utente non scorre (`grigliaFerma`): senza, la prima fila finiva sotto la barra.
- L'editor disegna fuori dal thread principale (`TelaMetal`), tenendo solo l'ultima richiesta.

## Funzioni e dove stanno
- **Trova lo scatto**: `Fotocamera.guarda` allarga lo zoom della metà, `Occhio.analizza` legge la scena (visi, scheletri, sagome, animali, salienza, dettagli, simmetria), `Compositore` immagina più tagli per ogni soggetto (`Taglio`), li giudica e ne tiene pochi e diversi; Vision ne vota una trentina (`estetica`). Chi è di spalle si riconosce dalla sagoma (`nuca`). `valuta` guida lo spostamento e lo zoom: usa sempre lo zoom del fotogramma analizzato, mai quello del momento, altrimenti lo zoom scappa.
- **Prova delle inquadrature**: workflow `Prova inquadrature` (`tools/inquadra`), circa 5 minuti: fogli con le proposte su una quarantina di foto nel ramo `prova-inquadrature`. Guardali dopo ogni modifica al compositore.
- **Look dal vivo**: `Elaboratore` sviluppa i fotogrammi e li manda alla `TelaMetal` del mirino (`LookVivi.swift`). Nel mirino solo colore e vignettatura; lo scatto riceve la ricetta completa in `Radice.ricevi`.
- **Raffica**: dito fermo sul pulsante (`premi`/`rilascia`), `MotoreFotocamera.raffica`, voto in `Giudice`, scelta in `SceltaRaffica`. Se l'app va in secondo piano senza scegliere, si salva la migliore.
- **Soggetto e sfondo**: `Separatore` (Vision) crea la maschera, `Pellicola` la usa per sfocatura e toni (`Ricetta.zone`).
- **Lunga esposizione**: `LungaPosa` allinea i fotogrammi con l'inseguitore a 480x640 e li somma; in questa modalità l'uscita video è a piena risoluzione.
- **Stile da una foto**: `CopiaStile` produce un `Colore` salvato in `Ricetta.stile`, attivo quando `look == "copiato"`.
- **LUT**: `EsportaLUT`, Rec.709 in entrata e in uscita, 33 punti.
- **Modifica insieme**: `VistaEditor(foto:insieme:)` e `Archivio.applica`; ritaglio, sorgente e seme restano di ogni foto (`Ricetta.applicata(a:)`).

## Punti delicati
- Coordinate sempre normalizzate con origine in alto a sinistra; `Giro` converte tra anteprima verticale e immagine dritta.
- In Pro si usa il singolo obiettivo (le fotocamere virtuali non accettano ISO, tempo e fuoco manuali). Il RAW Bayer vuole zoom 1 e priorità `.speed`.
- Nel renderer, dopo una somma riporta l'alfa a 1 e ritaglia, senza `settingAlphaOne` (su iOS copre le cornici).
- Colore in due passi: `Base` (luce lineare anche oltre 1 → 0...1, con esposizione e bianco) e poi un cubo LUT con `Emulsione` (il look) e `Stadio` (le regolazioni). I RAW passano da `Negativo`, che li decodifica una volta in virgola mobile.
- Un RAW non riconosciuto dà comunque un `CIRAWFilter`, ma con `nativeSize` zero: va controllato.
- Fuoco: ogni regolazione manuale tocca solo il suo parametro (`applicaManuali(prima:)`), altrimenti l'autofocus riparte.
- L'inseguitore riceve lo zoom di ogni fotogramma (`ins_zoom`): con i salti grandi riallinea l'immagine intera (`riparti`). Cambiando proposta si sposta solo il riquadro (`Aggancio.cambia`), senza ricominciare. Dopo ogni modifica prova `tools/prova/inseguitore.py` e `tools/prova/guida.py` (simula mano, zoom e inseguitore; gira anche senza Mac).
