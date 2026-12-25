const {chromium}=require('playwright'),fs=require('fs'),http=require('http'),path=require('path');
const FX=path.resolve(process.argv[2]);const HERE=__dirname;const T={'.js':'text/javascript','.html':'text/html','.png':'image/png'};
http.createServer((q,r)=>{const u=decodeURIComponent(q.url.split('?')[0]);const f=u.startsWith('/node_modules/')?path.join(FX,u):u.startsWith('/abs/')?u.slice(4):path.join(HERE,u);fs.readFile(f,(e,b)=>{r.writeHead(e?404:200,{'content-type':T[path.extname(f)]||'application/octet-stream'});r.end(b)})}).listen(8971,async()=>{
const J=JSON.parse(fs.readFileSync(process.argv[3]));const b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});const p=await b.newPage();p.on('pageerror',e=>console.log('오류',e.message));
await p.goto('http://127.0.0.1:8971/page.html');await p.waitForFunction('window.ready');await p.evaluate(([w,h])=>init(w,h),[J.W,J.H]);
for(const j of J.jobs){const t=Date.now();const u=await p.evaluate(d=>shot(d),{...j,bg:'/abs'+j.bg,hair:j.hair&&'/abs'+j.hair});fs.writeFileSync(j.out,Buffer.from(u.split(',')[1],'base64'));if(!process.env.Q)console.log(j.out,Date.now()-t+'ms')}
await b.close();process.exit()});
