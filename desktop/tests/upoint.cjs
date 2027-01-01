// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path'),crypto=require('node:crypto'),vm=require('node:vm');
const {Session,controls,grades,weightAtStar,nearestStar,cleanLocalMasks}=require('../worker.cjs');
const E=require('../../plugin/engine.js');

const sha=buf=>crypto.createHash('sha256').update(buf).digest('hex');
function maxDiff(a,b){
 assert.equal(a.length,b.length,'buffer length mismatch');
 let m=0;
 for(let i=0;i<a.length;i++){const d=Math.abs(a[i]-b[i]);if(d>m)m=d}
 return m;
}
function defaultDetail(){
 const d={};
 for(const [k,[,,def]] of Object.entries(controls))d[k]=def;
 return d;
}
const {makeSky}=require('./sky.cjs');
function regionDiff(bufA,bufB,w,x0,y0,x1,y1){
 let sum=0,max=0;
 for(let y=y0;y<y1;y++)for(let x=x0;x<x1;x++){
  const j=3*(y*w+x);
  for(let c=0;c<3;c++){const d=Math.abs(bufA[j+c]-bufB[j+c]);sum+=d;if(d>max)max=d}
 }
 return {sum,max};
}
function runPhotoshopMock(dir){
 const code=fs.readFileSync(path.join(__dirname,'../photoshop.js'),'utf8');
 let nextId=10;
 const createdLayers=[];
 const doc={
  id:1,name:'MingStarSoft Desktop',width:640,height:480,resolution:300,bitsPerChannel:16,layers:[],
  async createLayer(kind,{name}){
   const l={id:++nextId,name,kind,blendMode:'normal',visible:true,opacity:100,fillOpacity:100,
    async move(){},
    async duplicate(){const c={...this,id:++nextId};doc.layers.unshift(c);return c}
   };
   doc.layers.unshift(l);createdLayers.push(l);return l;
  },
  async createLayerGroup({name,blendMode,fromLayers}){
   const g={id:++nextId,name,kind:'group',blendMode,visible:true,opacity:100,layers:[...fromLayers]};
   doc.layers.unshift(g);return g;
  },
  async closeWithoutSaving(){}
 };
 const app={
  activeDocument:doc,
  async createDocument(){doc.layers=[{id:1,name:'Background',kind:'normal',visible:true,opacity:100}];return doc}
 };
 const C={
  LayerKind:{NORMAL:'normal',GROUP:'group'},
  BlendMode:{NORMAL:'normal',SCREEN:'screen',SUBTRACT:'subtract',PASSTHROUGH:'passThrough'},
  BitsPerChannelType:{SIXTEEN:16},
  ElementPlacement:{PLACEBEFORE:'before'}
 };
 const ctx={
  isCancelled:false,
  hostControl:{async suspendHistory(){return 1},async resumeHistory(){}}
 };
 const sandbox={
  require:name=>name==='fs'?fs:(name==='uxp'?{script:{executionContext:ctx}}:{}),
  DESKTOP_REQUEST:{dir,id:'mock1',action:'new'},
  app,C,SRGB_PROFILE:'sRGB IEC61966-2.1',
  ps:{action:{async batchPlay(){return [{_obj:'ok'}]}}},
  imaging:{async createImageDataFromBuffer(){return {dispose(){}}},async putLayerMask(){}},
  check:(ok,msg)=>{if(!ok)throw Error(msg)},
  commonDoc:()=>({doc,w:640,h:480,bitDepth:16,profile:'sRGB IEC61966-2.1'}),
  putRgbTileSafe:async()=>{},
  blendLabel:b=>b,blendConst:b=>b,
  addClippedCurves:async(d,l,name)=>({id:++nextId,name,isClippingMask:true}),
  setNaturalCurve:async()=>{},
  errorText:e=>String(e.message||e)
 };
 fs.writeFileSync(path.join(dir,'active.txt'),'mock1');
 return vm.runInNewContext('(async()=>{'+code+'})()',sandbox).then(()=>{
  const reply=JSON.parse(fs.readFileSync(path.join(dir,'reply-mock1.json'),'utf8'));
  assert.equal(reply.ok,true,'photoshop.js mock failed: '+reply.message+' '+(reply.detail||''));
  return {reply:reply.result,createdLayers};
 });
}

