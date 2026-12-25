"""글리터 룩: 부품(scatter·gems·draw)에 넣는 값 묶음. 새 룩 = 여기 한 덩어리 → `python looks.py` 가 packs/*.json 을 쓴다."""
import json, os
import parts as P, math
S=lambda **k:{"scatter":k}
G=lambda **k:{"gems":k}
def base(sm=.15,eye=.08,t=.97): return P.base_face(sm,eye)+P.tone(t)
A,B,C,D,N,F='glow_closeup','studio_profile','flash_night_selfie','vintage_cafe_selfie','snow_day','spring_film'
EYE=[33,246,161,160,159,158,157,173,133,155,154,153,145,144,163,7]; AEG=[112,26,22,23,24,110,25]; CHK=[36,50,117,111,143,156]; LID=[190,56,28,27,29,30,247]; W=["FFFFFF","FFF3EA","F4F1FF"]
CIR=P.CIR
def tint(x,y,size,col,a=.5,sy=1,blend="multiply",mirror=True):
    return [{"draw":{"path":CIR,"fill":{"radial":["#FF"+col,"#A0"+col,"#30"+col,"#00"+col]}},"on":"skin","x":xx,"y":y,"size":size,"sy":sy,"alpha":a,"blend":blend} for xx in ([x,1-x] if mirror else [x])]
