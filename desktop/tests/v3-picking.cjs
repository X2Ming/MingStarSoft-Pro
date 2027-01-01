// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const a=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const {makeSky}=require('./sky.cjs');
const {Session,grades,weightAtStar,cleanLocalMasks}=require('../worker.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'picking-'));
process.env.STARSOFT_DATA_ROOT=path.join(root,'data');
const lens=i=>({model:2,amount:grades[i-1][0],size:grades[i-1][1],swell:grades[i-1][2]});
const point={id:'p',kind:'point',cx:160.5/640,cy:120.5/480,rx:.04,ry:.04,polarity:'replace',source:'inherit',...lens(4)};
const detail={inner:25,outer:25,opacity:70,...lens(2)};
const base={shrink:25,boost:50,soft:50,range:112,sat:100,manual:true,picker:true,gpu:false,compare:true};
async function main(){
 const job=path.join(root,'jobs','sky');makeSky(job);
 const s=await Session.open(job);
 async function run(m,opts={},step=3){
  await s.render({...base,step,detail:{...detail,...opts},[step===2?'boostMasks':'localMasks']:m});
  return s.current;
 }
 const defaultFrame=await run([point]);
 const ref=s.index.snap(160.5,120.5),key=ref.key;
 const normal=cleanLocalMasks([point])[0];
 a.equal(normal.lm,50);a.equal(normal.chr,50);
 a.equal(defaultFrame.hits[0].stars.length,1);
 // A snapped catalog row has power but no p or flux. Also test a different
 // star so a self-match shortcut cannot hide a non-finite similarity.
 const neighbor={x:161,y:120,r:3,p:.8,flux:ref.power*.5,color:[1,.5,.25]};
 const near=weightAtStar(neighbor,normal,ref,640,480);
 a.ok(near>0&&near<1&&Number.isFinite(near));
 a.ok(weightAtStar(neighbor,{...normal,lm:0,chr:0},ref,640,480)<near);
 const strict={...point,lm:0,chr:0,source:'follow'};
 for(const mask of [strict,{...strict,anchor:key,op:37}]){
  const frame=await run([mask]);
  a.equal(frame.hits[0].stars.length,1);
  a.equal(frame.hits[0].stars[0][3],(mask.op??100)/100,'sample must match itself after boost');
 }
 const outside=await run([{...strict,anchor:key,cx:0,cy:0}]);
 a.equal(outside.hits[0].stars.length,0,'anchor does not bypass geometry');
 const pin={...point,id:'pin',polarity:'add',source:'only',include:[key]};
 const broad={...point,id:'broad',rx:2,ry:2,df:0,lm:100,chr:100,polarity:'add'};
 for(const masks of [[broad,{...pin,op:50}],[{...pin,op:50},broad]]){
  const frame=await run(masks,{limit:1,grade:0},2);
  a.equal(frame.items.length,1);
  a.deepEqual([frame.items[0].x,frame.items[0].y,frame.items[0].weight],[160,120,1],'keep the pin and strongest weight');
  a.equal(frame.hits.find(h=>h.id==='pin').stars[0][4],1);
 }
 // Real scans drift by fractions of a pixel after the curve is applied.
 const raw=await s.originalScan();
 s.original={...raw,all:raw.all.map(v=>s.index.id(v)===key?{...v,x:v.x+.25}:v)};
 const rawPoint={...point,id:'raw',source:'original',polarity:'add',op:75};
 const mixed=await run([broad,rawPoint],{grade:0},2);
 a.equal(mixed.hits[1].stars.length,1,'match raw and shrunk centroids by star ID');
 const globalCount=(await run([])).softCount;
 const extra=await run([rawPoint]);
 a.equal(extra.hits[0].stars.length,1);
 a.equal(extra.softCount,globalCount,'one star in global and raw passes counts only once');
 const empty=await run([{...pin,source:'follow',polarity:'exclude'}],{opacity:0,follow:0});
 a.ok(!empty.chosen.some(v=>s.index.id(v)===key),'forced exclusion acts on global stars');
 a.equal(empty.hits[0].stars.length,1);
 const weak=await run([pin],{follow:1,grade:0,strength:10});
 const target=v=>s.index.id(v)===key;
 const original=s.choices.choose(s.stage.followScan.all,weak.fo).find(target);
 const followed=weak.globalPasses[0].chosen.find(target);
 a.ok(followed.select>0&&followed.select<original.select*.2);
 a.equal(weak.haloPasses.at(-1).chosen.find(target).select,original.select,'pin bypasses the follow mask');
 const veto=await run([{...pin,exclude:[key]}],{follow:1,grade:0,strength:10});
 a.equal(veto.hits[0].stars.length,0);
 console.log('PASS default similarity, sample identity, pinned priority, cross-scan hits and follow overrides');
}
main().catch(e=>{console.error(e);process.exitCode=1});
