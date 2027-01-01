// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),crypto=require('node:crypto');
const {Session,grades}=require('../dist/worker.cjs');
const E=require('../dist/engine.js');
const base=process.argv[2]||require('node:os').tmpdir();
const folder=fs.mkdtempSync(path.join(base,'manual-'));
const dir=path.join(folder,'jobs','sample');
fs.mkdirSync(dir,{recursive:true});
const file=n=>path.join(dir,n);
const hash=a=>crypto.createHash('sha256').update(a).digest('hex');
const w=700,h=500;
const star=new Uint16Array(3*w*h),sky=new Uint16Array(3*w*h);
for(let y=0;y<h;y++)for(let x=0;x<w;x++){
 const i=3*(y*w+x),u=x%61-30,v=y%61-30,q=Math.floor(x/61)+Math.floor(y/61)*11;
 const r=1.5+q%7/2,f=(.23+.76*(q%17)/16)*Math.exp(-(u*u+v*v)/(2*r*r));
 for(let c=0;c<3;c++){
  star[i+c]=Math.round(f*(50000+c*5600));sky[i+c]=Math.round(4300+20200*Math.exp(-((x-270)**2)/22000)+1000*y/h+c*895);
 }
}
fs.writeFileSync(file('source.json'),JSON.stringify({mode:'stars',screen:true,w,h,profile:'sRGB IEC61966-2.1',depth:16,dpi:300}));
for(let y=0;y<h;y+=256)for(const [k,p] of [['in',star],['bg',sky]])
 fs.writeFileSync(file(k+'-'+y+'.bin'),p.subarray(y*3*w,(y+256)*3*w));
