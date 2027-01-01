// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Pass an isolated, already unpacked project directory.
'use strict';
const {Session}=require('../worker.cjs');
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const folder=path.resolve(process.argv[2]);
(async()=>{
 const s=await Session.open(folder);
 const o={shrink:75,boost:65,soft:50,range:105,sat:150,follow:true,manual:true,step:3,
  detail:{inner:50,outer:81,amount:480,size:125,swell:120,follow:1,threshold:36,inY1:13,inY2:62,inY3:135,inY4:200}};
 const stats=[];
 let ref;
 for(const [index,gpu] of [false,true,true,false].entries()){
  const tick=performance.now();
  s.stage=null;
  const r=await s.render({...o,gpu});
  const seconds=+((performance.now()-tick)*.001).toFixed(3);
  if(gpu)assert.ok(r.gpu,r.gpuError);
  const result={seconds,cache:r.scan,device:r.gpu||'CPU',refs:r.refs,boost:r.boost,soft:r.soft};
  const a=s.current.composite;
  if(!index)ref=a;
  else{
   let max=0,diff=0;
   for(let i=0;i<a.length;i++)if(a[i]!==ref[i]){max=Math.max(max,Math.abs(a[i]-ref[i]));diff++}
   Object.assign(result,{max,diff});
   assert.ok(max<=1,JSON.stringify(result));
  }
  console.log(JSON.stringify(result));stats.push(result);
 }
 fs.writeFileSync(path.join(folder,'timing.json'),JSON.stringify(stats,null,2));
})().catch(e=>{console.error(e);process.exitCode=1});
