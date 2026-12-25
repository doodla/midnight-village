const {chromium}=require('playwright'),fs=require('fs'),path=require('path');(async()=>{
const root=path.resolve(__dirname,'card/frontend',fs.readFileSync(__dirname+'/card_build.txt','utf8').trim());
const mt={'.html':'text/html','.js':'text/javascript','.mjs':'text/javascript','.wasm':'application/wasm','.json':'application/json'};
const srv=require('http').createServer((q,r)=>{let f=root+decodeURIComponent(q.url.split('?')[0]);if(f.endsWith('/rope.png'))f=__dirname+'/bold/i/rope.png';if(f.endsWith('/'))f+='index.html';fs.readFile(f,(e,d)=>{if(e){r.writeHead(404);return r.end()}r.writeHead(200,{'content-type':mt[path.extname(f)]||'application/octet-stream','cross-origin-opener-policy':'same-origin','cross-origin-embedder-policy':'require-corp'});r.end(d)})}).listen(0);
const [w,h]=(process.argv[2]||'411x915').split('x').map(Number);
const b=await chromium.launch(),p=await(await b.newContext({viewport:{width:w,height:h},deviceScaleFactor:2,isMobile:true,hasTouch:true})).newPage();
p.on('console',m=>console.log('LOG',m.text().slice(0,300)));p.on('pageerror',e=>console.log('ERR',e.message.slice(0,400)));
await p.goto('http://127.0.0.1:'+srv.address().port+'/');await p.waitForTimeout(6000);
fs.rmSync(__dirname+'/cl',{recursive:true,force:true});fs.mkdirSync(__dirname+'/cl');let i=0;const shot=n=>p.screenshot({path:`${__dirname}/cl/${String(i++).padStart(2,'0')}_${n}.png`});
const t=await p.context().newCDPSession(p),T=(type,x,y)=>t.send('Input.dispatchTouchEvent',{type,touchPoints:type=='touchEnd'?[]:[{x,y}]});
const x=w/2,y=h*.72;await shot('lies');
await T('touchStart',x,y);await p.waitForTimeout(230);await shot('up');await p.waitForTimeout(900);await shot('held');await T('touchEnd');await p.waitForTimeout(150);await shot('let_go');await p.waitForTimeout(1200);await shot('back');
for(const[n,s]of[['low',-1],['top',1]]){await T('touchStart',x,y);for(let k=1;k<=14;k++){await T('touchMove',x,y+s*k*6);await p.waitForTimeout(16);if(k==7)await shot(n+'_half')}await p.waitForTimeout(700);await shot(n);await T('touchEnd');await p.waitForTimeout(1200)}
await T('touchStart',x,y);await p.waitForTimeout(60);await T('touchEnd');await p.waitForTimeout(1500);await shot('tapped');await p.waitForTimeout(3000);await shot('closed');
await b.close();srv.close()})()