module.exports={runPhotoshopMock};
if(require.main===module)(async()=>{
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'starsoft-upoint-'));
 const oldDataRoot=process.env.STARSOFT_DATA_ROOT;
 const oldLowMem=process.env.STARSOFT_LOW_MEMORY;
 process.env.STARSOFT_DATA_ROOT=path.join(root,'data');
 try{
  // 1. Geometry, zero diffusion, and transpose invariance (ARCHITECTURE-0.9.md)
  {
   const W=4800,H=3200,unit=Math.min(W,H);
   const m={id:'t1',name:'测试点',kind:'point',polarity:'add',on:true,cx:0.5,cy:0.5,rx:150/unit,ry:150/unit,gap:0.12,angle:0,op:100,lm:100,chr:100,df:0};
   // 300x300 -> 480x300 -> 480x240 -> 240x120
   m.rx=240/unit; m.ry=120/unit;
   assert.equal(Math.round(2*m.rx*unit),480);
   assert.equal(Math.round(2*m.ry*unit),240);
   m.rx*=0.5; m.ry*=0.5;
   assert.equal(Math.round(2*m.rx*unit),240);
   assert.equal(Math.round(2*m.ry*unit),120);
   // Zero diffusion crisp boundary (no NaN)
   const inside={x:W*0.5+110-0.5,y:H*0.5-0.5,flux:1000,color:[1,1,1]};
   const outside={x:W*0.5+125-0.5,y:H*0.5-0.5,flux:1000,color:[1,1,1]};
   assert.equal(weightAtStar(inside,m,inside,W,H),1);
   assert.equal(weightAtStar(outside,m,inside,W,H),0);
   // Transpose invariance
   const mA={...m,cx:0.35,cy:0.62,rx:0.12,ry:0.12,df:50,lm:50,chr:50};
   const mB={...mA,cx:0.62,cy:0.35};
   const refA={x:0.35*W-0.5,y:0.62*H-0.5,flux:5000,color:[0.7,0.85,1.0]};
   const refB={x:0.62*H-0.5,y:0.35*W-0.5,flux:5000,color:[0.7,0.85,1.0]};
   const sA={x:0.35*W+210-0.5,y:0.62*H-130-0.5,flux:3200,color:[0.8,0.8,1.0]};
   const sB={x:0.62*H-130-0.5,y:0.35*W+210-0.5,flux:3200,color:[0.8,0.8,1.0]};
   const wA=weightAtStar(sA,mA,refA,W,H),wB=weightAtStar(sB,mB,refB,H,W);
   assert.ok(wA>0.1&&wA<0.95,'expected non-trivial feathered weight, got '+wA);
   assert.equal(Math.abs(wA-wB)<1e-12,true,'transpose invariance drift: '+Math.abs(wA-wB));
   console.log('PASS geometry, zero-diffusion, and transpose invariance');
  }

  // 2. Multi-pass per-control-point independent softening + exclude line
  const jobCpu=path.join(root,'job-cpu');
  const {w,h}=makeSky(jobCpu,640,480);
  const dBase=defaultDetail();
  dBase.inner=25; dBase.outer=25; dBase.opacity=0;
  dBase.model=2; dBase.amount=grades[0][0]; dBase.size=grades[0][1]; dBase.swell=grades[0][2]; // Global = 1号镜

  const makeReq=(localMasks,extra={})=>({
   shrink:25,boost:0,soft:30,range:100,sat:100,coreStyle:0,coreStrength:100,coreBlend:60,follow:false,quickLimit:0,
   manual:true,step:3,detail:{...dBase},localMasks,compare:true,gpu:false,...extra
  });

  // 2a. Legacy baseline (no localMasks): history version MUST stay 1 and output.json MUST omit halos
  const sCpu=await Session.open(jobCpu);
  const rLegacy=await sCpu.render(makeReq(undefined));
  const legacyAfter=fs.readFileSync(path.join(jobCpu,'after.rgb'));
  const preSoftRgb=fs.readFileSync(path.join(jobCpu,'preSoft.rgb'));
  const histV1=JSON.parse(fs.readFileSync(path.join(jobCpu,'history.json'),'utf8'));
  assert.equal(histV1.version,1,'legacy render without localMasks must keep history.version === 1');
  sCpu.export('ps');
  const outLegacy=JSON.parse(fs.readFileSync(path.join(jobCpu,'output.json'),'utf8'));
  assert.equal(outLegacy.halos,undefined,'legacy output.json must not emit halos array');
  assert.equal(fs.existsSync(path.join(jobCpu,'halo-0.bin')),true,'legacy halo-0.bin missing');

  // 2b. Quick Mode isolation: quick mode with localMasks present in payload must ignore localMasks completely
  const rQuickPlain=await sCpu.render({shrink:50,boost:0,soft:50,range:112,sat:100,manual:false,step:3,detail:{...dBase},compare:true,gpu:false});
  const quickPlainSha=sha(fs.readFileSync(path.join(jobCpu,'after.rgb')));

  // 3 distinct control items + 1 duplicate-recipe overlapping point to verify Math.max merging:
  const m1={
   id:'u1',name:'控制点 1',kind:'point',polarity:'add',on:true,
   cx:160.5/w,cy:120.5/h,rx:0.22,ry:0.18,gap:0.12,angle:0.3,op:100,lm:65,chr:65,df:45,
   model:2,amount:grades[3][0],size:grades[3][1],swell:grades[3][2],coreStrength:120,coreBlend:65,
   sat:120,threshold:19,transition:50,smode:0,far:28,tint:85,comp:100,lock:1,adaptive:1,repair:1
  };
  const m1SameRecipe={...m1,id:'u1b',name:'控制点 1B',cx:166.5/w,cy:124.5/h}; // same optical recipe -> merges with u1 via Math.max!
  const m2Psf={
   id:'u2',name:'控制点 2',kind:'point',polarity:'add',on:true,
   cx:480.5/w,cy:120.5/h,rx:0.20,ry:0.20,gap:0.12,angle:0,op:100,lm:70,chr:70,df:40,
   model:1,amount:450,size:150,swell:100,coreStrength:100,coreBlend:60,
   sat:135,threshold:19,transition:50,smode:1,far:28,tint:90,comp:100,lock:1,adaptive:1,repair:1 // PSF + LinearDodge!
  };
  const m3ExcludeLine={
   id:'u3',name:'控制线 1',kind:'line',polarity:'exclude',on:true,
   cx:0.5,cy:310/h,rx:0.16,ry:0.16,gap:30/Math.min(w,h),angle:0,op:100,lm:100,chr:100,df:50,
   model:2,amount:240,size:112,swell:100,coreStrength:100,coreBlend:60,
   sat:100,threshold:19,transition:50,smode:0,far:28,tint:85,comp:100,lock:1,adaptive:1,repair:1
  };
  const masks=[m1,m1SameRecipe,m2Psf,m3ExcludeLine];

  const rQuickWithMasks=await sCpu.render({shrink:50,boost:0,soft:50,range:112,sat:100,manual:false,step:3,detail:{...dBase},localMasks:masks,compare:true,gpu:false});
  assert.equal(sha(fs.readFileSync(path.join(jobCpu,'after.rgb'))),quickPlainSha,'Quick Mode leaked localMasks!');
  console.log('PASS legacy v1 backward compatibility & Quick Mode isolation');

  // Render full multi-pass U Point on CPU
  const rMultiCpu=await sCpu.render(makeReq(masks));
  assert.ok(rMultiCpu.preSoftVersion>0,'expected preSoftVersion > 0 in Step 3 with U Points');
  assert.equal(rMultiCpu.localMaskCounts.length,4,'expected counts for all 4 masks');
  const cpuAfter=fs.readFileSync(path.join(jobCpu,'after.rgb'));
  sCpu.export('tiff');
  const cpuU16=fs.readFileSync(path.join(jobCpu,'composite.u16'));
  sCpu.export('ps');
  const outMulti=JSON.parse(fs.readFileSync(path.join(jobCpu,'output.json'),'utf8'));
  assert.equal(outMulti.halos.length,3,'expected 3 halo passes (Global + merged u1/u1b 4号 + u2 PSF), got '+outMulti.halos.length);
  assert.equal(outMulti.halos[0].name,'星点柔焦 · 全局 · 光学扩散');
  assert.ok(outMulti.halos[1].name.includes('控制点 1等2处'),'expected merged same-recipe label, got '+outMulti.halos[1].name);
  assert.equal(outMulti.halos[2].name,'星点柔焦 · 控制点 2 · PSF 星晕');
  assert.equal(outMulti.halos[2].blend,'linearDodge');

  // Verify regional effects:
  // Top-left (4号 added) differs strongly from global 1号
  const diffTL=regionDiff(cpuAfter,legacyAfter,w,120,80,200,160);
  assert.ok(diffTL.max>=35,'top-left 4号 local point did not visibly boost halo over global 1号 (max='+diffTL.max+')');
  // Top-right (PSF LinearDodge added) differs strongly from global 1号
  const diffTR=regionDiff(cpuAfter,legacyAfter,w,440,80,520,160);
  assert.ok(diffTR.max>=25,'top-right PSF local point did not visibly alter halo (max='+diffTR.max+')');
  // Bottom-left (excluded by control line at y>=310) should return to preSoftRgb!
  const diffBLvsPre=regionDiff(cpuAfter,preSoftRgb,w,120,320,200,400);
  const diffBLvsGlobal=regionDiff(legacyAfter,preSoftRgb,w,120,320,200,400);
  assert.ok(diffBLvsGlobal.max>=15,'expected global 1号 to visibly soften bottom-left star');
  assert.equal(diffBLvsPre.max,0,'exclude control line should fully suppress global softening on bottom-left star (max='+diffBLvsPre.max+')');
  console.log('PASS per-control-point independent models (4号 + PSF LinearDodge) + exclude line + same-recipe merge');

  // Verify photoshop.js mock builds all 3 named halo layers inside MingStarSoft Desktop · D!
  const psMock=await runPhotoshopMock(jobCpu);
  assert.ok(psMock.reply.layers.includes('星点柔焦 · 全局 · 光学扩散'),'missing global layer in PS export');
  assert.ok(psMock.reply.layers.some(n=>n.includes('控制点 1等2处')),'missing merged local layer in PS export');
  assert.ok(psMock.reply.layers.includes('星点柔焦 · 控制点 2 · PSF 星晕'),'missing PSF local layer in PS export');
  const psfLayer=psMock.createdLayers.find(l=>l.name==='星点柔焦 · 控制点 2 · PSF 星晕');
  assert.equal(psfLayer.blendMode,'linearDodge','PSF local layer blend mode mismatch');
  console.log('PASS photoshop.js multi-layer export ('+psMock.reply.layers.join(' | ')+')');

  // 3. Old local masks must survive both v2 and v5 histories. Only newer versions are rejected.
  const histV2=JSON.parse(fs.readFileSync(path.join(jobCpu,'history.json'),'utf8'));
  assert.equal(histV2.version,2,'history with localMasks must promote version to 2');
  const sReopen=await Session.open(jobCpu);
  const rReopen=await sReopen.render(makeReq(undefined),true);
  assert.equal(maxDiff(fs.readFileSync(path.join(jobCpu,'after.rgb')),cpuAfter),0,'reopen restore mismatch');
  assert.equal(rReopen.params.localMasks.length,4,'reopen lost localMasks');
  const jobV5=path.join(root,'job-v5');
  makeSky(jobV5,640,480);
  fs.writeFileSync(path.join(jobV5,'history.json'),JSON.stringify({...histV2,version:5}));
  const v5=await Session.open(jobV5);
  const rV5=await v5.render(makeReq(undefined),true);
  assert.deepEqual(rV5.params.localMasks,rReopen.params.localMasks,'v5 changed saved local masks');
  assert.equal(maxDiff(fs.readFileSync(path.join(jobV5,'after.rgb')),cpuAfter),0,'v5 reopen restore mismatch');
  const jobNewer=path.join(root,'job-newer');
  makeSky(jobNewer,640,480);
  fs.writeFileSync(path.join(jobNewer,'history.json'),JSON.stringify({...histV2,version:8}));
  await assert.rejects(()=>Session.open(jobNewer),/需要更新版本的 MingStarSoft Desktop/);
  console.log('PASS history v2/v5 round-trip & v8 upgrade guard');

  // 4. OpenCL GPU FP64 parity (maxDiff === 0 on multi-pass halos!)
  const jobGpu=path.join(root,'job-gpu');
  makeSky(jobGpu,640,480);
  const sGpu=await Session.open(jobGpu);
  const rMultiGpu=await sGpu.render(makeReq(masks,{gpu:true}));
  if(rMultiGpu.gpu){
   const gpuAfter=fs.readFileSync(path.join(jobGpu,'after.rgb'));
   sGpu.export('tiff');
   const gpuU16=fs.readFileSync(path.join(jobGpu,'composite.u16'));
   assert.equal(maxDiff(cpuAfter,gpuAfter),0,'CPU vs GPU after.rgb mismatch on multi-pass U Point');
   assert.equal(maxDiff(new Uint16Array(cpuU16.buffer,cpuU16.byteOffset,cpuU16.byteLength/2),
                        new Uint16Array(gpuU16.buffer,gpuU16.byteOffset,gpuU16.byteLength/2)),0,'CPU vs GPU composite.u16 mismatch');
   console.log('PASS CPU vs GPU ('+rMultiGpu.gpu+') multi-pass U Point FP64 maxDiff = 0');
  }else{
   console.log('SKIP GPU check (no OpenCL FP64 device: '+rMultiGpu.gpuError+')');
  }

  // 5. Streaming (bands.cjs) parity with non-streaming (preview + TIFF + PS export)
  process.env.STARSOFT_LOW_MEMORY='1';
  const jobStream=path.join(root,'job-stream');
  makeSky(jobStream,640,480);
  const sStream=await Session.open(jobStream);
  const rStream=await sStream.render(makeReq(masks,{gpu:false}));
  assert.equal(rStream.stream,true,'expected streaming mode');
  assert.equal(rStream.divisor,1,'expected divisor=1 on 640x480');
  const streamAfter=fs.readFileSync(path.join(jobStream,'after.rgb'));
  assert.equal(maxDiff(cpuAfter,streamAfter),0,'Non-streaming vs streaming after.rgb mismatch');
  sStream.export('tiff');
  const streamU16=fs.readFileSync(path.join(jobStream,'composite.u16'));
  assert.equal(maxDiff(new Uint16Array(cpuU16.buffer,cpuU16.byteOffset,cpuU16.byteLength/2),
                       new Uint16Array(streamU16.buffer,streamU16.byteOffset,streamU16.byteLength/2)),0,'Non-streaming vs streaming composite.u16 mismatch');
  sStream.export('ps');
  const outStream=JSON.parse(fs.readFileSync(path.join(jobStream,'output.json'),'utf8'));
  assert.equal(outStream.halos.length,3,'streaming PS export halos count mismatch');
  for(const hs of outStream.halos){
   assert.equal(fs.existsSync(path.join(jobStream,hs.key+'-0.bin')),true,'missing streaming band '+hs.key+'-0.bin');
   assert.equal(maxDiff(fs.readFileSync(path.join(jobCpu,hs.key+'-0.bin')),
                        fs.readFileSync(path.join(jobStream,hs.key+'-0.bin'))),0,'streaming vs full PS halo band mismatch for '+hs.key);
  }
  console.log('PASS non-streaming vs streaming (bands.cjs) multi-pass U Point maxDiff = 0');
 }finally{
  if(oldDataRoot===undefined)delete process.env.STARSOFT_DATA_ROOT;else process.env.STARSOFT_DATA_ROOT=oldDataRoot;
  if(oldLowMem===undefined)delete process.env.STARSOFT_LOW_MEMORY;else process.env.STARSOFT_LOW_MEMORY=oldLowMem;
  fs.rmSync(root,{recursive:true,force:true});
 }
})().catch(e=>{console.error(e);process.exit(1)});
