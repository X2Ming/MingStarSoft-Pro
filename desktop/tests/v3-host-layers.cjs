// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const a=require('node:assert/strict'),path=require('node:path'),os=require('node:os'),fs=require('node:fs'),crypto=require('node:crypto');
const {Session,grades}=require('../worker.cjs'),{makeSky}=require('./sky.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'ps-native-'));
const w=640,h=480;
const lens=k=>({model:2,amount:grades[k-1][0],size:grades[k-1][1],swell:grades[k-1][2]});
const mask={...lens(4),id:'local',name:'局部',kind:'point',on:true,polarity:'replace',lm:100,chr:100,df:0,source:'inherit',cx:160.5/w,cy:120.5/h,rx:.036,ry:.036};
const defaults={shrink:50,boost:50,soft:50,sat:100,range:112,manual:true,step:3,gpu:false,
 detail:{inner:50,outer:50,profile:2,opacity:50,...lens(2)}};
const dig=b=>crypto.createHash('sha256').update(b).digest('hex');
const asU=b=>new Uint16Array(b.buffer,b.byteOffset,b.length/2);
function read(s,key){return asU(Buffer.concat([0,256].map(y=>fs.readFileSync(s.file(key+'-'+y+'.bin')))))}
async function run(low){
 const dir=path.join(root,low?'low':'full');makeSky(dir);
 process.env.STARSOFT_DATA_ROOT=path.join(root,'data');
 process.env.STARSOFT_LOW_MEMORY=low?'1':'0';
 const s=await Session.open(dir);if(low)s.bands.rows=64;
 const frames=[];
 const base={...defaults,detail:{...defaults.detail,amount:0}};
 await s.render(base);s.export('tiff');
 const pre=asU(fs.readFileSync(s.file('composite.u16')));
 for(const [op,smode] of [[0,0],[50,0],[100,0],[47,1],[61,2],[19,3],[100,0]]){
  await s.render({...defaults,localMasks:[{...mask,op,smode}]});
  const id='a'.repeat(32),marker=s.file('cancel-'+id);fs.writeFileSync(marker,'stop');
  for(const kind of ['ps','tiff'])a.throws(()=>s.export(kind,true,id),/已取消/);fs.unlinkSync(marker);
  s.export('tiff');const desired=asU(fs.readFileSync(s.file('composite.u16')));
  s.export('ps',true);const p=JSON.parse(fs.readFileSync(s.file('output.json')));
  const {uid,blend,key,digest}=p.edit.layers[0];
  a.equal(uid,'main');a.equal(blend,'screen','preserve the original screen layer outside the edited region');
  const top=read(s,key);a.equal(dig(JSON.stringify(p.edit.layers[0].bands)),digest);
  a.deepEqual(p.edit.layers[0].bands,[0,256].map(y=>dig(fs.readFileSync(s.file(key+'-'+y+'.bin')))));
  let drift=0,mismatch=0,max=0;
  for(let i=0;i<top.length;i++){
   const actual=Math.round(pre[i]+(65535-pre[i])*top[i]/65535);
   if(actual!==desired[i]){mismatch++;max=Math.max(max,Math.abs(actual-desired[i]))}
   if(frames.length&&desired[i]===frames[0].desired[i]&&top[i]!==frames[0].top[i])drift++;
  }
  a.equal(mismatch,0,'PS layer composition max '+max);a.equal(drift,0,'unaffected channel drift');
  frames.push({digest,raw:dig(top),base:p.edit.base,top,desired});
 }
 if(low){
  const token='b'.repeat(32),marker=s.file('cancel-'+token);
  let progress=0;
  s.notify=()=>{progress++;fs.writeFileSync(marker,'cancel')};
  a.throws(()=>s.export('ps',true,token),/已取消/);a.equal(progress,1);fs.unlinkSync(marker);
  s.notify=()=>{};s.export('ps',true);
  a.equal(JSON.parse(fs.readFileSync(s.file('output.json'))).edit.layers[0].digest,frames.at(-1).digest);
 }
 console.log('PASS',low?'band':'full','screen foreground, stable identity, exact RGB16 endpoints and cancellation');
 return frames.map(f=>[f.digest,f.raw,f.base]);
}
(async()=>{a.deepEqual(await run(false),await run(true))})().catch(e=>{console.error(e);process.exitCode=1});
