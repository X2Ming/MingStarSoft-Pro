// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const E=require('../../plugin/engine.js'),{Session}=require('../worker.cjs'),{makeSky}=require('./sky.cjs');
const box={x:0,y:0,w:240,h:240};
const opt={model:'filter',amount:4.8,range:1.94,coreSwell:1.4,coreStrength:.71,coreBlend:.6,
 blendMode:'screen',starSat:1.66,tint:.85,repairHalo:true};
const stars=[{x:120,y:120,r:9.9,p:.96,score:9,reference:{power:830,color:[1,.63,.39],trust:1,quality:.93},
 select:1,color:[1,.63,.39],ha:0,reliability:.98,rangeScale:1}];
const paint=extra=>E.paint(stars,box,{...opt,...extra}).rgb;
const delta=(a,b)=>{let v=0;for(let j=0;j<a.length;j++)v=Math.max(v,Math.abs(a[j]-b[j]));return v};
for(const preset of [{coreStrength:0},{coreStrength:1},{coreStrength:1.4},{coreBlend:0}]){
 assert.equal(delta(paint(preset),paint({...preset,coreBridge:false})),0);
}
const current=paint({}),old=paint({coreBridge:false});
const transient=paint({interactive:true}),drawError=delta(current,transient);
assert.ok(drawError<=257,'draft optical error '+drawError);
assert.ok(delta(current,paint({}))===0,'draft changed final output');
console.log('draft peak error (16-bit)',drawError);
assert.ok(delta(current,old)>100);
for(let r=0;r<105;r++){
 const j=3*(120*240+120+r);
 for(let c=0;c<3;c++){
  if(r>35)assert.equal(current[j+c],old[j+c],'outer colour changed');
  if(r)assert.ok(current[j+c]<=current[j-3+c]+1,'profile reversal at '+r);
 }
}
// The screenshot pair has a compact warm star, a wide wing and different
// core gains. Correct its inner shoulder only, never the far wing.
for(const strength of [.35,.96]){
 const star={...stars[0],r:4.56,p:.76,reference:{...stars[0].reference,power:72},wingSamples:[.04,0,0]};
 const o={...opt,coreStrength:strength,coreSwell:1.12,range:2.02,amount:6.09};
 const image=extra=>E.paint([star],box,{...o,...extra}).rgb;
 const before=image({}),after=image({shoulderFit:true});
 assert.ok(delta(before,after)>100);
 for(let r=1;r<70;r++)for(let c=0;c<3;c++){
  const i=3*(120*240+120+r)+c;
  assert.ok(after[i-3]>=after[i],'warm reversal');
  if(r>=13)assert.equal(before[i],after[i],'shoulder escaped');
 }
 for(const safe of [{range:1.58},{coreBlend:0},{coreStrength:0},{repairHalo:false}]){
  assert.equal(delta(image(safe),image({...safe,shoulderFit:true})),0);
 }
}
async function main(){
 const dir=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'optics-'));
 process.env.STARSOFT_DATA_ROOT=path.join(dir,'data');makeSky(dir);
 const settings={step:3,manual:true,shrink:50,boost:50,soft:50,range:112,sat:100,gpu:false,
  detail:{model:2,swell:140,coreStrength:71,coreBlend:60,amount:480,size:194,threshold:19,follow:0,sat:166,tint:85,rescue:0}};
 const s=await Session.open(dir);
 await s.render(settings);
 const fresh=s.current.composite.slice();
 assert.equal(s.history.version,5);assert.equal(s.current.o.coreBridge,true);assert.equal(s.current.o.shoulderFit,true);
 const hist=structuredClone(s.history);hist.version=4;
 delete hist.entries[0].settings.shoulderFit;
 fs.writeFileSync(s.file('history.json'),JSON.stringify(hist));
 const u4=await Session.open(dir);
 await u4.render({gpu:false},true);
 assert.ok(!u4.current.fo.shoulderFit&&u4.current.o.coreBridge);
 assert.ok(delta(fresh,u4.current.composite)>0);
 hist.version=3;
 delete hist.entries[0].settings.coreBridge;
 delete hist.entries[0].settings.shoulderFit;
 fs.writeFileSync(s.file('history.json'),JSON.stringify(hist));
 const prior=await Session.open(dir);
 await prior.render({gpu:false},true);
 assert.equal(prior.current.fo.coreBridge,false);
 const legacy=prior.current.composite.slice();
 await prior.render({...settings,frame:prior.current.frame});
 assert.equal(delta(prior.current.composite,fresh),0);
 assert.ok(delta(legacy,fresh)>0);
 const reload=await Session.open(dir);
 await reload.render({gpu:false},true);
 assert.equal(delta(reload.current.composite,fresh),0);
 assert.equal(reload.history.entries.length,2);
 await reload.render({gpu:false,historyIndex:0,restoreEntry:true,frame:reload.current.frame});
 assert.equal(delta(reload.current.composite,legacy),0);
 const filters=[{step:2,id:'first'},{step:2,id:'second',detail:{opacity:32}},{step:3,id:'halo'}];
 await s.render({...settings,filters,compare:true,forceFull:true});
 const cpu=s.current.composite.slice();
 const display=fs.readFileSync(s.file('after.rgb'));
 const gpuState=await s.render({...settings,filters,gpu:true,compare:true,forceFull:true});
 const max=delta(cpu,s.current.composite);
 assert.ok(max<=1,'GPU maximum difference '+max);
 assert.ok(delta(display,fs.readFileSync(s.file('after.rgb')))<=1,'GPU display');
 s.configureGpu(false);
 console.log('PASS partial strength, no reversal, outer wing, zero/default, v3 restore, v5 save, undo, multi-boost',gpuState.gpu||'CPU fallback','maxDiff',max);
}
main().catch(e=>{console.error(e);process.exitCode=1});
