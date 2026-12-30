#include "inseguitore.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>

#define LIV 3
#define MAXP 160
#define R 5                 // mezza finestra di Lucas-Kanade
#define N ((2 * R + 1) * (2 * R + 1))

typedef struct { int w, h; float *p; } Img;
typedef struct { float a, b, tx, ty; } Sim;

struct Inseguitore {
    int w, h;
    Img chiave[LIV], ora[LIV];
    float *tmp;
    float px[MAXP], py[MAXP];
    int n;
    Sim daInizio;           // inizio -> chiave
    Sim ultima;             // chiave -> fotogramma precedente
    float zoom, zoomUltima; // zoom della fotocamera adesso e all'ultimo riscontro; 0 = non si sa
    int persi;
    uint32_t caso;
};

static Sim componi(Sim g, Sim f) {   // g dopo f
    Sim r = { g.a * f.a - g.b * f.b, g.b * f.a + g.a * f.b,
              g.a * f.tx - g.b * f.ty + g.tx, g.b * f.tx + g.a * f.ty + g.ty };
    return r;
}
static inline void app(Sim s, float x, float y, float *u, float *v) { *u = s.a * x - s.b * y + s.tx; *v = s.b * x + s.a * y + s.ty; }

static inline float bil(const Img *m, float x, float y) {
    int i = (int)x, j = (int)y;
    float fx = x - i, fy = y - j;
    const float *q = m->p + (size_t)j * m->w + i;
    return (q[0] * (1 - fx) + q[1] * fx) * (1 - fy) + (q[m->w] * (1 - fx) + q[m->w + 1] * fx) * fy;
}
static inline int dentro(const Img *m, float x, float y, float b) { return x >= b && y >= b && x < m->w - 1 - b && y < m->h - 1 - b; }

static void liscia(const Img *s, float *t, float *d) {   // 1 4 6 4 1 separabile
    int w = s->w, h = s->h;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        const float *q = s->p + (size_t)y * w;
        int a = x > 1 ? x - 2 : 0, b = x > 0 ? x - 1 : 0, c = x < w - 1 ? x + 1 : w - 1, e = x < w - 2 ? x + 2 : w - 1;
        t[(size_t)y * w + x] = (q[a] + q[e] + 4 * (q[b] + q[c]) + 6 * q[x]) / 16;
    }
    for (int y = 0; y < h; y++) {
        int a = y > 1 ? y - 2 : 0, b = y > 0 ? y - 1 : 0, c = y < h - 1 ? y + 1 : h - 1, e = y < h - 2 ? y + 2 : h - 1;
        const float *qa = t + (size_t)a * w, *qb = t + (size_t)b * w, *q0 = t + (size_t)y * w, *qc = t + (size_t)c * w, *qe = t + (size_t)e * w;
        for (int x = 0; x < w; x++) d[(size_t)y * w + x] = (qa[x] + qe[x] + 4 * (qb[x] + qc[x]) + 6 * q0[x]) / 16;
    }
}

static void piramide(Inseguitore *t, Img *p, const uint8_t *g, int passo) {
    for (int y = 0; y < t->h; y++) for (int x = 0; x < t->w; x++) p[0].p[(size_t)y * t->w + x] = g[(size_t)y * passo + x];
    float *buf = t->tmp, *buf2 = t->tmp + (size_t)t->w * t->h;
    for (int l = 1; l < LIV; l++) {
        liscia(&p[l - 1], buf, buf2);
        for (int y = 0; y < p[l].h; y++) for (int x = 0; x < p[l].w; x++) p[l].p[(size_t)y * p[l].w + x] = buf2[(size_t)(2 * y) * p[l - 1].w + 2 * x];
    }
}

