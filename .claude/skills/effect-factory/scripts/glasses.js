// 3D 안경 공장: 값만 바꿔 끝없이. 단위 = 눈 사이 길이, 원점 = 두 눈 가운데, y 위로, z 카메라 쪽.
import * as T from 'three';
import {mergeGeometries} from 'three/addons/utils/BufferGeometryUtils.js';
const V=(x,y,z=0)=>new T.Vector3(x,y,z);
const BROW=[[-1.3111, 0.2657], [-1.2972, 0.2821], [-1.182, 0.2961], [-1.0668, 0.3092], [-0.9516, 0.3188], [-0.8364, 0.3271], [-0.7212, 0.3304], [-0.606, 0.3285], [-0.4908, 0.3208], [-0.3894, 0.3077], [-0.3065, 0.2874], [-0.2373, 0.2594], [-0.182, 0.2242], [-0.1452, 0.186], [-0.1295, 0.1449], [-0.1267, 0.1063], [-0.1341, 0.0652], [-0.1498, 0.029], [-0.1682, 0.0068], [-0.1811, 0.0097], [-0.1972, 0.0411], [-0.2189, 0.087], [-0.2512, 0.1353], [-0.3065, 0.1787], [-0.3756, 0.2111], [-0.4677, 0.2406], [-0.5599, 0.256], [-0.6521, 0.2643], [-0.7442, 0.2647], [-0.8364, 0.258], [-0.9055, 0.2464], [-0.9793, 0.2242], [-1.03, 0.1966], [-1.0668, 0.1594], [-1.0899, 0.1111], [-1.1037, 0.058], [-1.1111, 0.0048], [-1.1175, -0.0367], [-1.1406, -0.0435], [-1.182, -0.0338], [-1.2005, -0.0145], [-1.2143, 0.029], [-1.2327, 0.0676], [-1.2604, 0.0957], [-1.2926, 0.1159], [-1.3083, 0.1498], [-1.3129, 0.2077]];
const RIM=[[-1.1175, -0.0483], [-1.1106, -0.1208], [-1.0945, -0.1932], [-1.0645, -0.2802], [-1.0138, -0.372], [-0.9493, -0.4541], [-0.8756, -0.5193], [-0.7903, -0.57], [-0.6982, -0.6014], [-0.606, -0.6111], [-0.523, -0.6063], [-0.4401, -0.5845], [-0.3571, -0.5435], [-0.2834, -0.4855], [-0.2281, -0.4203], [-0.1935, -0.3527], [-0.1728, -0.2802], [-0.1636, -0.1932], [-0.1645, -0.0966], [-0.1728, -0.0048], [-0.1811, 0.0242], [-0.1972, 0.0531], [-0.2189, 0.1014], [-0.2512, 0.1498], [-0.3065, 0.1932], [-0.3756, 0.2271], [-0.4677, 0.256], [-0.5599, 0.2705], [-0.6521, 0.2778], [-0.7442, 0.2783], [-0.8364, 0.2725], [-0.9055, 0.2609], [-0.9793, 0.2386], [-1.0392, 0.2101], [-1.0806, 0.1691], [-1.1037, 0.1159], [-1.1152, 0.058], [-1.1189, 0.0]];
const RIMLOW=[[-1.1175, -0.0483], [-1.1106, -0.1208], [-1.0945, -0.1932], [-1.0645, -0.2802], [-1.0138, -0.372], [-0.9493, -0.4541], [-0.8756, -0.5193], [-0.7903, -0.57], [-0.6982, -0.6014], [-0.606, -0.6111], [-0.523, -0.6063], [-0.4401, -0.5845], [-0.3571, -0.5435], [-0.2834, -0.4855], [-0.2281, -0.4203], [-0.1935, -0.3527], [-0.1728, -0.2802], [-0.1636, -0.1932], [-0.1645, -0.0966], [-0.1728, -0.0048]];
export function lensPts(o){if(o.shape==='heart'){const P=[];for(let i=0;i<44;i++){const a=i/44*2*Math.PI,x=16*Math.sin(a)**3,y=13*Math.cos(a)-5*Math.cos(2*a)-2*Math.cos(3*a)-Math.cos(4*a);P.push([x/33*o.w-o.gap/2,(y+2.5)/29*o.h])}return P}const P=[];for(let i=0;i<40;i++){const a=i/40*2*Math.PI,c=Math.cos(a),s=Math.sin(a);const x=Math.sign(c)*Math.abs(c)**(2/o.sq),y=Math.sign(s)*Math.abs(s)**(2/o.sq);P.push([x*o.w/2-o.gap/2,y*o.h/2+(o.lift||0)*(Math.max(0,-x*.62+.38))**2.2*(y*.42+.58)-(o.drop||0)*Math.max(0,-y)*(.5-x*.3)])}return P}
const wrap=(x)=>-.05*x*x;                       // 얼굴을 감싸는 휨
function bend(g){const p=g.attributes.position,n=g.attributes.normal;for(let i=0;i<p.count;i++){const x=p.getX(i);p.setZ(i,p.getZ(i)+wrap(x));const nz=n.getZ(i),v=V(n.getX(i)+.1*x*nz,n.getY(i),nz).normalize();n.setXYZ(i,v.x,v.y,v.z)}p.needsUpdate=true;n.needsUpdate=true;return g}
const curve=(P,close)=>new T.CatmullRomCurve3(P.map(p=>V(...p)),close,'centripetal');
const shapeOf=P=>{const s=new T.Shape(curve(P,true).getPoints(160).map(p=>new T.Vector2(p.x,p.y)));return s};
export function build(o){
  o={...(o.kind==='browline'?{rim:.0135}:{}),kind:'full',w:.9,h:.84,sq:2.1,gap:1.27,rim:(o.kind==='browline'?.0135:.016),metal:'#d8a85c',body:'#15100d',tint:'#ffffff',tintA:.07,depth:.05,...o};
  const g=new T.Group(),front=new T.Group(),arms=new T.Group();g.add(front,arms);
  const metal=new T.MeshPhysicalMaterial({color:o.metal,metalness:1,roughness:o.rough??.2,envMapIntensity:1.25});
  const body=new T.MeshPhysicalMaterial({color:o.body,metalness:0,roughness:.42,clearcoat:.55,clearcoatRoughness:.18,transparent:!!o.bodyA,opacity:o.bodyA??1,envMapIntensity:o.bodyEnv??.42});
  const glass=new T.MeshPhysicalMaterial({color:o.tint,roughness:.02,metalness:0,transparent:true,opacity:o.tintA,envMapIntensity:1.6,clearcoat:1,depthWrite:false,side:T.DoubleSide});
  if(o.tint2){const col=(geo)=>{const p=geo.attributes.position,c=[],a=new T.Color(o.tint),b=new T.Color(o.tint2);geo.computeBoundingBox();const {min,max}=geo.boundingBox;for(let i=0;i<p.count;i++){const m=a.clone().lerp(b,1-(p.getY(i)-min.y)/(max.y-min.y));c.push(m.r,m.g,m.b)}geo.setAttribute('color',new T.Float32BufferAttribute(c,3))};glass._col=col;glass.vertexColors=true;glass.color.set('#fff')}
  const acetate=o.kind==='acetate', brow=o.kind==='browline';
  for(const s of [1,-1]){
    const side=new T.Group();side.scale.x=s;front.add(side);
    const P=brow?RIM:lensPts(o), c=curve(P,true);
    // 알
    const lg=bend(new T.ShapeGeometry(shapeOf(P),48));lg.translate(0,0,.004);if(glass._col)glass._col(lg);
    side.add(new T.Mesh(lg,glass));
    // 테
    if(acetate){
      const cx=P.reduce((a,p)=>a+p[0],0)/P.length, cy=P.reduce((a,p)=>a+p[1],0)/P.length, k=o.thick??.05;
      const Q=P.map(([x,y])=>{const d=Math.hypot(x-cx,y-cy);const t=k*(1+(y>cy?(o.browUp??.35):0));return [x+(x-cx)/d*t,y+(y-cy)/d*t]});
      const sh=shapeOf(Q);sh.holes.push(new T.Path(curve(P,true).getPoints(160).map(p=>new T.Vector2(p.x,p.y))));
      side.add(new T.Mesh(bend(new T.ExtrudeGeometry(sh,{depth:o.depth,bevelEnabled:true,bevelSize:.012,bevelThickness:.014,bevelSegments:5,curveSegments:96}).translate(0,0,-o.depth/2)),body));
    } else if(!o.rimless){
      side.add(new T.Mesh(bend(new T.TubeGeometry(brow?curve(RIMLOW,false):c,220,o.rim,14,!brow)),metal));
    }
    if(brow){
      side.add(new T.Mesh(bend(new T.ExtrudeGeometry(shapeOf(BROW),{depth:.05,bevelEnabled:true,bevelSize:.006,bevelThickness:.012,bevelSegments:6,curveSegments:120}).translate(0,0,-.02)),body));
      {const r=new T.Mesh(new T.CapsuleGeometry(.0125,.05,6,14).rotateZ(Math.PI/2).scale(1,1,.6),metal);r.position.set(-1.262,.215,.045+wrap(-1.262));side.add(r)}
    }
    if(o.pearl){const n=o.pearl,mt=new T.MeshPhysicalMaterial({color:o.pearlCol||'#fff6ee',roughness:.18,metalness:o.pearlMetal??0,clearcoat:1,sheen:1,envMapIntensity:1.3});for(let i=0;i<n;i++){const p=c.getPoint((.03+i/n*.44+.0)%1);const m=new T.Mesh(o.gem?new T.OctahedronGeometry(.034,0):new T.SphereGeometry(.028,20,14),mt);m.position.set(p.x,p.y,wrap(p.x)+.03);side.add(m)}}
    // 코받침
    const pad=new T.Mesh(new T.SphereGeometry(.05,20,14).scale(.42,1,.5),new T.MeshPhysicalMaterial({color:'#fff',transparent:true,opacity:.35,roughness:.1,clearcoat:1}));pad.position.set(-.215,-.1,-.12);pad.rotation.z=-.3;pad.rotation.y=-.7;
    if(!acetate&&!brow){side.add(pad);side.add(new T.Mesh(new T.TubeGeometry(curve([[-.262,.0,0],[-.235,-.005,-.05],[-.2,-.05,-.075],[-.212,-.09,-.11]]),24,.0085,8),metal))}
    // 다리: 경첩 → 귀 뒤로 휘어 내려감
    const minx=Math.min(...P.map(p=>p[0])), hx=brow?-1.285:minx-(acetate?.07:.0), hy=brow?.2:(o.armY??o.h*.2);
    const z0=wrap(hx), A=curve([[hx,hy,z0],[hx-.03,hy,z0-.1],[Math.min(hx+.05,-1.22),hy,z0-.5],[-1.25,hy-.03,z0-1.1],[-1.23,hy-.13,z0-1.45],[-1.2,hy-.42,z0-1.75]]);
    const as=new T.Group();as.scale.x=s;arms.add(as);
    const metalArm=!acetate&&!brow, ah=metalArm?.02:(o.armH??.055), aw=metalArm?.016:.024;
    const fr=[],n=60;const pos=[],idx=[];const up=V(0,1,0);
    for(let i=0;i<=n;i++){const p=A.getPoint(i/n),t=A.getTangent(i/n),b=new T.Vector3().crossVectors(t,up).normalize(),u=new T.Vector3().crossVectors(b,t).normalize();const taper=i<12?1.35-.35*i/12:1;for(let k=0;k<16;k++){const a=k/16*2*Math.PI,ca=Math.cos(a),sa=Math.sin(a),e=metalArm?1:.45;const q=p.clone().addScaledVector(b,Math.sign(ca)*Math.abs(ca)**e*aw).addScaledVector(u,Math.sign(sa)*Math.abs(sa)**e*ah*taper);pos.push(q.x,q.y,q.z)}}
    for(let i=0;i<n;i++)for(let k=0;k<16;k++){const a=i*16+k,b=i*16+(k+1)%16;idx.push(a,a+16,b,b,a+16,b+16)}
    const ag=new T.BufferGeometry();ag.setAttribute('position',new T.Float32BufferAttribute(pos,3));ag.setIndex(idx);ag.computeVertexNormals();
    const am=(metalArm?metal:body).clone();am.side=T.DoubleSide;as.add(new T.Mesh(ag,am));
    if(!brow){const hg=new T.Mesh(new T.BoxGeometry(.05,.05,.05),metalArm?metal:body);hg.position.set(hx+.01,hy,z0-.01);if(metalArm)side.add(hg)}
  }
  if(o.kind==='shield'){front.clear();const w=o.w,h=o.h,P=[[-w,.12*h],[-w*.96,.42*h],[-w*.6,.5*h],[0,.46*h],[w*.6,.5*h],[w*.96,.42*h],[w,.12*h],[w*.86,-.34*h],[w*.52,-.5*h],[w*.2,-.36*h],[0,-.02*h],[-w*.2,-.36*h],[-w*.52,-.5*h],[-w*.86,-.34*h]];
    const e=new T.ExtrudeGeometry(shapeOf(P),{depth:.012,bevelEnabled:true,bevelSize:.006,bevelThickness:.006,bevelSegments:3,curveSegments:120});const q=e.attributes.position;for(let i=0;i<q.count;i++){const x=q.getX(i);q.setZ(i,q.getZ(i)-.2*x*x)}e.computeVertexNormals();if(glass._col)glass._col(e);front.add(new T.Mesh(e,glass));
    const tb=new T.TubeGeometry(curve([[-w*1.0,.3*h],[-w*.6,.5*h],[0,.46*h],[w*.6,.5*h],[w*1.0,.3*h]]),120,.016,10);const r=tb.attributes.position;for(let i=0;i<r.count;i++){const x=r.getX(i);r.setZ(i,r.getZ(i)-.2*x*x+.01)}front.add(new T.Mesh(tb,metal));g.userData={front,arms};return g}
  // 다리(가운데)
  const inn=brow?-.2:Math.max(...lensPts(o).map(p=>p[0])), by=brow?.165:(o.bridgeY??o.h*.12);
  if(brow){ // 가운데 고리: 둥근 금 막대(위아래 홈 두 줄) + 양 끝 물림쇠
    const Y=o.brY??.158,add=(g,x,y,z,m=metal)=>{const q=new T.Mesh(g,m);q.position.set(x,y,z);front.add(q);return q};
    const rod=(r,w,sz=.7)=>new T.CylinderGeometry(r,r,w,32).rotateZ(Math.PI/2).scale(1,1,sz);
    // 가운데 통: 가로로 나란한 금 막대 세 줄 (사이가 홈), 양 끝 마개, 위로 지나는 얇은 금선, 양옆 까만 물림쇠
    for(const [dy,r] of [[.0235,.0125],[0,.0135],[-.0235,.0125]])add(rod(r,.2,.8),0,Y+dy,.022);
    const dark=body;
    for(const s of [1,-1]){
      const cap=new T.Shape();const R=.0365;cap.moveTo(-.011,-R);cap.lineTo(.011,-R);cap.lineTo(.011,R);cap.lineTo(-.011,R);cap.closePath();
      add(new T.ExtrudeGeometry(cap,{depth:.026,bevelEnabled:true,bevelSize:.004,bevelThickness:.005,bevelSegments:3}),s*.1,Y,.004);
      add(new T.BoxGeometry(.03,.062,.03),s*.128,Y-.003,.004,dark);
      const k=new T.Mesh(new T.TorusGeometry(.021,.0085,12,28),metal);k.position.set(-s*.2,-.138,-.014);k.rotation.y=s*.4;front.add(k);
      front.add(new T.Mesh(new T.TubeGeometry(curve([[-s*.167,-.105,0],[-s*.18,-.112,-.02],[-s*.2,-.12,-.02]]),16,.008,8),metal));}
    add(rod(.0065,.32,1),0,Y+.035,.012);
  } else if(acetate){
    const y=by,b=new T.Shape();const e=-inn-.03;b.moveTo(-e,y+.05);b.quadraticCurveTo(0,y+.10,e,y+.05);b.lineTo(e,y-.07);b.quadraticCurveTo(0,y+.02,-e,y-.07);b.closePath();
    front.add(new T.Mesh(new T.ExtrudeGeometry(b,{depth:o.depth,bevelEnabled:true,bevelSize:.012,bevelThickness:.014,bevelSegments:5}).translate(0,0,-o.depth/2),body));
  } else {
    const e=-inn;front.add(new T.Mesh(new T.TubeGeometry(curve([[-e,by-.02,wrap(e)],[-e*.5,by+.05,.02],[e*.5,by+.05,.02],[e,by-.02,wrap(e)]]),40,o.rim*1.1,12),metal));
    if(o.double)front.add(new T.Mesh(new T.TubeGeometry(curve([[-e-.2,by+o.h*.325,wrap(e)+.01],[0,by+o.h*.37,.01],[e+.2,by+o.h*.325,wrap(e)+.01]]),40,o.rim,12),metal));
  }
  g.userData={front,arms};return g;
}
