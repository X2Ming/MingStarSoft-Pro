// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const assert=require('node:assert/strict'),E=require('../../plugin/engine.js');
const {grades}=require('../worker.cjs');
const box={x:103,y:241,w:683,h:451};
const stars=Array.from({length:80},(_,i)=>({x:80+((i*67.5)%747),y:220+((i*241.42)%514),r:2.5+(i%9)*.81,
 p:.77,score:6,reference:{power:39+i*7,color:[.28,.64,1],trust:1,quality:.9},select:.07+i/100,
 color:i%2?[.28,.64,1]:[1,.56,.24],ha:.14,reliability:.91,rangeScale:1.23}));
assert.equal(typeof E.filterProfiles,'function','shared profile builder');
let g;
try{g=require('../gpu.cjs').create()}catch(e){console.log('SKIP OpenCL',e.message);process.exit(0)}
try{
 let max=0,where,count=0;
 for(const [amt,size,swell] of grades)for(const mode of ['screen','linearDodge','lighten','dodge']){
  const opt={model:'filter',amount:amt/100,range:size/100,coreSwell:swell/100,blendMode:mode,starSat:1,tint:.85,coreBlend:.6,repairHalo:true,warmth:5,hue:-3};
  const gpu=new Uint16Array(3*box.w*box.h);
  const expected=E.paint(stars,box,opt).rgb;
  assert.ok(g.paintFilter(E,stars,box,opt,gpu));
  for(let i=0;i<expected.length;i++){
   const v=Math.abs(expected[i]-gpu[i]);if(v>max){max=v;where={i,amt,mode}}if(v)count++;
  }
 }
 assert.ok(max<=1,JSON.stringify({max,where,count}));
 assert.equal(g.paintFilter(E,stars,box,{model:'psf'},new Uint16Array(3*box.w*box.h)),false);
 assert.equal(g.paintFilter(E,stars,box,{model:'filter',coreSwell:.1},new Uint16Array(3*box.w*box.h)),false);
 console.log('PASS',g.name,'16 accelerated filter combinations',JSON.stringify({max,where,count}));
}finally{g.release()}