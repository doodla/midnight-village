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
await p.goto(`http://localhost:${srv.address().port}/${process.env.HASH||(process.env.TEN?'':'#five')}`);
let n=0;const shot=async(l)=>p.screenshot({path:`${out}/${String(n++).padStart(2,'0')}-${l}.png`});
const until=(f)=>p.waitForFunction(f,null,{timeout:22000,polling:50});
const box=(id)=>p.evaluate(i=>{const t=trial.targets.find(t=>t.id==i);return t&&t.box.map(v=>v*trial.view.k)},id);
const tap=async id=>{const r=await box(id);await p.mouse.click(r[0]+r[2]/2,r[1]+r[3]/2)};
const hold=async(id,l)=>{const r=await box(id);await p.mouse.move(r[0]+r[2]/2,r[1]+r[3]/2);await p.mouse.down();await p.waitForTimeout(900);await shot(l);await p.mouse.up();await p.waitForTimeout(400)};
const strip=async(l,k,ms)=>{for(let i=0;i<k;i++){await shot(l+i);await p.waitForTimeout(ms)}};
await until(()=>window.trial&&trial.ui&&!document.getElementById('wait'));await strip('arrive',2,300);
const nap=ms=>p.waitForTimeout(ms),has=id=>p.waitForFunction(i=>trial.targets.some(t=>t.id==i)&&!trial.moving,id,{timeout:20000,polling:50});
const slide=async(from,to,l)=>{const r=await box(from),q=await box(to),x=r[0]+r[2]/2,y=r[1]+r[3]/2,X=q[0]+q[2]/2,Y=q[1]+q[3]/2;await p.mouse.move(x,y);await p.mouse.down();for(let i=1;i<=5;i++){await p.mouse.move(x+(X-x)*i/5,y+(Y-y)*i/5);await nap(40);if(i==3)await shot(l)}await p.mouse.up();await nap(500)};
await has('main');await nap(300);
if(process.env.TEN){await tap('n10');await nap(300);await has('main');await nap(300)}
await shot('table');await tap('main');await strip('deal',process.env.STRIP?6:3,120);
await has('card');await nap(400);await hold('card','held');await tap('main');await strip('down',2,150);
await has('p1');await nap(500);await shot('night');await slide('p0',process.env.PICK||'p2','drag');if(process.env.PICK2){await tap(process.env.PICK2);await nap(400)}await shot('picked');await tap('main');
await p.waitForFunction(()=>trial.targets.some(t=>t.id.startsWith('look')));await nap(400);
for(const id of await p.evaluate(()=>trial.targets.filter(t=>t.id.startsWith('look')).map(t=>t.id)))await hold(id,'look');await tap('main');await strip('dawn',process.env.STRIP?7:4,200);
await has('night');await nap(900);await shot('talk');await hold('night','mynight');await tap('main');
await has(await p.evaluate(()=>'p1'));await nap(400);await shot('vote');const last=await p.evaluate(()=>trial.targets.at(-1).id);await slide(last,process.env.VOTE||'p2','rope');await shot('voted');await tap('main');await nap(900);await shot('given');
await has('main');await nap(400);await shot('board');await tap('main');await until(()=>!document.getElementById('end').hidden);await nap(600);await shot('end');
if(process.env.BENCH){await p.click('#test');await p.waitForFunction(()=>!document.getElementById('end').hidden,null,{timeout:80000});await nap(500);await shot('bench');console.log(await p.innerText('#fine'))}
console.log(await p.evaluate(()=>trial.details()+'\nrunning at rest: '+trial.running));await b.close();srv.close()})().catch(e=>{console.log('FAIL',e.message);process.exit(1)});
