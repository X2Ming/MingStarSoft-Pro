// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Pass the synthetic job emitted by manual.cjs or a standalone --pair fixture.
// Run the resulting .psjs in PS and use --compare on its folder for a readback.
'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const assert=require('node:assert/strict'),{Session}=require('../dist/worker.cjs');
const src=path.resolve(process.argv[2]),meta=JSON.parse(fs.readFileSync(path.join(src,'source.json')));
const {w,h}=meta;
if(process.argv.includes('--compare')){
 const result=JSON.parse(fs.readFileSync(path.join(src,'native.json')));
 assert.ok(result.ok,result.reason);
 const fd=fs.openSync(path.join(src,'composite.u16'),'r');
 let max=0,sum=0,aboveOne=0,peak=null;
 try{
  for(let y=0;y<h;y+=256){
   const ps=fs.readFileSync(path.join(src,'ps-'+y+'.u16')),ref=Buffer.alloc(w*Math.min(256,h-y)*6);
   assert.equal(ps.length,ref.length);
   assert.equal(fs.readSync(fd,ref,0,ref.length,y*w*6),ref.length);
   for(let i=0;i<ps.length;i+=2){
    const a=ref.readUInt16LE(i),b=ps.readUInt16LE(i),delta=Math.abs(a-b);
    sum+=delta;
    if(delta>257)aboveOne++;
    if(delta>max){max=delta;peak={x:Math.floor(i/6)%w,y:y+Math.floor(i/(6*w)),channel:(i/2)%3,desktop:a,ps:b}}
   }
  }
 }finally{fs.closeSync(fd)}
 console.log(JSON.stringify({channels:w*h*3,mean:sum/(w*h*3),max,aboveOne,peak}));
 assert.equal(aboveOne,0);
 process.exit(0);
}
assert.ok(!meta.docId&&meta.depth===16&&(process.argv.includes('--pair')?meta.mode==='pair':w===700&&h===500&&meta.mode==='stars'));
const dir=fs.mkdtempSync(path.join(path.dirname(src),'curves-')).replace(/\\/g,'/');
const dist=f=>fs.readFileSync(path.join(__dirname,'../dist',f),'utf8');
const id=crypto.randomUUID();
async function generate(){
 for(const name of fs.readdirSync(src))if(/^(source\.json|(in|bg)-\d+\.bin)$/.test(name))
  fs.copyFileSync(path.join(src,name),dir+'/'+name);
 const s=await Session.open(dir);
 const points=[[0,0],[96,48],[255,255]];
 await s.render({manual:true,step:1,gpu:false,shrink:50,boost:50,soft:50,range:112,sat:100,
  detail:{inner:50,outer:155,sblend:process.argv.includes('--linear')?1:2},inCurve:points,outCurve:points});
 s.export('ps');s.export('tiff');
 fs.writeFileSync(dir+'/active.txt',id);
 const code=dist('ps-preamble.js')+'\n'+dist('photoshop.js').split('await starsoftDesktop(DESKTOP_REQUEST')[0]+
  '\nconst curveJob='+JSON.stringify({id,dir,w,h,action:'new'})+';\n'+String.raw`
async function testNativeCurves(job,ctx){
 const io=require('fs'),folder=job.dir+'/';
 let doc=null,docId;
 const result={ok:false};
 try{
  await starsoftDesktop(job,ctx);
  const reply=JSON.parse(String(io.readFileSync(folder+'reply-'+job.id+'.json','utf8')));
  check(reply.ok,reply.message+' '+reply.detail);
  const d=app.activeDocument;
  check(d.id===reply.result.doc&&d.name.indexOf('MingStarSoft Desktop')===0,'Unexpected document');
  doc=d;docId=d.id;
  const shape=doc.layers[0].layers[0],layers=Array.from(shape.layers);
  result.layers=layers.map(l=>[l.name,l.isClippingMask,l.visible]);
  result.size=[job.w,job.h];
  for(let y=0;y<job.h;y+=256){
   check(app.activeDocument.id===docId,'Test document changed');
   const height=Math.min(256,job.h-y);
   const shot=await imaging.getPixels({documentID:docId,componentSize:16,colorSpace:'RGB',applyAlpha:false,
    sourceBounds:{left:0,top:y,width:job.w,height}});
   try{
    const im=shot.imageData;
    check(im.width===job.w&&im.height===height&&[3,4].includes(im.components),'Unexpected RGB data');
    const a=await im.getData({chunky:true,fullRange:true});
    const rgb=new Uint16Array(im.width*im.height*3);
    for(let j=0,i=0;i<a.length;i+=im.components){
     rgb[j++]=a[i];rgb[j++]=a[i+1];rgb[j++]=a[i+2];
    }
    io.writeFileSync(folder+'ps-'+y+'.u16',new Uint8Array(rgb.buffer));
   }finally{shot.imageData.dispose()}
  }
  const names=['星点保护 · 原始亮度','自定义曲线 · 银河内','缩星曲线 · 银河内','银河内星层',
    '自定义曲线 · 银河外','缩星曲线 · 银河外','银河外星层','原始星点'];
  check(layers.length===8&&names.every((n,i)=>layers[i].name.indexOf(n)===0),'Layer order mismatch');
  check(!layers[7].visible&&[1,2,4,5].every(i=>layers[i].isClippingMask),'Clipping mismatch');
  result.ok=true;
 }catch(e){result.reason=errorText(e);result.stack=String(e.stack).slice(0,250)}
 finally{
  if(doc&&app.activeDocument.id===docId&&doc.name.indexOf('MingStarSoft Desktop')===0)await doc.closeWithoutSaving();
  io.writeFileSync(folder+'native.json',JSON.stringify(result));
 }
}
await testNativeCurves(curveJob,require('uxp').script.executionContext);`;
 fs.writeFileSync(dir+'/check.psjs',code);
 console.log(path.resolve(dir,'check.psjs'));
}
generate().catch(e=>{console.error(e);process.exitCode=1});
