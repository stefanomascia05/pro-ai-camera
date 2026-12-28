# Genera ProAICamera/Resources/pose.json e un foglio di controllo.
# Angoli in gradi: 0 = verso il basso, 90 = verso destra (di chi guarda), 180 = verso l'alto.
# a = arto a sinistra di chi guarda, b = arto a destra di chi guarda.
import json, math, sys, os
def f(lean=0,sh=0,hip=0,head=0,aU=-8,aF=-4,bU=8,bF=4,aT=-4,aS=-2,bT=4,bS=2,sw=1,hw=1,L=None,x=0,scale=1,turn=0):
    return dict(lean=lean,sh=sh,hip=hip,head=head,aU=aU,aF=aF,bU=bU,bF=bF,aT=aT,aS=aS,bT=bT,bS=bS,sw=sw,hw=hw,len=L or {},x=x,scale=scale,turn=turn)
P=[]
def p(id,cat,nome,nota,figs,prop=None,crop="intera"):
    P.append(dict(id=id,cat=cat,nome=nome,nota=nota,figure=figs if isinstance(figs,list) else [figs],prop=prop,taglio=crop))
S="In piedi"; D="Seduti"; M="In movimento"; V="Mezzo busto"; C="In coppia"
# --- In piedi
p("peso","%s"%S,"Peso su una gamba","Sposta il peso su un'anca e lascia l'altro ginocchio morbido.",f(lean=-3,sh=-5,hip=8,head=5,aU=-10,aF=-3,bU=14,bF=6,aT=2,aS=0,bT=20,bS=-4))
p("tasca",S,"Mano in tasca","Una mano in tasca con il pollice fuori, l'altra libera.",f(lean=2,sh=4,hip=-6,head=-4,aU=-10,aF=-2,bU=26,bF=-20,aT=-12,aS=0,bT=3,bS=1,L=dict(bF=.8)))
p("tasche",S,"Mani in tasca","Gomiti larghi, spalle basse.",f(aU=-26,aF=20,bU=26,bF=-20,aT=-9,aS=-5,bT=9,bS=5,L=dict(aF=.8,bF=.8)))
p("braccia-conserte",S,"Braccia conserte","Mento un filo in avanti, piedi larghi quanto le spalle.",f(aU=-16,aF=97,bU=16,bF=-99,aT=-8,aS=-4,bT=8,bS=4,L=dict(aU=.95,bU=.95,aF=.95,bF=.95)))
p("fianco",S,"Mano sul fianco","Allontana il gomito dal busto: la vita si vede meglio.",f(lean=-2,sh=-4,hip=7,head=6,aU=-48,aF=42,bU=10,bF=5,aT=0,aS=0,bT=18,bS=-3,L=dict(aU=.95,aF=.95)))
p("fianchi",S,"Mani sui fianchi","Petto aperto e sguardo dritto in camera.",f(aU=-50,aF=44,bU=50,bF=-44,aT=-11,aS=-7,bT=11,bS=7,L=dict(aU=.95,aF=.95,bU=.95,bF=.95)))
p("capelli",S,"Mano tra i capelli","Gomito verso l'esterno, non verso la camera.",f(lean=3,sh=-7,hip=6,head=-8,aU=-12,aF=-4,bU=138,bF=-128,aT=-2,aS=0,bT=17,bS=-4,L=dict(bU=.95,bF=1.0)))
p("incrociate",S,"Gambe incrociate","Incrocia le caviglie e tieni il peso sul piede dietro.",f(lean=0,sh=3,hip=-4,head=-5,aU=-9,aF=8,bU=9,bF=-8,aT=8,aS=9,bT=-6,bS=-10))
p("muro",S,"Appoggio al muro","Schiena al muro, un piede appoggiato dietro.",f(lean=-6,head=8,aU=-6,aF=6,bU=24,bF=-20,aT=6,aS=4,bT=40,bS=-54,sw=.55,hw=.45,L=dict(bF=.8)),prop="muro")
p("spalla",S,"Spalla al muro","Spalla e testa verso il muro, piede esterno davanti.",f(lean=12,sh=6,hip=-4,head=6,aU=-24,aF=22,bU=4,bF=8,aT=-14,aS=8,bT=-10,bS=-4,L=dict(aF=.85)),prop="muro-dx")
p("spalle",S,"Di spalle, volto girato","Dai le spalle alla camera e gira solo il viso.",f(lean=-2,sh=3,hip=-5,head=14,aU=-9,aF=-2,bU=9,bF=2,aT=-5,aS=-1,bT=8,bS=-1,turn=1))
p("profilo",S,"Profilo","Corpo di lato, mento leggermente alzato.",f(lean=-3,head=8,aU=-14,aF=2,bU=4,bF=22,aT=-7,aS=-10,bT=9,bS=2,sw=.3,hw=.3,turn=1))
p("braccia-alte",S,"Braccia in alto","Allungati verso il cielo, mani rilassate.",f(sh=0,hip=5,head=6,aU=-160,aF=168,bU=160,bF=-168,aT=0,aS=0,bT=15,bS=-3))
p("aperte",S,"Braccia aperte","Occupa tutta l'inquadratura, dita distese.",f(aU=-98,aF=-104,bU=98,bF=104,aT=-12,aS=-8,bT=12,bS=8))
# --- Seduti
p("bordo",D,"Seduti sul bordo","Siediti sulla punta, schiena lunga, mani sulle ginocchia.",f(lean=0,head=4,aU=-20,aF=8,bU=20,bF=-8,aT=-28,aS=2,bT=28,bS=-2,L=dict(aT=.62,bT=.62,aF=.9,bF=.9)),prop="seduta")
p("gomiti",D,"Gomiti sulle ginocchia","Piegati in avanti, mani unite al centro.",f(lean=0,head=0,aU=-24,aF=30,bU=24,bF=-30,aT=-34,aS=4,bT=34,bS=-4,L=dict(torso=.72,aU=.8,bU=.8,aF=.85,bF=.85,aT=.55,bT=.55)),prop="seduta")
p("accavallate",D,"Gambe accavallate","Accavalla la gamba più vicina alla camera.",f(lean=-6,head=5,aU=-6,aF=52,bU=22,bF=-28,aT=74,aS=2,bT=80,bS=28,sw=.7,hw=.4,L=dict(aT=.95,bT=.95,aF=.9,bF=.8)),prop="seduta")
p("laterale",D,"Di lato","Seduti di profilo, viso verso la camera.",f(lean=-8,head=8,aU=-32,aF=-20,bU=22,bF=62,aT=84,aS=6,bT=78,bS=-14,sw=.45,hw=.3),prop="seduta")
p("terra-ginocchio",D,"A terra, ginocchio su","Un braccio appoggiato sul ginocchio alzato.",f(lean=-14,head=10,aU=-34,aF=-24,bU=62,bF=66,aT=134,aS=14,bT=88,bS=86,sw=.7,hw=.4,L=dict(aT=.95,bT=.95,bF=.85,aS=.86)),prop="terra")
p("incrociate-terra",D,"Gambe incrociate a terra","Schiena dritta, polsi sulle ginocchia.",f(lean=0,head=3,aU=-30,aF=-16,bU=30,bF=16,aT=-78,aS=74,bT=78,bS=-74,L=dict(aT=.85,bT=.85,aS=.9,bS=.9)),prop="terra")
p("gradini",D,"Sui gradini","Una gamba distesa in basso, l'altra piegata.",f(lean=-6,sh=-3,head=8,aU=-38,aF=-12,bU=30,bF=44,aT=30,aS=6,bT=66,bS=10,sw=.8,hw=.6,L=dict(aT=.8,bT=.8,aF=.9,bF=.9)),prop="seduta")
p("accovacciati",D,"Accovacciati","Talloni sollevati, avambracci sulle cosce.",f(lean=4,head=-6,aU=-10,aF=44,bU=40,bF=20,aT=-72,aS=48,bT=70,bS=-28,L=dict(torso=.88,aT=.8,bT=.8,aS=.9,bS=.9,aF=.85,bF=.85)),prop="terra")
# --- In movimento
p("camminata",M,"Camminata","Cammina davvero e scatta mentre il piede è a metà passo.",f(lean=3,head=-2,aU=-24,aF=-6,bU=22,bF=38,aT=-24,aS=-36,bT=24,bS=8,sw=.6,hw=.45))
p("verso",M,"Verso la camera","Un piede davanti all'altro sulla stessa linea.",f(lean=0,sh=-3,hip=6,head=4,aU=-16,aF=-4,bU=14,bF=8,aT=3,aS=1,bT=2,bS=12,L=dict(bS=.82,bT=.96)))
p("indietro",M,"Sguardo indietro","Cammina via e girati all'ultimo momento.",f(lean=-3,sh=4,hip=-6,head=16,aU=-18,aF=-8,bU=16,bF=30,aT=-15,aS=-30,bT=9,bS=3,sw=.85,turn=1))
p("salto",M,"Salto","Ginocchia piegate, braccia larghe. Usa un tempo di 1/500 o più rapido.",f(lean=-4,head=6,aU=-128,aF=-150,bU=122,bF=148,aT=-42,aS=-100,bT=48,bS=-36),prop="salto")
p("giro",M,"Giro su se stessi","Gira piano: vestito e capelli seguono dopo.",f(lean=5,sh=6,hip=-5,head=12,aU=-76,aF=-58,bU=70,bF=96,aT=-3,aS=2,bT=22,bS=-34))
# --- Mezzo busto
p("tre-quarti",V,"Tre quarti","Ruota le spalle di 45 gradi e riporta il viso in camera.",f(lean=-2,sh=5,head=-7,aU=-10,aF=0,bU=10,bF=6,sw=.72),crop="busto")
p("mento",V,"Mano al mento","Sfiora il mento senza appoggiare il peso.",f(lean=4,sh=-4,head=8,aU=-14,aF=62,bU=16,bF=-150,L=dict(bU=.95,bF=1.12)),crop="busto")
p("colletto",V,"Mani al colletto","Tieni il bavero della giacca, gomiti bassi.",f(head=3,aU=-22,aF=148,bU=22,bF=-148,L=dict(aU=.9,bU=.9,aF=.88,bF=.88)),crop="busto")
p("spalla-avanti",V,"Oltre la spalla","Guarda la camera da sopra la spalla.",f(lean=-8,sh=9,head=14,aU=-6,aF=0,bU=4,bF=-6,sw=.55,turn=1),crop="busto")
p("tempia",V,"Mano alla tempia","Dita distese, gomito alto.",f(lean=2,sh=-6,head=-9,aU=-9,aF=0,bU=112,bF=-138,L=dict(bU=.82,bF=.98)),crop="busto")
p("cornice",V,"Viso incorniciato","Avambracci sopra e di lato al viso.",f(head=5,aU=-142,aF=112,bU=60,bF=-164,L=dict(aU=.95,aF=1.0,bU=.75,bF=1.1)),crop="busto")
# --- In coppia
p("mano-nella-mano",C,"Mano nella mano","Camminate vicini e guardatevi, non la camera.",[f(x=-1.45,lean=1,head=10,aU=-14,aF=-4,bU=18,bF=16,aT=-10,aS=-14,bT=9,bS=3,scale=1.04),f(x=1.45,lean=-1,head=-10,aU=-20,aF=-18,bU=14,bF=6,aT=-8,aS=-3,bT=11,bS=16,scale=.97)])
p("abbraccio-lato",C,"Abbraccio di lato","Fianchi a contatto, un braccio attorno alle spalle.",[f(x=-.92,lean=2,head=7,aU=-24,aF=20,bU=74,bF=88,aT=-8,aS=-3,bT=3,bS=2,L=dict(aF=.8,bU=.72,bF=.32),scale=1.05),f(x=.92,lean=-3,head=-9,aU=-50,aF=-72,bU=14,bF=6,aT=-2,aS=-1,bT=14,bS=-2,scale=.96,L=dict(aF=.8))])
p("fronte",C,"Fronte a fronte","Fronti vicine e occhi chiusi.",[f(x=-1.0,lean=5,head=6,aU=10,aF=68,bU=20,bF=84,aT=-8,aS=-6,bT=3,bS=0,sw=.4,hw=.35,scale=1.05,L=dict(bF=.72,aF=.85)),f(x=1.0,lean=-5,head=-4,aU=-24,aF=-112,bU=-14,bF=-92,aT=-3,aS=0,bT=9,bS=5,sw=.4,hw=.35,scale=.98)])
p("dietro",C,"Abbraccio da dietro","Mento sulla spalla di chi sta davanti.",[f(x=-.42,lean=3,head=10,aU=-20,aF=52,bU=26,bF=-40,aT=-9,aS=-4,bT=9,bS=3,scale=1.07),f(x=.35,lean=-1,head=-8,aU=-16,aF=74,bU=16,bF=-78,aT=-4,aS=-1,bT=8,bS=1,scale=.93,L=dict(aF=.9,bF=.9))])
p("schiena",C,"Schiena contro schiena","Appoggiatevi davvero l'uno all'altro.",[f(x=-.72,lean=5,head=-4,aU=-8,aF=74,bU=0,bF=-50,aT=-14,aS=-8,bT=-6,bS=2,sw=.4,hw=.35,L=dict(bF=.6)),f(x=.72,lean=-5,head=4,aU=0,aF=50,bU=8,bF=-74,aT=6,aS=-2,bT=14,bS=8,sw=.4,hw=.35,L=dict(aF=.6),scale=.97)])
json.dump(P,open(os.path.join(os.path.dirname(__file__),'..','ProAICamera','Resources','pose.json'),'w'),ensure_ascii=False,separators=(',',':'))
print(len(P),'pose')

