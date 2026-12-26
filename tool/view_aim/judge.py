# 안 배운 사진으로 재기: 잘 찍은 사진에 괜히 말하나, 치우친 화면에서 맞는 쪽을 말하나
import os,sys,json,random,numpy as np
from PIL import Image,ImageDraw
from ai_edge_litert.interpreter import Interpreter
from aim import px
it=Interpreter(sys.argv[1],num_threads=3); it.allocate_tensors(); I=it.get_input_details()[0]['index']; O=it.get_output_details()[0]['index']
def ask(im,b): it.set_tensor(I,px(im,b)[None]); it.invoke(); return it.get_tensor(O)[0].copy()
if __name__=='__main__':
    val=[f'img/{i:05d}.jpg' for i in range(0,len(json.load(open('list.json'))),12)]; r=random.Random(5); G=[];F=[];T=[]
    for p in val:
        if not os.path.exists(p): continue
        im=Image.open(p).convert('RGB'); w,h=im.size; G.append(ask(im,(0,0,w,h)))
        for _ in range(4):
            s=r.uniform(.6,.85); x=r.choice([0,.15,.5,.85,1]);y=r.choice([0,.15,.5,.85,1]); x*=1-s;y*=1-s
            F.append(ask(im,(w*x,h*y,w*(x+s),h*(y+s)))); T.append(((.5-x-s/2)/s,(.5-y-s/2)/s))
    G,F,T=map(np.array,(G,F,T)); n=np.hypot
    far=n(*T.T)>.12
    for worth in(.08,.1,.13):
        for un in(9,-.8,-1.2,-1.6):
            say=(n(*F[:,:2].T)>worth)&(F[:,2]<un); g=((n(*G[:,:2].T)>worth)&(G[:,2]<un)).mean(); k=say&far
            c=(F[:,:2]*T).sum(1)/n(*F[:,:2].T)/np.maximum(n(*T.T),1e-6)
            err=n(*(F[:,:2]-T).T)
            print(f'문턱{worth} 헷갈림<{un}: 좋은 사진에 말함 {g:.2f} 치우친 데 말함 {k.sum()/far.sum():.2f} 맞는쪽 {(c[k]>.5).mean():.2f} 반대 {(c[k]<0).mean():.2f} 더 가까워짐 {(err[k]<n(*T[k].T)).mean():.2f}')
