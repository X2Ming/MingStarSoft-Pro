// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const {Session}=require('../worker.cjs'),{makeSky}=require('./sky.cjs');
const base=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'library-'));
process.env.STARSOFT_DATA_ROOT=path.join(base,'data');
const opts={shrink:30,boost:50,soft:50,range:119,sat:100,manual:true,detail:{profile:2,graded:1,rescue:67,inner:30,outer:40},step:3};
const checkOut=(s)=>fs.readFileSync(s.file('after.rgb'));
async function load(suffix,w=640,h=480,modified=false){
 const dir=path.join(base,suffix);makeSky(dir,w,h);
 if(modified){const f=path.join(dir,'in-0.bin'),b=fs.readFileSync(f);b[0]^=1;fs.writeFileSync(f,b)}
 const s=await Session.open(dir);await s.render(opts);return s;
}
(async()=>{
 const s=await load('a');
 const id=s.index.snap(160,120).key;
 const m={id:'m1',kind:'point',cx:.25,cy:.25,rx:.0035,ry:.004,polarity:'replace',source:'only',include:[id],anchor:id,
  sx:.25,sy:.25,op:77,lm:25,df:10,warmth:17,hue:-24,model:2,amount:480,size:158,swell:160,group:'a',lock:0};
 const l={...m,id:'m2',kind:'line',cx:.56,cy:.45,angle:.334,gap:.153,source:'original',polarity:'exclude',exclude:[id],include:null};
 const b={...m,id:'b1',polarity:'add',source:'only'};
 await s.render({...opts,localMasks:[m,l],boostMasks:[b],inCurve:[[0,0],[106,88],[255,255]]});
 const orig=s.current.o,after=checkOut(s);
 const save=(name,scope,positions)=>s.preset({op:'save',name,scope,positions}).item;
 const both=save('全图 2 号 · 主星 4 号','both',true);
 const recipe=save('不带位置','both',false);
 const global=save('仅全局','global',true);
 const local=save('仅点线','local',false);
 const again=s.preset({op:'list'});
 assert.equal(again.items.length,4);assert.equal(s.history.entries.length,2);
 assert.equal(both.count,3);assert.equal(both.same,true);
 const fn=x=>path.join(process.env.STARSOFT_DATA_ROOT,'presets-v1',x.id+'.json');
 const json=fs.readFileSync(fn(recipe),'utf8');
 for(const key of ['cx','cy','gap','rx','ry','angle','sx','sy','anchor','include','exclude','group'])
  assert.ok(!json.includes('"'+key+'":'),'leaks '+key);
 assert.ok(!json.includes(id));
 const apply=(s,x,confirm=false)=>s.preset({op:'apply',id:x.id,revision:x.revision,confirm});
 await s.render(opts);
 const exact=apply(s,both);assert.deepEqual(exact.settings,orig);
 await s.render(exact.settings);assert.ok(checkOut(s).equals(after));
 const t=await load('b',640,480,true);
 const u=await load('c',850,507);
 for(const other of [t,u]){
  assert.equal(other.preset({op:'list'}).items.find(x=>x.id===both.id).same,false);
  const request=apply(other,both);assert.ok(request.confirmation&&!request.settings);
  const before=other.history.entries.length;
  const adapted=apply(other,both,true);assert.equal(adapted.disabled,3);
  for(const item of [...adapted.settings.boostMasks,...adapted.settings.localMasks]){
   assert.ok(!item.on&&!item.include&&!item.exclude&&!item.anchor&&item.sx==null&&item.sy==null);
  }
  assert.equal(adapted.settings.localMasks[0].source,'only');
  assert.equal(other.history.entries.length,before);
  await other.render(adapted.settings);assert.equal(other.history.entries.length,before+1);
 }
 const pin=t.index.snap(480,360).key;
 const target={...m,id:'target',include:[pin],anchor:pin,sx:.75,sy:.75,cx:.76,cy:.81,rx:.13,group:'current',amount:100,op:32};
 await t.render({...opts,localMasks:[target],detail:{profile:2,graded:0,rescue:32}});
 const merged=apply(t,recipe);
 const point=merged.settings.localMasks[0],line=merged.settings.localMasks[1];
 assert.equal(point.id,'target');assert.equal(point.anchor,pin);assert.equal(point.group,'current');assert.equal(point.cx,.76);
 assert.equal(point.amount,480);assert.equal(point.op,77);assert.ok(!line.on);assert.equal(merged.disabled,2);
 assert.equal(merged.settings.detail.rescue,67);
 const globals=apply(t,global).settings;
 assert.equal(globals.localMasks[0].op,32);assert.equal(globals.detail.rescue,67);
 const locals=apply(t,local).settings;
 assert.equal(locals.detail.rescue,32);assert.equal(locals.localMasks[0].op,77);
 assert.throws(()=>s.preset({op:'delete',id:'../outside',revision:local.revision}));
 assert.throws(()=>save('   ','local',false));
 fs.appendFileSync(fn(local),' ');
 assert.throws(()=>apply(s,local),/已变化/);
 fs.writeFileSync(fn(local),'not-json');
 const list=s.preset({op:'list'});assert.equal(list.items.length,3);assert.equal(list.ignored,1);
 s.preset({op:'delete',id:both.id,revision:both.revision});assert.ok(!fs.existsSync(fn(both)));
 console.log('PASS preset scopes, RGB, both mask stages, disabled missing slots, new ratio and same-size different scene, corruption and revision guards');
})().catch(e=>{console.error(e);process.exitCode=1});
