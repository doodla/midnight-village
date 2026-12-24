// node film.js outdir width height [cpu] [reduced]
const {chromium}=require('playwright'),http=require('http'),fs=require('fs'),path=require('path');
const [,,out,W=411,H=800,cpu=1,red='']=process.argv;const root='/home/user/midnight-village/docs/design/one-world/site';
const mt={html:'text/html',js:'text/javascript',webp:'image/webp',ttf:'font/ttf'};
(async()=>{fs.mkdirSync(out,{recursive:true});
const srv=http.createServer((q,r)=>{const f=path.join(root,q.url.split('?')[0].replace(/\/$/,'/village.html'));fs.readFile(f,(e,b)=>{if(e){r.writeHead(404);r.end();return}r.writeHead(200,{'content-type':mt[f.split('.').pop()]});r.end(b)})}).listen(0);
const b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']});
const c=await b.newContext({viewport:{width:+W,height:+H},deviceScaleFactor:+(process.env.DPR||1.5),hasTouch:true,reducedMotion:red?'reduce':'no-preference'});
const p=await c.newPage();p.on('console',m=>m.type()=='error'&&console.log('CONSOLE',m.text()));p.on('pageerror',e=>console.log('ERR',e.stack));
if(+cpu>1){const s=await c.newCDPSession(p);await s.send('Emulation.setCPUThrottlingRate',{rate:+cpu})}
await p.goto(`http://localhost:${srv.address().port}/${process.env.HASH||''}`);
let n=0;const shot=async(l)=>p.screenshot({path:`${out}/${String(n++).padStart(2,'0')}-${l}.png`});
const until=(f)=>p.waitForFunction(f,null,{timeout:15000,polling:50});
const box=(id)=>p.evaluate(i=>{const t=trial.targets.find(t=>t.id==i);return t&&t.box.map(v=>v*trial.view.k)},id);
const tap=async id=>{const r=await box(id);await p.mouse.click(r[0]+r[2]/2,r[1]+r[3]/2)};
const hold=async(id,l)=>{const r=await box(id);await p.mouse.move(r[0]+r[2]/2,r[1]+r[3]/2);await p.mouse.down();await p.waitForTimeout(900);await shot(l);await p.mouse.up();await p.waitForTimeout(400)};
const strip=async(l,k,ms)=>{for(let i=0;i<k;i++){await shot(l+i);await p.waitForTimeout(ms)}};
await until(()=>window.trial&&trial.ui&&!document.getElementById('wait'));await strip('arrive',2,300);
await until(()=>trial.targets.length&&trial.ui.a==1);await shot('table');await tap('main');await strip('deal',process.env.STRIP?6:3,120);
await until(()=>trial.targets.some(t=>t.id=='card')&&!trial.moving);await p.waitForTimeout(400);await shot('card');await hold('card','held');await shot('ready');await tap('main');await strip('down',2,150);
await until(()=>trial.targets.some(t=>t.id=='p1'));await p.waitForTimeout(500);await shot('night');
{const r=await box('p0'),q=await box('p2');await p.mouse.move(r[0]+r[2]/2,r[1]+r[3]/2);await p.mouse.down();for(let i=0;i<6;i++){await p.mouse.move(r[0]+r[2]/2+i*30,r[1]+r[3]/2+i*8);await p.waitForTimeout(40)}await shot('drag');await p.mouse.up()}
await p.waitForTimeout(300);await tap(process.env.PICK||'p1');if(process.env.PICK2)await p.waitForTimeout(200),await tap(process.env.PICK2||'p6');await p.waitForTimeout(700);await shot('picked');await tap('main');
await until(()=>trial.targets.some(t=>t.id.startsWith('look')));await p.waitForTimeout(400);
for(const id of await p.evaluate(()=>trial.targets.filter(t=>t.id.startsWith('look')).map(t=>t.id)))await hold(id,'look');await tap('main');await strip('dawn',process.env.STRIP?7:4,200);
await until(()=>trial.targets.some(t=>t.id=='night'));await p.waitForTimeout(900);await shot('talk');await hold('night','mynight');await tap('main');
await until(()=>!document.getElementById('end').hidden);await p.waitForTimeout(700);await shot('end');
console.log(await p.evaluate(()=>trial.details()+'\nrunning at rest: '+trial.running));await b.close();srv.close()})().catch(e=>{console.log('FAIL',e.message);process.exit(1)});
