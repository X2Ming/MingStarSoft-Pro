// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Exercise the packaged UXP logic against in-memory Photoshop API substitutes.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const dir=path.resolve(process.argv[2]),file=n=>path.join(dir,n);
const plan=JSON.parse(fs.readFileSync(file('output.json')));
const meta=JSON.parse(fs.readFileSync(file('source.json')));
assert.equal(meta.w,700);assert.equal(meta.h,500);assert.equal(plan.layers,4);
const script=fs.readFileSync(path.join(__dirname,'../dist/photoshop.js'),'utf8').split('await starsoftDesktop(DESKTOP_REQUEST')[0];
let serial=40,commit=false;
const masks=new Set(),rgb=new Set(),curves=[],targets=[],tiles=[];
const create=(doc,name,mode='normal')=>{
 const layer={kind:'pixel',name,blendMode:mode,id:++serial,
   async duplicate(){return create(doc,this.name,this.blendMode)}};
 doc.layers.unshift(layer);return layer;
};
const doc={layers:[{id:1}],id:2,bitsPerChannel:16,
 async createLayer(k,options){return create(this,options.name)},
 async createLayerGroup({name,blendMode,fromLayers}){
  for(const l of fromLayers)assert.ok(this.layers.includes(l));
  this.layers=this.layers.filter(l=>!fromLayers.includes(l));
  const group=create(this,name,blendMode);group.kind='group';group.layers=fromLayers;return group;
 }};
const app={activeDocument:doc,createDocument:async()=>doc};
const api={
 require,app,commonDoc:()=>({doc,bitDepth:16,w:meta.w,h:meta.h,profile:meta.profile}),
 C:{LayerKind:{NORMAL:'pixel',GROUP:'group'},BlendMode:{SCREEN:'screen',NORMAL:'normal'},BitsPerChannelType:{SIXTEEN:16}},
 check:(ok,msg)=>assert.ok(ok,msg),errorText:e=>e.stack||e.message,
 ps:{action:{batchPlay:async()=>[{}]}},blendConst:v=>v,blendLabel:v=>v,
 imaging:{createImageDataFromBuffer:(data,b)=>{assert.equal(data.length,b.width*b.height);return {data,dispose(){}}},
  putLayerMask:({layerID,imageData,targetBounds})=>{
   masks.add(layerID);tiles.push({layerID,data:imageData.data,y:targetBounds.top});
  }},
 putRgbTileSafe:(s,d,id,b,n,a)=>{assert.equal(a.length,b.w*b.h*3);rgb.add(id)},
 addClippedCurves:async(d,l,name)=>{targets.push(l.name);return {isClippingMask:true,id:++serial,name}},
 setNaturalCurve:(curve,points)=>curves.push([curve.name,points])
};
const invoke=Function(...Object.keys(api),script+';return starsoftDesktop')(...Object.values(api));
(async()=>{
 const id='mock';
 fs.writeFileSync(file('active.txt'),id);
 await invoke({dir,id,action:'new'},{hostControl:{suspendHistory:()=>1,resumeHistory:(sid,done)=>{commit=done}}});
 const answer=JSON.parse(fs.readFileSync(file('reply-'+id+'.json')));
 assert.ok(answer.ok,answer.message);assert.ok(commit);
 const [halo,boost,shape,bg]=doc.layers[0].layers;
 assert.ok(halo.name.startsWith('星点柔焦'));
 assert.ok(bg.name.startsWith('去星背景'));
 assert.equal(shape.layers[2].name,'原始星点');assert.equal(shape.layers[2].visible,false);
 assert.equal(boost.layers.length,4);assert.ok(boost.layers.every(l=>l.blendMode==='linearDodge'));
 assert.equal(boost.opacity,plan.opacity);
 assert.deepEqual(curves.map(c=>c[1]),[plan.plan.outer,plan.plan.inner]);
 assert.equal(masks.size,4);assert.equal(rgb.size,4);
 console.log('PASS packaged script with simulated PS: mask bands, editable curves, raw backup, 4 linear-dodge copies, halo, transaction');
 const original=fs.readFileSync(file('output.json'));
 const points=[[0,0],[96,48],[255,255]];
 const custom={...plan,userCurves:{outer:points,inner:points},starBlend:'screen',negative:true};
 targets.length=tiles.length=curves.length=0;masks.clear();commit=false;
 try{
  fs.writeFileSync(file('output.json'),JSON.stringify(custom));
  await invoke({dir,id,action:'new'},{hostControl:{suspendHistory:()=>1,resumeHistory:(sid,done)=>{commit=done}}});
  const customReply=JSON.parse(fs.readFileSync(file('reply-'+id+'.json')));
  assert.ok(customReply.ok,customReply.message);assert.ok(commit);
  const group=doc.layers[0].layers;
  assert.equal(group.length,4);
  const [restore,inside,outside,backup]=group[2].layers;
  assert.equal(restore.name,'星点保护 · 原始亮度');assert.equal(backup.visible,false);
  assert.deepEqual(targets,[outside.name,'缩星曲线 · 银河外',inside.name,'缩星曲线 · 银河内']);
  assert.deepEqual(curves.map(c=>c[1]),[plan.plan.outer,points,plan.plan.inner,points]);
  assert.deepEqual(masks,new Set([restore.id,inside.id,group[1].id]));
  const restoreTiles=tiles.filter(t=>t.layerID===restore.id);
  assert.equal(restoreTiles.length,2);
  for(const {y,data} of restoreTiles){
   const mask=fs.readFileSync(file('protect-'+y+'.bin'));
   for(let i=0;i<data.length;i++)assert.equal(data[i],65535-mask.readUInt16LE(2*i));
  }
 }finally{fs.writeFileSync(file('output.json'),original)}
 console.log('PASS custom above automatic curves, one inverse protection and no subtraction in Screen');
})().catch(e=>{console.error(e);process.exitCode=1});
