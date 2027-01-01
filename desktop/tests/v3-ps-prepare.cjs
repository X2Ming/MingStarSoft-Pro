// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const a=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const {Session,grades}=require('../worker.cjs'),{makeSky}=require('./sky.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'ps-prep-'));
process.env.STARSOFT_DATA_ROOT=path.join(root,'store');
const lens=n=>({model:2,amount:grades[n-1][0],size:grades[n-1][1],swell:grades[n-1][2]});
const opts={manual:true,step:3,shrink:50,boost:50,soft:50,range:112,sat:100,gpu:false};
const pin={id:'test',name:'local',on:true,kind:'point',polarity:'replace',cx:160.5/640,cy:120.5/1024,rx:.033,ry:.023,lm:100,chr:100,df:0,source:'inherit',...lens(4)};
const plan=s=>JSON.parse(fs.readFileSync(s.file('output.json')));
function bind(s,edit){
 const link={v:1,token:'5'.repeat(24),groupId:12,version:1,source:s.sourceHash,cache:{stamp:edit.stamp,base:edit.base,bands:edit.layers[0].bands}};
 fs.writeFileSync(s.file('ps-link.json'),JSON.stringify(link));return link;
}
function snapshot(s,prior){
 const p=plan(s),l=p.edit.layers[0];
 const pixels=l.bands.map((b,i)=>prior&&prior.p.edit.layers[0].bands[i]===b?prior.pixels[i]:fs.readFileSync(s.file(l.key+'-'+i*256+'.bin')));
 delete p.edit.parent;
 return {p,pixels};
}
async function run(low){
 const dir=path.join(root,low?'low':'full');makeSky(dir,640,1024);process.env.STARSOFT_LOW_MEMORY=low?'1':'0';
 let s=await Session.open(dir),prior;if(s.bands)s.bands.rows=64;
 for(const [op,override,eligible] of [[0,{},false],[50,{},true],[100,{},true],[100,{},true],[35,{},true],[0,{},true],[42,{opacity:67},false],[84,{opacity:67},true],[34,{opacity:67,...lens(3)},false],[56,{blackMask:1},false],[58,{blackMask:1},true]]){
  const opt={...opts,localMasks:[{...pin,op}],detail:{inner:50,outer:50,profile:2,opacity:50,...lens(2),...override}};
  if(op===50){
   const fresh=path.join(root,low?'return-low':'return');makeSky(fresh,640,1024);
   s=await Session.open(fresh);const link=bind(s,prior.p.edit);
   fs.writeFileSync(s.file('ps-return.json'),JSON.stringify({...link,settings:prior.p.edit.settings}));
   s=await Session.open(fresh);if(s.bands)s.bands.rows=64;
   await s.render({gpu:false},true);a.equal(s.current.o.localMasks[0].op,0);
  }
  await s.render(opt);
  if(op===35)fs.writeFileSync(s.file(plan(s).edit.layers[0].key+'-768.bin'),Buffer.alloc(640*256*6,13));
  if(op===84)fs.unlinkSync(s.file(plan(s).edit.layers[0].key+'-512.bin'));
  const write=fs.writeFileSync,files=new Set();
  fs.writeFileSync=(p,...args)=>{if(String(p).endsWith('.bin'))files.add(path.basename(p));return write(p,...args)};
  try{s.export('ps',true,'',true)}finally{fs.writeFileSync=write}
  const cached=snapshot(s,prior);
  a.equal(files.has('raw-0.bin'),!eligible,'reuse previous foundation '+op);
  if(op===100||op===50)a.ok(files.size<=2,'avoid unrelated distant bands');
  s.export('ps',true);prior=snapshot(s);a.deepEqual(prior,cached,'full layers vs updated layers op='+op);
  bind(s,prior.p.edit);
 }
 const stale=bind(s,prior.p.edit);stale.cache.bands[1]='9'.repeat(64);
 fs.writeFileSync(s.file('ps-link.json'),JSON.stringify(stale));
 s.export('ps',true,'',true);a.ok(!plan(s).edit.parent,'mismatched receipt must use complete calculation');
 bind(s,prior.p.edit);
 const id='e'.repeat(32),marker=s.file('cancel-'+id);
 s.notify=()=>fs.writeFileSync(marker,'cancel');
 a.throws(()=>s.export('ps',true,id,true),/已取消/);fs.unlinkSync(marker);s.notify=()=>{};
 s.export('ps',true,'',true);const result=snapshot(s);
 s.export('ps',true);a.deepEqual(result,snapshot(s),'retry after cancelled update');
 console.log('PASS',low?'band':'full','PS reread from a fresh job, partial preparation, stale/missing band, new foundation, receipt mismatch and cancel');
}
(async()=>{await run(false);await run(true)})().catch(e=>{console.error(e);process.exitCode=1});