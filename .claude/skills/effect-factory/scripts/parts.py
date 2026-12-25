"""효과 공장 부품 틀: 값만 바꿔 끝없이 만든다. 결과는 재료 6개로 된 레시피(값 묶음)뿐 — 엔진은 효과 이름을 모른다."""
import json,math,random
def r3(x): return round(x,4)
def smooth(P,close=False):
    """점들을 지나는 매끈한 선 (Catmull-Rom → 3차 곡선)."""
    n=len(P); g=(lambda i:P[i%n]) if close else (lambda i:P[max(0,min(n-1,i))])
    s=f"M{r3(P[0][0])} {r3(P[0][1])}"
    for i in range(n if close else n-1):
        a,b,c,d=g(i-1),g(i),g(i+1),g(i+2)
        s+=" C"+" ".join(str(r3(v)) for v in (b[0]+(c[0]-a[0])/6,b[1]+(c[1]-a[1])/6,c[0]-(d[0]-b[0])/6,c[1]-(d[1]-b[1])/6,c[0],c[1]))
    return s+(" Z" if close else "")
def rough(P,j=.01,step=.03,seed=1):
    """굵은 매직으로 그린 듯 거친 테두리."""
    R=random.Random(seed); o=[]; n=len(P)
    for i in range(n):
        (x0,y0),(x1,y1)=P[i],P[(i+1)%n]; k=max(1,int(math.hypot(x1-x0,y1-y0)/step))
        o+=[(x0+(x1-x0)*q/k+R.uniform(-j,j),y0+(y1-y0)*q/k+R.uniform(-j,j)) for q in range(k)]
    return "M"+" L".join(f"{r3(x)} {r3(y)}" for x,y in o)+" Z"
CIR="M-0.5 0 C-0.5 -0.67 0.5 -0.67 0.5 0 C0.5 0.67 -0.5 0.67 -0.5 0 Z"
SHAPE=dict(dot=CIR,star="M0 -0.5 Q0.05 -0.05 0.5 0 Q0.05 0.05 0 0.5 Q-0.05 0.05 -0.5 0 Q-0.05 -0.05 0 -0.5 Z",heart="M0 0.42 C-0.75 -0.1 -0.4 -0.6 0 -0.22 C0.4 -0.6 0.75 -0.1 0 0.42 Z",
 gem="M-0.5 -0.12 L-0.25 -0.42 L0.25 -0.42 L0.5 -0.12 L0 0.5 Z",hex="M-0.5 0 L-0.25 -0.43 L0.25 -0.43 L0.5 0 L0.25 0.43 L-0.25 0.43 Z",
 snow="M0 -0.5 L0.07 -0.1 L0.43 -0.25 L0.12 0 L0.43 0.25 L0.07 0.1 L0 0.5 L-0.07 0.1 L-0.43 0.25 L-0.12 0 L-0.43 -0.25 L-0.07 -0.1 Z",moon="M0.2 -0.45 C-0.35 -0.4 -0.35 0.4 0.2 0.45 C-0.7 0.6 -0.7 -0.6 0.2 -0.45 Z")
def hole(cx,cy,rx,ry,x,y,a=.8,b=1.12): return f"smooth({a},{b},len(({x}-{cx})/{rx},({y}-{cy})/{ry}))"
def where(z,x,y):
    """얼굴 어디에. 눈 둘레·입·콧구멍은 늘 비운다."""
    f=f"smooth(0.52,0.45,len({x}-0.5,({y}-0.52)*0.92))*{hole(.315,.36,.185,.115,x,y)}*{hole(.685,.36,.185,.115,x,y)}*{hole(.5,.715,.2,.085,x,y)}*{hole(.5,.59,.1,.045,x,y)}"
    g=dict(all="1",cheek=f"min(1,1.7*(bump({x}-0.23,{y}-0.55,0.22)+bump({x}-0.77,{y}-0.55,0.22)))",nose=f"min(1,1.8*(bump({x}-0.24,({y}-0.5)*1.5,0.22)+bump({x}-0.76,({y}-0.5)*1.5,0.22)+bump(({x}-0.5)*0.6,({y}-0.47)*1.5,0.14)))",
      tear=f"min(1,2.6*(bump(({x}-0.29)*2.2,({y}-0.64)*0.8,0.2)+bump(({x}-0.71)*2.2,({y}-0.64)*0.8,0.2)))",under=f"min(1,2.6*(bump(({x}-0.29)*0.8,({y}-0.5)*2.4,0.16)+bump(({x}-0.71)*0.8,({y}-0.5)*2.4,0.16)))",
      temple=f"min(1,2*(bump({x}-0.13,({y}-0.42)*0.8,0.17)+bump({x}-0.87,({y}-0.42)*0.8,0.17)))",forehead=f"min(1,1.8*bump(({x}-0.5)*0.6,({y}-0.17)*1.3,0.2))",half=f"step({x},0.5)")
    if z=="lid": return f"min(1,2.6*(bump(({x}-0.31)*0.95,({y}-0.315)*2.3,0.12)+bump(({x}-0.69)*0.95,({y}-0.315)*2.3,0.12)))*step({y},0.35)"
    return f+"*"+g[z]
