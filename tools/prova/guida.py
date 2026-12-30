# uso: guida.py inseguitore.so [mano|scatti|finta] [giri]   (gcc -O2 -shared -fPIC -o inseguitore.so ProAICamera/Core/inseguitore.c -lm)
# Simula tutta la guida: mano che insegue il punto, zoom automatico, inseguitore. Conta allineamenti veri, falsi e perdite.
import ctypes, cv2, numpy as np, math, sys, time
L=ctypes.CDLL(sys.argv[1]); L.ins_crea.restype=ctypes.c_void_p; L.ins_aggiorna.restype=ctypes.c_float
modo=sys.argv[2] if len(sys.argv)>2 else 'mano'; W,H=240,320
import os
D=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','foto')
def foto(n): return cv2.imread(os.path.join(D,n+'.jpg'),0)
def corsa(img,rng,verb=False):
    h0,w0=img.shape; base=min(h0,w0/.75)*.46            # altezza vista a 1x
    fps,ogni,rit=(30,2,2) if modo!='finta' else (8,1,1)
    zf=rng.choice([1,1.5,2,2.4,3,4]); hh=base/zf/ .5*.5; hw=hh*.75
    lim=base/.5; X0=(w0-lim*.75)/2; Y0=(h0-lim)/2
    tx=rng.uniform(X0+hw/2,X0+lim*.75-hw/2); ty=rng.uniform(Y0+hh/2,Y0+lim-hh/2)
    cx,cy,z=w0/2,h0/2,.5; meta=.5; fino=0
    t=ctypes.c_void_p(L.ins_crea(W,H)); out=(ctypes.c_float*4)(1,0,0,0); tr=None; persi=0
    v=np.zeros(2); storia=[]; al=0; M0=None; r=None; falso=0; T=0; trem=np.zeros(2); perdite=0; coda=[]; mancate=0; errmax=0
    veloce=2.2
    def M(cx,cy,z):
        k=H/(base/z); return np.array([[k,0,W/2-k*cx],[0,k,H/2-k*cy]])
    N=int(fps*14)
    for i in range(N):
        T=i/fps
        passo=veloce/fps; d=math.log2(meta/z); z=meta if abs(d)<=passo else z*2**(passo if d>0 else -passo)
        # mano
        if r is not None:
            storia.append((r[0]-.5,r[1]-.5)); e=np.array(storia[max(0,len(storia)-1-int(.22*fps))])
            guad=2.2 if modo!='scatti' else 5.0
            vis=np.clip(e*guad,-1.3 if modo=='scatti' else -.7,1.3 if modo=='scatti' else .7)
            v+=(vis-v)*min(1,8/fps)
            trem=trem*.9+rng.normal(0,.0012,2)
            cx+=(v[0]/fps+trem[0]*.5/z)*base/z*.75; cy+=(v[1]/fps+trem[1]*.5/z)*base/z
        if i%ogni: continue
        A=M(cx,cy,z); mo=int(np.hypot(*v)*W/60)                    # mosso a 1/60
        g=cv2.warpAffine(img,A,(W,H),flags=cv2.INTER_AREA,borderMode=cv2.BORDER_REFLECT).astype(np.float32)
        if mo>1: g=cv2.blur(g,(mo,1) if abs(v[0])>abs(v[1]) else (1,mo))
        g=np.ascontiguousarray(np.clip(g*(1.06 if z>1 else 1)+rng.normal(0,3,g.shape),0,255).astype(np.uint8)); p=g.ctypes.data_as(ctypes.POINTER(ctypes.c_uint8))
        coda.append((z,A,p,g)); 
        zf_,A_,p_,g_=coda[-1]
        zl=z*2**(min(rit/fps*veloce,abs(math.log2(meta/z)))*(1 if meta>z else -1)) if meta!=z else z   # lo zoom letto è un po' più avanti
        L.ins_zoom(t,ctypes.c_float(zl))
        if M0 is None: L.ins_inizia(t,p_,W); M0=A_; c0=M0@np.array([tx,ty,1]); w00=hw*M0[0,0]; r=(c0[0]/W,c0[1]/H,w00/W); continue
        q=L.ins_aggiorna(t,p_,W,out)
        if q==0:
            persi+=1; perdite+=1
            if persi==10 and z>.625: meta=max(.5,z/1.8)
            if persi>34: return 'perso',T,errmax
            continue
        persi=0; a,b,ox,oy=out; k=math.hypot(a,b); x=(a*c0[0]-b*c0[1]+ox)/W; y=(b*c0[0]+a*c0[1]+oy)/H; r=(x,y,w00/W*k)
        vero=A_@np.array([tx,ty,1]); err=math.hypot(vero[0]/W-x,vero[1]/H-y); errmax=max(errmax,err*zf/zl if zl<zf else err)
        # valuta
        s=r[2]; dd=math.hypot(x-.5,(y-.5)); ora=zl
        centrato=dd<.055
        if centrato and .93<s<1.07:
            al+=1
            if al>=int(.45*fps/ogni):
                return ('ok' if err<.06 and abs(math.log2(z/zf))<.12 else 'falso'),T,err
        else: al=0
        fermo=T>fino and abs(math.log2(ora/z))<.03
        if fermo and (s<.95 or s>1.06):
            mezzo=max(abs(x-.5)+s/2,abs(y-.5)+s/2); kk=1/s if centrato else min(1/s,.47/max(.01,mezzo))
            if kk>1.14 or kk<.86 or (centrato and abs(kk-1)>.04):
                meta=min(10,max(.5,ora*kk)); fino=T+abs(math.log2(meta/ora))/veloce+.3
    return 'tempo',T,errmax
from collections import Counter
tot=Counter(); tempi=[]
G=int(sys.argv[3]) if len(sys.argv)>3 else 10
for n in ('palazzo','caffe','gatto','razzo'):
    img=foto(n); c=Counter()
    for k in range(G):
        e,T,err=corsa(img,np.random.default_rng(k*7+1)); c[e]+=1; 
        if e=='ok': tempi.append(T)
    tot+=c; print(f'{n:9s}',dict(c),flush=True)
print('totale',dict(tot),'tempo medio %.1f s'%(np.mean(tempi) if tempi else 0))