blush=lambda col="FF8FA6",a=.45,y=.56,size=.36: tint(.25,y,size,col,a,.8)
fine=lambda w,cols=W,per=6000,size=.0105,**k:S(per=per,size=size,where=w,cols=cols,low=.85,**k)
def big(w,per=260,size=.02,cols=W,**k): return S(**{**dict(per=per,size=size,where=w,cols=cols,seed=4,cross=.5,crossSize=9,low=.88),**k})
L={}
full=[{"all":True}]
NOSE=[{"draw":{"path":P.rough([(-.46,-.2),(-.24,-.36),(.24,-.36),(.46,-.2),(.44,.06),(.2,.36),(-.2,.36),(-.44,.06)],.012,.05,5),"fill":"#15100E"},"on":"skin","x":.5,"y":.475,"size":.062}]
L['판다 글리터']=(B,base()+[S(per=2300,size=.0115,cols=W,where=full,clump=.25,low=.85,body=.8,edge=.7,rim=.3),S(per=380,size=.019,seed=5,cols=W,low=.88,where=full,rim=.3,cross=.06,crossSize=8)]+P.ear("panda",s=.6,x=.8,y=-1.2,line=.14,tilt=.42)+NOSE)
L['은빛 이슬']=(A,base()+[S(per=2600,size=.0085,cols=W,where=full,clump=.5,low=.85,body=.5),S(per=200,size=.017,seed=5,cols=W,where=full,body=.7,cross=.25,crossSize=10)])
L['홀로그램']=(C,base()+[S(per=1900,size=.0145,where=full,iri=.9,low=.92,shape=["flake","chip","hex"],cross=.08,crossSize=9)])
L['솜사탕']=(D,base()+blush("FF7FB0",.35)+[S(per=2200,size=.012,cols=["FF8FC4","FFC1E0","D9B8FF","FFFFFF"],where=full,clump=.5,low=.9),S(per=180,size=.02,cols=["FFD6EC","FFFFFF"],where=full,seed=3,cross=.4,crossSize=9)])
GB=[{"line":[205,50,117,111],"r":[.2,.34,.3,.15],"soft":1}]
L['금박']=(B,base()+[S(per=170,size=.05,cols=["E3AE45","F3CB66","CF9430"],where=GB,shape="foil",vary=2.2,low=.66,body=1,glintCol="FFF6D8",sharp=14,spread=.6,cross=0,halo=.15,seed=3),fine(GB,["F3CB66","FFE9B0"],2600)])
L['애교살']=(B,base()+[fine([{"line":AEG,"r":[.05,.09,.1,.09,.05],"soft":.8}],["FFE9DC","FFFFFF","FFD9C9"],9500,.0115,clump=.1),big([{"line":AEG,"r":.085}],600,.021,crossSize=7)])
L['장미 애교살']=(C,base()+tint(.32,.44,.2,"E8537F",.55,.45)+[fine([{"line":AEG,"r":[.06,.12,.13,.13,.1],"soft":.9}],["FF9DBB","FFD0DC","FFFFFF"],8500,.0115,clump=.15),big([{"line":AEG,"r":.1}],420,.022,["FFE0EA"],crossSize=8)])
TR=[23,230,101,50]
TR=[23,230,101]
L['눈물 반짝']=(A,base()+[fine([{"line":AEG,"r":[.03,.06,.075,.06,.03],"soft":.8}],W,8500,.011,clump=.1),fine([{"line":TR,"r":[.075,.06,.035],"soft":.8}],W,11000,.0115,clump=.2),big([{"line":TR,"r":.06}],500,.02,crossSize=7),G(line=[101],n=1,size=.1,kind="drop",cols=["E6EFFF"],off=[0,.12])])
LINER=[{"line":[160,161,246,33,130,226],"r":[0,.02,.035,.045,.04,0],"soft":.5},{"line":[145,144,163,7,33],"r":[0,.03,.04,.045,.045],"soft":.5}]
L['눈꼬리 반짝']=(B,base()+[S(per=15000,size=.0105,where=LINER,holes=False,cols=["D5DCFF","FFFFFF","F1E6FF"],low=.85,body=.9,clump=0,rim=0,**{"not":[{"poly":EYE,"grow":.012}]}),big([{"line":[33,130,226],"r":.07}],1000,.02,holes=False,crossSize=9,rim=0,**{"not":[{"poly":EYE,"grow":.02}]}),G(line=[226],n=1,size=.05,cols=["F4F6FF"],off=[-.06,.0]),G(line=[163,7],n=2,size=[.032,.04],cols=["F4F6FF"],off=[-.02,.07])])
LD=[{"line":[173,157,158,159,160,161,246],"r":[.07,.13,.16,.17,.16,.14,.08],"soft":.6}]
UP={"line":[193,55,65,52,53,46],"r":.11,"soft":.3}
L['아이홀']=(D,base()+tint(.32,.33,.2,"D9826B",.4,.45)+[S(per=9500,size=.0115,holes=False,where=LD,cols=["F2A48D","FFD2C2","FFFFFF"],low=.85,body=.8,clump=.1,rim=0,**{"not":[{"poly":EYE,"grow":.012},UP,{"line":[133,145,33],"r":.09}]}),big(LD,420,.02,holes=False,crossSize=7,rim=0,**{"not":[{"poly":EYE,"grow":.02},UP,{"line":[133,145,33],"r":.09}]})])
L['큐빅 라인']=(B,base()+[G(line=AEG,n=7,size=[.035,.055,.07,.075,.07,.055,.04],off=[0,.05])])
L['진주 눈물']=(A,base()+[G(line=AEG,n=6,size=[.03,.045,.055,.055,.045,.03],kind="pearl",cols=["EBD9D4"],off=[0,.05]),G(line=[101,205],n=2,size=[.05,.07],kind="pearl",cols=["EBD9D4"],off=[.02,-.06]),big([{"line":[23,101,205],"r":.1}],200,.016,crossSize=8)])
L['보석 별자리']=(C,base()+[G(line=[143,111,117,50],n=5,size=[.05,.09,.05,.07,.045],cols=["FFFFFF","FFC4DE","DCE6FF"],kind="gem"),big([{"line":[143,111,117,50],"r":.16}],260,.017,crossSize=9)])
L['광대']=(C,base()+[fine([{"line":CHK,"r":[.1,.24,.28,.2,.1],"soft":1}],["FFD9E8","FFFFFF"],iri=.3),big([{"line":CHK,"r":.22}],crossSize=11)])
L['하트 볼']=(A,base()+blush("FF7F9E",.45)+[S(per=70,size=.074,where=[{"line":[50,117,111],"r":.38,"soft":.7}],shape="heart",upright=True,cols=["FF5F92","FF8FB6","FFC4D8"],body=1,low=.95,shine=.9,glint=.6,vary=1.2,cross=0,halo=.1,seed=8),fine([{"line":[50,117,111],"r":.42}],["FFD0E0","FFFFFF"],1500)])
FR=[{"line":[195,50,117],"r":[.16,.3,.22],"soft":1}]
L['별 주근깨']=(D,base()+blush("F08A6E",.35,.52)+[S(per=75,size=.055,where=FR,shape="star",upright=True,cols=["C98A3C","E9B765","FFE2A6"],body=1,low=.9,shine=.85,glint=.8,sharp=30,vary=1.6,cross=0,halo=.1,seed=6),fine(FR,["F6D27A","FFFFFF"],900)])
L['벚꽃 볼']=(A,base()+blush("FF8FA6",.4)+[S(per=60,size=.07,where=[{"line":[205,50,117,111],"r":.42,"soft":.8}],shape="petal",cols=["FFB3CB","FFD3E0","FF9ABB"],body=.96,low=.9,shine=.9,glint=.25,vary=1.1,cross=0,halo=0,seed=15),fine([{"line":[50,117,111],"r":.42}],["FFD0E0","FFFFFF"],1300)])
MM=[{"line":[21,139,156,143,111,117,50],"r":[.2,.3,.28,.26,.24,.2,.05],"soft":.9}]
L['인어']=(B,base()+[S(per=1100,size=.034,where=MM,shape="hex",vary=3,iri=.28,cols=["57D9C7","6FB7FF","B79BFF","9DE8F0"],low=.82,body=.7,glint=.45,sharp=40,cross=0,halo=0,rim=.2,clump=.2),fine(MM,["BFF7EE","FFFFFF","BFD9FF"],5200,rim=.2,clump=.1),big(MM,130,.016,crossSize=10,rim=.2)])
LIPS=[61,185,40,39,37,0,267,269,270,409,291,375,321,405,314,17,84,181,91,146]; INN=[78,191,80,81,82,13,312,311,310,415,308,324,318,402,317,14,87,178,88,95]
LW=[{"poly":LIPS,"grow":-.012}]; LN={"not":[{"poly":INN,"grow":.004}]}
L['입술 반짝']=(B,base()+[S(per=6500,size=.0105,holes=False,rim=0,skinOnly=False,where=LW,cols=["FFB9CB","FFFFFF","FF8FB0"],low=.8,body=.6,clump=.35,clumpSize=.1,**LN),S(per=700,size=.02,holes=False,rim=0,skinOnly=False,seed=3,where=LW,cross=.45,crossSize=7,cols=W,**LN)])
L['머리 요정가루']=(D,base()+[S(hair=True,per=90,size=.02,z=.0,cols=["FFE7B8","FFFFFF","FFD0E6"],low=.95,shine=.95,clump=.75,clumpSize=.4,cross=.45,crossSize=9,glint=1.5,spread=.35,shape="flake"),S(hair=True,per=620,size=.0095,seed=8,cols=["FFE7B8","FFFFFF"],low=.95,shine=.95,clump=.75,clumpSize=.4,body=.8)])
def ring(rx,ry,n=40): return P.smooth([(rx*math.cos(i/n*2*math.pi),ry*math.sin(i/n*2*math.pi)) for i in range(n)],True)
def glow(path,col,sw,blur,a,**k): return {"draw":{"path":path,"stroke":col,"sw":sw},"on":"head","alpha":a,"blur":blur,"blend":"screen",**k}
RG=dict(y=-2.75,z=-.35)
L['천사 링']=(N,base()+[glow(ring(.85,.2),"#FFE3A0",.16,.16,.75,**RG),glow(ring(.85,.2),"#FFF3CF",.05,.02,.9,**RG),S(path=ring(.85,.2),line=.035,per=9000,size=.016,cols=["FFE9A8","FFFFFF"],low=1,shine=1,clump=0,cross=.04,crossSize=10,**RG),fine([{"line":CHK,"r":[.1,.2,.24,.18,.1]}],["FFE9C8","FFFFFF"],3500)])
CAT="M-0.62 0.5 C-0.66 -0.1 -0.42 -0.75 -0.2 -0.98 C0.12 -0.72 0.5 -0.2 0.62 0.34 C0.25 0.18 -0.25 0.22 -0.62 0.5 Z"
CATI="M-0.42 0.24 C-0.44 -0.12 -0.3 -0.52 -0.18 -0.7 C0.06 -0.5 0.32 -0.12 0.42 0.12 C0.14 0.03 -0.18 0.06 -0.42 0.24 Z"
BUN="M-0.3 0.75 C-0.52 0.2 -0.5 -0.95 -0.12 -1.3 C0.24 -1.1 0.42 -0.2 0.3 0.68 C0.1 0.6 -0.12 0.62 -0.3 0.75 Z"
BUNI="M-0.17 0.42 C-0.32 0 -0.3 -0.75 -0.1 -1.02 C0.12 -0.85 0.24 -0.1 0.17 0.38 C0.05 0.33 -0.06 0.35 -0.17 0.42 Z"
def gear(path,inner,x,y,rot,scale=.9,line="#FFFFFF",g="#FFB3D0",icol=("FF9FC0","FFD0E0","FFFFFF")):
    k=dict(x=x,y=y,z=-.3,rot=rot,scale=scale,mirror=True); o=[]
    for sd in (1,-1):
        h=dict(x=sd*x,y=y,z=-.3,rot=sd*rot,size=scale,sx=sd)
        o+=[{"draw":{"path":inner,"fill":["#55"+g[1:],"#CC"+g[1:]]},"on":"head",**h},glow(path,g,.14,.12,.8,**h),{"draw":{"path":path,"stroke":line,"sw":.045},"on":"head",**h}]
    return o+[S(path=inner,per=4200,size=.0125,cols=list(icol),low=1,shine=1,clump=.35,**k),S(path=path,line=.03,per=5200,size=.0125,cols=W,low=1,shine=1,clump=0,cross=.05,crossSize=11,seed=5,**k)]
