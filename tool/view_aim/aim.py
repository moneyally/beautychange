# 지금 화면만 보고 '사진 찍은 사람이 잡았던 가운데' 가 어느 쪽인지 바로 맞히게 가르친다 (자리마다 매기지 않고 한 번에)
import sys,json,random,time,numpy as np,torch,torch.nn as nn,torch.nn.functional as F,multiprocessing as mp
from PIL import Image
from ai_edge_litert.interpreter import Interpreter
N=10
_it=None
def eye(batch):
    global _it
    if _it is None:
        _it=Interpreter('eye.tflite',num_threads=1); _it.allocate_tensors()
    i=_it.get_input_details()[0]['index']; o=[d['index'] for d in _it.get_output_details()]
    A=[];B=[]
    for x in batch:
        _it.set_tensor(i,x[None]); _it.invoke(); A.append(_it.get_tensor(o[0])[0]); B.append(_it.get_tensor(o[1])[0])
    return np.stack(A).astype('f2'),np.stack(B).astype('f2')
def px(im,b,flip=False):
    c=im.resize((224,224),Image.BILINEAR,box=b)
    if flip: c=c.transpose(Image.FLIP_LEFT_RIGHT)
    return np.asarray(c,'f4')/255
def one(a):
    p,seed=a; r=random.Random(seed)
    try: im=Image.open(p).convert('RGB')
    except Exception: return None
    w,h=im.size; g=[];T=[];flip=r.random()<.5
    for i in range(N):
        if i==0: sx,sy=r.uniform(.96,1),r.uniform(.96,1); x,y=r.uniform(0,1-sx),r.uniform(0,1-sy)
        else:
            s=r.uniform(.5,.92); q=r.uniform(.86,1.16); sx,sy=min(s*q,.98),min(s/q,.98)
            # 폰은 보통 한쪽으로 조금 치우친다 → 가운데 근처도 끝도 고루
            x=(1-sx)*(r.random() if r.random()<.6 else r.choice([0,1,.5])); y=(1-sy)*(r.random() if r.random()<.6 else r.choice([0,1,.5]))
        g.append(px(im,(w*x,h*y,w*(x+sx),h*(y+sy)),flip))
        dx=(.5-x-sx/2)/sx; T.append((-dx if flip else dx,(.5-y-sy/2)/sy))
    A,B=eye(g); return A,B,np.array(T,'f4')
class Aim(nn.Module):
    def __init__(s,k=64,j=16,f=96):
        super().__init__(); s.a=nn.Conv2d(432,k,1); s.b=nn.Conv2d(40,j,2,2); s.f=nn.Linear((k+j)*49,f); s.o=nn.Linear(f,3); s.d=nn.Dropout(.4)
    def forward(s,A,B):
        x=torch.cat([F.relu(s.a(A)),F.relu(s.b(B))],1).flatten(1); return s.o(s.d(F.relu(s.f(s.d(x)))))
def nll(o,t):
    b=o[:,2:].clamp(-4,2); return ((o[:,:2]-t).abs()*torch.exp(-b)+b).mean()
if __name__=='__main__':
    E=int(sys.argv[1]); kinds=[k for _,k in json.load(open('list.json'))]; all_=[(f'img/{i:05d}.jpg',k) for i,k in enumerate(kinds)]
    # 열두 장에 한 장은 가르치지 않고 재는 데만 쓴다
    tr=[p for i,(p,_) in enumerate(all_) if i%12]; val=[p for i,(p,k) in enumerate(all_) if i%12==0 and k!='person'][:500]; vp=[p for i,(p,k) in enumerate(all_) if i%12==0 and k=='person'][:500]
    torch.set_num_threads(2); net=Aim(); opt=torch.optim.AdamW(net.parameters(),1e-3,weight_decay=.03); sch=torch.optim.lr_scheduler.OneCycleLR(opt,2e-3,total_steps=E*(len(tr)//32+1)); pool=mp.Pool(4)
    def bs(fs,ep,n=32):
        g=[]
        for r in pool.imap_unordered(one,[(f,ep*100003+i) for i,f in enumerate(fs)],8):
            if r is None: continue
            g.append(r)
            if len(g)==n: yield tuple(torch.from_numpy(np.concatenate([q[k] for q in g])).float() for k in range(3)); g=[]
    f=lambda A,B:net(A.permute(0,3,1,2),B.permute(0,3,1,2))
    best=9
    for ep in range(E):
        t0=time.time(); net.train(); L=[]
        for A,B,t in bs(random.sample(tr,len(tr)),ep+1): l=nll(f(A,B),t); opt.zero_grad(); l.backward(); opt.step(); sch.step(); L.append(l.item())
        net.eval(); vs=[]; line=''
        for name,fs in(('두루',val),('사람',vp)):
            O=[];T=[]
            with torch.no_grad():
                for A,B,t in bs(fs,0,16): O.append(f(A,B)); T.append(t)
            o=torch.cat(O);t=torch.cat(T); v=nll(o,t).item(); vs.append(v); far=t.norm(dim=1)>.15; say=o[:,:2].norm(dim=1)>.08
            cos=F.cosine_similarity(o[:,:2],t); id=t.norm(dim=1)<.04
            line+=f' | {name} {v:.3f} 말함 {say[far].float().mean():.2f} 맞는쪽 {(cos[far&say]>.5).float().mean():.2f} 반대 {(cos[far&say]<0).float().mean():.2f} 괜히 {say[id].float().mean():.2f}'
        v=sum(vs); print(ep,f'{np.mean(L):.3f}{line} {time.time()-t0:.0f}s',flush=True)
        if v<best: best=v; torch.save(net.state_dict(),sys.argv[2])
