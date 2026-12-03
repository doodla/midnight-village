const {chromium}=require('playwright');const fs=require('fs');const {execSync}=require('child_process');
(async()=>{
  const [,, page, query, out, mode]=process.argv;
  const b=await chromium.launch();const p=await b.newPage({viewport:{width:780,height:1800}});
  await p.goto('file://'+__dirname+'/mock/'+page+'?'+query);await p.waitForTimeout(600);
  await p.evaluate(()=>document.fonts.ready);
  const n=await p.evaluate(()=>window.TOTAL_FRAMES);
  const dir=__dirname+'/frames/'+out;fs.rmSync(dir,{recursive:true,force:true});fs.mkdirSync(dir,{recursive:true});
  if(mode==='sheet'){const picks=process.argv.slice(6).map(Number);for(const i of picks){await p.evaluate(i=>window.setFrame(i),i);await p.screenshot({path:`${dir}/s${String(i).padStart(4,'0')}.jpg`,quality:70,type:'jpeg'})}}
  else{for(let i=0;i<n;i++){await p.evaluate(i=>window.setFrame(i),i);await p.screenshot({path:`${dir}/f${String(i).padStart(4,'0')}.jpg`,quality:92,type:'jpeg'})}
    fs.mkdirSync(__dirname+'/out',{recursive:true});
    execSync(`ffmpeg -y -loglevel error -framerate 30 -i ${dir}/f%04d.jpg -c:v libx264 -pix_fmt yuv420p -crf 20 -movflags +faststart ${__dirname}/out/${out}.mp4`)}
  console.log(out,n);await b.close()})();
