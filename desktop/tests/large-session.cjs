// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const fs=require('node:fs'),assert=require('node:assert/strict'),path=require('node:path');
const {Session}=require('../worker.cjs');
const start=performance.now(),dir=path.resolve(process.argv[2],'jobs','300');
let prev='';
function log(message){
 const {rss,heapUsed}=process.memoryUsage();
 console.log(((performance.now()-start)/1000).toFixed(2),message,'RSS/heap MB',Math.round(rss/1e6),Math.round(heapUsed/1e6));
}
(async()=>{
 const s=await Session.open(dir,(pct,message)=>{if(message!==prev){prev=message;log(message)}});
 const opts={shrink:75,boost:65,soft:50,range:125,sat:135,follow:true,compare:true,gpu:process.env.STARSOFT_GPU==='1'};
 const first=await s.render(opts);
 assert(first.stream&&first.divisor>1);
 log([first.w,first.h,first.refs,first.boost,first.soft,first.divisor,first.gpu,first.gpuError].join(' '));
 const r=await s.render({...opts,soft:65});
 assert.equal(r.preSoftVersion,first.preSoftVersion);
 for(const k of ['before','after','preSoft'])assert.equal(fs.statSync(s.file(k+'.rgb')).size,3*Math.ceil(s.w/r.divisor)*Math.ceil(s.h/r.divisor));
 log('re-render');
 if(process.argv.includes('--ps')){
  s.export('ps');
  const output=JSON.parse(fs.readFileSync(s.file('output.json')));
  assert(output.boost&&output.soft);
  const layers={zone:1,protect:1,raw:3,mask:1,boost:3,halo:3};
  if(output.negative)layers.negative=3;
  for(const [name,n] of Object.entries(layers))for(let y=0;y<s.h;y+=256){
   assert.equal(fs.statSync(s.file(name+'-'+y+'.bin')).size,s.w*Math.min(256,s.h-y)*2*n);
  }
  log('PASS native layered bands '+Object.keys(layers).join(','));
 }else{
  s.export('tiff');
  assert.equal(fs.statSync(s.file('composite.u16')).size,s.w*s.h*6);
 }
 log('done peak '+Math.round(process.resourceUsage().maxRSS/1024)+' MiB');
 if(s.gpu)s.gpu.release();
})().catch(e=>{console.error(e);process.exitCode=1});
