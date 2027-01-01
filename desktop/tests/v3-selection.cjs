// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const a=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {Session,grades,cleanLocalMasks}=require('../worker.cjs');
const {makeSky}=require('./sky.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'selection-'));
process.env.STARSOFT_DATA_ROOT=path.join(root,'data');
const lens=n=>({model:2,amount:grades[n-1][0],size:grades[n-1][1],swell:grades[n-1][2]});
const point={id:'main',kind:'point',cx:160.5/640,cy:120.5/480,rx:.04,ry:.04,op:100,df:0,lm:100,chr:100,polarity:'replace',source:'inherit',...lens(4)};
const base={shrink:25,boost:50,soft:50,range:112,sat:100,step:3,manual:true,detail:{...lens(2),opacity:0,inner:25,outer:25},gpu:false};
const max=(x,y)=>{a.equal(x.length,y.length);let m=0,at=-1;for(let i=0;i<x.length;i++){const v=Math.abs(x[i]-y[i]);if(v>m){m=v;at=i}}return {m,at}};
function same(x,y,label){const r=max(x,y);a.equal(r.m,0,label+' '+JSON.stringify(r))}
async function main(){
 const dir=path.join(root,'memory');makeSky(dir);
 a.equal(cleanLocalMasks([point])[0].polarity,'replace');
 const s=await Session.open(dir);
 const run=async(masks=[],detail={},opts={})=>{
  const r=await s.render({...base,detail:{...base.detail,...detail},localMasks:masks,compare:true,...opts});
  a.equal(r.persistent,true);return s.current.composite.slice();
 };
 const untouched=await run(),before=await run([],{amount:0});
 const full=await run([point]);a.ok(max(full,untouched).m>500);
 same(await run([{...point,op:0}]),untouched,'zero');
 same(await run([{...point,on:false}]),untouched,'disabled');
 same(await run([{...point,cx:.002,cy:.002,rx:.001,ry:.001}]),untouched,'no hit');
 same(await run([{...point,source:'only'}]),untouched,'empty manual');
 same(await run([{...point,amount:0}]),untouched,'no recipe');
 same(await run([{...point,op:50,...lens(2)}]),untouched,'identity');
 const localOnly=await run([point],{amount:0});
 const win=(x,y)=>{const z=[];for(let v=y-25;v<y+25;v++)for(let u=x-25;u<x+25;u++)for(let c=0;c<3;c++)z.push((v*640+u)*3+c);return z};
 const core=win(160,120);
 for(const j of core)a.equal(full[j],localOnly[j],'100% endpoint');
 for(const j of win(480,360))a.equal(full[j],untouched[j]);
 const half=await run([{...point,op:50}]);
 same(half,full.map((v,i)=>Math.round(.5*(v+untouched[i]))),'50% screen');
 for(const mode of [1,2,3]){
  const m={...point,smode:mode},end=await run([m]);
  same(await run([{...m,op:50}]),end.map((v,i)=>Math.round(.5*(v+untouched[i]))),'mixed '+mode);
 }
 same(await run([point,{...point,id:'copy',op:60}]),full,'overlap same recipe');
 const other={...point,id:'other',...lens(1)};
 const first=await run([other]);
 same(await run([point,other]),full.map((v,i)=>Math.round(.5*(v+first[i]))),'different recipes');
 const excl={...point,id:'x',polarity:'exclude'};
 same(await run([point,excl]),full,'exclude below replace');
 const add={...point,id:'a',polarity:'add'};
 same(await run([excl,add]),full,'independent explicit add');
 const hit=s.index.snap(160.5,120.5,20);a.ok(hit&&hit.key);
 a.equal(s.index.snap(.5,.5,20),null);
 const only={...point,source:'only',include:[hit.key],cx:0,cy:0,lm:0,chr:0,df:100};
 same(await run([only]),full,'force overrides geometry');
 same(await run([{...only,exclude:[hit.key]}]),untouched,'veto');
 same(await run([{...only,include:['bad'+hit.key]}]),untouched,'stale');
 same(await run([{...point,anchor:'bad'+hit.key}]),untouched,'no adjacent binding');
 const blank={follow:1,opacity:0};
 same(await run([{...point,source:'follow'}],blank),before,'follow empty');
 const raw=await run([{...point,source:'original'}],blank);
 a.ok(max(raw,before).m>500);
 a.equal(s.current.hits[0].stars.length,1);
 const spec={...base,step:2,detail:{...base.detail,opacity:68},boostMasks:[{...only,polarity:'add'}]};
 const two=await s.render(spec);a.equal(two.boost,1);
 a.equal((await s.render({...spec,boostMasks:[{...spec.boostMasks[0],include:[]}]})).boost,0);
 a.equal((await s.render({...spec,boostMasks:[...spec.boostMasks,{...only,polarity:'exclude',id:'e'}]})).boost,0);
 a.equal((await s.render({...spec,detail:{...spec.detail,blackMask:1}})).boost,0);
 const follow=await s.render({...spec,step:3,detail:{...spec.detail,follow:1}});
 a.equal(follow.boost,1);a.equal(follow.soft,1);
 console.log('PASS true endpoint interpolation, overlaps, exclusion, single-star pins, raw/follow and isolated boost');
 const final=await run([only],{opacity:0});
 a.equal(s.history.version,3);s.export('ps');
 const plan=JSON.parse(fs.readFileSync(s.file('output.json')));
 a.equal(plan.halos[0].blend,'linearDodge');
 const fresh=await Session.open(dir);await fresh.render({},true);same(final,fresh.current.composite,'reopen');
 const gpu=await run([only],{opacity:0},{gpu:true});
 same(final,gpu,'GPU');
 console.log('device',s.gpu?.name||s.gpuError);s.gpu?.release();
 const b=path.join(root,'bands');makeSky(b);
 process.env.STARSOFT_LOW_MEMORY='1';
 const stream=await Session.open(b);stream.bands.rows=64;
 await stream.render({...base,localMasks:[only]});stream.export('tiff');
 const buf=fs.readFileSync(stream.file('composite.u16'));
 same(final,new Uint16Array(buf.buffer,buf.byteOffset,buf.length/2),'bands');
 console.log('PASS PS residual, history and 16-bit full, GPU and 64-row bands, maxDiff = 0');
}
main().catch(e=>{console.error(e);process.exitCode=1});
