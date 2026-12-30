#ifndef INSEGUITORE_H
#define INSEGUITORE_H
#include <stdint.h>

#ifndef __clang__
#define _Nullable
#define _Nonnull
#endif

// Segue lo spostamento della scena tra fotogrammi in scala di grigi (origine in alto a sinistra).
typedef struct Inseguitore Inseguitore;

Inseguitore *_Nullable ins_crea(int larghezza, int altezza);
void ins_libera(Inseguitore *_Nullable t);
// Fissa il fotogramma di partenza.
void ins_inizia(Inseguitore *_Nonnull t, const uint8_t *_Nonnull grigi, int passo);
// Similitudine dal fotogramma di partenza a quello attuale: x' = a·x − b·y + tx, y' = b·x + a·y + ty.
// Restituisce la qualità 0...1; 0 = nessun riscontro e out (4 valori) non cambia.
float ins_aggiorna(Inseguitore *_Nonnull t, const uint8_t *_Nonnull grigi, int passo, float *_Nonnull out);
// Zoom a cui è stato preso il prossimo fotogramma (o quello di partenza): aiuta a non perdersi mentre si ingrandisce.
void ins_zoom(Inseguitore *_Nonnull t, float zoom);
// Quanti punti sta seguendo.
int ins_punti(const Inseguitore *_Nonnull t);
#endif
