# Prova l'inseguitore su movimenti simulati: errore rispetto alla verità, con rumore, mosso, cambi di luce e un ostacolo.
import ctypes, cv2, numpy as np, time, sys, os, math
L=ctypes.CDLL(sys.argv[1]); L.ins_crea.restype=ctypes.c_void_p; L.ins_aggiorna.restype=ctypes.c_float
W,H=240,320; D=os.path.join(os.path.dirname(__file__),'..','foto')
rng=np.random.default_rng(3)
def vista(img,cx,cy,h,ang,scala_out=1):
    k=H/h; a=math.radians(ang); M=np.array([[k*math.cos(a),-k*math.sin(a),0],[k*math.sin(a),k*math.cos(a),0]],float)
    M[:,2]=[W/2-(M[0,0]*cx+M[0,1]*cy),H/2-(M[1,0]*cx+M[1,1]*cy)]
    return cv2.warpAffine(img,M,(W,H),flags=cv2.INTER_AREA,borderMode=cv2.BORDER_REFLECT),M
def pt(M,p): return M@np.array([p[0],p[1],1.])
def prova(nome,img,percorso,passi,disturbo=0,sbalzi=0):
    t=ctypes.c_void_p(L.ins_crea(W,H)); err=[];errs=[];falliti=0;tempo=0;persa=None
    out=(ctypes.c_float*4)(1,0,0,0)
    M0=None
    for i in range(passi+1):
        cx,cy,h,ang=percorso(i/passi)
        if sbalzi and i: cx+=rng.normal(0,sbalzi); cy+=rng.normal(0,sbalzi)
        g,M=vista(img,cx,cy,h,ang)
        g=g.astype(np.float32)
        if disturbo:
            g=g*(1+0.35*math.sin(i/6))+rng.normal(0,disturbo,g.shape)
            if i%7==3: g=cv2.blur(g,(7,1))
            x=int((i*5)%(W-60)); g[120:230,x:x+50]=90+20*math.sin(i)
        g=np.ascontiguousarray(np.clip(g,0,255).astype(np.uint8)); p=g.ctypes.data_as(ctypes.POINTER(ctypes.c_uint8))
        if i==0: L.ins_inizia(t,p,W); M0=M; continue
        t0=time.perf_counter(); q=L.ins_aggiorna(t,p,W,out); tempo+=time.perf_counter()-t0
        if q==0: falliti+=1; continue
        inv=cv2.invertAffineTransform(M0); T=np.vstack([M,[0,0,1]])@np.vstack([inv,[0,0,1]])
        a,b,tx,ty=out; S=np.array([[a,-b,tx],[b,a,ty]])
        c=[pt(S,(W/2,H/2))-pt(T[:2],(W/2,H/2))]; k=math.hypot(T[0,0],T[1,0]); err.append(np.linalg.norm(c[0])/W); errs.append(abs(math.hypot(a,b)/k-1))
    print(f"{nome:34s} centro max {max(err or [9])*100:5.1f}%  medio {np.mean(err or [9])*100:5.2f}%  scala max {max(errs or [9])*100:5.1f}%  falliti {falliti:2d}/{passi}  {tempo/passi*1000:.1f} ms")
for f in sorted(os.listdir(D)):
    img=cv2.imread(os.path.join(D,f),0); h,w=img.shape; n=f[:-4]
    prova(n+' panoramica+zoom',img,lambda t:(w*(.30+.38*t),h*(.46+.08*t),h*(.86-.36*t),0),45)
    prova(n+' zoom out',img,lambda t:(w*.5,h*.5,h*(.45+.45*t),0),40)
    prova(n+' rotazione',img,lambda t:(w*.5,h*.5,h*.7,14*math.sin(t*5)),40)
    prova(n+' veloce',img,lambda t:(w*(.28+.44*t),h*.5,h*.7,0),12)
    prova(n+' mano ferma',img,lambda t:(w*.5,h*.5,h*.7,0),60,sbalzi=6)
    prova(n+' disturbi',img,lambda t:(w*(.32+.34*t),h*(.46+.08*t),h*(.84-.30*t),4*math.sin(t*6)),60,disturbo=5,sbalzi=3)
