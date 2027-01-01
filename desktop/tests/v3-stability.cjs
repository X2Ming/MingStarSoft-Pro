// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {makeSky}=require('./sky.cjs'),{Session,grades}=require('../worker.cjs'),gpu=require('../gpu.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'faults-'));
const defaults={shrink:40,boost:40,soft:50,range:112,sat:100,manual:true,step:3,compare:true,gpu:false,
 detail:{inner:25,outer:25,profile:2,opacity:40,model:2,amount:240,size:112,swell:100}};
const rgb=(s,k='after.rgb')=>fs.readFileSync(s.file(k));
const check=(a,b,name)=>assert.ok(a.equals(b),name);
async function run(low){
 const ws=path.join(root,low?'band':'full'),dir=path.join(ws,'jobs','fixture');
 process.env.STARSOFT_LOW_MEMORY=low?'1':'0';
 process.env.STARSOFT_DATA_ROOT=path.join(ws,'data');
 makeSky(dir,645,483);
 const s=await Session.open(dir);
 await s.render(defaults);
 const original=rgb(s);
 const real=gpu.create;
 try{
  gpu.create=()=>{throw Error('emulated missing driver')};
  const trial=await s.render({...defaults,gpu:true});
  assert.ok(!trial.gpu&&trial.gpuError.includes('missing driver'));check(original,rgb(s),'driver fallback');
  await s.render(defaults);
  let released=0;
  gpu.create=()=>({name:'simulated device',shrink(){throw Error('emulated device fault')},release(){released++}});
  const fault=await s.render({...defaults,gpu:true});
  assert.ok(!fault.gpu&&fault.gpuError.includes('device fault')&&released===1);
  check(original,rgb(s),'device fallback');
 }finally{gpu.create=real}
 const r=await s.render(defaults);
 s.export('tiff');
 const old=rgb(s,'composite.u16'),stat=fs.statfsSync;
 try{
  fs.statfsSync=()=>({bavail:0,bsize:4096});
  for(const type of ['ps','tiff'])assert.throws(()=>s.export(type),/磁盘空间不足/);
  check(old,rgb(s,'composite.u16'),'full disk damaged last output');
 }finally{fs.statfsSync=stat}
 s.export('tiff');check(old,rgb(s,'composite.u16'),'resumed export');
 const anchor=s.index.snap(160,120).key,other=s.index.snap(480,360).key;
 const base={id:'star',kind:'point',source:'only',anchor,include:[anchor],cx:.25,cy:.25,rx:.03,ry:.03,
  polarity:'replace',model:2,amount:grades[3][0],size:grades[3][1],swell:grades[3][2],lm:100,chr:100};
 const otherSide=new Session();
 const mirror=path.join(ws,'jobs','mirror');makeSky(mirror,645,483);
 await otherSide.load(mirror,()=>{});
 let frame=r.frame,hits=0;
 for(const [i,op] of [100,50,10,80,1,0,100,99,42,51,23,68,41,0,42,80,100].entries()){
  const m={...base,op};
  if(i>7&&i<11){m.include=[anchor,other];m.source='original'}
  if(i===11){m.hue=12;m.warmth=23}
  if(i>=12){m.include=[other];m.anchor=other}
  const o={...defaults,localMasks:[m],picker:true};
  const next=await s.render({...o,frame,deferHistory:true});
  frame=next.frame;
  if(next.patch)hits++;
  await otherSide.render({...o,forceFull:true,deferHistory:true});
  check(rgb(s),rgb(otherSide),'chained preview '+i);
  if(!low)check(Buffer.from(s.current.composite.buffer),Buffer.from(otherSide.current.composite.buffer),'chained 16bit '+i);
  else if(i%4===0){s.export('tiff');otherSide.export('tiff');check(rgb(s,'composite.u16'),rgb(otherSide,'composite.u16'),'chained export '+i)}
 }
 assert.ok(hits>5,'no incremental coverage');
 const n=s.history.entries.length;s.commitHistory();assert.equal(s.history.entries.length,n+1);
 const stale=await s.render({...defaults,frame:frame-3});assert.ok(!stale.patch);
 check(original,rgb(s),'stale frame recovery');
 fs.truncateSync(s.file('after.rgb'),40);
 const recovered=await s.render({...defaults,localMasks:[base],frame:stale.frame});
 assert.ok(!recovered.patch&&rgb(s).length===645*483*3,'invalid preview file');
 const cache=path.join(s.cacheDir,s.key+'.v8');
 if(fs.existsSync(cache)){
  fs.writeFileSync(cache,'bad cache');
  const cold=await Session.open(dir);
  assert.notEqual(cold.cache,'命中');await cold.render(defaults);check(original,rgb(cold),'cache corruption');
 }
 const b=rgb(s,'in-0.bin');b[3]^=1;fs.writeFileSync(s.file('in-0.bin'),b);
 await assert.rejects(Session.open(dir),/源图像不符/);
 b[3]^=1;fs.writeFileSync(s.file('in-0.bin'),b);
 const back=await Session.open(dir);await back.render(defaults);check(original,rgb(back),'restored source');
 console.log('PASS',low?'streaming':'ordinary','disk full, cache miss/corruption, missing and failing GPU, stale frame, source change,',hits,'chained dirty renders');
}
(async()=>{await run(false);await run(true)})().catch(e=>{console.error(e);process.exitCode=1});
