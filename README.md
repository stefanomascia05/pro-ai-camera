# Pro AI Camera

App per iPhone (iOS 18 o successivo) che trova l'inquadratura, guida lo scatto e sviluppa le foto. Tutto avviene sul telefono.

- **Trova lo scatto**: Vision analizza la scena, un compositore propone fino a tre inquadrature e il riquadro resta agganciato mentre ti muovi. Porti il punto nell'anello e scatti.
- **Mirino**: 24 look dal vivo, raffica che sceglie lo scatto migliore, lunga esposizione a mano libera.
- **Pose**: 38 sagome con confronto dal vivo della posizione del corpo.
- **Pro**: tempo, ISO, luce, bianco, fuoco, istogramma, RAW e ProRAW dove il telefono li offre.
- **Sviluppo**: 24 look, curve, tinte, ruote, primari, grana, alone, bagliore, polvere, graffi, cornici e data. Soggetto e sfondo si regolano separatamente, lo stile si può copiare da un'altra foto e i look si esportano come LUT. L'originale non viene mai modificato.

## Com'è fatto

| Cartella | Contenuto |
|---|---|
| `ProAICamera/Core` | Motore senza interfaccia: ricetta, colore, look, effetti, composizione, aggancio, pose |
| `ProAICamera/Camera` | AVFoundation, mirino, controlli |
| `ProAICamera/Editor` | Modifica delle foto |
| `ProAICamera/Libreria` | Archivio, importazione, esportazione |
| `tools` | Prove automatiche, icona, generatore delle pose |

Il progetto Xcode si genera con [XcodeGen](https://github.com/yonaskolb/XcodeGen) da `project.yml`. A ogni push GitHub Actions compila l'`.ipa` senza firma (ramo `builds`).

## Foto di prova

`tools/foto` serve solo alle prove e non finisce nell'app: `gatto`, `caffe` e `razzo` vengono da scikit-image (CC0); `palazzo` è di danielbuechele, [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/), da scikit-learn.
