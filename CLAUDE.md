# Pro AI Camera: note per chi continua il lavoro

- Rispondi in italiano, breve e semplice: il proprietario non è un programmatore. Vuole ogni volta un `.ipa` pronto, che firma e installa da solo sull'iPhone.
- **Repository pubblico**: niente dati personali, chiavi o password nel codice.
- Bundle ID `com.stefanomascia.proaicamera`, nome visualizzato `Pro AI Camera`: non cambiarli, altrimenti l'app installata perde le foto.
- A ogni consegna aumenta `MARKETING_VERSION` e `CURRENT_PROJECT_VERSION` in `project.yml`.
- iOS 18 minimo. Le API di iOS 26 (Liquid Glass) solo tramite `.vetro(in:)` in `UI/Tema.swift`.
- Nome, icona, look e cornici sono originali. Non copiare nomi, grafica o risorse di altre app o marchi di pellicole.

## Dati dell'utente
`Documents/Foto/<uuid>/` contiene `originale.*`, `foto.json` (con la `Ricetta`) e `miniatura.jpg`. I look salvati stanno in `Documents/look.json`. Si leggono con `JSONTollerante`: i campi nuovi devono avere un valore di default nella struct; quelli esistenti non vanno rinominati.

## Build e prove
- Push su `main` → workflow `Build IPA`: `.ipa` nel ramo `builds` (controlla `BUILD.txt`), workflow `Schermate`: immagini dal simulatore nel rami `prova-app-camera` e `prova-app-editor`.
- Modifiche a `Core` → workflow `Prova motore`: fogli di look, effetti, cornici, inquadrature, errore dell'aggancio e pose nel ramo `prova-motore`.
- Usa i runner `macos-26-intel`: gli altri restano spesso in coda.
- Nel simulatore non c'è fotocamera: `FotocameraFinta` usa una foto. Fotocamera vera, RAW, zoom tra obiettivi e livella si provano solo su iPhone.

## Punti delicati
- Coordinate sempre normalizzate con origine in alto a sinistra; `Giro` converte tra anteprima verticale e immagine dritta.
- In Pro si usa il singolo obiettivo (le fotocamere virtuali non accettano ISO, tempo e fuoco manuali). Il RAW Bayer vuole zoom 1 e priorità `.speed`.
- Nel renderer, dopo una somma riporta l'alfa a 1 e ritaglia, senza `settingAlphaOne` (su iOS copre le cornici).
- Colore in due passi: `Base` (luce lineare anche oltre 1 → 0...1, con esposizione e bianco) e poi un cubo LUT con `Emulsione` (il look) e `Stadio` (le regolazioni). I RAW passano da `Negativo`, che li decodifica una volta in virgola mobile.
- Un RAW non riconosciuto dà comunque un `CIRAWFilter`, ma con `nativeSize` zero: va controllato.
- Fuoco: ogni regolazione manuale tocca solo il suo parametro (`applicaManuali(prima:)`), altrimenti l'autofocus riparte.
