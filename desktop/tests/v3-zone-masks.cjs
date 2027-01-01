// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const a=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const {Session,cleanZoneMasks,applyZoneMasks}=require('../worker.cjs');
const {makeSky}=require('./sky.cjs'),E=require('../../plugin/engine.js');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'zone-'));
process.env.STARSOFT_DATA_ROOT=path.join(root,'store');
const point={id:'p',kind:'point',cx:.25,cy:.25,rx:.28,ry:.33,df:70,op:75,lm:100,chr:100};
const line={...point,id:'l',kind:'line',cy:.6,gap:.31,angle:.12,op:100,polarity:'exclude'};
const masks=[line,point],opts={manual:true,step:1,gpu:false,shrink:50,boost:50,range:112,sat:100,soft:50,
 detail:{inner:5,outer:90,profile:2,sky:0}};
const asBytes=v=>Buffer.from(v.buffer,v.byteOffset,v.byteLength);
function unit(){
 const f={w:900,h:900,gw:3,gh:3,lum:new Float32Array(9).fill(.8),previewRgb:new Uint8Array(27)};
 for(let i=0;i<9;i++)f.previewRgb.set([200,100,50],3*i);
 f.lum[3]=.2;f.previewRgb.set([30,180,80],3*5);
 const paint=(list,only=null)=>applyZoneMasks(new Float32Array(9).fill(.4),f,cleanZoneMasks(list),only);
 const p={...point,cx:.5,cy:.5,rx:.45,ry:.45,df:0,op:100};
 const l={...line,angle:0,cy:.5};
 a.equal(paint([p,l])[4],0);a.equal(paint([l,p])[4],1);
 a.equal(paint([{...p,op:50}])[4].toFixed(2),'0.70');
 a.equal(paint([p,l],'p')[0],0);a.equal(paint([p,l],'l')[7],1);
 a.equal(paint([{...p,on:false}],'p')[4],0);
 a.ok(paint([{...p,lm:0}],'p')[3]<.01);
 a.ok(paint([{...p,chr:0}],'p')[5]<.01);
 const green=paint([{...p,chr:0,sx:5/6,sy:.5}],'p');
 a.equal(green[5],1);a.ok(green[4]<.01);
 for(const invalid of [{op:101},{source:'only'},{model:2},{include:[]},{polarity:'replace'},{sx:1},{rx:-1},{angle:NaN},{cx:'0.3'}])
  a.throws(()=>cleanZoneMasks([{...point,...invalid}]));
 a.throws(()=>cleanZoneMasks([point,point]));
 a.throws(()=>cleanZoneMasks(Array.from({length:33},(_,i)=>({...point,id:String(i)}))));
}
function plane(s,key){return Buffer.concat([0,256].map(y=>fs.readFileSync(s.file(key+'-'+y+'.bin'))))}
async function open(name,w=640,h=480){
 const dir=path.join(root,name);makeSky(dir,w,h);
 return Session.open(dir);
}
async function main(){
 unit();
 const s=await open('memory');
 await s.render(opts);
 const original=s.current.composite.slice(),catGrid=s.cat.grid.slice(),saved=s.current.o;
 const oldStage=s.stage,prev=s.current,hist=JSON.stringify(s.history);
 const timing=[];
 const scratch={a:new Float32Array(catGrid.length),b:new Float32Array(catGrid.length)};
 for(const sky of [0,1,2,3])for(const smooth of [0,1,4,24]){
  const cfg={sky,skyBase:0,smooth,black:16,white:65,gamma:127,grad:46,zoneMasks:cleanZoneMasks(masks)};
  a.deepEqual(s.zoneGrid(cfg,null,scratch).grid,s.zoneGrid(cfg).grid,'live and committed float grid');
 }
 for(let i=0;i<24;i++){
  const start=performance.now();
  const info=s.liveMask({sky:3,skyBase:0,black:10+i,white:71,gamma:110,smooth:5,grad:22,zoneMasks:masks,maxDim:480});
  a.deepEqual(info,{kind:'liveMask',outW:480,outH:360});
  if(i>3)timing.push(performance.now()-start);
 }
 timing.sort((a,b)=>a-b);
 console.log('liveMask ms median',timing[10],'p95',timing[18],'peak',timing.at(-1));
 a.ok(timing[18]<50);
 s.liveMask({zoneMasks:masks,maxDim:640});
 const preview=fs.readFileSync(s.file('live-mask.gray'));
 a.equal(preview.length,640*480);
 a.strictEqual(s.stage,oldStage);a.strictEqual(s.current,prev);a.equal(JSON.stringify(s.history),hist);
 a.deepEqual(s.cat.grid,catGrid);
 await s.render({...opts,zoneMasks:masks,view:1});
 a.notEqual(s.stage.id,oldStage.id);a.equal(s.history.version,3);
 const {zone,star}=s.stage,full=s.current.composite.slice();
 a.notDeepEqual(full,original);
 let delta=0;for(let i=0;i<zone.length;i++)delta=Math.max(delta,Math.abs(preview[i]-Math.round(zone[i]/257)));
 a.ok(delta<=1);
 a.deepEqual(s.cat.grid,catGrid);
 s.export('ps');a.ok(plane(s,'zone').equals(asBytes(zone)));
 const preset=s.preset({op:'save',scope:'local',name:'zone',positions:true}).item;
 const apply=(t,confirm)=>t.preset({op:'apply',id:preset.id,revision:preset.revision,confirm});
 a.deepEqual(apply(s).settings.zoneMasks,s.current.o.zoneMasks);
 const other=await open('other',670,496);
 await other.render(opts);a.ok(apply(other).confirmation);
 const moved=apply(other,true);a.equal(moved.settings.step,1);
 a.ok(moved.settings.zoneMasks.every(m=>!m.on&&m.sx==null&&!m.source));
 const fresh=await Session.open(s.folder);
 await fresh.render({gpu:false},true);a.deepEqual(fresh.current.composite,full);
 await fresh.render(saved);a.deepEqual(fresh.current.composite,original);
 const legacy={...saved};delete legacy.zoneMasks;
 for(const version of [1,2,3]){
  const history={version,source:s.sourceHash,active:0,entries:[{at:'2026-12-25T00:00:00Z',parent:-1,settings:legacy}]};
  fs.writeFileSync(s.file('history.json'),JSON.stringify(history));
  const opened=await Session.open(s.folder);
  a.equal(opened.history.version,version);
  await opened.render({gpu:false},true);
  a.deepEqual(opened.current.composite,original,'legacy v'+version);
  a.ok(!opened.current.o.zoneMasks);
 }
 process.env.STARSOFT_LOW_MEMORY='1';
 const stream=await open('bands');stream.bands.rows=64;
 await stream.render(opts);
 const key=stream.bands.maskKey;
 const before=stream.bands.grid;
 stream.liveMask({sky:0,maxDim:1280,zoneMasks:masks,activeId:'p',solo:true});
 a.strictEqual(stream.bands.grid,before);
 await stream.render({...opts,zoneMasks:masks,view:1});
 a.notEqual(stream.bands.maskKey,key);
 a.ok(plane(stream,'star').equals(asBytes(star)));
 stream.export('ps');a.ok(plane(stream,'zone').equals(asBytes(zone)));
 stream.export('tiff');a.ok(fs.readFileSync(stream.file('composite.u16')).equals(asBytes(full)));
 const expected=E.renderMaskTile(stream.bands.grid,stream.cat.f,stream.box);
 a.deepEqual(expected,zone);
 console.log('PASS Lm/Chr, independent sample, solo, ordered zones, history, presets, CPU and bands exact 16-bit');
}
main().catch(e=>{console.error(e);process.exitCode=1});
