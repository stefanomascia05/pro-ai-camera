# Crea due DNG simili a quelli dell'iPhone partendo da un RAW vero: lineare a 3 canali (come ProRAW) e Bayer, con orientamento verticale.
import sys, numpy as np, rawpy, tifffile
src, out = sys.argv[1:3]
def rat(v, d=1000000): return (int(round(v * d)), d)
M = [0.9, -0.3, -0.05, -0.45, 1.25, 0.2, -0.05, 0.2, 0.6]            # XYZ -> camera, valori tipici
sm = [x for v in M for x in rat(v)]
wb = rawpy.imread(src).camera_whitebalance; neutro = [wb[1] / wb[0], 1.0, wb[1] / wb[2]]
def tag(orient, modello, marca, extra=()):
    return [(254, 'I', 1, 0, False), (274, 'H', 1, orient, False), (271, 's', 0, marca, False), (272, 's', 0, modello, False), (50706, 'B', 4, bytes([1, 4, 0, 0]), False), (50707, 'B', 4, bytes([1, 1, 0, 0]), False),
            (50708, 's', 0, marca + ' ' + modello, False), (50721, '2i', 9, sm, False), (50728, '2I', 3, [x for v in neutro for x in rat(v)], False), (50778, 'H', 1, 21, False),
            (50730, '2i', 1, rat(0.0), False), *extra]
r = rawpy.imread(src)
lin = r.postprocess(gamma=(1, 1), no_auto_bright=True, output_bps=16, use_camera_wb=False, user_wb=[1, 1, 1, 1], output_color=rawpy.ColorSpace.raw, half_size=True)
nero3 = [(50714, 'H', 3, [0, 0, 0], False), (50717, 'H', 3, [65535] * 3, False)]
for nome, o, mod, marca in [('lineare', 6, 'iPhone 16 Pro', 'Apple'), ('lineare-altra', 1, 'Prova', 'Banco')]:
    tifffile.imwrite(f'{out}/{nome}.dng', lin, photometric=34892, planarconfig='contig', extratags=tag(o, mod, marca, nero3), metadata=None)
r = rawpy.imread(src)
b = r.raw_image_visible.astype(np.uint16); b = b[:b.shape[0] // 2 * 2, :b.shape[1] // 2 * 2]
nero = int(np.mean(r.black_level_per_channel)); b = np.clip(b.astype(int) - nero, 0, None).astype(np.uint16)
c = r.raw_pattern; cfa = bytes([{0: 0, 1: 1, 2: 2, 3: 1}[int(v)] for v in c.flatten()])
bianco = int(r.white_level - nero)
ex = [(33421, 'H', 2, [2, 2], False), (33422, 'B', 4, cfa, False), (50710, 'B', 3, bytes([0, 1, 2]), False), (50711, 'H', 1, 1, False), (50714, 'H', 1, 0, False), (50717, 'H', 1, bianco, False)]
for nome, o, mod, marca in [('bayer', 6, 'iPhone 16 Pro', 'Apple'), ('bayer-altra', 1, 'Prova', 'Banco')]:
    tifffile.imwrite(f'{out}/{nome}.dng', b, photometric=32803, extratags=tag(o, mod, marca, ex), metadata=None)
print('dng creati', lin.shape, b.shape)
