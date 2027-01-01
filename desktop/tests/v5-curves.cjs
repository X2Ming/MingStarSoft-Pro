// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const E=require('../../plugin/engine.js'),{Session}=require('../worker.cjs'),{makeSky}=require('./sky.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'curves-'));
process.env.STARSOFT_DATA_ROOT=path.join(root,'data');
const first=[[0,0],[100,38],[230,180],[255,255]],second=[[0,0],[74,19],[255,255]];
const controls={inner:105,outer:135,sblend:1,profile:2,graded:1,magMain:95,magBright:125,magMiddle:165,
 curveGraded:1,curveMagMain:24,curveMagBright:35,curveMagMiddle:10};
const base={manual:true,zoneMasks:[{id:'zone',kind:'point',cx:.25,cy:.25,rx:.24,ry:.24,lm:100,chr:100,df:60,op:100,polarity:'add'}],step:1,shrink:50,boost:50,soft:50,range:112,sat:100,gpu:false,detail:controls};
const legacy={...base,inCurve:first,outCurve:second};
const mode=(x,y=x,d={})=>({...legacy,detail:{...controls,inCurveMode:x,outCurveMode:y,...d}});
const rect=[0,0,640,480];
const original=dir=>Buffer.concat([0,256].map(y=>fs.readFileSync(path.join(dir,'in-'+y+'.bin'))));
const bytes=a=>Buffer.from(a.buffer,a.byteOffset,a.byteLength);
const same=(a,b,n)=>assert.ok(a.equals(b),n);
const diff=(a,b,n)=>assert.ok(!a.equals(b),n);
function checkBands(){
 const stars=[0,.25,.5,.75,1].map(zone=>({zone,power:10,keep:.25,trust:1}));
 const g=E.gradeField(stars,[0,0,0,0,0],[1,2,3,4,5],[100,100,100,100,100]);
 assert.deepEqual(g.map(s=>s.keep),[.25,.4375,.625,.8125,1]);
}
async function test(stream){
 process.env.STARSOFT_LOW_MEMORY=stream?'1':'0';
 const dir=path.join(root,stream?'bands':'memory');makeSky(dir);
 process.env.STARSOFT_DATA_ROOT=path.join(dir,'data');
 const s=await Session.open(dir);
 const out=async input=>{
  await s.render(input);
  if(!stream)return Buffer.from(bytes(s.current.composite));
  s.export('tiff');return fs.readFileSync(s.file('composite.u16'));
 };
 const old=await out(legacy);
 assert.equal(s.current.o.detail.inCurveMode,2);
 assert.equal(s.history.version,3);
 same(old,await out(mode(2)),'legacy');
 const slider=await out(mode(0));
 same(slider,await out(base),'inactive curves applied');
 same(slider,await out(mode(0,0,{curveMagBright:175,curveGraded:0})),'custom grades leaked');
 const custom=await out(mode(1));
 const stage=s.stage.id;
 same(custom,await out(mode(1,1,{inner:0,outer:200,magMiddle:12,graded:0,inY2:88})),'slider leaked');
 assert.equal(s.stage.id,stage);
 diff(slider,custom,'must differ');
 diff(custom,old,'composed custom');
 diff(old,slider,'legacy curve ignored');
 diff(custom,await out(mode(1,1,{curveGraded:0})),'no custom brightness response');
 diff(slider,await out(mode(0,0,{graded:0})),'no slider brightness response');
 same(original(dir),await out({...mode(1),inCurve:null,outCurve:null}),'identity must leave 16-bit pixels intact');
 const mixed=mode(1,0);
 const a=await out(mixed);
 same(a,await out({...mode(1,0,{inner:5}),outCurve:first}),'mixed leaked');
 diff(a,await out(mode(0,1)),'swapping regions had no effect');
 await out(mixed);
 const history=s.history.entries.length;
 s.liveCurve({...mixed.detail,...mixed,rect,maxDim:640});
 same(fs.readFileSync(s.file('live.rgb')),fs.readFileSync(s.file('after.rgb')),'live mixed');
 const draft=async o=>{await s.draft({...o,rect});return fs.readFileSync(s.file('live.rgb'))};
 const drag=await draft({...mixed,inCurve:second});
 same(drag,await draft({...mode(1,0,{inner:192}),inCurve:second}),'dormant slider draft');
 diff(drag,await draft({...mixed,inCurve:null}),'curve draft');
 const mask=await draft({...mode(1,0,{curveMagMain:0}),view:2});
 for(let j=0;j<mask.length;j+=3)assert.ok(mask[j]===mask[j+1]&&mask[j]===mask[j+2],'protection draft not gray');
 assert.equal(s.history.entries.length,history);
 s.export('ps',true);
 const meta=JSON.parse(fs.readFileSync(s.file('output.json'),'utf8'));
 assert.deepEqual(meta.plan.inner,first);
 assert.deepEqual(meta.userCurves,{inner:null,outer:null},'second PS adjustment');
 const filters=[{step:1,id:'one',detail:mixed.detail,inCurve:first,outCurve:second,masks:[{id:'p',kind:'point',cx:.33,cy:.3,rx:.23,ry:.21,polarity:'exclude'}]},
  {step:1,id:'two',selected:true,detail:mode(0,1).detail,inCurve:second,outCurve:first}];
 const rows=await out({...base,filters});
 const recipe=s.preset({op:'save',scope:'both',positions:true,name:'Switch'}).item;
 const p=s.preset({op:'apply',id:recipe.id,revision:recipe.revision});
 assert.deepEqual(p.settings.filters,s.current.o.filters,'preset changed a layer');
 assert.equal(s.history.version,5);
 const reload=await Session.open(dir);
 await reload.render({gpu:false},true);reload.export('tiff');
 same(rows,fs.readFileSync(reload.file('composite.u16')),'v5 restore');
 await reload.render({historyIndex:0,restoreEntry:true,gpu:false});
 reload.export('tiff');same(old,fs.readFileSync(reload.file('composite.u16')),'v3 undo');
 console.log('PASS slider, custom, identity, legacy, mixed, grades, live, draft, mask, PS, v5, preset',stream?'bands':'memory');
 return [slider,custom,a,rows];
}
async function main(){
 checkBands();
 const one=await test(false),two=await test(true);
 one.forEach((b,i)=>same(b,two[i],'16-bit band mismatch '+i));
 console.log('PASS 16-bit parity');
}
main().catch(e=>{console.error(e.stack.slice(0,1250));process.exitCode=1});
