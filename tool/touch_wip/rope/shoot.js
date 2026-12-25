const {chromium}=require('playwright'),fs=require('fs'),{execFileSync}=require('child_process');
(async()=>{const[mode,out,opt='{}',slow='4']=process.argv.slice(2);const O=JSON.parse(opt);if(O.scene!=null)O.scene=JSON.parse(fs.readFileSync(__dirname+'/scenes.json'))[O.scene];const b=await chromium.launch();const p=await b.newPage({viewport:O.scene?{width:O.scene.W,height:O.scene.H}:{width:411,height:915},deviceScaleFactor:2});
p.on('pageerror',e=>console.log('ERR',e.message));await p.goto('file://'+__dirname+'/rope.html');const len=await p.evaluate(o=>open_(o),O);
if(mode=='still'){fs.mkdirSync(out,{recursive:true});for(const t of process.argv.slice(6).map(Number)){await p.evaluate(t=>draw(t),t);await p.screenshot({path:`${out}/${String(t).padStart(5,'0')}.png`})}}
else{const d=out+'-f';fs.mkdirSync(d,{recursive:true});let i=0;const go=async dt=>{for(let t=0;t<len;t+=dt){await p.evaluate(t=>draw(t),t);await p.screenshot({path:`${d}/${String(i++).padStart(5,'0')}.jpg`,type:'jpeg',quality:90})}};
await go(1000/60);const n=i;if(slow!='0')await go(1000/60/+slow);execFileSync('ffmpeg',['-y','-loglevel','error','-framerate','60','-i',`${d}/%05d.jpg`,'-pix_fmt','yuv420p','-crf','22','-movflags','+faststart',out+'.mp4'])}
await b.close()})()
