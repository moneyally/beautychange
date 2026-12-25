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
def base_face(smooth=.62,eye=.1):
    """밑바탕: 피부 매끈 + 눈 살짝 크게 (상한 .16 — 과하면 딴 얼굴)."""
    k=min(eye,.16); g=lambda a:f"-eyeL{a}*e{a}*{k}*bump(eyeLx,eyeLy,0.62)-eyeR{a}*e{a}*{k}*bump(eyeRx,eyeRy,0.62)"
    return [{"color":{"blur":.0125},"only":"skin","alpha":smooth},{"grid":{"cols":60,"rows":90,"from":["x"+g("x"),"y"+g("y")]}}]
def tone(b=.9): return [{"color":{"bright":b,"contrast":1.04}}]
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
