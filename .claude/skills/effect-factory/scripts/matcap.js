// node matcap.js $FX_DIR 출력.png
const {chromium}=require('playwright'),fs=require('fs'),http=require('http'),path=require('path');
const FX=path.resolve(process.argv[2]),T={'.js':'text/javascript','.html':'text/html'};
http.createServer((q,r)=>{const u=q.url.split('?')[0],f=u.startsWith('/node_modules/')?path.join(FX,u):path.join(__dirname,u);fs.readFile(f,(e,b)=>{r.writeHead(e?404:200,{'content-type':T[path.extname(f)]||'application/octet-stream'});r.end(b)})}).listen(8972,async()=>{
const b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']}),p=await b.newPage();p.on('pageerror',e=>console.log('오류',e.message));
await p.goto('http://127.0.0.1:8972/matcap.html');await p.waitForFunction('window.ready');fs.writeFileSync(process.argv[3],Buffer.from((await p.evaluate(()=>bake())).split(',')[1],'base64'));await b.close();process.exit()});