def dots(n,size,seed,a,col="FFFFFF",zone="all",shape="dot",soft=True,p=2.2,tw=4,blend="dodge",keep=.45,upright=False):
    x=f"(0.02+0.96*rnd(i,{seed}))"; y=f"(0.02+0.97*rnd(i,{seed+1}))"; c="#FF"+col
    return {"draw":{"path":SHAPE[shape],"fill":{"radial":[c,c,c,"#70"+col,"#00"+col]} if soft else c},"on":"skin","blend":blend,"repeat":n,"x":x,"y":y,
      "size":f"{size}*(0.55+0.9*pow(rnd(i,{seed+2}),{p}))","sy":f"0.7+0.4*rnd(i,{seed+5})" if shape=="dot" else 1,"rot":f"(rnd(i,{seed+3})-0.5)*{0.7 if upright else 6}",
      "alpha":f"{a}*(0.55+0.45*rnd(i,{seed+6}))*{where(zone,x,y)}*({keep}+{1-keep}*pow(0.5+0.5*sin(t*{tw}+rnd(i,{seed+4})*6.28),1.5))"}
def glitter(cols=("FFFFFF",),zone="all",density=1.,big=1.,seed=1):
    """고운 가루 한 겹 + 또렷한 알갱이 + 가끔 큰 것. 개수·크기는 견본 사진을 재서 맞춘 값.
    흰 알갱이는 dodge (내 얼굴 빛에 반응). 색 알갱이는 밝은 피부에서 dodge 하면 하얗게 날아가서 제 색으로 얹고 하얀 속점을 더한다."""
    o=[]; k=len(cols)
    for j,c in enumerate(cols):
        q=seed+j*97
        if c.upper()=="FFFFFF":
            o+=[dots(int(5200*density/k),.0042,q,.55,c,zone,p=1.2,keep=.8),dots(int(7000*density/k),.0064,q+20,1,c,zone,p=1.6,keep=.72),dots(int(420*density*big/k),.0092,q+40,1,c,zone,p=1,keep=.8)]
        else:
            o+=[dots(int(5200*density/k),.0046,q,.7,c,zone,p=1.2,keep=.8,blend="normal"),dots(int(8000*density/k),.0078,q+20,1,c,zone,p=1.4,keep=.8,blend="normal"),dots(int(700*density*big/k),.0118,q+40,1,c,zone,p=1,keep=.85,blend="normal"),
                dots(int(1500*density/k),.0052,q+60,1,"FFFFFF",zone,p=1.6,keep=.3)]
    return o
def flare(col="#FF3CC8",a=.9):
    """번들거리는 자리만 색 테두리 + 하얀 속으로 번쩍. 빛이 없으면 아무것도 안 나온다."""
    return [{"color":{"local":.075,"gain":11,"over":.12,"blur":.010,"tint":col},"only":"skin","blend":"screen","alpha":a},{"color":{"local":.075,"gain":16,"over":.14,"blur":.002,"tint":"#FFF3DC"},"only":"skin","blend":"screen"}]
def base_face(smooth=.62,eye=.1):
    """밑바탕: 피부 매끈 + 눈 살짝 크게 (상한 .16 — 과하면 딴 얼굴)."""
    k=min(eye,.16); g=lambda a:f"-eyeL{a}*e{a}*{k}*bump(eyeLx,eyeLy,0.62)-eyeR{a}*e{a}*{k}*bump(eyeRx,eyeRy,0.62)"
    return [{"color":{"blur":.0125},"only":"skin","alpha":smooth},{"grid":{"cols":60,"rows":90,"from":["x"+g("x"),"y"+g("y")]}}]