const quick={shrink:50,boost:50,soft:50,range:112,sat:100,coreStyle:0,coreStrength:100,coreBlend:60,follow:false};
(async()=>{
 const s=await Session.open(dir),render=async(step,detail={},view=0)=>{
  const result=await s.render({...quick,manual:true,step,detail,view});
  return {...result,image:hash(s.current.composite),preview:hash(fs.readFileSync(file('after.rgb')))};
 };
 await s.render(quick);const original=hash(s.current.composite);
 assert.equal(s.current.o.quickLimit,0);
 const firstHistory=fs.readFileSync(file('history.json'));
 const old=JSON.parse(firstHistory);
 delete old.entries[old.active].settings.quickLimit;
 fs.writeFileSync(file('history.json'),JSON.stringify(old));
 try{
  const restored=await Session.open(dir);
  await restored.render({deferHistory:true},true);
  assert.equal(restored.current.o.quickLimit,150);
  assert.equal(restored.current.bo.limit,150);
 }finally{fs.writeFileSync(file('history.json'),firstHistory)}
 const winter=await render(1,{sky:2});
 const detail=winter.params.detail;
 assert.deepEqual(['black','white','gamma','smooth','grad'].map(k=>detail[k]),winter.maskOpt);
 assert.equal(detail.skyBase,2);
 const feather=await render(1,{...detail,sky:3,smooth:detail.smooth+1});
 assert.deepEqual(feather.maskOpt,winter.maskOpt.map((v,i)=>i===3?v+1:v));
 console.log('PASS legacy quick limit, adaptive defaults and independent mask adjustments');
 const a=await render(1);assert.equal(a.boost+a.soft,0);
 const b=await render(1,{},1);assert.equal(a.image,b.image);assert.notEqual(a.preview,b.preview);
 const changed=await render(1,{outer:97,inner:0,profile:0,sky:3,black:10,white:40});
 assert.notEqual(a.image,changed.image);
 const curves=await render(1,{inY1:10,inY2:65,inY3:147,inY4:188});
 assert.notEqual(curves.image,a.image);
 s.export('ps');
 const tuned=JSON.parse(fs.readFileSync(file('output.json')));
 assert.equal(tuned.plan.inner[2][1],65);assert.equal(tuned.boost+tuned.soft,0);
 await assert.rejects(render(1,{inY1:24,inY2:2,inY3:145,inY4:200}));
 // 200% shrink strength, ACR free-point cascade, star blend mode, and liveCurve preview
 const hi100=await render(1,{inner:100,outer:100});
 const hi200=await render(1,{inner:200,outer:200});
 assert.notEqual(hi100.image,hi200.image);
 const acrRes=await s.render({...quick,manual:true,step:1,detail:{inner:150,outer:150,sblend:1},inCurve:[[0,0],[90,32],[255,255]]});
 assert.ok(Array.isArray(acrRes.maskOpt)&&acrRes.maskOpt.length===5);
 const acrAltBlend=await s.render({...quick,manual:true,step:1,detail:{inner:150,outer:150,sblend:2},inCurve:[[0,0],[90,32],[255,255]]});
 assert.notEqual(hash(s.current.composite),hash(fs.readFileSync(file('before.rgb'))));
 const live=s.liveCurve({inner:150,outer:150,sblend:2,inCurve:[[0,0],[90,32],[255,255]],rect:[0,0,w,h],maxDim:400});
 assert.equal(live.kind,'live');assert.equal(fs.readFileSync(file('live.rgb')).length,live.outW*live.outH*3);
 const c=await render(2);assert.ok(c.boost>0 && !c.soft);
 const preBoostCheck=await s.render({...quick,manual:true,step:2,compare:true,detail:{}});
 assert.ok(preBoostCheck.preBoostVersion>0);
 assert.equal(hash(fs.readFileSync(file('preBoost.rgb'))),a.preview);
 assert.notEqual(c.image,a.image);
 const mild=await render(2,{limit:5,core:15,layers:1});
 assert.equal(mild.boost,5);assert.notEqual(mild.image,c.image);
 const adapt=await render(2,{limit:0,cut:15});
 const manualHigh=await render(2,{limit:2500,cut:15});
 assert.equal(adapt.boost,manualHigh.boost);assert.ok(adapt.boost>=c.boost);
 const normal=await render(3);assert.equal(normal.image,original);
 const blank=await render(3,{blackMask:1,follow:1});
 assert.equal(blank.image,a.image);
 s.export('ps');assert.ok(JSON.parse(fs.readFileSync(file('output.json'))).blackMask);
 assert.equal(fs.readFileSync(file('mask-0.bin')).some(Boolean),false);
 assert.equal((await render(3,{follow:1,opacity:0})).image,a.image);
 assert.equal((await render(3,{amount:0})).image,c.image);
 const outputs=new Set();
 for(const [amount,size,swell] of grades)outputs.add((await render(3,{amount,size,swell})).image);
 assert.deepEqual(grades,Object.values(E.FILTER_GRADES).map(g=>[g.amt,g.size,g.swell]));
 assert.equal(outputs.size,4);
 for(const model of [0,1])outputs.add((await render(3,{model,amount:270})).image);
 assert.equal(outputs.size,6);
 const x=await render(3,{follow:1,limit:22});
 const y=await render(3,{follow:1,limit:10});
 assert.ok(x.soft>0&&x.image!==y.image);
 assert.equal((await render(3,{follow:1,limit:22})).image,x.image);
 await assert.rejects(render(3,{layers:11}));
 const z=await render(3,{layers:4,amount:340,size:134,swell:130,follow:1,bmode:1});
 assert.ok(z.boost>0&&z.soft>0);
 // Verify Plugin 0.8.9 sync: tight vs full coreStyle, coreStrength, coreBlend, and CPU vs GPU bit-exactness
 const stTight=await render(2,{coreStyle:0,layers:3,core:0,keep:60});
 const stFull=await render(2,{coreStyle:1,layers:5,core:115,keep:55});
 assert.notEqual(stTight.image,stFull.image);
 const f0=await render(3,{amount:340,size:134,swell:130,coreStrength:0,coreBlend:60});
 const f60=await render(3,{amount:340,size:134,swell:130,coreStrength:60,coreBlend:0});
 const f60b=await render(3,{amount:340,size:134,swell:130,coreStrength:60,coreBlend:100});
 assert.notEqual(f0.image,f60.image);
 assert.notEqual(f60.image,f60b.image);
 // Verify CPU vs OpenCL GPU parity for BOTH tight and full core styles!
 for(const [label,detail] of [['tight',{coreStyle:0,layers:3,core:45,keep:60,amount:340,size:134,swell:130,coreStrength:60,coreBlend:60}],
   ['full',{coreStyle:1,layers:5,core:115,keep:55,amount:340,size:134,swell:130,coreStrength:100,coreBlend:80}]]){
  s.stage=null;const cpu=await s.render({...quick,manual:true,step:3,detail,gpu:false});
  const cpuBuf=new Uint16Array(s.current.composite);
  s.stage=null;const gpu=await s.render({...quick,manual:true,step:3,detail,gpu:true});
  if(gpu.gpu){
   let maxDiff=0;
   for(let i=0;i<cpuBuf.length;i++)maxDiff=Math.max(maxDiff,Math.abs(cpuBuf[i]-s.current.composite[i]));
   assert.ok(maxDiff<=1,label+' CPU vs GPU maxDiff='+maxDiff);
   console.log('PASS GPU parity ('+label+', '+gpu.gpu+'): maxDiff='+maxDiff);
  }
 }
 // A stale render is never accepted into history. No additional render is
 // required to obtain the exact pre-softening image on CPU or GPU.
 for(const gpu of [false,true]){
  const opts={...quick,gpu,compare:true,deferHistory:true};
  const count=s.history.entries.length;
  const first=await s.render(opts);
  const compare=hash(fs.readFileSync(file('preSoft.rgb')));
  assert.notEqual(compare,hash(fs.readFileSync(file('after.rgb'))));
  const next=await s.render({...opts,soft:75,coreStrength:120});
  assert.equal(next.preSoftVersion,first.preSoftVersion);
  await s.render({...opts,soft:0});
  assert.equal(hash(fs.readFileSync(file('after.rgb'))),compare);
  const changed=await s.render({...opts,boost:gpu?87:82});
  assert.notEqual(changed.preSoftVersion,first.preSoftVersion);
  assert.notEqual(hash(fs.readFileSync(file('preSoft.rgb'))),compare);
  assert.equal(s.history.entries.length,count);
  s.commitHistory();
  assert.equal(s.history.entries.length,count+1);
  assert.throws(()=>s.commitHistory());
 }
 const dup={...quick,soft:61};
 await s.render(dup);const index=s.history.active;
 await s.render(quick);await s.render(dup);
 const n=s.history.entries.length;
 await s.render({...dup,historyIndex:index});
 assert.equal(s.history.active,index);assert.equal(s.history.entries.length,n);
 console.log('PASS preSoft cache, stale render suppression and repeated history selection');
 // Re-render z as final state for output.cjs and history reopen verification
 const zFinal=await render(3,{layers:4,amount:340,size:134,swell:130,follow:1,bmode:1});
 s.export('ps');
 const plan=JSON.parse(fs.readFileSync(file('output.json')));
 assert.equal(plan.layers,4);assert.equal(plan.boostBlend,'linearDodge');
 const fresh=await Session.open(dir);await fresh.render({},true);
 assert.equal(hash(fresh.current.composite),zFinal.image);
 console.log('PASS stage isolation, density, masks, 0.8.9 tight/full/coreStrength/coreBlend, GPU parity, aperture grades, three models, follow cache, native export, history');
 console.log(dir);
})().catch(e=>{console.error(e);process.exitCode=1});