L['고양이 글리터']=(N,base()+gear(CAT,CATI,.92,-1.5,.24,.78)+[fine([{"line":CHK,"r":[.1,.2,.24,.18,.1]}],W,3500),fine([{"line":[4,5],"r":.13}],["FFB7CF","FFFFFF"],6000)])
L['토끼 글리터']=(N,base()+gear(BUN,BUNI,.52,-1.95,.12,.78)+blush("FF8FA6",.4)+[fine([{"line":[50,117],"r":.3}],["FFD0E0","FFFFFF"],3000)])
UP1="M0 0 C-0.1 -0.42 -0.5 -1.02 -1.02 -1.06 C-1.3 -1.0 -1.24 -0.55 -1.02 -0.3 C-0.8 -0.08 -0.35 0.02 0 0 Z"
LO1="M0 0.02 C-0.35 0.0 -0.86 0.02 -0.92 0.34 C-0.94 0.62 -0.7 0.72 -0.58 0.9 C-0.44 1.06 -0.28 0.8 -0.18 0.5 C-0.1 0.3 -0.02 0.2 0 0.02 Z"
VE="M-0.06 -0.06 Q-0.45 -0.5 -0.98 -0.92 M-0.06 -0.05 Q-0.5 -0.32 -1.08 -0.62 M-0.05 -0.03 Q-0.4 -0.14 -0.92 -0.32 M-0.05 0.06 Q-0.4 0.14 -0.8 0.38 M-0.05 0.08 Q-0.3 0.36 -0.52 0.78"
def bf(x,y,s,rot,z,cols,flap=.8):
    o=[]
    for sx in (1,-flap):
        h=dict(on="head",x=x,y=y,z=z,rot=rot,size=s,sx=sx)
        for w in (LO1,UP1):
            o+=[{"draw":{"path":w,"fill":{"radial":["#F0FFFFFF","#E6"+cols[1],"#F0"+cols[0]]},"stroke":"#"+cols[2],"sw":.05},**h}]
        o+=[{"draw":{"path":VE,"stroke":"#90"+cols[2],"sw":.018},**h},{"draw":{"path":"M0 -0.05 Q-0.06 -0.4 -0.26 -0.56","stroke":"#"+cols[2],"sw":.028},**h}]
    for m in (1,-flap):
        for w in (LO1,UP1): o+=[S(path=w,scale=s,sxx=m,x=x,y=y,z=z,rot=rot,per=5000,size=.0125,cols=["FFFFFF","EFE6FF"],low=1,shine=1,clump=.6,body=.8,cross=.02,crossSize=9)]
    return o+[{"draw":{"path":"M0 -0.14 C0.06 -0.05 0.05 0.3 0 0.42 C-0.05 0.3 -0.06 -0.05 0 -0.14 Z","fill":"#"+cols[2]},"on":"head","x":x,"y":y,"z":z,"rot":rot,"size":s}]
