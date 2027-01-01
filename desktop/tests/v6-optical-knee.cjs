// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),crypto=require('node:crypto'),assert=require('node:assert/strict');
const E=require('../../plugin/engine.js');
const {Session,controls,grades}=require('../worker.cjs');

const sha=buf=>crypto.createHash('sha256').update(buf).digest('hex');

function defaultDetail(){
 const d={};
 for(const [k,v] of Object.entries(controls))d[k]=v[2];
 return d;
}

function makeSky(dir,w=640,h=480){
 fs.mkdirSync(dir,{recursive:true});
 const bg=new Uint16Array(3*w*h),inp=new Uint16Array(3*w*h);
 for(let y=0;y<h;y++)for(let x=0;x<w;x++){
  const i=3*(y*w+x);
  // Subtle Milky Way gradient from dark left/top to brighter right/bottom
  const mw=Math.exp(-(((x-w*.65)/(w*.38))**2+((y-h*.55)/(h*.45))**2));
  bg[i]=Math.round((0.06+0.14*mw)*65535);
  bg[i+1]=Math.round((0.065+0.13*mw)*65535);
  bg[i+2]=Math.round((0.08+0.12*mw)*65535);
  inp[i]=bg[i];inp[i+1]=bg[i+1];inp[i+2]=bg[i+2];
 }
 // Mix of bright, medium, small, and close-pair stars
 const stars=[
  // Bright stars (top row)
  {x:120,y:100,r:6.2,amp:1.00,col:[0.58,0.78,1.00]},
  {x:320,y:100,r:5.6,amp:0.99,col:[1.00,0.74,0.44]},
  {x:520,y:100,r:5.2,amp:0.98,col:[0.96,0.92,0.88]},
  // Two identical medium stars for Quick Mode & U Point comparison (middle row)
  {x:160,y:240,r:3.2,amp:0.94,col:[0.66,0.82,1.00]},
  {x:480,y:240,r:3.2,amp:0.94,col:[0.66,0.82,1.00]},
  // Close pair (center)
  {x:314,y:240,r:2.9,amp:0.92,col:[1.00,0.84,0.62]},
  {x:326,y:244,r:2.6,amp:0.88,col:[0.68,0.86,1.00]},
  // Smaller background stars (bottom half + scattered)
  ...Array.from({length:60},(_,i)=>({
   x:32+((i*73)%576),
   y:310+((i*41)%148),
   r:1.95+0.35*(i%3)/2,
   amp:0.70+0.16*(i%4)/3,
   col:i%2?[0.85,0.88,1.0]:[1.0,0.84,0.68]
  }))
 ];
 for(const s of stars){
  const R=Math.ceil(s.r*4.5);
  for(let dy=-R;dy<=R;dy++){
   const yy=Math.round(s.y+dy);if(yy<0||yy>=h)continue;
   for(let dx=-R;dx<=R;dx++){
    const xx=Math.round(s.x+dx);if(xx<0||xx>=w)continue;
    const d2=(dx*dx+dy*dy)/(s.r*s.r);
    const prof=Math.pow(1+d2/1.4,-2.4);
    const k=3*(yy*w+xx);
    for(let c=0;c<3;c++){
     const v=Math.min(65535,Math.round(inp[k+c]+s.amp*s.col[c]*prof*65535));
     inp[k+c]=v;
    }
   }
  }
 }
 for(let y=0;y<h;y+=256){
  const rows=Math.min(256,h-y);
  const off=3*y*w,len=3*rows*w;
  const toBuf=a=>Buffer.from(a.buffer,a.byteOffset+off*2,len*2);
  fs.writeFileSync(path.join(dir,`in-${y}.bin`),toBuf(inp));
  fs.writeFileSync(path.join(dir,`bg-${y}.bin`),toBuf(bg));
 }
 fs.writeFileSync(path.join(dir,'source.json'),JSON.stringify({
  w,h,depth:16,profile:'sRGB IEC61966-2.1',mode:'pair',screen:false,input:'in',background:'bg'
 }));
 return {w,h};
}

