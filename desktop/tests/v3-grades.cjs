// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const a=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const E=require('../../plugin/engine.js'),{Session,controls,grades}=require('../worker.cjs');
const {makeSky}=require('./sky.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'grades-'));
process.env.STARSOFT_DATA_ROOT=path.join(root,'private-cache');
const sample=Array.from({length:1000},(_,i)=>({power:Math.exp(i/160),r:2,sigma:2,x:i,y:1,trust:1,keep:.6}));
const weights=[10,45,80,105,135],copy=JSON.stringify(sample);
const graded=E.gradeField(sample,weights);
a.equal(graded.length,1000);
a.ok(graded[0].keep<.6&&graded.at(-1).keep>.92);
for(let i=1;i<graded.length;i++)a.ok(graded[i].keep>=graded[i-1].keep-1e-10);
const scaled=E.gradeField(sample.map(s=>({...s,power:s.power*17})),weights);
for(let i=0;i<sample.length;i++)a.ok(Math.abs(scaled[i].keep-graded[i].keep)<1e-10);
a.equal(JSON.stringify(sample),copy);
a.deepEqual(E.gradeField(sample,Array(5).fill(100)),sample);
for(const n of [0,1,2,6,80])a.ok(E.gradeField(sample.slice(0,n).map(s=>({...s,power:1})),weights).every(s=>s.keep>=0&&s.keep<=1));
const broad=E.gradeField([{x:10,y:10,sigma:2,r:4,power:100,keep:.9,trust:1}],[0,20,50,80,110]);
const broadMask=E.protectionTile(broad,{x:0,y:0,w:21,h:21});
a.ok(broadMask[10*21+13]>22000&&broadMask[10*21+13]<39000,'preserve part of the shoulder, retain shrink response');
a.equal(broadMask[10*21+10],0);
a.equal(broadMask[0],65535);
const rgb=[.31,.55,1];
a.deepEqual(E.toneColor(rgb,0,0),rgb);
a.ok(E.toneColor(rgb,50,0)[0]>.31);
a.notDeepEqual(E.toneColor(rgb,0,28),rgb);
const core={x:4,y:4,r:2,clipPeak:1,color:rgb,quality:1,trust:1,skyRGB:[.04,.06,.07]};
const box={x:0,y:0,w:9,h:9},blank=new Uint16Array(9*9*3).fill(65535);
const mild=E.coreCorrection(E.colorCores([core],65,65),box,blank);
const full=E.coreCorrection(E.colorCores([core],100,65),box,blank);
a.ok(mild[120]>0&&mild[120]<full[120]*.2,'preserve a near-white centre at the recommended setting');
a.ok(mild[120]<mild[123],'increase the colour smoothly towards the measured shoulder');
a.equal(E.colorCores([{...core,whitePeak:.41}],90,80).length,0);
const pass=E.colorCores([core],70,60);
const delta=E.coreCorrection(pass,box,blank);
a.ok(delta[120]>delta[121]&&delta[121]>delta[122]&&delta[122]===0);
a.equal(delta[0],0);
a.deepEqual(E.coreCorrection([...pass,...pass],box,blank),delta);
a.equal(E.coreCorrection(pass,box,blank.map(()=>2700)).some(Boolean),false);
for(const mod of [{quality:0},{quality:.1},{color:null},{color:[1,1,1]},{trust:0},{clipPeak:.78}])a.equal(E.colorCores([{...core,...mod}],95,30).length,0);
a.deepEqual(E.colorCores([core],0,80),[]);
// A grade-4 saturated plateau can extend well past the measured input radius.
// Fading the correction too soon produces a dark trough around 0.8 r and an outer ring.
const wide={x:0,y:0,w:181,h:1};
const plateau=new Uint16Array(3*wide.w);
for(let x=0;x<wide.w;x++){
 const r=Math.abs(x-90)/20;
 for(let c=0;c<3;c++)plateau[3*x+c]=Math.round(65535*(.25+.75*Math.exp(-Math.pow(r/[2.04,2.20,2.42][c],6))));
}
const col=E.coreCorrection(E.colorCores([{...core,x:90,y:0,r:20,power:1300}],65,65),wide,plateau);
for(let x=91;x<wide.w;x++)for(let c=0;c<3;c++){
 const i=3*x+c;
 a.ok(plateau[i]-col[i]<=plateau[i-3]-col[i-3]+8,'non-monotone shoulder at '+(x-90)+' channel '+c);
}
const params={shrink:50,boost:50,soft:50,range:112,sat:100,gpu:false,compare:true};
const detail={amount:grades[1][0],size:grades[1][1],swell:grades[1][2]};
const same=(x,y)=>a.ok(x.byteLength===y.byteLength&&Buffer.from(x.buffer,x.byteOffset,x.byteLength).equals(Buffer.from(y.buffer,y.byteOffset,y.byteLength)));
async function main(){
 const dir=path.join(root,'image');makeSky(dir);
 const f=path.join(dir,'in-0.bin'),src=fs.readFileSync(f);
 for(const x0 of [160,480])for(let y=117;y<=123;y++)for(let x=x0-3;x<=x0+3;x++)
  if(Math.hypot(x-x0,y-120)<2.45)for(let c=0;c<3;c++)src.writeUInt16LE(65535,6*(640*y+x)+c*2);
 fs.writeFileSync(f,src);
 const s=await Session.open(dir);
 const run=async(d={},o={})=>{
  await s.render({...params,detail:{...detail,...d},step:3,manual:true,...o});
  return s.current.composite.slice();
 };
 const base=await run();
 same(await run({graded:0,magMain:0,rescue:0}),base);
 const grade=await run({graded:1});
 a.ok(grade.some((v,i)=>v!==base[i]));
 same(await run({graded:1,magMain:100,magBright:100,magMiddle:100,magFine:100,magDust:100}),base);
 const color=await run({rescue:75,colorBlend:70});
 for(const x of [160,480]){
  const i=3*(640*120+x);
  console.log('core',x,'before',base.slice(i,i+3),'after',color.slice(i,i+3));
  a.ok(x===160?color[i]<base[i]&&color[i+2]===base[i+2]:color[i+2]<base[i+2]&&color[i]===base[i]);
 }
 a.ok(color.every((v,i)=>v<=base[i]));
 s.export('ps');
 const plan=JSON.parse(fs.readFileSync(s.file('output.json')));
 a.equal(plan.halos.at(-1).blend,'subtract');
 const mask={kind:'point',source:'only',include:[s.index.snap(160,120).key],cx:160/640,cy:120/480,rx:.04,ry:.04,id:'temp',polarity:'replace',...detail,warmth:60,hue:14};
 const tint=await run({}, {localMasks:[mask]});
 a.ok(tint.some((v,i)=>v!==base[i]));
 a.equal(tint[3*(640*120+480)],base[3*(640*120+480)]);
 await a.rejects(run({magMain:-1}));await a.rejects(run({colorBlend:110}));await a.rejects(run({}, {localMasks:[{...mask,hue:80}]}));
 await s.render({...params,graded:true,rescue:true});
 a.equal(s.history.version,3);
 const quick=s.current.composite.slice();
 same(await run({graded:1,rescue:65}),quick);
 await run({rescue:75,colorBlend:70});
 const restored=await Session.open(dir);
 await restored.render({gpu:false},true);same(restored.current.composite,color);
 process.env.STARSOFT_LOW_MEMORY='1';
 const low=await Session.open(dir);await low.render({gpu:false},true);low.export('tiff');
 const pixels=fs.readFileSync(low.file('composite.u16'));same(pixels,color);
 console.log('Five-band scale invariance, cold/warm shoulders, confidence fallback, PS subtraction, quick, saved state and streamed export passed',root);
}
main().catch(e=>{console.error(e);process.exitCode=1});