// Angoli ben distribuiti: i migliori due di ogni casella di una griglia 8 x 10.
static void trovaPunti(Inseguitore *t) {
    const Img *m = &t->chiave[0];
    const int GX = 8, GY = 10, bordo = 9;
    t->n = 0;
    for (int gy = 0; gy < GY; gy++) for (int gx = 0; gx < GX; gx++) {
        int x0 = bordo + (m->w - 2 * bordo) * gx / GX, x1 = bordo + (m->w - 2 * bordo) * (gx + 1) / GX;
        int y0 = bordo + (m->h - 2 * bordo) * gy / GY, y1 = bordo + (m->h - 2 * bordo) * (gy + 1) / GY;
        float s1 = 0, s2 = 0; int ax = 0, ay = 0, bx = 0, by = 0;
        for (int y = y0; y < y1; y += 2) for (int x = x0; x < x1; x += 2) {
            float gxx = 0, gyy = 0, gxy = 0;
            for (int j = -3; j <= 3; j++) for (int i = -3; i <= 3; i++) {
                const float *q = m->p + (size_t)(y + j) * m->w + x + i;
                float dx = q[1] - q[-1], dy = q[m->w] - q[-m->w];
                gxx += dx * dx; gyy += dy * dy; gxy += dx * dy;
            }
            float tr = (gxx + gyy) * 0.5f, d = sqrtf((gxx - gyy) * (gxx - gyy) * 0.25f + gxy * gxy), e = tr - d;
            if (e > s1) {
                if (s1 > 0 && abs(ax - x) + abs(ay - y) > 8) { s2 = s1; bx = ax; by = ay; }
                s1 = e; ax = x; ay = y;
            } else if (e > s2 && abs(ax - x) + abs(ay - y) > 8) { s2 = e; bx = x; by = y; }
        }
        const float soglia = 49 * 9.0f;     // gradiente medio di circa 3 livelli
        if (s1 > soglia && t->n < MAXP) { t->px[t->n] = ax; t->py[t->n++] = ay; }
        if (s2 > soglia && t->n < MAXP) { t->px[t->n] = bx; t->py[t->n++] = by; }
    }
}

// Correlazione normalizzata al livello più piccolo: corregge gli spostamenti bruschi.
static float grezzaA(const Inseguitore *t, Sim s, int l, int raggio, int salto, float *ox, float *oy) {
    const float k = 1.0f / (1 << l);
    const Img *c = &t->chiave[l], *o = &t->ora[l];
    float best = -2;
    // Ingrandendo resta in vista solo il centro: si aspettano meno punti e si prendono più fitti.
    const float scala2 = s.a * s.a + s.b * s.b, attesi = scala2 > 1 ? 1 / scala2 : 1;
    const int P = l < LIV - 1 ? 3 : (scala2 > 2 ? 1 : 2);
    int cap = (c->w / P + 1) * (c->h / P + 1);
    float *vx = malloc(sizeof(float) * cap * 3); if (!vx) return -2;
    float *vy = vx + cap, *vv = vy + cap; int n = 0;
    for (int y = 2; y < c->h - 2; y += P) for (int x = 2; x < c->w - 2; x += P) {
        float u, v; app(s, x / k, y / k, &u, &v);
        vx[n] = u * k; vy[n] = v * k; vv[n++] = c->p[(size_t)y * c->w + x];
    }
    for (int dy = -raggio; dy <= raggio; dy += salto) for (int dx = -raggio; dx <= raggio; dx += salto) {
        double sa = 0, sb = 0, saa = 0, sbb = 0, sab = 0; int m = 0;
        for (int i = 0; i < n; i++) {
            int x = (int)(vx[i] + dx + 0.5f), y = (int)(vy[i] + dy + 0.5f);
            if (x < 0 || y < 0 || x >= o->w || y >= o->h) continue;
            float a = vv[i], b = o->p[(size_t)y * o->w + x];
            sa += a; sb += b; saa += a * a; sbb += b * b; sab += a * b; m++;
        }
        if (m < n * attesi * 0.25f || m < 50) continue;
        double va = saa - sa * sa / m, vb = sbb - sb * sb / m;
        if (va < 1 || vb < 1) continue;
        float c1 = (float)((sab - sa * sb / m) / sqrt(va * vb));
        c1 -= 0.0006f * sqrtf((float)(dx * dx + dy * dy)) + 0.10f * fmaxf(0, 1 - (float)m / (n * attesi));
        if (c1 > best) { best = c1; *ox = dx / k; *oy = dy / k; }
    }
    free(vx);
    return best;
}
static float grezza(const Inseguitore *t, Sim s, int raggio, int salto, float *ox, float *oy) { return grezzaA(t, s, LIV - 1, raggio, salto, ox, oy); }