L['나비']=(B,base()+bf(1.1,-.28,.3,.5,-.15,["8EA2FF","CDB8FF","5A56B8"],.6)+bf(.98,.36,.15,-.45,.05,["C39CFF","FFC9E6","7A55B0"],.7)+[fine([{"line":[143,111,117,50],"r":[.14,.22,.2,.05],"side":"R"}],["C9D8FF","FFFFFF"],5000),big([{"line":[139,143,117],"r":.3,"side":"R"}],150,.017,crossSize=10)])
L['눈 오는 밤']=(N,base()+blush("FF6F7D",.2,.54)+[S(air=True,per=9,size=.085,shape="bokeh",cols=["FFFFFF","DDE8FF"],low=1,shine=1,body=.5,glint=0,vary=2),S(air=True,per=26,size=.03,shape="dot",cols=["FFFFFF"],low=1,shine=1,body=.85,glint=0,vary=2,seed=9),S(hair=True,per=60,size=.022,shape="dot",cols=["FFFFFF"],low=1,shine=1,body=.95,glint=0,clump=.5),fine(FR,W,1500)])
L['이마 보석']=(C,base()+[G(line=[127,162,21,54,103,67,109,10,338,297,332,284,251,389,356],n=27,side="C",size=[.045,.045],kind="gem",cols=["F4F6FF"],off=[0,.1]),G(line=[151],n=1,side="C",size=.1,kind="drop",cols=["F4F6FF"],off=[0,-.02]),G(line=[151],n=1,side="C",size=.05,kind="gem",cols=["F4F6FF"],off=[0,-.17])])

