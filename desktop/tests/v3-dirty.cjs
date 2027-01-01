// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const a=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const {makeSky}=require('./sky.cjs'),{Session,grades}=require('../worker.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'dirty-'));
process.env.STARSOFT_DATA_ROOT=path.join(root,'data');
const lens=i=>({amount:grades[i-1][0],size:grades[i-1][1],swell:grades[i-1][2],model:2});
const detail={inner:25,outer:25,profile:2,coreStyle:1,opacity:40,core:115,keep:55,...lens(2)};
const opt={shrink:25,boost:40,soft:50,range:112,sat:100,step:3,manual:true,detail,picker:true,gpu:false,compare:true};
const m={kind:'point',id:'m',name:'edit',source:'inherit',cx:160.5/640,cy:120.5/480,rx:.035,ry:.035,lm:100,chr:100,df:0,polarity:'replace',...lens(4)};
const far={...m,cx:480.5/640,cy:360.5/480};
const add={...m,id:'other',polarity:'add',op:47,...lens(1)};
const v=(s,p)=>fs.readFileSync(s.file(p));
function compare(x,y,name){
 a.equal(x.byteLength,y.byteLength);
 const u=Buffer.from(x.buffer,x.byteOffset,x.byteLength),w=Buffer.from(y.buffer,y.byteOffset,y.byteLength);
 if(!u.equals(w)){
  let mx=0,at=0,n=0;
  for(let k=0;k<x.length;k++)if(x[k]!==y[k]){n++;if(Math.abs(x[k]-y[k])>mx){mx=Math.abs(x[k]-y[k]);at=k}}
  a.fail(name+' max='+mx+' index='+at+' count='+n);
 }
}
const cases=[
 ['start',[]],['switch',[m]],['mid',[{...m,op:50}]],['low',[{...m,op:18}]],['end',[m]],['unchanged',[m]],
 ['move',[far]],['disable',[{...far,on:false}]],['overlap',[m,add]],['overlap2',[m,{...add,op:99}]],
 ['alternate',[{...m,op:65,smode:2},{...add,polarity:'replace',smode:3}]],['delete',[add]],
 ['mix',[{...m,polarity:'exclude',op:80},add]],['identity',[{...m,...lens(2)}]],['reset',[]],
 ['boost',[m],{opacity:72}],['boostAdj',[{...m,op:41}],{opacity:72}],['global',[m],lens(3)],
 ['tier',[m],{graded:1,rescue:65}],['tierAdj',[{...m,hue:-20,op:67}],{graded:1,rescue:65}],
 ['line',[{...m,kind:'line',op:34,angle:1.5}]],['clear',[]]
];
async function trial(low,gpu=false){
 process.env.STARSOFT_LOW_MEMORY=low?'1':'0';
 const dir=path.join(root,(low?'band':'full')+(gpu?'GPU':'CPU'));makeSky(dir);
 const s=await Session.open(dir);if(low)s.bands.rows=64;
 let frame,canvas,patches=0;
 for(const [name,localMasks,values] of cases){
  const cmd={...opt,gpu,detail:{...detail,...values},localMasks,frame};
  const r=await s.render(cmd);
  a.ok(r.timing&&Number.isInteger(r.frame),'missing frame/timing report');
  const screen=v(s,'after.rgb'),final=low?null:s.current.composite.slice();
  if(r.patch){
   patches++;const {x,y,w,h}=r.patch;
   a.equal(r.patch.parent,frame);
   if(w&&h){
    const part=v(s,'patch.rgb');a.equal(part.length,w*h*3);
    for(let j=0;j<h;j++)part.copy(canvas,((y+j)*640+x)*3,j*w*3,(j+1)*w*3);
   }
   compare(canvas,screen,'patch sent to WPF '+name);
  }else canvas=Buffer.from(screen);
  if(name==='mid'||name==='switch'||name==='tierAdj')a.ok(r.patch&&r.patch.w<640,'expected local redraw '+name);
  if(name==='unchanged')a.equal(r.patch.w,0);
  if(name==='global'||name==='boost')a.ok(!r.patch);
  if(['mid','move','overlap','tierAdj'].includes(name)){
   s.export('tiff');const raw=v(s,'composite.u16');
   for(const [x,y,w,h] of [[0,0,95,67],[121,87,91,74],[447,313,65,103],[280,244,163,51]]){
    const reply=s.inspect({rect:[x,y,w,h]});a.equal(reply.w,w);
    const native=v(s,'inspect.u16');
    for(let j=0;j<h;j++)compare(native.subarray(j*w*6,(j+1)*w*6),raw.subarray(((j+y)*640+x)*6,((j+y)*640+x+w)*6),'native '+name);
   }
  }
  const ref=await s.render({...cmd,forceFull:true,frame:r.frame});
  a.ok(!ref.patch);
  compare(screen,v(s,'after.rgb'),name+' screen');if(final)compare(final,s.current.composite,name+' u16');
  frame=ref.frame;
 }
 const before=v(s,'history.json'),current=s.current,old=v(s,'after.rgb');
 const live=await s.liveSoft({...opt,gpu,localMasks:[m],rect:[80,58,171,133]});
 a.equal(live.kind,'live');a.equal(live.outW,171);
 a.equal(s.current,current);compare(before,v(s,'history.json'),'transient history');compare(old,v(s,'after.rgb'),'transient canvas');
 const temp=v(s,'live.rgb');
 const reply=await s.render({...opt,gpu,localMasks:[m],frame:1});a.ok(!reply.patch,'stale parent may not patch');
 s.inspect({rect:[80,58,171,133]});compare(temp,v(s,'inspect.rgb'),'live vs accepted');
 a.throws(()=>s.inspect({rect:[-1,0,4,4]}));a.throws(()=>s.inspect({rect:[2,2,9000,4700]}));
 const pin=s.index.snap(160,120).key;
 await s.render({...opt,localMasks:[{...m,source:'only',include:[pin]}],gpu});
 a.equal(s.original,undefined,'manual pin of an existing star must not force a new raw scan');
 a.ok(patches>=10);
 console.log('PASS',low?'bands':'full',gpu?s.gpu?.name||s.gpuError:'CPU',patches,'patches. 16-bit, screen, moves, live and native checks');
 s.gpu?.release();
}
(async()=>{await trial(false);await trial(true);await trial(true,true)})().catch(e=>{console.error(e);process.exitCode=1});