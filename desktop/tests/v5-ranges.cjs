// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {Session}=require('../worker.cjs'),{makeSky}=require('./sky.cjs'),rank=require('../ranked-stars.cjs');
const E=require('../../plugin/engine.js'),mix=require('../optical-mix.cjs'),draft=require('../range-draft.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'ranges-'));
const basic={step:3,manual:true,gpu:false,picker:true,shrink:50,boost:50,soft:50,range:112,sat:100,detail:{}};
const recipe=(b,n,step=3,extra={},masks=[])=>({...basic,step,filters:[
 {step:2,id:'b',selected:true,detail:{boostCount:b,boostRange:10000,boostFine:1,boostFade:20,limit:1,...extra},masks:step===2?masks:[]},
 {step:3,id:'s',selected:true,detail:{softCount:n,softRange:10000,softFine:1,softFade:25,threshold:100,...extra},masks:step===3?masks:[]}
]});
const maxDiff=(a,b)=>a.reduce((v,q,i)=>Math.max(v,Math.abs(q-b[i])),0);
const same=(a,b,label)=>assert.ok(a.equals(b),label);
function unit(){
 assert.deepEqual(Array.from({length:11},(_,i)=>rank.countAt(10000,i*1000)),[0,5,20,60,150,350,800,1600,3200,5800,10000]);
 for(const t of [0,1,18,300,10000,78543]){
  let a=0;
  for(let v=0;v<=10000;v++){
   const n=rank.countAt(t,v);assert.ok(n>=a&&n<=t);
   a=n;
  }
  assert.equal(a,t);
 }
 const accepted={trust:1,r:2.2,power:5,shape:{snr:8,ecc:.3,p:.2,ha:.01,ext:.02}};
 assert.equal(rank.classify(accepted),2);
 assert.equal(rank.classify({...accepted,r:1.7}),1);
 for(const shape of [{snr:2},{ecc:.91},{ha:.9}])assert.equal(rank.classify({...accepted,shape:{...accepted.shape,...shape}}),0);
 assert.equal(rank.classify({...accepted,r:.6}),0);
 for(const theta of [0,10,60,100]){
  assert.equal(rank.edgeWeight(40,40,80,theta),0);
  assert.equal(rank.edgeWeight(79,80,80,theta),1);
  assert.equal(rank.edgeWeight(0,40,80,theta),1);
 }
}
function dense(){
 const {StarIndex}=require('../selection.cjs');
 const rows=[];
 for(let k=0;k<2500;k++)rows.push({x:5+11*(k%50),y:6+10*Math.floor(k/50),r:1.6+(k%10)/10,trust:1,
  power:4+(k%50)*.35,score:8,quality:.9,color:[1,.8,.7],shape:{snr:9,ecc:.2,p:.5,bg:.1,ha:0,ext:.02,reliability:.9,u:.1}});
 const pool=new rank.Catalog(E,new StarIndex(rows,'same'));
 const other=new rank.Catalog(E,new StarIndex(rows.slice().reverse(),'same'));
 assert.deepEqual(pool.all.map(s=>s.key),other.all.map(s=>s.key),'tie break');
 const ctx={w:560,h:520,focus:true};
 const opt={model:'filter',range:1.65,amount:4.8,bgBoost:1,filterScale:pool.scale,tint:.85,starSat:1,ranked:true,coreSwell:1.2};
 const box={x:15,y:75,w:137,h:111},cache={};
 const view={box:{x:0,y:0,w:560,h:520},outW:280,outH:260,d:2};
 for(const n of [2500,2499,2398,2402,300,318,0]){
  const {items}=pool.select(3,{softCount:n,softFade:12,softFine:1},opt,[],ctx);
  assert.equal(items.length,n);
  const pass={chosen:items,fo:opt};
  if(n===2500){
   assert.equal(maxDiff(mix.paint(E,pass,box),E.paint(items,box,opt).rgb),0,'tile seam');
   const small=mix.scalePass(pass,2);
   assert.equal(maxDiff(mix.paint(E,small,box),E.paint(small.chosen,box,opt).rgb),0,'scaled seam');
  }
  assert.equal(maxDiff(draft.halo(cache,E,pool,view,pass),draft.halo({},E,pool,view,pass)),0,'dirty proxy '+n);
  const bo={feather:2,grade:.78,strength:1};
  const bs=pool.select(2,{boostCount:n,boostFine:1,boostFade:30},bo,[],ctx);
  assert.equal(maxDiff(draft.boostMask(cache,E,pool,view,bs.items,bo),draft.boostMask({},E,pool,view,bs.items,bo)),0,'dirty boost '+n);
 }
}
async function test(bands){
 const dir=path.join(root,bands?'bands':'memory');makeSky(dir);
 process.env.STARSOFT_DATA_ROOT=path.join(dir,'data');
 process.env.STARSOFT_LOW_MEMORY=bands?'1':'0';
 const s=await Session.open(dir),run=async(q,expected)=>{
  const r=await s.render(q);
  if(expected!=null)assert.equal(r.range.actual,expected);
  if(r.range){
   assert.equal(r.range.lit.reduce((a,b)=>a+b),r.range.actual);
   assert.equal(r.range.hist.reduce((a,b)=>a+b),r.range.total);
  }
  return r;
 };
 const pixels=()=>{
  s.export('tiff');
  const data=fs.readFileSync(s.file('composite.u16'));
  if(!bands)same(Buffer.from(s.current.composite.buffer),data,'memory');
  s.inspect({rect:[0,0,640,480]});
  same(fs.readFileSync(s.file('inspect.u16')),data,'inspect');
  return data;
 };
 const legacy=await run({...basic,detail:{cut:15,threshold:15}});
 assert.equal(legacy.range,undefined);
 const old=pixels();
 const r=await run(recipe(3,12),12),pool=s.pool,N=pool.all.length;
 assert.equal(r.boost,3);assert.equal(r.soft,12);assert.ok(N>=12);
 const a=s.current.chosen[0],b=s.current.items[0];
 const baseline=s.current.haloPasses[0].fo;
 for(const key of ['bgBlack','bgGamma','bgWhite','hiProtect'])
  assert.equal(baseline[key],pool.auto[key],'prior scan changed '+key);
 const held=pixels();
 await run(recipe(3,12,3,{threshold:15,limit:3000,cut:100}),12);
 same(held,pixels(),'old thresholds leaked');
 await run(recipe(-1,-1),N);
 assert.equal(s.current.items.length,N);
 assert.equal(s.current.chosen[0].select,a.select);assert.equal(s.current.items[0].weight,b.weight);
 assert.equal(s.current.chosen[0].r,a.r);
 await run(recipe(0,12,3,{opacity:0}),12);
 await run(recipe(3,12,3,{opacity:0,follow:1}),0);
 await run(recipe(3,12,3,{follow:1}),3);
 await run(recipe(3,0),0);
 const pin=pool.all.at(-1).key;
 await run(recipe(3,7,3,{softFade:0}),7);
 const seq=await run({...recipe(3,8,3,{softFade:0}),frame:s.current.frame},8);
 assert.equal(seq.timing.mode,'patch');
 const patch=pixels(),file=fs.readFileSync(s.file('after.rgb'));
 await run({...recipe(3,8,3,{softFade:0}),forceFull:true},8);
 same(patch,pixels(),'rank patch pixels');
 same(file,fs.readFileSync(s.file('after.rgb')),'rank patch display');
 const only={id:'p',kind:'point',cx:.5,cy:.5,source:'only',include:[pin]};
 for(const j of [2,3]){
  await run(recipe(0,0,j,{},[only]),1);
  await run(recipe(0,0,j,{},[{...only,exclude:[pin]}]),0);
  await run(recipe(-1,-1,j,{},[{...only,polarity:'exclude'}]),N-1);
  await run(recipe(-1,-1,j,{},[{...only,polarity:'exclude',on:false}]),N);
  const t=pool.all[0],point={id:'k',kind:'point',cx:(t.x+.5)/640,cy:(t.y+.5)/480,rx:.02,lm:100,chr:100,df:0};
  await run(recipe(-1,-1,j,{},[point]),1);
  await run(recipe(-1,-1,j,{},[{...point,polarity:'exclude'}]),N-1);
  await run(recipe(-1,-1,j,{},[point,{...point,kind:'line',id:'l',cy:0,polarity:'exclude'}]),0);
 }
 const q=recipe(3,9);
 q.filters.push({step:3,id:'more',detail:{softCount:2,softRange:5000,amount:356,softFade:0,softFine:1}});
 await run(q,9);const multi=pixels();
 const size=s.history.entries.length;
 const live=await s.draft({...recipe(3,5),rect:[0,0,640,480]});
 assert.equal(live.range.actual,5);assert.equal(s.history.entries.length,size);
 const dot=fs.readFileSync(s.file('range.bin'));
 assert.equal(dot.length,9*20);
 assert.equal(Array.from({length:9},(_,i)=>dot.readFloatLE(20*i+12)).filter(v=>v<0).length,4);
 const preset=s.preset({op:'save',scope:'both',positions:true,name:'Range'}).item;
 const p=s.preset({op:'apply',id:preset.id,revision:preset.revision});assert.deepEqual(p.settings.filters,s.current.o.filters);
 assert.equal(s.history.version,5);
 const reload=await Session.open(dir);
 const back=await reload.render({gpu:false,picker:true},true);
 assert.equal(back.range.actual,9);
 assert.deepEqual(reload.current.haloPasses[0].fo,baseline,'legacy to range auto levels changed on reload');
 reload.export('tiff');same(multi,fs.readFileSync(reload.file('composite.u16')),'reopen');
 await reload.render({gpu:false,restoreEntry:true,historyIndex:0});
 reload.export('tiff');same(old,fs.readFileSync(reload.file('composite.u16')),'undo legacy');
 assert.equal(pool,s.pool);
 if(!bands){
  await run(recipe(3,-1),N);const cpu=s.current.composite.slice();
  const gpu=await run({...recipe(3,-1),gpu:true},N);
  assert.ok(maxDiff(cpu,s.current.composite)<=1,'GPU parity');
  console.log('device',gpu.gpu||'CPU fallback','maxDiff',maxDiff(cpu,s.current.composite));
  s.configureGpu(false);
 }
 console.log('PASS endpoints, independence, masks, pins, fade, follow, presets, old history, TIFF',bands?'bands':'memory');
 return [multi,held,old];
}
async function main(){unit();dense();const a=await test(false),b=await test(true);a.forEach((v,i)=>same(v,b[i],'parity'));console.log('PASS spatial, draft, 16-bit parity')}
main().catch(e=>{console.error(e.stack.slice(0,1000));process.exitCode=1});