function regionEnergy(u16,baseU16,w,cx,cy,rad){
 let sum=0;
 for(let y=cy-rad;y<=cy+rad;y++)for(let x=cx-rad;x<=cx+rad;x++){
  const k=3*(y*w+x);
  for(let c=0;c<3;c++)sum+=Math.max(0,u16[k+c]-baseU16[k+c]);
 }
 return sum;
}

(async()=>{
 const root=fs.mkdtempSync(path.join(os.tmpdir(),'starsoft-knee-'));
 const prevData=process.env.STARSOFT_DATA_ROOT;
 process.env.STARSOFT_DATA_ROOT=path.join(root,'data');
 try{
  // 1. Arch-like continuous scale calibration (no power > 28 floor cliff)
  {
   const archEnergies=[];
   for(let i=0;i<960;i++)archEnergies.push(6+21*Math.pow(i/960,1.6));
   for(let i=0;i<40;i++)archEnergies.push(28+220*Math.pow(i/39,2.1));
   const legacy=E.filterScale(archEnergies.filter(e=>e>28));
   const knee=E.filterScaleKnee(archEnergies);
   const uOf=(sc,p)=>Math.max(0,Math.min(1,(Math.log(p)-sc.loLog)/sc.logSpan));
   assert.equal(uOf(legacy,18),0,'expected legacy filterScale to clip power=18 to 0');
   assert.ok(uOf(knee,18)>0.22,'expected filterScaleKnee to resolve power=18 continuously, got '+uOf(knee,18));
   assert.ok(uOf(knee,10)<uOf(knee,18)&&uOf(knee,18)<uOf(knee,35)&&uOf(knee,35)<uOf(knee,120),'expected strict ordering across medium/bright stars');
   console.log('PASS filterScaleKnee continuous calibration');
  }

  // 2. Radial LUT monotonicity, bounds, midResponse separation, giantTame, and scalar neighbor protection
  {
   const kneeScale=E.filterScaleKnee([6,8,10,14,18,24,32,45,70,120,240]);
   const box={x:0,y:0,w:300,h:300};
   const makeStar=(power,r,col,extra={})=>({
    x:150,y:150,r,p:.95,bg:.14,flux:power,power,reliability:.96,contrast:1,select:1,ha:0,
    color:col,reference:{power,r,color:col},...extra
   });
   for(const midResponse of [0,0.25,0.45,0.75,1.0]){
    for(const coreBlend of [0,0.6,1.0]){
     for(const coreStrength of [0,0.5,1.0,2.0]){
      for(const star of [
       makeStar(14,2.2,[0.52,0.76,1.0]),
       makeStar(60,4.2,[1.0,0.70,0.38],{bg:0.42}),
       makeStar(220,14.0,[0.95,0.92,0.88],{closePair:0.75,crowd:0.65})
      ]){
       const profs=E.filterProfiles([star],box,{
        model:'filter',opticalKnee:true,kneeScale,amount:2.4,range:1.12,coreSwell:1.0,
        coreStrength,coreBlend,midResponse,starSat:1.0,tint:0.85,repairHalo:true
       });
       assert.equal(profs.length,1);
       for(const lut of [profs[0].lutR,profs[0].lutG,profs[0].lutB]){
        for(let k=0;k<lut.length;k++){
         assert.ok(Number.isFinite(lut[k])&&lut[k]>=0&&lut[k]<=1,'LUT value out of bounds: '+lut[k]);
         if(k>0)assert.ok(lut[k]<=lut[k-1]+1e-6,`LUT reversal at k=${k}: ${lut[k-1]} -> ${lut[k]}`);
        }
        assert.ok(lut[lut.length-1]<1e-4,'outer LUT boundary must taper to zero');
       }
      }
     }
    }
   }
   // midResponse scales medium-star output strongly while keeping bright star core stable
   const medStar=makeStar(18,2.4,[0.60,0.80,1.0]);
   const sumLut=p=>p.lutR.reduce((a,b)=>a+b,0)+p.lutG.reduce((a,b)=>a+b,0)+p.lutB.reduce((a,b)=>a+b,0);
   const pLow=E.filterProfiles([medStar],box,{model:'filter',opticalKnee:true,kneeScale,amount:2.4,range:1.12,coreSwell:1,coreStrength:1,coreBlend:.6,midResponse:.15})[0];
   const pHigh=E.filterProfiles([medStar],box,{model:'filter',opticalKnee:true,kneeScale,amount:2.4,range:1.12,coreSwell:1,coreStrength:1,coreBlend:.6,midResponse:.85})[0];
   assert.ok(sumLut(pHigh)>sumLut(pLow)*1.9,`expected strong midResponse lift on medium star: low=${sumLut(pLow)}, high=${sumLut(pHigh)}`);
   // coreStrength = 0 removes core, keeps outer halo
   const pNoCore=E.filterProfiles([makeStar(120,4.5,[0.6,0.8,1])],box,{model:'filter',opticalKnee:true,kneeScale,amount:2.4,range:1.12,coreSwell:1,coreStrength:0,coreBlend:.6,midResponse:.45})[0];
   const pWithCore=E.filterProfiles([makeStar(120,4.5,[0.6,0.8,1])],box,{model:'filter',opticalKnee:true,kneeScale,amount:2.4,range:1.12,coreSwell:1,coreStrength:1,coreBlend:.6,midResponse:.45})[0];
   assert.ok(pNoCore.lutR[0]>0.02&&pNoCore.lutR[0]<pWithCore.lutR[0]*0.65,'coreStrength=0 should keep outer halo and suppress added core');
   // closePair & crowd reduce scalar amplitude smoothly without dip
   const sIso=makeStar(80,4.0,[0.7,0.85,1],{closePair:0,crowd:0});
   const sCrowd=makeStar(80,4.0,[0.7,0.85,1],{closePair:0.8,crowd:0.8});
   const pIso=E.filterProfiles([sIso],box,{model:'filter',opticalKnee:true,kneeScale,amount:2.4,range:1.12,coreSwell:1,coreStrength:1,coreBlend:.6,midResponse:.45})[0];
   const pCrowd=E.filterProfiles([sCrowd],box,{model:'filter',opticalKnee:true,kneeScale,amount:2.4,range:1.12,coreSwell:1,coreStrength:1,coreBlend:.6,midResponse:.45})[0];
   assert.ok(sumLut(pCrowd)<sumLut(pIso)*0.88,'expected closePair/crowd neighbor protection to gently attenuate crowded star');
   console.log('PASS opticalKnee LUT monotonicity, bounds, midResponse, coreStrength=0, and neighbor protection');
  }

  // 3. Full Session integration: legacy compatibility, opticalKnee persistence, midResponse, GPU parity, U Point, Personal Presets
  const jobDir=path.join(root,'job-session');
  const {w,h}=makeSky(jobDir,640,480);

  // 3a. Legacy session without opticalKnee keeps version=1 and reopens bit-identically
  const sLegacy=await Session.open(jobDir);
  const legacyReq={shrink:35,boost:0,soft:50,range:112,sat:100,coreStyle:0,coreStrength:100,coreBlend:60,follow:false,gpu:false};
  const rLeg=await sLegacy.render(legacyReq);
  assert.equal(rLeg.params.opticalKnee,undefined,'legacy request must not set opticalKnee');
  assert.equal(rLeg.params.midResponse,undefined,'legacy request must not emit top-level midResponse');
  const legacyHash=sha(Buffer.from(sLegacy.current.composite.buffer));
  const legacyHist=JSON.parse(fs.readFileSync(path.join(jobDir,'history.json'),'utf8'));
  assert.equal(legacyHist.version,1,'legacy history must remain version 1');
  const sReopenLeg=await Session.open(jobDir);
  await sReopenLeg.render({shrink:0,boost:0,soft:0,range:100,sat:100,follow:false,opticalKnee:true,midResponse:75,gpu:false},true);
  assert.equal(sReopenLeg.current.o.opticalKnee,undefined,'reopened legacy project must stay legacy opticalKnee=false');
  assert.equal(sha(Buffer.from(sReopenLeg.current.composite.buffer)),legacyHash,'reopened legacy project must be bit-identical');
  console.log('PASS legacy backward compatibility & bit-exact reopen');

  // 3b. Optical knee Quick Mode & Manual Step 3 (ranked + unranked) + midResponse separation
  const jobKnee=path.join(root,'job-knee');
  makeSky(jobKnee,640,480);
  const sKnee=await Session.open(jobKnee);
  const rBase=await sKnee.render({shrink:35,boost:0,soft:0,range:112,sat:100,coreStyle:0,coreStrength:100,coreBlend:60,midResponse:45,opticalKnee:true,follow:false,gpu:false});
  const baseComp=sKnee.current.composite.slice();
  const rLow=await sKnee.render({shrink:35,boost:0,soft:50,range:112,sat:100,coreStyle:0,coreStrength:100,coreBlend:60,midResponse:20,opticalKnee:true,follow:false,gpu:false});
  const lowComp=sKnee.current.composite.slice();
  const rHigh=await sKnee.render({shrink:35,boost:0,soft:50,range:112,sat:100,coreStyle:0,coreStrength:100,coreBlend:60,midResponse:85,opticalKnee:true,follow:false,gpu:false});
  const highComp=sKnee.current.composite.slice();
  assert.equal(rHigh.params.opticalKnee,true);
  assert.equal(rHigh.params.midResponse,85);
  const eLow=regionEnergy(lowComp,baseComp,w,160,240,22);
  const eHigh=regionEnergy(highComp,baseComp,w,160,240,22);
  assert.ok(eHigh>eLow*1.35,`Quick Mode midResponse=85 should lift medium star energy over midResponse=20 (low=${eLow}, high=${eHigh})`);
  const kneeHist=JSON.parse(fs.readFileSync(path.join(jobKnee,'history.json'),'utf8'));
  assert.equal(kneeHist.version,5,'opticalKnee history version must be 5 (never rejected v6)');
  const highHash=sha(Buffer.from(highComp.buffer));
  const sReopenKnee=await Session.open(jobKnee);
  await sReopenKnee.render({shrink:0,boost:0,soft:0,range:100,sat:100,follow:false,gpu:false},true);
  assert.equal(sReopenKnee.current.o.opticalKnee,true);
  assert.equal(sReopenKnee.current.o.midResponse,85);
  assert.equal(sha(Buffer.from(sReopenKnee.current.composite.buffer)),highHash,'reopened opticalKnee project must be bit-identical');

  // Manual Step 3 with ranked selection (softRange=10000 covers all stars)
  const dMan=defaultDetail();
  dMan.inner=35;dMan.outer=35;dMan.opacity=0;dMan.model=2;dMan.amount=grades[1][0];dMan.size=grades[1][1];dMan.swell=grades[1][2];
  dMan.softRange=10000;dMan.softFade=15;
  await sKnee.render({shrink:35,boost:0,soft:50,range:112,sat:100,midResponse:20,opticalKnee:true,manual:true,step:3,detail:{...dMan,midResponse:20},gpu:false});
  const manLow=sKnee.current.composite.slice();
  await sKnee.render({shrink:35,boost:0,soft:50,range:112,sat:100,midResponse:85,opticalKnee:true,manual:true,step:3,detail:{...dMan,midResponse:85},gpu:false});
  const manHigh=sKnee.current.composite.slice();
  assert.ok(regionEnergy(manHigh,baseComp,w,160,240,22)>regionEnergy(manLow,baseComp,w,160,240,22)*1.35,'Manual Step 3 ranked midResponse=85 must lift medium star');
  console.log('PASS opticalKnee Quick Mode + Manual Step 3 ranked midResponse & persistence');

  // 3c. OpenCL GPU parity (if GPU is present)
  const rCpu=await sKnee.render({shrink:35,boost:0,soft:50,range:112,sat:100,midResponse:45,opticalKnee:true,manual:true,step:3,detail:{...dMan,midResponse:45},gpu:false});
  const cpuBuf=sKnee.current.composite.slice();
  const rGpu=await sKnee.render({shrink:35,boost:0,soft:50,range:112,sat:100,midResponse:45,opticalKnee:true,manual:true,step:3,detail:{...dMan,midResponse:45},gpu:true});
  if(rGpu.gpu){
   const gpuBuf=sKnee.current.composite;
   let maxDiff=0;
   for(let i=0;i<cpuBuf.length;i++){
    const d=Math.abs(cpuBuf[i]-gpuBuf[i]);
    if(d>maxDiff)maxDiff=d;
   }
   assert.ok(maxDiff<=1,`GPU parity drift for opticalKnee too large: maxDiff=${maxDiff} on ${rGpu.gpu}`);
   console.log(`PASS opticalKnee GPU parity (${rGpu.gpu}, maxDiff=${maxDiff}/65535)`);
  }else{
   console.log('SKIP GPU parity (no OpenCL GPU available)');
  }

  // 3d. U Point per-mask midResponse separation on two identical medium stars
  const dUp=defaultDetail();
  dUp.inner=35;dUp.outer=35;dUp.opacity=0;dUp.model=2;dUp.amount=0;dUp.size=112;dUp.swell=100;dUp.threshold=15;
  const upBase={
   kind:'point',polarity:'add',on:true,rx:0.16,ry:0.16,gap:0.12,angle:0,op:100,lm:100,chr:100,df:50,
   model:2,amount:grades[1][0],size:grades[1][1],swell:grades[1][2],coreStrength:100,coreBlend:60,
   sat:100,threshold:15,transition:50,smode:0,far:28,tint:85,comp:100,lock:1,adaptive:1,repair:1,warmth:0,hue:0
  };
  await sKnee.render({
   shrink:35,boost:0,soft:50,range:112,sat:100,midResponse:45,opticalKnee:true,manual:true,step:3,detail:dUp,gpu:false,
   localMasks:[
    {...upBase,id:'u1',name:'低响应点',cx:160.5/w,cy:240.5/h,midResponse:15},
    {...upBase,id:'u2',name:'高响应点',cx:480.5/w,cy:240.5/h,midResponse:85}
   ]
  });
  const eUpLow=regionEnergy(sKnee.current.composite,baseComp,w,160,240,22);
  const eUpHigh=regionEnergy(sKnee.current.composite,baseComp,w,480,240,22);
  assert.ok(eUpHigh>eUpLow*1.35,`U Point per-mask midResponse=85 should exceed midResponse=15 (low=${eUpLow}, high=${eUpHigh})`);
  console.log('PASS U Point per-mask midResponse separation');

  // 3e. Personal Preset save/apply preserves opticalKnee & midResponse
  await sKnee.render({shrink:35,boost:0,soft:50,range:112,sat:100,midResponse:30,opticalKnee:true,follow:false,gpu:false});
  const saved=sKnee.preset({op:'save',name:'KneePreset',scope:'global',positions:false});
  assert.ok(saved.item&&saved.item.id,'preset save failed');
  const listed=sKnee.preset({op:'list'});
  assert.equal(listed.items.length,1);
  const applied=sKnee.preset({op:'apply',id:saved.item.id,revision:saved.item.revision,confirm:true});
  assert.equal(applied.settings.opticalKnee,true,'preset apply lost opticalKnee');
  assert.equal(applied.settings.midResponse,30,'preset apply lost midResponse');
  console.log('PASS personal preset opticalKnee + midResponse round-trip');

  console.log('ALL v6-optical-knee TESTS PASSED');
 }finally{
  if(prevData===undefined)delete process.env.STARSOFT_DATA_ROOT;
  else process.env.STARSOFT_DATA_ROOT=prevData;
  fs.rmSync(root,{recursive:true,force:true});
 }
})().catch(e=>{console.error(e);process.exitCode=1;});
