# 필터·효과를 '진짜 폰 화면' 같은 그림으로 보기 (ADR 0021 보탬). 우리 가상 인물 사진만 쓴다.
#   1) python3 tool/dark_room/frames.py <폴더>   → room.png · dark.png · day.png
#   2) cd apps/mobile && REAL=<폴더> OUT=<폴더>/o WHAT=cameras|filters flutter test test_shots/dark_room_test.dart
#   3) cd <폴더> && python3 <저장소>/tool/dark_room/score.py 'o/*.png' 1     (1 얼룩 · 2 또렷함 · 3 자글거림 차례)
# 어두운 방에서 폰이 찍은 것처럼: 어둡게 + 노란 전등 + 잡음 + 폰의 잡음 지우기 + 색은 반 크기 + 살짝 흔들림
import os,sys
import numpy as np
from PIL import Image, ImageFilter
rng=np.random.default_rng(7)
R=os.path.join(os.path.dirname(os.path.abspath(__file__)),'../../apps/mobile/assets/ai_covers/')
def lin(x): return np.where(x<=.04045,x/12.92,((x+.055)/1.055)**2.4)
def srgb(x):
    x=np.clip(x,0,1); return np.where(x<=.0031308,x*12.92,1.055*x**(1/2.4)-.055)
def crop34(im):
    w,h=im.size; t=3/4
    if w/h>t: nw=int(h*t); im=im.crop(((w-nw)//2,0,(w+nw)//2,h))
    else: nh=int(w/t); im=im.crop((0,(h-nh)//2,w,(h+nh)//2))
    return im.resize((1080,1440),Image.LANCZOS)
def sim(im,ev,light,noise,move):
    a=lin(np.asarray(im,float)/255)*ev*np.array(light)
    if move:
        k=np.zeros_like(a)
        for i in range(move): k+=np.roll(a,(i//2,i),(0,1))
        a=k/move
    a+=rng.normal(size=a.shape)*np.sqrt(np.clip(a,0,None)*noise+noise*noise*.6)
    v=srgb(a)
    y=v@[.299,.587,.114]; cb=v[...,2]-y; cr=v[...,0]-y
    def med(p,s,r):
        q=Image.fromarray(np.clip((p*.5+.5)*255,0,255).astype('uint8'))
        if s>1: q=q.resize((1080//s,1440//s),Image.BOX)
        q=q.filter(ImageFilter.MedianFilter(r)).filter(ImageFilter.GaussianBlur(1))
        return (np.asarray(q.resize((1080,1440),Image.BILINEAR),float)/255-.5)*2
    cb=med(cb,4,5); cr=med(cr,4,5)
    ys=np.asarray(Image.fromarray(np.clip(y*255,0,255).astype('uint8')).filter(ImageFilter.MedianFilter(3)),float)/255
    y=ys*.7+y*.3
    b=np.asarray(Image.fromarray(np.clip(y*255,0,255).astype('uint8')).filter(ImageFilter.GaussianBlur(1.6)),float)/255
    y=y+(y-b)*.8
    r_=y+cr; b_=y+cb; g=(y-.299*r_-.114*b_)/.587
    return Image.fromarray((np.clip(np.stack([r_,g,b_],-1),0,1)*255).astype('uint8'))
for n,src,ev,l,no,mv in [('room','cafe_snap',.28,(1.12,1,.72),.0016,3),('dark','vintage_cafe_selfie',.12,(1.2,1,.62),.0016,4),('day','glow_closeup',.8,(1,1,1),.0004,0)]:
    im=crop34(Image.open(R+src+'.webp').convert('RGB'))
    sim(im,ev,l,no,mv).save(os.path.join(sys.argv[1],n+'.png'))
