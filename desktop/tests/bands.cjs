// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const fs=require('node:fs'),os=require('node:os'),path=require('node:path'),crypto=require('node:crypto');
const assert=require('node:assert/strict'),{Session}=require('../dist/worker.cjs'),{budget}=require('../dist/bands.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'bands-'));
const w=699,h=517,GiB=2**30;
delete process.env.STARSOFT_LOW_MEMORY;
assert(budget(45000000,2*GiB,8*GiB).stream);
assert(budget(300000000,64*GiB,128*GiB).stream);
assert(!budget(45000000,9*GiB,16*GiB).stream);
assert.equal(budget(45000000,900000000,8*GiB).threads,1);
function fixture(dir,mode){
 fs.mkdirSync(dir,{recursive:true});
 fs.writeFileSync(path.join(dir,'source.json'),JSON.stringify({mode,screen:mode==='stars',w,h,profile:'sRGB IEC61966-2.1',depth:16,dpi:300}));
 for(let y=0;y<h;y+=256){
  const a=new Uint16Array(w*Math.min(256,h-y)*3),bg=new Uint16Array(a.length);
  for(let k=0;k<a.length;k++){
   const x=(k/3|0)%w,j=y+Math.floor(k/3/w),u=x%61-29,v=(j+15)%64-15;
   bg[k]=3000+Math.round(15500*Math.exp(-((x-270)**2)/24000))+j+k%3*571;
   const star=Math.round((41000+5000*(k%3))*Math.exp(-(u*u+v*v)/24));
   a[k]=mode==='stars'?star:Math.min(65535,bg[k]+star-(x%9===0?20:0));
  }
  fs.writeFileSync(path.join(dir,'in-'+y+'.bin'),a);fs.writeFileSync(path.join(dir,'bg-'+y+'.bin'),bg);
 }
}
async function run(mode,stream,gpu){
 const dir=path.join(root,mode+stream+gpu,'jobs','case');
 fixture(dir,mode);
 process.env.STARSOFT_LOW_MEMORY=stream?'1':'0';
 const s=await Session.open(dir),result=[];
 if(stream)s.bands.rows=64;
 assert.equal(!!s.bands,stream);
 const hash=name=>crypto.createHash('sha256').update(fs.readFileSync(s.file(name))).digest('hex');
 const q={gpu,shrink:50,boost:70,range:120,soft:75,sat:125,compare:true};
 const old={inner:50,outer:81,sky:2,inY1:12,inY2:68,inY3:122,inY4:194};
 const curve={manual:true,step:1,outCurve:[[0,0],[96,48],[255,255]]};
 for(const opt of [{},{follow:true,coreStyle:1},{manual:true,detail:{profile:0,sky:1},step:1,view:2},
   {...curve,detail:{...old,sblend:2}},{...curve,detail:{...old,outer:155,sblend:1}},
   {manual:true,detail:{blackMask:1},step:2,view:3},{manual:true,detail:{coreStyle:1,core:122,model:1,smode:1,follow:1},step:3}]){
  const r=await s.render({...q,...opt});
  if(gpu)assert(r.gpu,r.gpuError);
  s.export('tiff');s.export('ps');
  if(opt.outCurve){
   const plan=JSON.parse(fs.readFileSync(s.file('output.json')));
   assert.equal(plan.negative,mode==='pair'&&opt.detail.sblend===1);
   const after=fs.readFileSync(s.file('after.rgb'));
   for(const maxDim of [1200,256]){
    const rect=[13,23,643,481],stride=Math.ceil(rect[2]/maxDim);
    const v=s.liveCurve({...opt,...opt.detail,rect,maxDim});
    assert.deepEqual([v.x,v.y,v.w,v.h],rect);
    assert.deepEqual([v.outW,v.outH],rect.slice(2).map(n=>Math.ceil(n/stride)));
    const live=fs.readFileSync(s.file('live.rgb'));
    for(let y=0,j=0;y<v.outH;y++)for(let x=0;x<v.outW;x++){
     const k=((y*stride+v.y)*w+x*stride+v.x)*3;
     for(let c=0;c<3;c++)assert.equal(live[j++],after[k+c],mode+' '+stream+' '+x+','+y+' at '+stride);
    }
   }
  }
  const names=fs.readdirSync(dir).filter(k=>/^(before|after)\.rgb|^(mask|boost|protect|raw|zone|negative|halo)-|^output.json|^composite.u16/.test(k));
  if(r.preSoftVersion)names.push('preSoft.rgb');
  result.push(Object.fromEntries(names.map(k=>[k,hash(k)])));
 }
 if(s.gpu)s.gpu.release();
 return result;
}
(async()=>{
 for(const mode of ['pair','stars']){
  const reference=await run(mode,false,false);
  assert.deepEqual(await run(mode,true,false),reference);
  if(process.argv.includes('--gpu'))assert.deepEqual(await run(mode,true,true),reference);
  console.log('PASS',mode,reference.length,'renders, native TIFF, layer planes, drag compare, odd sizes and seams');
 }
})().catch(e=>{console.error(e);process.exitCode=1});
