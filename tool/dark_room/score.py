import numpy as np,sys,glob,os
from PIL import Image,ImageFilter
from multiprocessing import Pool
M1=np.array([[.4122214708,.5363325363,.0514459929],[.2119034982,.6806995451,.1073969566],[.0883024619,.2817188376,.6299787005]])
M2=np.array([[.2104542553,.7936177850,-.0040720468],[1.9779984951,-2.4285922050,.4505937099],[.0259040371,.7827717662,-.8086757660]])
def lab(im):
    x=np.asarray(im,float)/255; l=np.where(x<=.04045,x/12.92,((x+.055)/1.055)**2.4)
    return np.cbrt(l@M1.T)@M2.T
def load(p):
    im=Image.open(p).convert('RGB'); return im, lab(im.filter(ImageFilter.GaussianBlur(4)).resize((270,360),Image.BOX))
def grad(l): return np.hypot(l[1:,1:]-l[:-1,1:],l[1:,1:]-l[1:,:-1])
def sharp(im):
    y=np.asarray(im.convert('L'),float); b=np.asarray(im.convert('L').filter(ImageFilter.GaussianBlur(3)),float)
    return y-b, y.std()
def one(a):
    src,p=a; i0,l0=load(src); i1,l1=load(p)
    # 얼룩: 이웃한 두 자리의 색이 원본보다 얼마나 더 벌어졌나 (칸 4)
    d=l1[...,1:]-l0[...,1:]
    r=4; w=np.lib.stride_tricks.sliding_window_view(d,(9,9),(0,1))[::3,::3]
    m=w.mean((-1,-2)); blot=np.percentile(np.sqrt(((w-m[...,None,None])**2).mean((-1,-2)).sum(-1)),99.5)
    # 또렷함: 원본 결(가는 무늬)이 얼마나 남았나 = 원본 결에 대한 회귀 기울기 / 대비 배율
    h0,c0=sharp(i0); h1,c1=sharp(i1); keep=(h0*h1).sum()/(h0*h0).sum()/(c1/c0)
    # 자글거림: 원본에 없던 가는 무늬
    r=h1-h0*(h0*h1).sum()/(h0*h0).sum(); 
    return os.path.basename(p)[:-4],round(blot*1000,1),round(keep,2),round(r.std(),1),round((l1[...,0].mean()-l0[...,0].mean()),2)
if __name__=='__main__':
    pat=sys.argv[1]; fs=sorted(glob.glob(pat))
    with Pool(4) as p: R=p.map(one,[(os.path.basename(f).split('__')[0]+'.png',f) for f in fs])
    key=int(sys.argv[2]) if len(sys.argv)>2 else 1
    for r in sorted(R,key=lambda r:-r[key])[:int(sys.argv[3]) if len(sys.argv)>3 else 99]: print('%-44s 얼룩 %5s 또렷 %5s 자글 %5s 밝기 %5s'%r)
    B=np.array([r[1:] for r in R]); print('가운데값',np.median(B,0))