# ---- disegno di controllo (stessa cinematica di PoseFigure.swift)
def solve(g):
    s=g['scale'];L=g['len'];l=lambda k,d:d*L.get(k,1)*s
    v=lambda a,r:(math.sin(math.radians(a))*r,-math.cos(math.radians(a))*r)  # y verso l'alto
    add=lambda p,q:(p[0]+q[0],p[1]+q[1])
    J={'hip':(0,0)}
    up=v(180-g['lean'],1); up=(math.sin(math.radians(g['lean'])),math.cos(math.radians(g['lean'])))
    t=l('torso',2.35)
    J['neck']=(up[0]*t,up[1]*t)
    def side(c,w,tilt,ang):
        a=math.radians(ang+tilt); return (c[0]-math.cos(a)*w,c[1]+math.sin(a)*w),(c[0]+math.cos(a)*w,c[1]-math.sin(a)*w)
    J['aSh'],J['bSh']=side(J['neck'],.82*g['sw']*s,-g['sh'],g['lean'])
    J['aHip'],J['bHip']=side(J['hip'],.46*g['hw']*s,-g['hip'],0)
    ha=math.radians(g['lean']+g['head']); J['headBase']=add(J['neck'],(math.sin(ha)*.32*s,math.cos(ha)*.32*s)); J['head']=add(J['neck'],(math.sin(ha)*.86*s,math.cos(ha)*.86*s)); J['headAng']=g['lean']+g['head']
    for c in 'ab':
        J[c+'El']=add(J[c+'Sh'],v(g[c+'U'],l(c+'U',1.32))); J[c+'Wr']=add(J[c+'El'],v(g[c+'F'],l(c+'F',1.15))); J[c+'Ha']=add(J[c+'Wr'],v(g[c+'F'],.42*s))
        J[c+'Kn']=add(J[c+'Hip'],v(g[c+'T'],l(c+'T',1.85))); J[c+'An']=add(J[c+'Kn'],v(g[c+'S'],l(c+'S',1.75)))
        out=-1 if c=='a' else 1
        J[c+'To']=add(J[c+'An'],(out*.30*s,-.20*s))
    m=min(J['aTo'][1],J['bTo'][1],J['hip'][1]-.45*s)
    r={}
    for k,q in J.items(): r[k]=q if k=='headAng' else (q[0]+g['x'],q[1]-m)
    r['s']=s; return r