def tone(b=.9): return [{"color":{"bright":b,"contrast":1.04}}]
def sparkle(zone="under",n=26,size=.03,seed=70,col="FFFFFF"): return [dots(n,size,seed,1,col,zone,"star",False,1.2,3,"normal",.05,True)]
# ── 머리에 붙는 것 (단위 = 눈 사이 길이, 원점 = 두 눈 가운데) ──
def ear(kind="panda",out="#000000",inn="#FFFFFF",core=None,x=.86,y=-.92,z=-.05,s=.44,tilt=.5,line=.17,seed=3):
    A={"panda":[(-.42,.22),(-.44,-.02),(-.36,-.22),(-.2,-.36),(0,-.41),(.2,-.36),(.36,-.22),(.44,-.02),(.42,.22),(.2,.14),(0,.11),(-.2,.14)],
       "cat":[(-.42,.36),(-.38,-.05),(-.24,-.5),(-.14,-.55),(.06,-.32),(.28,-.02),(.42,.32),(.14,.25),(-.14,.27)],
       "bunny":[(-.2,.62),(-.32,.2),(-.36,-.3),(-.28,-.78),(-.08,-1.0),(.1,-.86),(.22,-.4),(.26,.1),(.2,.55),(0,.5)],
       "bear":[(-.44,.3),(-.48,0),(-.4,-.3),(-.18,-.46),(.08,-.47),(.32,-.36),(.46,-.1),(.44,.18),(.2,.22),(-.14,.28)],
       "pup":[(-.3,-.4),(0,-.46),(.26,-.3),(.4,.1),(.36,.6),(.14,.78),(-.1,.56),(-.2,.1)]}[kind]
    P=[]; n=len(A)
    for i in range(n):  # 부드럽게 채운 뒤 거칠게
        a,b,c,d=A[i-1],A[i],A[(i+1)%n],A[(i+2)%n]
        for q in range(5):
            t=q/5; P.append(tuple(.5*(2*b[k]+(c[k]-a[k])*t+(2*a[k]-5*b[k]+4*c[k]-d[k])*t*t+(3*b[k]-a[k]-3*c[k]+d[k])*t**3) for k in (0,1)))
    return [{"draw":{"path":rough(P,.012,.035,seed+(sg>0)),"fill":inn,"stroke":out,"sw":line},"on":"head","x":sg*x,"y":y,"z":z,"size":s,"sx":-sg,"rot":sg*tilt} for sg in (-1,1)]+([{"draw":{"path":rough([(px*.52,py*.52+.06) for px,py in P],.01,.035,seed+7),"fill":core},"on":"head","x":sg*x,"y":y,"z":z,"size":s,"sx":-sg,"rot":sg*tilt} for sg in (-1,1)] if core else [])
def nose(col="#0A0806",s=.17,y=.3,kind="blob"):
    P={"blob":[(-.46,-.2),(-.24,-.36),(.24,-.36),(.46,-.2),(.44,.06),(.2,.36),(-.2,.36),(-.44,.06)],"heart":[(0,.42),(-.44,-.02),(-.4,-.32),(-.16,-.36),(0,-.18),(.16,-.36),(.4,-.32),(.44,-.02)]}[kind]
    return [{"draw":{"path":rough(P,.016,.06,5),"fill":col,"stroke":col,"sw":.06},"on":"head","y":y,"z":.6,"size":s}]
def whiskers(col="#000000",n=3): return [{"draw":{"path":"M0 0 Q0.5 -0.06 1 0.03","stroke":col,"sw":.05},"on":"head","repeat":2*n,"x":f"if(i<{n},-1,1)*0.72","y":f"0.72+mod(i,{n})*0.14","z":.35,"size":.62,"sx":f"if(i<{n},-1,1)","rot":f"if(i<{n},-1,1)*(mod(i,{n})-1)*0.17"}]
def lens(w,h,sq=2.4,lift=0.,drop=0.,n=28):
    """안경알 모양: sq 2 = 동그라미, 4 = 네모. lift = 바깥쪽 올라감, drop = 아래로 처짐."""
    P=[]
    for i in range(n):
        a=i/n*2*math.pi; c,s=math.cos(a),math.sin(a); x=math.copysign(abs(c)**(2/sq),c); y=math.copysign(abs(s)**(2/sq),s)
        P.append((x*w/2,(y*h/2)-lift*max(0,-x)*(1 if y<0 else .25)+drop*max(0,y)*.5))
    return P