// Lucas-Kanade di un punto, con la finestra già deformata secondo la similitudine prevista.
static int segui(const Inseguitore *t, Sim s, float px, float py, float *ux, float *uy) {
    float u, v; app(s, px, py, &u, &v);
    float dx = 0, dy = 0;
    float T[N], res = 0;
    for (int l = LIV - 1; l >= 0; l--) {
        const float k = 1.0f / (1 << l);
        const Img *c = &t->chiave[l], *o = &t->ora[l];
        const float cx = px * k, cy = py * k;
        if (!dentro(c, cx, cy, R + 1)) { if (l == 0) return 0; continue; }
        float mt = 0; int i = 0;
        for (int y = -R; y <= R; y++) for (int x = -R; x <= R; x++) mt += T[i++] = bil(c, cx + x, cy + y);
        mt /= N;
        const float lung = sqrtf(s.a * s.a + s.b * s.b) * R * 1.42f + 2;
        for (int it = 0; it < 7; it++) {
            const float bx = (u + dx) * k, by = (v + dy) * k;
            if (!dentro(o, bx, by, lung)) { if (l == 0) return 0; break; }
            float gxx = 0, gyy = 0, gxy = 0, ex = 0, ey = 0, mi = 0;
            float I[N], GX[N], GY[N];
            i = 0;
            for (int y = -R; y <= R; y++) for (int x = -R; x <= R; x++, i++) {
                const float X = bx + s.a * x - s.b * y, Y = by + s.b * x + s.a * y;
                I[i] = bil(o, X, Y); mi += I[i];
                GX[i] = (bil(o, X + 1, Y) - bil(o, X - 1, Y)) * 0.5f;
                GY[i] = (bil(o, X, Y + 1) - bil(o, X, Y - 1)) * 0.5f;
            }
            mi /= N;
            // guadagno: compensa i cambi di esposizione
            float tt = 0, ti = 0;
            for (i = 0; i < N; i++) { tt += (T[i] - mt) * (T[i] - mt); ti += (I[i] - mi) * (I[i] - mi); }
            float g = tt > 1 ? sqrtf(ti / tt) : 1; if (g < 0.5f) g = 0.5f; if (g > 2) g = 2;
            res = 0;
            for (i = 0; i < N; i++) {
                const float e = (T[i] - mt) * g - (I[i] - mi);
                gxx += GX[i] * GX[i]; gyy += GY[i] * GY[i]; gxy += GX[i] * GY[i];
                ex += GX[i] * e; ey += GY[i] * e; res += fabsf(e);
            }
            res /= N;
            const float det = gxx * gyy - gxy * gxy;
            if (det < 1e-2f * N) { if (l == 0) return 0; break; }
            float qx = (gyy * ex - gxy * ey) / det, qy = (gxx * ey - gxy * ex) / det;
            const float q = sqrtf(qx * qx + qy * qy);
            if (q > 3) { qx *= 3 / q; qy *= 3 / q; }
            dx += qx / k; dy += qy / k;
            if (q < 0.02f) break;
        }
    }
    float contrasto = 0, m = 0; for (int i = 0; i < N; i++) m += T[i]; m /= N; for (int i = 0; i < N; i++) contrasto += fabsf(T[i] - m); contrasto /= N;
    if (res > 5 + contrasto * 0.55f) return 0;
    *ux = u + dx; *uy = v + dy;
    return 1;
}

static uint32_t casuale(Inseguitore *t) { t->caso ^= t->caso << 13; t->caso ^= t->caso >> 17; t->caso ^= t->caso << 5; return t->caso; }

static int adatta(Inseguitore *t, const float *ax, const float *ay, const float *bx, const float *by, int n, Sim *out) {
    if (n < 8) return 0;
    int meglio = 0; Sim m = {1, 0, 0, 0};
    const float tol = 1.6f;
    for (int g = 0; g < 160; g++) {
        const int i = casuale(t) % n, j = casuale(t) % n;
        const float dx = ax[j] - ax[i], dy = ay[j] - ay[i], q = dx * dx + dy * dy;
        if (q < 400) continue;
        const float ex = bx[j] - bx[i], ey = by[j] - by[i];
        Sim s; s.a = (dx * ex + dy * ey) / q; s.b = (dx * ey - dy * ex) / q;
        const float sc = s.a * s.a + s.b * s.b; if (sc < 0.16f || sc > 6.25f) continue;
        s.tx = bx[i] - s.a * ax[i] + s.b * ay[i]; s.ty = by[i] - s.b * ax[i] - s.a * ay[i];
        int c = 0;
        for (int k = 0; k < n; k++) { float u, v; app(s, ax[k], ay[k], &u, &v); u -= bx[k]; v -= by[k]; c += u * u + v * v < tol * tol; }
        if (c > meglio) { meglio = c; m = s; if (c > n * 0.95) break; }
    }
    if (meglio < 8) return 0;
    for (int giro = 0; giro < 3; giro++) {     // minimi quadrati sui punti concordi
        double sx = 0, sy = 0, su = 0, sv = 0, A = 0, B = 0, Q = 0; int c = 0;
        static const float T2 = 1.6f * 1.6f;
        char ok[MAXP];
        for (int k = 0; k < n; k++) { float u, v; app(m, ax[k], ay[k], &u, &v); u -= bx[k]; v -= by[k]; ok[k] = u * u + v * v < T2; if (ok[k]) { sx += ax[k]; sy += ay[k]; su += bx[k]; sv += by[k]; c++; } }
        if (c < 8) return 0;
        sx /= c; sy /= c; su /= c; sv /= c;
        for (int k = 0; k < n; k++) if (ok[k]) {
            const double x = ax[k] - sx, y = ay[k] - sy, u = bx[k] - su, v = by[k] - sv;
            A += x * u + y * v; B += x * v - y * u; Q += x * x + y * y;
        }
        if (Q < 1) return 0;
        m.a = (float)(A / Q); m.b = (float)(B / Q);
        m.tx = (float)(su - m.a * sx + m.b * sy); m.ty = (float)(sv - m.b * sx - m.a * sy);
        meglio = c;
    }
    *out = m;
    return meglio;
}

