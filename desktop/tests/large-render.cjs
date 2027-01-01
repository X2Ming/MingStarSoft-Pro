// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Offline stress test only. Reuse a measured _DSC4289 star field and 16-bit
// planes. No input limits are changed, no new panorama is written to disk.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {Session}=require('../dist/worker.cjs'),E=require('../dist/engine.js');
const root=path.resolve(process.argv[2]);
const opts={shrink:50,boost:50,soft:50,range:125,sat:100,coreStyle:0,coreStrength:100,coreBlend:60,follow:false,gpu:true,deferHistory:true};
(async()=>{
 const s=await Session.open(path.join(root,'jobs',process.argv[3]||'4289'));
 const result=await s.render(opts);
 assert.ok(result.gpu,result.gpuError);
 const W=20000,H=15000,N=1000,{bo,fo,chosen}=s.current;
 const {star,boost,mask}=s.stage;
 const catalog=[];
 for(let y=0;y<H;y+=s.h)for(let x=0;x<W;x+=s.w)
  for(const a of chosen)if(a.x+x<W&&a.y+y<H)catalog.push({...a,x:a.x+x,y:a.y+y});
 const rgb=()=>new Uint16Array(N*N*3);
 const raw=rgb(),sky=rgb(),layer=rgb(),alpha=new Uint16Array(N*N),out=rgb();
 const after=Buffer.alloc(N*N*3),before=Buffer.alloc(N*N*3);
 const copy=(dst,src,x,y,n)=>{
  for(let j=0;j<N;j++){
   const p=((y+j)%s.h)*s.w*n;
   const row=(x%s.w)*n,k=j*N*n,len=Math.min(N*n,s.w*n-row);
   dst.set(src.subarray(p+row,p+row+len),k);
   if(len<N*n)dst.set(src.subarray(p,p+N*n-len),k+len);
  }
 };
 let peak=0,copyMs=0,paintMs=0,composeMs=0,tiles=0,changed=0,checked=0;
 const start=performance.now();
 for(let y=0;y<H;y+=N)for(let x=0;x<W;x+=N){
  let t=performance.now();
  copy(raw,star,x,y,3);copy(sky,s.base,x,y,3);copy(layer,boost,x,y,3);copy(alpha,mask,x,y,1);
  copyMs+=performance.now()-t;t=performance.now();
  const box={x,y,w:N,h:N};
  const halo=E.paint(catalog,box,fo).rgb;
  paintMs+=performance.now()-t;t=performance.now();
  s.gpu.compose(raw,sky,0,alpha,layer,bo,halo,fo,out,after,before);
  composeMs+=performance.now()-t;
  if(!after.equals(before))changed++;
  if(x>=N&&x+N+300<s.w && y>=N&&y+N+300<s.h){
   for(let j=0;j<N;j++){
    const k=3*((y+j)*s.w+x);
    assert.ok(Buffer.from(out.buffer,j*N*6,N*6).equals(Buffer.from(s.current.composite.buffer,k*2,N*6)));
   }
   checked+=N*N;
  }
  peak=Math.max(peak,process.memoryUsage().rss);
  if(++tiles%50===0)console.log('tiles',tiles,'elapsed',Math.round(performance.now()-start));
 }
 assert.equal(tiles*N*N,300000000);assert.ok(checked>0&&changed>0);
 const report={W,H,tiles,changed,checked,stars:catalog.length,gpu:result.gpu,seconds:(performance.now()-start)/1000,copyMs,paintMs,composeMs,peakSampleMiB:peak/1048576};
 console.log(report);fs.writeFileSync(path.join(root,'large-render.json'),JSON.stringify(report,null,2));
})().catch(e=>{console.error(e);process.exitCode=1});