def glasses(kind="round",w=.9,h=.84,sq=2.1,lift=0.,drop=0.,gap=1.27,y=-.01,z=.42,rim=.035,col=("#8E6A2C","#F2D79A"),tint=("#1EFFFFFF","#05FFFFFF"),double=False,gems=None,arm=None,rimless=False):
    """안경: 알 모양·두께·색·렌즈색 아무 값. browline = 위만 두꺼운 반테."""
    D,H=col; L=[]; dark=("#3A2F28","#14100D")
    BROW=[(-1.13,-.36),(-1.02,-.372),(-.84,-.368),(-.64,-.35),(-.44,-.31),(-.3,-.258),(-.21,-.2),(-.186,-.15),(-.2,-.09),(-.238,-.05),(-.262,-.066),(-.272,-.11),(-.3,-.165),(-.36,-.222),(-.46,-.27),(-.6,-.304),(-.76,-.312),(-.875,-.292),(-.955,-.24),(-1.0,-.17),(-1.022,-.095),(-1.05,-.085),(-1.08,-.1),(-1.092,-.185),(-1.122,-.235),(-1.138,-.3)]
    RIM=[(-1.045,-.1),(-1.03,.06),(-.975,.22),(-.88,.35),(-.76,.43),(-.64,.452),(-.51,.42),(-.385,.34),(-.3,.21),(-.262,.07),(-.252,-.06)]
    for s in (1,-1):
        b={"on":"head","sx":s,"y":y,"z":z}
        if kind=="browline":
            g=smooth(RIM+[(-.3,-.17),(-.45,-.27),(-.65,-.31),(-.85,-.3),(-.98,-.22)],True); r=smooth(RIM)
        else: g=smooth([(px-gap/2,py) for px,py in lens(w,h,sq,lift,drop)],True); r=g
        L+=[{"draw":{"path":r,"stroke":"#000000","sw":rim*1.5},**b,"y":y+.045,"z":z-.12,"alpha":.22,"blur":.05}]
        L+=[{"draw":{"path":g,"fill":list(tint)},**b}]
        if not rimless: L+=[{"draw":{"path":r,"stroke":D,"sw":rim},**b},{"draw":{"path":r,"stroke":H,"sw":rim*.42},**b,"y":y-rim*.12}]
        if kind=="browline":
            L+=[{"draw":{"path":smooth(BROW,True),"fill":list(dark)},**b},{"draw":{"path":smooth([(-1.1,-.345),(-.95,-.355),(-.7,-.342),(-.46,-.298),(-.3,-.24)]),"stroke":"#5CFFFFFF","sw":.008},**b},
                {"draw":{"path":CIR,"fill":[H,D]},"on":"head","x":-s*1.085,"y":y-.29,"z":z,"size":.034},{"draw":{"path":CIR,"fill":[H,D]},"on":"head","x":-s*1.035,"y":y-.29,"z":z,"size":.034}]
        ox=1.12 if kind=="browline" else gap/2+w/2; oy=y-.27 if kind=="browline" else y-h*.16
        ac=arm or (dark[1] if kind=="browline" else D)
        L.insert(0,{"draw":{"path":"M0 -0.045 L1.5 -0.02 L1.5 0.03 L0 0.035 Z","fill":ac},"on":"head","plane":"side","x":-s*ox,"y":oy,"z":z,"behind":"hair"})
        L+=[{"draw":{"path":"M0 0 C0.05 0.02 0.05 0.09 0 0.1","stroke":H if kind=="browline" else D,"sw":.022},"on":"head","x":-s*.25,"y":y+.04,"z":z-.05,"sx":-s}]
        if gems: L+=[{"draw":{"path":SHAPE["star"],"fill":gems},"on":"head","repeat":9,"x":f"{-s}*({gap/2}+{w/2}*cos(3.5+i*0.24))","y":f"{y}+{h/2}*sin(3.5+i*0.24)","z":z,"size":"0.07+0.05*mod(i,2)"}]
    e=.2 if kind=="browline" else gap/2-w/2+.02; by=y-(.2 if kind=="browline" else h*.12)
    for q,(dy) in enumerate((0,-.15) if double else (0,)):
        bl=kind=="browline"; P=[(-e,.004),(-e*.45,-.008),(e*.45,-.008),(e,.004)] if bl else [(-e,.02),(-e*.45,-.018),(e*.45,-.018),(e,.02)]
        L+=[{"draw":{"path":smooth(P),"stroke":D,"sw":.062 if kind=="browline" else rim*1.25},"on":"head","y":by+dy,"z":z+.04},{"draw":{"path":smooth(P),"stroke":H,"sw":.03 if kind=="browline" else rim*.5},"on":"head","y":by+dy-.006,"z":z+.04}]
    return L