Inseguitore *ins_crea(int w, int h) {
    if (w < 80 || h < 80) return NULL;
    Inseguitore *t = calloc(1, sizeof *t); if (!t) return NULL;
    t->w = w; t->h = h; t->caso = 2463534242u;
    int ok = (t->tmp = malloc(sizeof(float) * w * h * 2)) != NULL;
    for (int l = 0; l < LIV; l++) {
        Img m = { w >> l, h >> l, NULL };
        m.p = calloc((size_t)m.w * m.h, sizeof(float)); ok = ok && m.p; t->chiave[l] = m;
        m.p = calloc((size_t)m.w * m.h, sizeof(float)); ok = ok && m.p; t->ora[l] = m;
    }
    if (!ok) { ins_libera(t); return NULL; }
    return t;
}
void ins_libera(Inseguitore *t) {
    if (!t) return;
    for (int l = 0; l < LIV; l++) { free(t->chiave[l].p); free(t->ora[l].p); }
    free(t->tmp); free(t);
}
int ins_punti(const Inseguitore *t) { return t->n; }

void ins_inizia(Inseguitore *t, const uint8_t *g, int passo) {
    piramide(t, t->chiave, g, passo);
    trovaPunti(t);
    Sim i = {1, 0, 0, 0};
    t->daInizio = i; t->ultima = i; t->persi = 0;
    t->zoomUltima = t->zoom;
}

void ins_zoom(Inseguitore *t, float zoom) {
    t->zoom = zoom;
    if (t->zoomUltima <= 0) t->zoomUltima = zoom;
}

// Ingrandisce attorno al centro dell'immagine.
static Sim ingrandita(const Inseguitore *t, Sim s, float k) {
    const float cx = t->w * 0.5f, cy = t->h * 0.5f;
    Sim r = {s.a * k, s.b * k, (s.tx - cx) * k + cx, (s.ty - cy) * k + cy};
    return r;
}

// Questo fotogramma diventa il nuovo riferimento.
static int nuovaChiave(Inseguitore *t, Sim tot) {
    for (int l = 0; l < LIV; l++) { Img x = t->chiave[l]; t->chiave[l] = t->ora[l]; t->ora[l] = x; }
    const int prima = t->n;
    trovaPunti(t);
    if (t->n < 8 && prima >= 8) {           // zona senza dettagli: si torna al riferimento di prima
        for (int l = 0; l < LIV; l++) { Img x = t->chiave[l]; t->chiave[l] = t->ora[l]; t->ora[l] = x; }
        trovaPunti(t);
        return 0;
    }
    t->daInizio = tot;
    Sim i = {1, 0, 0, 0}; t->ultima = i;
    return 1;
}

// Se tra un riscontro e l'altro lo zoom ha fatto un salto grande i singoli punti non bastano più: si allinea l'immagine
// intera con la scala che si conosce già e si riparte da qui.
static float riparti(Inseguitore *t, Sim s, float c, float z, float *out) {
    if (c < 0.72f || fabsf(logf(z)) < 0.12f) { t->persi++; return 0; }
    // In un cielo o su un muro ogni posizione va quasi bene: ci si fida solo se spostandosi un poco il riscontro cala di netto.
    float cala = 0;
    for (int i = 0; i < 4; i++) {
        Sim q = s; float a, b;
        q.tx += (i == 0) * 14 - (i == 1) * 14; q.ty += (i == 2) * 14 - (i == 3) * 14;
        const float d = c - grezza(t, q, 0, 1, &a, &b);
        if (i == 0 || d < cala) cala = d;
    }
    if (cala < 0.10f) { t->persi++; return 0; }
    float ox = 0, oy = 0;
    if (grezzaA(t, s, LIV - 2, 3, 1, &ox, &oy) > 0.5f) { s.tx += ox; s.ty += oy; }
    const Sim tot = componi(s, t->daInizio);
    if (!nuovaChiave(t, tot)) { t->persi++; return 0; }
    t->persi = 0; t->zoomUltima = t->zoom;
    out[0] = tot.a; out[1] = tot.b; out[2] = tot.tx; out[3] = tot.ty;
    return 0.3f;
}

