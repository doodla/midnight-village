// 03: the talk's minus held by a real finger. node len.cjs <web> <out> [look]
const fs=require('fs');let s=fs.readFileSync(__dirname+'/fall.cjs','utf8');
const cut=s.indexOf(" await p.addInitScript(init);await p.goto(u)");
s=s.slice(0,cut)+` await p.goto(u);await p.waitForTimeout(9000);
 const [nx,ny,sx,sy]=[206,543,206,675];const tap=async(x,y,w)=>{await p.touchscreen.tap(x,y);await p.waitForTimeout(w)};
 await tap(nx,ny,500);await p.keyboard.type('Ana');await p.waitForTimeout(300);await tap(sx,sy,5000);
 await p.screenshot({path:'len-1.png'});
 const A=JSON.parse(process.env.AT||'{}');
 if(A.edit){await tap(...A.edit,2500);const cd=await c.newCDPSession(p);const T=(type,x,y)=>cd.send('Input.dispatchTouchEvent',{type,touchPoints:type==='touchEnd'?[]:[{x,y}]});
  for(let k=0;k<(A.swipes||0);k++){await T('touchStart',206,620);for(let y=620;y>=130;y-=30){await T('touchMove',206,y);await p.waitForTimeout(16)}await p.waitForTimeout(200);await T('touchEnd');await p.waitForTimeout(900)}
  await p.screenshot({path:'len-2.png'});
  if(A.holds){const h0=Date.now()-t0;for(const [x,y,ms] of A.holds){await T('touchStart',x,y);await p.waitForTimeout(ms);await T('touchEnd');await p.waitForTimeout(1300)}await p.screenshot({path:'len-3.png'});console.log(JSON.stringify({h0,patched}))}}
 const v=await p.video().path();await b.close();srv.close();console.log(v)})();`;
s=s.replace("const asked=[];","const asked=[];const patched=[];Object.assign(lobby,J('lobby/created_with_defaults'));lobby.host=J('lobby/detail_waiting').host;")
 .replace("lobby.code=L.lobby_code;","")
 .replace("if(/lobbies\\//.test(x))return go(lobby);","if(/lobbies\\//.test(x)){if(q.method()==='PATCH'){const d=JSON.parse(q.postData());patched.push([Date.now()-t0,d]);Object.assign(lobby.lengths,d.settings||d);lobby.rev=(lobby.rev||0)+1;await new Promise(r=>setTimeout(r,150))}return go(lobby)}")
 .replace("'fallv'","'lenv'").replace("t.table.lobby_code=L.lobby_code","t.table.lobby_code=lobby.code");
fs.writeFileSync(__dirname+'/len-run.cjs',s);