if len(sys.argv)>1:
    import cairocffi as cairo
    cols=9;cw=210;ch=300;rows=-(-len(P)//cols)
    sf=cairo.ImageSurface(cairo.FORMAT_RGB24,cols*cw,rows*ch);c=cairo.Context(sf);c.set_source_rgb(.08,.08,.09);c.paint()
    def limb(c,p,q,r1,r2):
        dx,dy=q[0]-p[0],q[1]-p[1];d=math.hypot(dx,dy) or 1e-6;a=math.atan2(dy,dx)
        c.new_path();c.arc(p[0],p[1],r1,a+math.pi/2,a+3*math.pi/2);c.arc(q[0],q[1],r2,a-math.pi/2,a+math.pi/2);c.close_path();c.fill()
    for i,pp in enumerate(P):
        c.save();c.translate((i%cols)*cw+cw/2,(i//cols)*ch+ch-34);u=29;c.scale(u,-u)
        for g in pp['figure']:
            J=solve(g);s=J['s'];c.push_group();c.set_source_rgb(1,1,1)
            def cut(p,q,r1,r2,g=.09):
                c.set_operator(cairo.OPERATOR_DEST_OUT);limb(c,p,q,(r1+g)*s,(r2+g)*s);c.set_operator(cairo.OPERATOR_OVER)
            def chain(k,seq,gap):
                if gap:
                    for x,y,r1,r2 in seq: cut(J[k+x],J[k+y],r1,r2)
                for x,y,r1,r2 in seq: limb(c,J[k+x],J[k+y],r1*s,r2*s)
            leg=[('Hip','Kn',.40,.27),('Kn','An',.26,.15),('An','To',.16,.11)]
            arm=[('Sh','El',.25,.18),('El','Wr',.18,.12),('Wr','Ha',.13,.10)]
            chain('a',leg,False);chain('b',leg,True)
            c.set_line_join(cairo.LINE_JOIN_ROUND);c.new_path()
            for q in (J['aSh'],J['bSh'],J['bHip'],J['aHip']): c.line_to(*q)
            c.close_path();c.set_line_width(.5*s);c.stroke_preserve();c.fill()
            limb(c,J['neck'],J['headBase'],.24*s,.2*s)
            c.save();c.translate(*J['head']);c.rotate(-math.radians(J['headAng']));c.scale(.42*s,.54*s);c.new_path();c.arc(0,0,1,0,7);c.fill();c.restore()
            for k in ('ba' if g['turn'] else 'ab'): chain(k,arm,True)
            c.pop_group_to_source();c.paint_with_alpha(.62)
        c.restore();c.set_source_rgb(1,.8,.4);c.set_font_size(13);c.move_to((i%cols)*cw+8,(i//cols)*ch+ch-10);c.show_text(pp['nome'])
    sf.write_to_png(sys.argv[1])
