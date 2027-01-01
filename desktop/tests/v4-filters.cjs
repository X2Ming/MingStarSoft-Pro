// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {Session}=require('../worker.cjs'),{makeSky}=require('./sky.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'filters-'));
process.env.STARSOFT_DATA_ROOT=path.join(root,'data');
const point={kind:'point',id:'p',cx:.25,cy:.25,rx:.16,ry:.16,op:100,df:40,lm:100,chr:100};
const line={...point,kind:'line',id:'l',cy:.45,gap:.1};
const minus=m=>({...m,id:'x'+m.id,polarity:'exclude'});
const defaults={shrink:50,boost:50,soft:50,range:112,sat:100,manual:true,step:1,gpu:false,picker:true,
 detail:{inner:112,outer:112,profile:3,sky:0,cut:15,threshold:15,grade:0,amount:240,opacity:75}};
const layer=(step,id,masks=[],extra={})=>({id,step,name:id,masks,...extra});
const plane=(s,name)=>Buffer.concat([0,256].map(y=>fs.readFileSync(s.file(name+'-'+y+'.bin'))));
const bytes=a=>Buffer.from(a.buffer,a.byteOffset,a.byteLength);
const read16=b=>new Uint16Array(b.buffer,b.byteOffset,b.byteLength/2);
function same(a,b){assert.ok(bytes(a).equals(bytes(b)),'16-bit pixels differ')}
function near(a,b,x,y,r=14){
 let n=0;
 for(let j=y-r;j<=y+r;j++)for(let i=x-r;i<=x+r;i++)for(let c=0;c<3;c++){
  const k=3*(640*j+i)+c;n=Math.max(n,Math.abs(a[k]-b[k]));
 }
 return n;
}
async function render(s,step,filters,extra={}){
 await s.render({...defaults,step,filters,...extra});
 if(!s.bands)return s.current.composite;
 s.export('tiff');
 return read16(fs.readFileSync(s.file('composite.u16')));
}
async function shrink(s){
 const run=(masks,extra={})=>render(s,1,[layer(1,'A',masks,extra)]);
 const original=await run([],{on:false}),global=await run([]);
 same(global,await render(s,1,[]));
 assert.ok(near(original,global,160,120)>100);
 const positive=await run([point]),negative=await run([minus(point)]);
 for(let i=0;i<original.length;i++)assert.ok(Math.abs(positive[i]+negative[i]-original[i]-global[i])<=1,'complement');
 assert.equal(near(positive,original,480,120),0);assert.equal(near(positive,global,160,120),0);
 assert.equal(near(negative,global,480,120),0);assert.equal(near(negative,original,160,120),0);
 same(global,await run([{...point,on:false}]));
 same(original,await run([{...point,op:0}]));
 same(positive,await run([point,{...point,id:'p2'}]));
 const mix=await run([line,minus({...point,cy:.75})]);
 assert.equal(near(mix,original,160,360),0);assert.equal(near(mix,global,480,360),0);
 same(mix,await run([minus({...point,cy:.75}),line]));
 const layers=[layer(1,'A',[point]),layer(1,'B',[line],{detail:{inner:40,outer:86},opacity:47})];
 const a=await render(s,1,layers),len=s.history.entries.length;
 const focus=layers.map((f,i)=>({...f,selected:i===1}));
 same(a,await render(s,1,focus));assert.equal(s.history.entries.length,len);
 assert.equal(near(a,positive,160,120),0);assert.ok(near(a,original,480,360)>25);
 s.liveCurve({...s.current.o.detail,rect:[0,0,640,480],maxDim:640});
 assert.ok(fs.readFileSync(s.file('live.rgb')).equals(fs.readFileSync(s.file('after.rgb'))),'live curve');
 s.export('ps',true);
 const meta=JSON.parse(fs.readFileSync(s.file('output.json')));
 assert.deepStrictEqual(meta.shrinks.map(f=>f.name),['A','B']);
 const out=read16(plane(s,'raw'));
 for(const p of meta.shrinks){
  const rgb=read16(plane(s,p.key)),mask=read16(plane(s,p.mask));
  for(let j=0;j<out.length;j++)out[j]=Math.round(out[j]+(rgb[j]-out[j])*mask[j/3|0]/65535);
 }
 for(let j=0;j<out.length;j++)assert.ok(Math.abs(out[j]+sBg(s,j)-a[j])<=2,'PS curve stack');
 assert.equal(s.history.version,4);
 s.liveMask({scope:true,zoneMasks:[point],maxDim:640});
 const view=fs.readFileSync(s.file('live-mask.gray'));
 assert.equal(view[120*640+160],255);assert.equal(view[120*640+480],0);
 return a;
}
let bg;
function sBg(s,j){if(!bg)bg=read16(plane(s,'bg'));return bg[j]}
async function starLayers(s,step){
 const off=[layer(2,'boost',[],{on:false})];
 const run=(masks,extra={})=>render(s,step,[...(step===3?off:[]),layer(step,'A',masks,extra)]);
 const original=await run([],{on:false}),global=await run([]);
 assert.ok(near(original,global,160,120)>100,'global effect '+step);
 const a=await run([point]),negative=await run([minus(point)]);
 assert.equal(near(a,original,480,120),0,'outside point '+step);
 assert.equal(near(a,global,160,120),0,'inside point '+step);
 assert.equal(near(negative,original,160,120),0,'inside exclusion '+step);
 assert.equal(near(negative,global,480,120),0,'outside exclusion '+step);
 const remaining=s.current.hits.find(row=>!row.id).stars;
 assert.ok(remaining.some(([x,y])=>Math.hypot(x-480,y-120)<4),'combined preview omits unmasked stars');
 assert.ok(!remaining.some(([x,y])=>Math.hypot(x-160,y-120)<4),'combined preview includes excluded star');
 same(global,await run([{...point,on:false}]));
 same(a,await run([point,{...point,id:'p2'}]));
 const both=await run([line,minus({...point,cy:.75})]);
 assert.equal(near(both,original,160,360),0);assert.equal(near(both,global,480,360),0);
 same(both,await run([minus({...point,cy:.75}),line]));
 const half=await run([point],{opacity:50});
 for(let j=0;j<half.length;j++)assert.ok(Math.abs(2*half[j]-original[j]-a[j])<=2,'linear filter opacity '+step);
 const layers=[...(step===3?off:[]),layer(step,'A',[point]),layer(step,'B',[line],{detail:step===3?{amount:125,sat:146}:{layers:7,core:80},opacity:57})];
 const stack=(await render(s,step,layers)).slice();
 assert.equal(near(stack,a,160,120),0);assert.ok(near(stack,a,480,360)>10);
 const current=s.current.o;
 const moved=structuredClone(current);
 moved.filters.find(f=>f.id==='A').masks[0].cx=.75;
 const history=s.history.entries.length;
 await s.liveHits(moved);
 if(step===3)await s.liveSoft({...moved,rect:[0,0,640,480]});
 assert.equal(s.history.entries.length,history);
 assert.ok(fs.readFileSync(s.file('hits.bin')).readUInt32LE()===1);
 s.inspect({rect:[0,0,640,480]});
 assert.ok(bytes(stack).equals(fs.readFileSync(s.file('inspect.u16'))),'native matches TIFF');
 s.export('ps',true);
 const meta=JSON.parse(fs.readFileSync(s.file('output.json')));
 assert.equal((step===2?meta.boosts:meta.halos).length,2);
 const live=step===3?fs.readFileSync(s.file('live.rgb')):null;
 await s.render({...moved,frame:s.current.frame});
 if(live)assert.ok(live.equals(fs.readFileSync(s.file('after.rgb'))),'live soft exact');
 const reload=await Session.open(s.folder);
 await reload.render({gpu:false},true);
 assert.ok(fs.readFileSync(s.file('after.rgb')).length===640*480*3);
 const restored=await render(s,step,layers);
 same(restored,stack);
 return stack;
}
async function main(){
 const results=[];
 for(const stream of [false,true]){
  process.env.STARSOFT_LOW_MEMORY=stream?'1':'0';
  const dir=path.join(root,stream?'stream':'memory');makeSky(dir);
  const s=await Session.open(dir);
  const shrinkPixels=await shrink(s);
  const boostPixels=await starLayers(s,2);
  const softPixels=await starLayers(s,3);
  const all=[layer(1,'A',[point]),layer(1,'B',[line]),layer(2,'C',[point]),layer(2,'D',[line],{detail:{coreStyle:1,core:115}}),
   layer(3,'E',[point],{detail:{follow:1}}),layer(3,'F',[line],{detail:{sat:160,rescue:80}})];
  const allPixels=await render(s,3,all);
  assert.ok(s.current.softCount>0&&s.current.items.length>0);
  s.export('ps',true);
  assert.ok(JSON.parse(fs.readFileSync(s.file('output.json'))).edit.settings.filters.length===6);
  if(!stream){
   s.export('ps');
   const {createdLayers}=await require('./upoint.cjs').runPhotoshopMock(dir);
   const names=createdLayers.map(l=>l.name);
   assert.ok(names.includes('A')&&names.includes('B'));
   assert.equal(names.filter(n=>n.startsWith('星点强化')).length,2);
   assert.ok(names.some(n=>n.startsWith('E ·'))&&names.some(n=>n.startsWith('F ·')));
  }
  const original=s.current.o;
  for(const scope of ['both','local','global']){
   const preset=s.preset({op:'save',scope,name:'filters',positions:true}).item;
   assert.equal(preset.count,scope==='global'?0:6);
   const request={op:'apply',id:preset.id,revision:preset.revision};
   const data=s.preset(request).settings;
   assert.deepStrictEqual(data.filters,original.filters,'preset '+scope);
   if(scope==='both'){
    const source=s.sourceHash;
    try{
     s.sourceHash='different';
     assert.ok(s.preset(request).confirmation);
     const changed=s.preset({...request,confirm:true});
     assert.equal(changed.disabled,6);
     assert.ok(changed.settings.filters.every(f=>!f.masks[0].on&&!f.masks[0].anchor));
    }finally{s.sourceHash=source}
   }
  }
  const preset=s.preset({op:'save',scope:'both',name:'layout',positions:false}).item;
  const file=path.join(root,'data','presets-v1',preset.id+'.json');
  assert.ok(!fs.readFileSync(file,'utf8').includes('"cx"'),'positions leaked to recipe');
  const revised=s.preset({op:'apply',id:preset.id,revision:preset.revision});
  assert.deepStrictEqual(revised.settings.filters,original.filters);
  results.push([shrinkPixels,boostPixels,softPixels,allPixels]);
  console.log('PASS scope, complement, disabled, overlap, line, focus, live, PS',stream?'stream':'memory');
 }
 for(let i=0;i<results[0].length;i++)assert.ok(bytes(results[0][i]).equals(bytes(results[1][i])),'16-bit equivalence step '+(i+1));
 console.log('PASS 16-bit parity in',root);
}
main().catch(e=>{console.error(e.stack.slice(0,1400));process.exitCode=1});
