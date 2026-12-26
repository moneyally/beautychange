// 비치는 방: 위는 밝은 하늘빛, 아래는 따뜻한 어두움, 왼쪽 위 큰 창(살 있음)과 오른쪽 가는 조명
import * as T from 'three';
export function room(){const s=new T.Scene();const g=new T.SphereGeometry(50,48,32),p=g.attributes.position,c=[];const A=new T.Color('#e6edf8'),B=new T.Color('#a7a2a6'),C=new T.Color('#5d5350');
  for(let i=0;i<p.count;i++){const y=p.getY(i)/50,m=y>0?B.clone().lerp(A,Math.min(1,y*1.5)):B.clone().lerp(C,Math.min(1,-y*2));c.push(m.r,m.g,m.b)}g.setAttribute('color',new T.Float32BufferAttribute(c,3));s.add(new T.Mesh(g,new T.MeshBasicMaterial({vertexColors:true,side:T.BackSide})));
  const panel=(x,y,z,w,h,k)=>{const m=new T.Mesh(new T.PlaneGeometry(w,h),new T.MeshBasicMaterial({color:new T.Color(k,k,k*1.03),side:T.DoubleSide}));m.position.set(x,y,z);m.lookAt(0,0,0);s.add(m)};
  for(const [i,j] of [[0,0],[1,0],[0,1],[1,1]])panel(-20+i*8.6,9+j*10.4,36,7.8,9.6,7);panel(19,-4,38,2.4,20,4);panel(0,40,0,34,34,3);return s}