float ins_aggiorna(Inseguitore *t, const uint8_t *g, int passo, float *out) {
    piramide(t, t->ora, g, passo);
    if (t->n < 8) return 0;
    Sim prev = t->ultima;
    float ox = 0, oy = 0;
    // Dopo una perdita si cerca su tutta l'immagine.
    const int raggio = t->persi ? 26 : 9, salto = t->persi > 6 ? 2 : 1;
    float c = grezza(t, prev, raggio, salto, &ox, &oy);
    // Se lo zoom si è mosso si sa già quanto dev'essere cambiata la scala. Il fotogramma può essere un po' più vecchio
    // del valore letto, quindi si provano anche le vie di mezzo.
    const float z = t->zoom > 0 && t->zoomUltima > 0 ? t->zoom / t->zoomUltima : 1;
    if (fabsf(z - 1) > 0.015f) {
        static const float quote[] = {1.0f, 0.75f, 0.5f, 0.25f};
        const Sim base = prev;
        for (int i = 0; i < 4; i++) {
            const Sim q = ingrandita(t, base, powf(z, quote[i]));
            float qx = 0, qy = 0;
            const float d = grezza(t, q, raggio, salto, &qx, &qy);
            if (d > c) { c = d; prev = q; ox = qx; oy = qy; }
        }
    }
    const Sim attesa = prev;
    if (c > 0.25f) { prev.tx += ox; prev.ty += oy; }
    float ax[MAXP], ay[MAXP], bx[MAXP], by[MAXP]; int n = 0, visibili = 0;
    Sim s = prev; int buoni = 0;
    for (int giro = 0; giro < 2; giro++) {      // il secondo giro riparte dalla stima del primo
        n = 0; visibili = 0;
        for (int i = 0; i < t->n; i++) {
            float u, v; app(s, t->px[i], t->py[i], &u, &v);
            if (!dentro(&t->ora[0], u, v, R + 3)) continue;
            visibili++;
            float x, y;
            if (segui(t, s, t->px[i], t->py[i], &x, &y)) { ax[n] = t->px[i]; ay[n] = t->py[i]; bx[n] = x; by[n++] = y; }
        }
        Sim r; const int b = adatta(t, ax, ay, bx, by, n, &r);
        if (!b) { if (giro == 0) { buoni = 0; break; } else break; }
        const float cambio = fabsf(r.a - s.a) + fabsf(r.b - s.b);
        buoni = b; s = r;
        if (cambio < 0.02f && giro == 0) break;
    }
    if (buoni < 8 || buoni < visibili * 0.30f) return riparti(t, prev, c, z, out);
    // Controprova sull'insieme: scarta le corrispondenze che tornano nei singoli punti ma non nell'immagine.
    float z0, z1;
    float serve = buoni > 30 ? 0.35f : 0.55f;
    // Un salto grande deve essere molto convincente.
    float ux, uy, vx, vy;
    app(attesa, t->w * 0.5f, t->h * 0.5f, &ux, &uy); app(s, t->w * 0.5f, t->h * 0.5f, &vx, &vy);
    if (hypotf(ux - vx, uy - vy) > t->w * 0.12f && serve < 0.80f) serve = 0.80f;
    if (grezza(t, s, 0, 1, &z0, &z1) < serve) return riparti(t, prev, c, z, out);
    t->persi = 0; t->ultima = s; t->zoomUltima = t->zoom;
    const Sim tot = componi(s, t->daInizio);
    out[0] = tot.a; out[1] = tot.b; out[2] = tot.tx; out[3] = tot.ty;
    // Se la scena è cambiata abbastanza, questo fotogramma diventa il nuovo riferimento.
    const float sc = sqrtf(s.a * s.a + s.b * s.b);
    if (sc > 1.22f || sc < 0.82f || fabsf(s.b) > 0.20f || visibili < t->n * 0.62f || buoni < 16) {
        nuovaChiave(t, tot);
    }
    const float q = (float)buoni / (visibili > 0 ? visibili : 1);
    return q > 1 ? 1 : q;
}