# ── 안경은 어울리는 룩과 짝지어 찍는다 (반테 두 개는 오너가 좋다고 한 것 — 모양을 건드리지 않는다) ──
GL=[('반테','판다 글리터',B),('반테 선글라스','은빛 이슬',C),('긱시크 뿔테',None,B),('은테','애교살',C),('호피 뿔테','별 주근깨',A),('보잉','금박',A),('작은 타원',None,C),('하트','하트 볼',B),('분홍 무테','솜사탕',C),('보라 무테','홀로그램',D),('큐빅 캣아이',None,B),('노랑 틴트','별 주근깨',D)]
if __name__=='__main__':
    H=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','packs'); WIDE={'고양이 글리터','토끼 글리터','천사 링','눈 오는 밤','머리 요정가루'}
    def dump(n,es): open(f'{H}/{n}.json','w').write('{"name":"%s","effects":[\n'%n+',\n'.join(json.dumps(e,ensure_ascii=False,separators=(',',':')) for e in es)+'\n]}\n')
    dump('glitter',[dict(name=k,face=f,wide=k in WIDE,layers=l) for k,(f,l) in L.items()])
    dump('glasses',[dict(name=g+(f' + {l}' if l else ''),face=f,layers=L[l][1] if l else base(),glasses=g) for g,l,f in GL])
