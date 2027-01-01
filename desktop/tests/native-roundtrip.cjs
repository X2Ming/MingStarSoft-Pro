// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Run after manual.cjs, with its standalone synthetic fixture as the only input.
'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto'),assert=require('node:assert/strict');
const dir=path.resolve(process.argv[2]).replace(/\\/g,'/');
const src=JSON.parse(fs.readFileSync(dir+'/source.json'));
assert.ok(src.w===700&&src.h===500&&!src.docId&&src.mode==='stars');
const dist=f=>fs.readFileSync(path.join(__dirname,'../dist',f),'utf8');
const id=crypto.randomUUID();
fs.writeFileSync(dir+'/active.txt',id);
const code=dist('ps-preamble.js')+'\n'+dist('photoshop.js').split('await starsoftDesktop(DESKTOP_REQUEST')[0]+
'\nconst sampleJob='+JSON.stringify({id,dir})+';\n'+String.raw`
async function testLayers(job,ctx){
 const io=require('fs'),path=job.dir+'/';
 let doc=null,result,docId;
 async function run(action){
  if(action!=='new')check(doc&&app.activeDocument.id===docId,'Test document changed');
  await starsoftDesktop({...job,action},ctx);
  const r=JSON.parse(String(io.readFileSync(path+'reply-'+job.id+'.json','utf8')));
  check(r.ok,r.message+' '+r.detail);
  return r.result;
 }
 try{
  const created=await run('new');
  const d=app.activeDocument;
  check(d.id===created.doc&&d.name.indexOf('MingStarSoft Desktop')===0,'Wrong test document');
  doc=d;docId=d.id;
  const top=doc.layers[0],children=Array.from(top.layers);
  const shape=children.find(l=>l.name.indexOf('星点分层塑型组')===0);
  const boost=children.find(l=>l.name.indexOf('星点强化组')===0);
  const raw=Array.from(shape.layers).find(l=>l.name==='原始星点');
  const bg=children.find(l=>l.name.indexOf('去星背景')===0);
  const n=Array.from(boost.layers).length;
  check(n===4,'Unexpected boost layers');
  const pick=async l=>{
   check(app.activeDocument.id===docId,'Changed');
   await ps.action.batchPlay([{_obj:'select',_target:[{_ref:'layer',_id:l.id}],makeVisible:false}],{});
  };
  await pick(raw);
  const nested=await run('read');
  check(nested.inId===raw.id&&nested.bgId===bg.id,'Deep raw layer lookup failed');
  check(nested.screen,'Raw stars should inherit Screen');
  await ps.action.batchPlay([{_obj:'select',_target:[{_ref:'layer',_id:bg.id}],makeVisible:false,
    selectionModifier:{_enum:'selectionModifierType',_value:'addToSelection'}}],{});
  check(doc.activeLayers.length===2,'Failed to select raw and background');
  const pair=await run('read');
  check(pair.inId===raw.id&&pair.bgId===bg.id&&pair.screen,'Two-layer selection changed blend');
  await pick(raw);
  const fresh=await raw.duplicate();
  await fresh.move(bg,C.ElementPlacement.PLACEBEFORE);
  fresh.name='原始星点';fresh.visible=true;await pick(fresh);
  const direct=await run('read');
  check(direct.inId===fresh.id&&direct.bgId===bg.id,'Sibling lookup failed');
  const written=await run('write');
  check(written.doc===docId&&doc.layers[1].id===top.id,'The prior group must survive');
  result={ok:true,boostLayers:n,deep:nested.input,dualScreen:pair.screen,sibling:direct.background,output:written.layers};
 }catch(e){result={ok:false,reason:errorText(e),stack:String(e.stack).slice(0,250)}}
 finally{
  if(doc&&app.activeDocument.id===docId&&doc.name.indexOf('MingStarSoft Desktop')===0)await doc.closeWithoutSaving();
 }
 io.writeFileSync(path+'native.json',JSON.stringify(result));
}
await testLayers(sampleJob,require('uxp').script.executionContext);`;
fs.writeFileSync(dir+'/roundtrip.psjs',code);
console.log(dir+'/roundtrip.psjs');
