// WIP. Films test_screens/vote_end_moment_main.dart in Chrome with each frame's time:
// `node tool/vote_end_cast.cjs <build folder> <out folder> <cpu slowdown> <runs> ['?late=1500']`.
// Software drawing here: compare two builds with it, do not read it as a phone's times.
const {chromium}=require('playwright'),fs=require('fs');const [,,root,out,cpu,n,q]=process.argv;
const T={js:'text/javascript',mjs:'text/javascript',wasm:'application/wasm',html:'text/html',json:'application/json'};
const srv=require('http').createServer((r,a)=>{let f=root+decodeURIComponent(r.url.split('?')[0]);if(f.endsWith('/'))f+='index.html';fs.readFile(f,(e,d)=>{a.writeHead(e?404:200,{'content-type':T[f.split('.').pop()]||'application/octet-stream'});a.end(d)})});
(async()=>{await new Promise(d=>srv.listen(0,d));const url=`http://localhost:${srv.address().port}/${q||''}`;
const b=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});
for(let k=0;k<+n;k++){const c=await b.newContext({viewport:{width:411,height:838},deviceScaleFactor:1,isMobile:true,hasTouch:true});const p=await c.newPage();p.on('pageerror',e=>console.log('ERR',String(e).slice(0,200)));
 const s=await c.newCDPSession(p);await p.goto(url);await p.waitForFunction(()=>window.mvReady,null,{timeout:60000});await p.waitForTimeout(1500);
 await s.send('Emulation.setCPUThrottlingRate',{rate:+cpu});
 const f=[];s.on('Page.screencastFrame',e=>{f.push([e.metadata.timestamp*1000,e.data]);s.send('Page.screencastFrameAck',{sessionId:e.sessionId}).catch(()=>{})});
 await s.send('Page.startScreencast',{format:'jpeg',quality:70,everyNthFrame:1});await p.waitForTimeout(400);
 const r=await p.evaluate(()=>new Promise(d=>{const g=[];const t0=performance.now();let l=t0;const w=Date.now();const tick=()=>{const x=performance.now();g.push(Math.round(x-l));l=x;x-t0<5000?requestAnimationFrame(tick):d([w,g])};window.mvGo();requestAnimationFrame(tick)}));
 await s.send('Page.stopScreencast');const dir=`${out}/${k}`;fs.rmSync(dir,{recursive:true,force:true});fs.mkdirSync(dir,{recursive:true});
 for(const [t,d] of f){const m=Math.round(t-r[0]);if(m>=-60)fs.writeFileSync(`${dir}/${String(Math.max(m,0)).padStart(5,'0')}.jpg`,Buffer.from(d,'base64'))}
 const g=r[1];console.log(out.split('/').pop(),k,'frames',g.length,'worst',Math.max(...g),'>50:',g.filter(x=>x>50).length,'first',g.slice(0,12).join(','),'cast',f.length);await c.close()}
await b.close();srv.close()})().catch(e=>{console.error(e);process.exit(1)});
