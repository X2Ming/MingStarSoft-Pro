// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
// Exercise real, deliberately reversed two-layer inputs (8-bit and 16-bit).
// Supply a fresh QA directory. Execute the emitted .psjs only in Photoshop.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),crypto=require('node:crypto');
const {Session}=require('../dist/worker.cjs'),{makeSky}=require('./sky.cjs');
const [mode,folder]=process.argv.slice(2),root=path.resolve(folder),at=n=>path.join(root,n);
const dist=n=>fs.readFileSync(path.join(__dirname,'../dist',n),'utf8');
process.env.STARSOFT_DATA_ROOT=at('cache');
async function runPairs(cfg,ctx){
 const io=require('fs'),storage=require('uxp').storage.localFileSystem,base=cfg.root+'/';
 const initial=Array.from(app.documents).map(d=>d.id),time=Date.now();
 const reports=[];
 let d=null;
 const save=()=>io.writeFileSync(base+cfg.mode+'.json',JSON.stringify(reports));
 const guard=()=>check(d&&d.id===app.activeDocument.id&&!initial.includes(d.id),'Not the new QA document');
 async function call(q){
  guard();const [r]=await ps.action.batchPlay([q],{});
  check(r&&r._obj!=='error','PS selection failed');return r;
 }
 for(const depth of [16,8]){
  const dir=base+depth,filename='StarSoftPair-'+cfg.id+'-'+depth+'.psd',url=(base.startsWith('/')?'file://':'file:/')+base+filename;
  const row={depth,ok:false,closed:false,items:[]};reports.push(row);save();
  async function run(action,expect=true){
   guard();
   const id=('00000'+depth+row.items.length).slice(-6)+cfg.id.slice(0,26);
   io.writeFileSync(dir+'/active.txt',id);
   await starsoftDesktop({dir,id,action,links:base+'links'},ctx);
   const r=JSON.parse(String(io.readFileSync(dir+'/reply-'+id+'.json','utf8')));
   row.items.push({action,ok:r.ok,mode:r.result&&r.result.mode,message:r.message,ms:Date.now()-time});save();
   check(r.ok===expect,r.message||'Unsafe write accepted');
   return expect?r.result:r;
  }
  try{
   let input,bg;
   if(cfg.mode==='source'){
    d=await app.createDocument({name:'StarSoftPair-temp',width:640,height:480,resolution:300,mode:'RGBColorMode',fill:'black',colorProfileName:SRGB_PROFILE});
    guard();
    d.bitsPerChannel=depth===16?C.BitsPerChannelType.SIXTEEN:C.BitsPerChannelType.EIGHT;
    const src=commonDoc();
    for(const key of ['in','bg']){
     const l=await d.createLayer(C.LayerKind.NORMAL,{name:key==='in'?'有星原图':'去星背景'});
     if(key==='in')input=l;else bg=l;
     for(let y=0;y<480;y+=256){
      const b=io.readFileSync(base+'source/'+key+'-'+y+'.bin');
      const pixels=new Uint16Array(b.buffer||b,b.byteOffset||0,b.byteLength/2);
      await putRgbTileSafe(src,d,l.id,{x:0,y,w:640,h:Math.min(256,480-y)},3,pixels);
     }
    }
    check(d.layers[0].id===bg.id,'background must be above the original');
   }else{
    const file=await storage.getEntryWithUrl(url);
    const opened=await app.open(file);
    check(!initial.includes(opened.id)&&opened.name===filename,'Unexpected file');d=opened;
    input=d.layers[1];bg=d.layers[0];
   }
   await call({_obj:'select',_target:[{_ref:'layer',_id:bg.id}],makeVisible:false});
   await call({_obj:'select',_target:[{_ref:'layer',_id:input.id}],makeVisible:false,selectionModifier:{_enum:'selectionModifierType',_value:'addToSelection'}});
   check(d.activeLayers.length===2,'expected two selected layers');
   const meta=await run('read');
   check(meta.mode==='pair'&&meta.inId===input.id&&meta.bgId===bg.id&&meta.depth===depth,'incorrect source detection');
   row.inId=meta.inId;row.bgId=meta.bgId;
   if(cfg.mode==='source'){
    const file=await storage.createEntryWithUrl(url,{overwrite:false});
    await d.saveAs.psd(file,{maximizeCompatibility:true},true);
   }else{
    input.name='原图改名';bg.name='背景改名';
    const result=await run('write');
    const group=d.layers[0];check(result.group===group.id&&d.layers.length===4,'missing result or overwritten source');
    await call({_obj:'select',_target:[{_ref:'layer',_id:group.id}],makeVisible:false});
    const linked=await run('read');
    check(linked.linked&&linked.inId===input.id&&linked.bgId===bg.id,'linked input mismatch');
    const same=await run('update');check(same.updated===0,'unnecessary repaint');
    const src=commonDoc();
    await putRgbTileSafe(src,d,input.id,{x:0,y:0,w:1,h:1},3,new Uint16Array([65535,65535,65535]));
    const bad=await run('update',false);
    check(String(bad.message).includes('像素已修改')&&d.layers.length===4,'expected source edit refusal');
   }
   row.ok=true;
  }catch(e){row.reason=String(e);row.stack=String(e.stack).slice(0,360)}
  finally{
   if(d&&d.id===app.activeDocument.id&&!initial.includes(d.id)){await d.closeWithoutSaving();row.closed=true}
   d=null;save();
  }
 }
}
(async()=>{
 if(mode==='source'){
  assert.ok(!fs.existsSync(root));fs.mkdirSync(root,{recursive:true});
  for(const name of ['8','16','links'])fs.mkdirSync(at(name));
  makeSky(at('source'));fs.writeFileSync(at('id.txt'),crypto.randomUUID().replaceAll('-',''));
 }else{
  const checks=JSON.parse(fs.readFileSync(at((mode==='verify'?'write':'source')+'.json')));
  assert.ok(checks.length===2&&checks.every(r=>r.ok&&r.closed),JSON.stringify(checks));
  for(const depth of ['8','16']){
   const s=await Session.open(at(depth));
   if(mode==='write'){
    await s.render({manual:true,step:3,detail:{model:2,inner:50,outer:50,profile:2},shrink:50,boost:50,soft:50,range:112,sat:100,gpu:false});
    s.export('ps',true);
    let bright=false;
    for(const y of [0,256]){
     const words=key=>{const b=fs.readFileSync(at(depth+'/'+key+'-'+y+'.bin'));return new Uint16Array(b.buffer,b.byteOffset,b.length/2)};
     const raw=words('raw'),input=words('in'),bg=words('bg');
     assert.ok(raw.every((n,i)=>n===Math.max(0,input[i]-bg[i])));
     bright ||= raw.some(n=>n>32768);
    }
    assert.ok(bright);
    fs.writeFileSync(at(depth+'.sha'),s.sourceHash);
   }else{
    assert.equal(s.sourceHash,fs.readFileSync(at(depth+'.sha'),'utf8'));
    await s.render({},true);assert.equal(s.current.o.detail.model,2);
    console.log('PASS pair, actual difference, source rename, no-op update, changed pixel refusal',depth,s.sourceHash);
   }
  }
 }
 if(mode!=='verify'){
  const cfg={id:fs.readFileSync(at('id.txt'),'utf8'),root:root.replace(/\\/g,'/'),mode};
  const script=dist('ps-preamble.js')+'\n'+dist('photoshop.js').split('await starsoftDesktop(DESKTOP_REQUEST')[0]+'\n'+runPairs.toString()+
   '\nawait runPairs('+JSON.stringify(cfg)+',require("uxp").script.executionContext);';
  fs.writeFileSync(at(mode+'.psjs'),script);
 }
})().catch(e=>{console.error(e);process.exitCode=1});
