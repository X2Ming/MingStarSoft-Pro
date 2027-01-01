// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),{execFileSync}=require('node:child_process');
const GiB=2**30;
const mix=require('./optical-mix.cjs'),frames=require('./frame-cache.cjs');
function availableMemory(){
 const raw=os.freemem();
 if(process.platform!=='darwin')return raw;
 try{
  const out=execFileSync('/usr/bin/vm_stat',{encoding:'utf8',timeout:500});
  const ps=/page size of (\d+) bytes/i.exec(out);
  const pageSize=ps?Number(ps[1]):16384;
  let pages=0;
  for(const key of ['Pages free','Pages inactive','Pages speculative','Pages purgeable']){
   const m=new RegExp(key+':\\s+(\\d+)').exec(out);
   if(m)pages+=Number(m[1]);
  }
  if(pages>0)return Math.max(raw,pages*pageSize);
 }catch{}
 return raw;
}
function budget(n,free=availableMemory(),total=os.totalmem()){
 // Budget for Photoshop, the WPF bitmaps and driver allocations, even on a cold start.
 // For a small image the fixed reserve can exceed all available RAM.
 // In that case allow the image buffers at most 10% of free memory.
 const reserve=Math.max(1.25*GiB,Math.min(3*GiB,total*.15));
 const spare=Math.max(free*.10,free-reserve);
 const low=process.env.STARSOFT_LOW_MEMORY==='1'||total<=9*GiB;
 const stream=process.env.STARSOFT_LOW_MEMORY==='1'||n>80000000||n*86>spare||n*120>total||(low&&n>16000000);
 const cap=Math.max(3000000,Math.min(low?5000000:16000000,Math.floor(spare/140)));
 let scale=1;
 if(stream)while(n/(scale*scale)>cap)scale*=2;
 return {stream,scale,threads:Math.min(low?2:stream?4:8,Math.max(1,Math.floor(spare/(320*1024*1024)))),
  slab:low||spare<2*GiB?600000:spare<5*GiB?1200000:2400000};
}
function checkSpace(dir,bytes){
 const stat=fs.statfsSync(dir);
 if(stat.bavail*stat.bsize<bytes+512*1024*1024)
  throw Error('临时磁盘空间不足，请为 '+dir+' 预留至少 '+Math.ceil(bytes/GiB+.5)+' GB 可用空间。');
}
function exportSpace(session,kind){
 const {starBlend,haloPasses,items,blackMask}=session.current;
 const passes=session.stage?.passes||[];
 const shrinkBytes=passes.length>1?6+8*passes.filter(p=>!p.off).length:10;
 const bytes=kind==='tiff'?6:shrinkBytes+6*Number(starBlend.negative)+(session.stage?.boosts?8*session.stage.boosts.length:items.length||blackMask?8:0)+6*haloPasses.length;
 checkSpace(session.folder,bytes*session.w*session.h);
}
function file(dir,key,y){return path.join(dir,key+'-'+y+'.bin')}
function read(dir,key,W,b){
 const out=Buffer.allocUnsafe(b.w*b.h*6);
 for(let y=b.y;y<b.y+b.h;){
  const anchor=y-y%256,end=Math.min(anchor+256,b.y+b.h),fd=fs.openSync(file(dir,key,anchor),'r');
  try{
   while(y<end){
    const rows=b.w===W?end-y:1,len=rows*b.w*6;
    if(fs.readSync(fd,out,(y-b.y)*b.w*6,len,((y-anchor)*W+b.x)*6)!==len)throw Error('分块数据不完整，请重新读取图像。');
    y+=rows;
   }
  }finally{fs.closeSync(fd)}
 }
 return new Uint16Array(out.buffer,out.byteOffset,out.length/2);
}
// Read only the rows sampled by a zoomed-out live viewport. One open file per
// 256-row band and one scratch row, even for a full panorama.
function sampledPlane(dir,key,W,box,step){
 if(step===1)return read(dir,key,W,box);
 const {x,y,w,h}=box,out=new Uint16Array(3*Math.ceil(w/step)*Math.ceil(h/step));
 const row=new Uint16Array(3*w);
 let i=0;
 for(let gy=y;gy<y+h;){
  const anchor=gy-gy%256,end=Math.min(anchor+256,y+h);
  const fd=fs.openSync(file(dir,key,anchor),'r');
  try{
   for(;gy<end;gy+=step){
    const n=fs.readSync(fd,row,0,row.byteLength,((gy-anchor)*W+x)*6);
    if(n!==row.byteLength)throw Error('分块数据不完整，请重新读取图像。');
    for(let j=0;j<row.length;j+=3*step){
     out[i++]=row[j];out[i++]=row[j+1];out[i++]=row[j+2];
    }
   }
  }finally{fs.closeSync(fd)}
 }
 return out;
}
function rawBlock(dir,W,b,pair,keep=false){
 const orig=read(dir,'in',W,b);
 if(!pair)return {raw:orig};
 const bg=read(dir,'bg',W,b),raw=keep?new Uint16Array(orig.length):orig;
 for(let i=0;i<raw.length;i++)raw[i]=Math.max(0,orig[i]-bg[i]);
 return {raw,orig,bg};
}
function scanBlock(E,{bandDir,plane,w,h,field,grid,pair,compact},t){
 const b=E.bounds(t,w,h);
 if(compact)return require('./micro-stars.cjs').scan(rawBlock(bandDir,w,b,pair).raw,b,t,compact,E,field);
 if(grid){
  const {raw,orig,bg}=rawBlock(bandDir,w,b,pair,true);
  return E.measureReferences(raw,b,t,field,grid,orig||null,bg||null,true,true);
 }
 const pixels=plane==='inputStars'?rawBlock(bandDir,w,b,pair).raw:read(bandDir,plane,w,b);
 return E.scan(pixels,b.w,b.h,b.x,b.y,t,null,null,field);
}
function write(dir,name,b,data){
 fs.writeFileSync(file(dir,name,b.y-b.y%256),data,{flag:b.y%256?'a':'w'});
}
// Box filtering uses the true sample count in the last row/column of odd panoramas.
function reduce(src,dst,b,d,mask=false){
 const stride=Math.ceil(b.w/d),nc=mask?1:3;
 for(let y=0;y<b.h;y+=d)for(let x=0;x<b.w;x+=d){
  const hi=Math.min(b.h,y+d),right=Math.min(b.w,x+d),n=(hi-y)*(right-x);
  let r=0,g=0,blue=0;
  for(let row=y;row<hi;row++){
   for(let j=nc*(row*b.w+x),end=j+nc*(right-x);j<end;j+=nc){
    r+=src[j];if(!mask){g+=src[j+1];blue+=src[j+2]}
   }
  }
  const k=3*((b.y+y)/d*stride+x/d);
  dst[k]=Math.round(r/n);dst[k+1]=mask?dst[k]:Math.round(g/n);dst[k+2]=mask?dst[k]:Math.round(blue/n);
 }
}
const rgb=frames.toRgb;
class Bands{
 constructor(session,E,stacked,atomic,policy){
  this.s=session;this.E=E;this.stacked=stacked;this.atomic=atomic;
  const {w,h}=session;
  this.d=policy.scale;this.w=Math.ceil(w/this.d);this.h=Math.ceil(h/this.d);
  this.rows=256;
  while(this.rows>this.d&&this.rows*w>policy.slab)this.rows/=2;
  this.length=3*this.w*this.h;this.negative=false;
  checkSpace(session.folder,6*w*h+6*this.length);
 }
 *blocks(){
  const {w,h}=this.s;
  for(let y=0;y<h;y+=this.rows)yield {x:0,y,w,h:Math.min(this.rows,h-y)};
 }
 read(key,b){
  const t=performance.now(),values=read(this.s.folder,key,this.s.w,b);
  if(this.s.metrics)this.s.metrics.readMs=(this.s.metrics.readMs||0)+performance.now()-t;
  return values;
 }
 scan(plane){return {bandDir:this.s.folder,plane,pair:this.s.meta.mode==='pair'}}
 before(){
  const {s,d}=this,plane=new Uint16Array(this.length);
  for(const b of this.blocks()){
   const a=this.read('in',b),bg=this.read('bg',b);
   if(s.meta.mode==='pair'){
    if(!this.negative)for(let j=0;j<a.length;j++)if(a[j]<bg[j]){this.negative=true;break}
   }else for(let j=0;j<a.length;j++)a[j]=s.meta.screen?Math.round(bg[j]+(65535-bg[j])*a[j]/65535):Math.min(65535,bg[j]+a[j]);
   reduce(a,plane,b,d);
  }
  this.atomic(s.file('before.rgb'),rgb(plane));
 }
 mask(b,which){
  if(which===1)return this.E.renderMaskTile(this.grid,this.s.cat.f,b);
  const prot=this.E.protectionTile(this.groups[b.y/this.rows],b);
  return this.scope?this.scope(b,prot):prot;
 }
 selectShrink(p){
  this.grid=p.grid;this.groups=p.groups;this.scope=p.scope;
  if(this.maskKey!==p.maskKey)this.liveCache=null;
  this.maskKey=p.maskKey;
 }
 groupStars(stars){
  // Index the exact protection footprint once. Very wide panoramas can have
  // hundreds of slabs, most of which do not intersect any given star.
  const groups=Array.from({length:Math.ceil(this.s.h/this.rows)},()=>[]);
  for(const star of stars){
   if(!star.keep)continue;
   const radius=this.E.protectionRadius(star);
   const a=Math.max(0,Math.floor((star.y-radius)/this.rows));
   const z=Math.min(groups.length-1,Math.floor((star.y+radius)/this.rows));
   for(let j=a;j<=z;j++)groups[j].push(star);
  }
  return groups;
 }
 shrink(passes,active){
  this.pre=null;this.key=null;this.preBoost=null;this.preBoostKey=null;
  for(const p of passes)p.groups=this.groupStars(p.stars);
  this.selectShrink(passes[active]);
  const {s}=this;
  for(const b of this.blocks()){
   const {raw}=rawBlock(s.folder,b.w,b,s.meta.mode==='pair');
   const {star}=s.shrinkBlock(passes,b,raw,active);
   write(s.folder,'star',b,star);
   s.notify(43+Math.floor(11*(b.y+b.h)/s.h),'分块缩星 · 原始分辨率');
  }
 }
 // Spatial row index for boost dabs so full-sky mosaics with thousands of boosted stars stay fast.
 boostBucket(b,items){
  if(!items||!items.length)return [];
  if(this.boostItemsRef!==items){
   const groups=Array.from({length:Math.ceil(this.s.h/this.rows)},()=>[]);
   for(const it of items){
    const a=Math.max(0,Math.floor((it.y-it.R)/this.rows));
    const z=Math.min(groups.length-1,Math.floor((it.y+it.R)/this.rows));
    for(let j=a;j<=z;j++)groups[j].push(it);
   }
   this.boostItemsRef=items;this.boostGroups=groups;
  }
  if(b.y%this.rows===0&&b.h<=this.rows)return this.boostGroups[b.y/this.rows]||items;
  return items.filter(t=>t.x+t.R>=b.x&&t.y+t.R>=b.y&&t.x-t.R<b.x+b.w&&t.y-t.R<b.y+b.h);
 }
 // All coordinates are native. Include BOTH shoulders in the boost kernel's support.
 parts(b,bo,items,buildBoost){
  if(!buildBoost)return {star:this.read('star',b)};
  const {s,E}=this,pad=bo.coreStyle==='tight'?0:E.corePad;
  const y=Math.max(0,b.y-pad),x=Math.max(0,b.x-pad);
  const box={x,y,w:Math.min(s.w,b.x+b.w+pad)-x,h:Math.min(s.h,b.y+b.h+pad)-y};
  const padded=this.read('star',box);
  let boosted=s.gpu?new Uint16Array(padded.length):null;
  if(!s.accelerated(g=>g.boost(padded,bo,box.w,box.h,boosted)))boosted=E.boostPixels(padded,bo.keep,bo.core,box.w,bo.coreStyle);
  const crop=a=>box.w===b.w?a.subarray(3*(b.y-y)*b.w,3*(b.y-y+b.h)*b.w):mix.cut(a,box,b);
  return {star:crop(padded),boost:crop(boosted),mask:E.renderBoostMaskTile(this.boostBucket(b,items),b,16)};
 }
 compose(b,bo,items,black=false,halo=null,fo=null,prepared=null,starMode=null){
  const {s,E}=this;
  if(s.stage?.boosts&&items.length){
   const out=s.boostBlock(b,black?-1:starMode);
   if(halo)for(let j=0;j<out.length;j++)if(halo[j])out[j]=mix.blend(E,out[j],halo[j],fo.blendMode);
   return out;
  }
  const {star,boost,mask}=prepared||this.parts(b,bo,items,items.length);
  const bg=black?null:this.read('bg',b),mode=black?-1:(starMode!=null?starMode:(s.meta.screen?1:0));
  if(!black&&mode!==1&&this.negative){
   const orig=this.read('in',b);
   for(let j=0;j<bg.length;j++)bg[j]=Math.min(bg[j],orig[j]);
  }
  const out=new Uint16Array(star.length);
  if(!s.accelerated(g=>g.compose(star,bg,mode,mask,boost,bo,halo,fo,out,black?null:Buffer.allocUnsafe(star.length)))){
   for(let j=0;j<out.length;j++){
    let v=black?star[j]:mode===1?Math.round(bg[j]+(65535-bg[j])*star[j]/65535):mode===2?Math.max(bg[j],star[j]):mode===3?Math.round(65535*E.blendPx(bg[j]/65535,star[j]/65535,'dodge')):Math.min(65535,bg[j]+star[j]);
    if(mask&&mask[(j/3)|0])v=this.stacked(v,boost[j],mask[(j/3)|0]*bo.opacity/65535,bo.blendMode,bo.layers);
    if(halo)v=fo.blendMode==='screen'?Math.round(v+(65535-v)*halo[j]/65535):Math.round(65535*E.blendPx(v/65535,halo[j]/65535,fo.blendMode));
    out[j]=v;
   }
  }
  return out;
 }
 follow(bo,items,key,starMode=null){
  const {s}=this;
  checkSpace(s.folder,6*s.w*s.h);
  const pre=key===this.key?null:new Uint16Array(this.length);
  for(const b of this.blocks()){
   const parts=s.stage.boosts?null:this.parts(b,bo,items,true);
   write(s.folder,'follow',b,this.compose(b,bo,items,true,null,null,parts,-1));
   if(pre)reduce(this.compose(b,bo,items,false,null,null,parts,starMode),pre,b,this.d);
   s.notify(74+Math.floor(2*(b.y+b.h)/s.h),'分块测量强化星点');
  }
  if(pre){this.key=key;this.pre=pre}
 }
 clearFollow(){
  for(let y=0;y<this.s.h;y+=256)fs.rmSync(file(this.s.folder,'follow',y),{force:true});
 }
 preview(key,compare,preBoostKey,compareBoost,view,{bo,items,focusItems=items,chosen,fo,haloPasses,starMode}){
  const {s,w,h,d,E}=this;
  if(compareBoost&&s.preBoostKey!==preBoostKey){
   let pb=this.preBoostKey===preBoostKey?this.preBoost:null;
   if(!pb){
    pb=new Uint16Array(this.length);
    for(const b of this.blocks())reduce(this.compose(b,bo,[],false,null,null,null,starMode),pb,b,d);
    this.preBoost=pb;this.preBoostKey=preBoostKey;
   }
   this.atomic(s.file('preBoost.rgb'),rgb(pb));s.preBoostKey=preBoostKey;s.preBoostVersion++;
  }
  let plane;
  if(view||this.key!==key){
   plane=new Uint16Array(this.length);
   for(const b of this.blocks()){
    const src=!view?this.compose(b,bo,items,false,null,null,null,starMode):view===3?E.renderBoostMaskTile(this.boostBucket(b,focusItems),b,16):this.mask(b,view);
    reduce(src,plane,b,d,!!view);
    s.notify(80+Math.floor(14*(b.y+b.h)/s.h),'分块合成 · 缩放预览');
   }
   if(!view){this.pre=plane;this.key=key}
  }else plane=this.pre;
  const display=rgb(plane);
  if(compare&&s.preKey!==key){
   this.atomic(s.file('preSoft.rgb'),display);s.preKey=key;s.preSoftVersion++;
  }
  const passes=haloPasses||((chosen&&chosen.length)?[{chosen,fo}]:[]);
  if(passes.length&&!view){
   const scaled=passes.map(p=>mix.scalePass(p,d));
   const box={x:0,y:0,w,h};
   let drawn=false;
   if(s.gpu&&scaled.length===1&&scaled[0].opacity==null&&scaled[0].fo.model==='filter'&&!scaled[0].sources&&w*h<=16000000){
    const halo=new Uint16Array(plane.length);
    drawn=s.acceleratedFilter(scaled[0],box,halo);
    if(drawn){
     const mode=scaled[0].fo.blendMode;
     for(let i=0;i<display.length;i++)if(halo[i])display[i]=frames.rgb8[mix.blend(E,plane[i],halo[i],mode)];
    }
   }
   if(!drawn)for(const t of E.tiles(w,h)){
    const final=mix.stack(E,scaled,t,mix.cut(plane,box,t));
    for(let y=0,k=0;y<t.h;y++)for(let j=3*((y+t.y)*w+t.x),end=j+3*t.w;j<end;j++,k++)display[j]=frames.rgb8[final[k]];
   }
  }
  this.atomic(s.file('after.rgb'),display);
 }
 liveProtection(box,step,lw,lh){
  const first=Math.floor(box.y/this.rows),last=Math.floor((box.y+box.h-1)/this.rows);
  const out=new Uint16Array(lw*lh);
  out.fill(65535);
  for(let i=first;i<=last;i++){
   const top=Math.max(0,Math.ceil((i*this.rows-box.y)/step));
   const bottom=Math.min(lh,Math.ceil(((i+1)*this.rows-box.y)/step));
   if(top>=bottom)continue;
   const y=box.y+top*step;
   const slab={x:box.x,y,w:lw,h:bottom-top};
   let stars=this.groups[i];
   if(step>1){
    // Express the same profile in sample coordinates, without expanding a
    // full native mask or losing a star that straddles a slab boundary.
    stars=stars.map(a=>({x:(a.x-box.x)/step,y:(a.y-y)/step,r:a.r/step,sigma:a.sigma/step,keep:a.keep,crown:a.crown}));
    slab.x=slab.y=0;
   }
   out.set(this.E.protectionTile(stars,slab),top*lw);
  }
  return out;
 }
 livePlanes(box,step,key){
  const {s,E}=this,{w,h,gw,gh}=s.cat.f;
  const lw=Math.ceil(box.w/step),lh=Math.ceil(box.h/step);
  const rawP=sampledPlane(s.folder,'in',w,box,step),bgP=sampledPlane(s.folder,'bg',w,box,step);
  const baseP=this.negative?new Uint16Array(bgP.length):bgP;
  if(s.meta.mode==='pair')for(let j=0;j<rawP.length;j++){
   if(this.negative)baseP[j]=Math.min(bgP[j],rawP[j]);
   rawP[j]=Math.max(0,rawP[j]-bgP[j]);
  }
  const zoneP=step===1?E.renderMaskTile(this.grid,s.cat.f,box):new Uint16Array(lw*lh);
  if(step>1)for(let y=0,i=0;y<lh;y++)for(let x=0;x<lw;x++)
   zoneP[i++]=Math.round(65535*E.sampleGrid(this.grid,gw,gh,w,h,box.x+x*step,box.y+y*step));
  return {key,lw,lh,rawP,bgP,baseP,zoneP,protP:this.liveProtection(box,step,lw,lh)};
 }
 liveCurve(u,v,starMode,rx,ry,rw,rh,maxDim,blendStarPx){
  const {s}=this,step=Math.max(1,Math.ceil(Math.max(rw,rh)/maxDim));
  const key=[rx,ry,rw,rh,step].join(',');
  if(this.liveCache?.key!==key)
   this.liveCache=this.livePlanes({x:rx,y:ry,w:rw,h:rh},step,key);
  const {lw,lh,rawP,bgP,baseP,zoneP,protP}=this.liveCache;
  const bgUse=starMode===1?bgP:baseP;
  const buf=Buffer.allocUnsafe(3*lw*lh);
  for(let p=0,j=0;p<lw*lh;p++){
   const z=zoneP[p]/65535,q=protP[p]/65535;
   for(let c=0;c<3;c++,j++){
    const a=rawP[j],st=Math.round(a+q*(v[a]+z*(u[a]-v[a])-a));
    buf[j]=Math.round(blendStarPx(bgUse[j],st,starMode)/257);
   }
  }
  this.atomic(s.file('live.rgb'),buf);
  return {kind:'live',x:rx,y:ry,w:rw,h:rh,outW:lw,outH:lh};
 }
 export(kind,manifest=null,guard=()=>{}){
  const {s,E}=this,{items,chosen,haloPasses,fo,bo,blackMask,starBlend}=s.current,tiff=kind==='tiff';
  const passes=haloPasses||((chosen&&chosen.length)?[{key:'halo',chosen,fo}]:[]);
  const emitPlane=(key,b,plane)=>{
   if(manifest)manifest.band(key,plane,b.y);
   write(s.folder,key,b,plane);
  };
  exportSpace(s,kind);
  const fd=tiff?fs.openSync(s.file('composite.u16'),'w'):null;
  try{
   for(const b of this.blocks()){
    guard();
    if(tiff&&passes.some(p=>p.cores||p.opacity!=null||p.sources&&passes.length>1)){
     const pixels=this.compose(b,bo,items,false,null,null,null,starBlend.code);
     fs.writeFileSync(fd,mix.renderTo(E,passes,b,pixels));
    }else if(tiff){
     const base=passes[0]?.sources?this.compose(b,bo,items,false,null,null,null,starBlend.code):null;
     const halo0=passes.length?mix.paint(E,passes[0],b,base):null;
     const pixels=base||this.compose(b,bo,items,false,halo0,passes.length?passes[0].fo:null,null,starBlend?starBlend.code:null);
     if(base)for(let i=0;i<pixels.length;i++)pixels[i]+=halo0[i];
     for(let pi=1;pi<passes.length;pi++){
      const pfo=passes[pi].fo,hp=pfo.micro?mix.paint(E,passes[pi],b,pixels):E.paint(passes[pi].chosen,b,pfo).rgb;
      if(!s.accelerated(g=>g.blendHalo(pixels,hp,pfo,pixels,null))){
       for(let j=0;j<pixels.length;j++){
        pixels[j]=pfo.blendMode==='screen'?Math.round(pixels[j]+(65535-pixels[j])*hp[j]/65535)
         :Math.round(65535*E.blendPx(pixels[j]/65535,hp[j]/65535,pfo.blendMode));
       }
      }
     }
     fs.writeFileSync(fd,pixels);
    }else{
     const {raw,orig,bg}=rawBlock(s.folder,b.w,b,s.meta.mode==='pair',starBlend.negative);
     if(starBlend.negative){
      for(let j=0;j<bg.length;j++)bg[j]=Math.max(0,bg[j]-orig[j]);
      emitPlane('negative',b,bg);
     }
     emitPlane('raw',b,raw);
     if(s.stage.passes.length>1)s.shrinkBlock(s.stage.passes,b,raw,s.stage.active,(key,data)=>emitPlane(key,b,data));
     else{emitPlane('zone',b,this.mask(b,1));emitPlane('protect',b,this.mask(b,2))}
     if(s.stage.boosts)s.boostBlock(b,starBlend.code,(key,data)=>emitPlane(key,b,data));
     else if(items.length||blackMask){
      const {boost,mask}=this.parts(b,bo,items,true);
      emitPlane('boost',b,boost);emitPlane('mask',b,mask);
     }
     mix.layers(E,passes,b,()=>this.compose(b,bo,items,false,null,null,null,starBlend.code),
      (p,rgb)=>emitPlane(p.key,b,rgb),!!manifest);
    }
    s.notify(Math.floor(95*(b.y+b.h)/s.h),tiff?'原尺寸合成 · 16 位':'准备 Photoshop 分层数据');
   }
  }finally{if(tiff)fs.closeSync(fd)}
 }
}
module.exports={Bands,budget,scanBlock,exportSpace,sampledPlane,availableMemory};
