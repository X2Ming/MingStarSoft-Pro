// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

// Single-photo mode shares the native project, history and spatial U Point
// editor with stage 1. It never calls the star detector or requires a bg plane.
const fs=require('node:fs');
const zones=require('./zone-masks.cjs'),{sampledPlane}=require('./bands.cjs');
const plateKey=d=>[d.pfStyle,d.pfGate,d.pfKnee,d.pfRadius,d.pfAngle,d.pfRays].join('/');
const labels=['HDF','辉光','黑柔','白柔','横纹','光华'];
const controls={
 pfStyle:[0,5,0],pfAmount:[0,200,62],pfRadius:[1,200,52],pfGate:[0,100,62],
 pfKnee:[1,100,48],pfBlack:[0,100,35],pfColor:[0,200,100],pfWarm:[-100,100,0],
 pfAngle:[-90,90,0],pfRays:[2,8,4]
};
const keys=Object.keys(controls);
const clip=x=>x<=0?0:x>=1?1:x;
const ease=x=>x*x*(3-2*x);
const bytes=v=>Buffer.from(v.buffer,v.byteOffset,v.byteLength);
const word=b=>new Uint16Array(b.buffer,b.byteOffset,b.byteLength/2);
const check=(ok,msg)=>{if(!ok)throw Error(msg)};

// The original encoding and ICC bytes go back to the native writer. Only
// the light estimate uses a transfer curve; spatial filtering never runs in
// 8-bit display space. Keep a dense toe for the inverse transfer function.
function transfer(profile){
 const p=String(profile||'');
 const power=/ProPhoto|ROMM/i.test(p)?1.8:/Adobe RGB|Display RGB/i.test(p)?2.19921875:0;
 const decode=v=>power?(power===1.8&&v<.03125?v/16:v**power):v<=.04045?v/12.92:((v+.055)/1.055)**2.4;
 const encode=v=>power?(power===1.8&&v<.001953125?16*v:v**(1/power)):v<=.0031308?v*12.92:1.055*v**(1/2.4)-.055;
 const lin=new Float32Array(65536),inv=new Float32Array(65537);
 for(let i=0;i<=65535;i++){lin[i]=decode(i/65535);inv[i]=encode(i/65536)}
 inv[65536]=1;
 return {lin,inv};
}
function encoded(inv,v){
 const t=clip(v)*65536,i=Math.min(65535,t|0);
 return inv[i]+(inv[i+1]-inv[i])*(t-i);
}

// One running sum for an entire line. Skew successive scanlines for oblique
// streaks. Each pixel is visited exactly once and the sum never wraps edges.
// Multiple passes form an even, smoothly tapering kernel at constant cost.
function sweep(src,dst,w,h,r,vertical,slope=0){
 const n=vertical?h:w,m=vertical?w:h;
 if(Math.abs(slope)*(n-1)<.5)slope=0;
 if(!r||n===1){dst.set(src);return}
 const pitch=vertical?3:3*w,step=vertical?3*w:3;
 const origin=slope<0?Math.round((n-1)*slope):0;
 const off=new Int32Array(n),pos=new Int32Array(n);
 for(let j=0;j<n;j++){
  off[j]=Math.round(j*slope)-origin;
  pos[j]=j*step+off[j]*pitch;
 }
 const extra=Math.abs(origin||off[n-1]),den=1/(2*r+1);
 for(let y=-extra;y<m;y++){
  const base=y*pitch;
  let lo=0,hi=n-1;
  if(slope){
   while(lo<n&&(y+off[lo]<0||y+off[lo]>=m))lo++;
   while(hi>=lo&&(y+off[hi]<0||y+off[hi]>=m))hi--;
   if(hi<lo)continue;
  }
  let a=0,b=0,c=0;
  const first=base+pos[lo],last=base+pos[hi];
  if(!slope){a=src[first]*r;b=src[first+1]*r;c=src[first+2]*r}
  for(let k=lo;k<=Math.min(hi,lo+r);k++){
   const j=base+pos[k];a+=src[j];b+=src[j+1];c+=src[j+2];
  }
  if(!slope&&lo+r>hi){
   const t=lo+r-hi;a+=src[last]*t;b+=src[last+1]*t;c+=src[last+2]*t;
  }
  for(let x=lo;x<=hi;x++){
   const j=base+pos[x];
   dst[j]=a*den;dst[j+1]=b*den;dst[j+2]=c*den;
   if(x-r>=lo||!slope){
    const k=x-r>=lo?base+pos[x-r]:first;
    a-=src[k];b-=src[k+1];c-=src[k+2];
   }
   if(x+r+1<=hi||!slope){
    const k=x+r+1<=hi?base+pos[x+r+1]:last;
    a+=src[k];b+=src[k+1];c+=src[k+2];
   }
  }
 }
}
function add(dst,src,k){for(let i=0;i<dst.length;i++)dst[i]+=src[i]*k}
function soften(a,b,w,h,r){
 // Three separable passes suppress the flat plateau of a single box.
 for(let j=0;j<3;j++){
  const half=Math.floor(r+(j+.5)/3);
  if(half){sweep(a,b,w,h,half,false);sweep(b,a,w,h,half,true)}
 }
}
function rays(src,temp,work,out,w,h,opt,r){
 const count=opt.pfStyle===4?1:opt.pfRays;
 soften(src,temp,w,h,Math.max(.65,Math.min(2.4,r*.06)));
 add(out,src,.09);
 for(let axis=0;axis<count;axis++){
  const angle=opt.pfAngle*Math.PI/180+axis*Math.PI/count;
  const x=Math.cos(angle),y=Math.sin(angle),vert=Math.abs(y)>Math.abs(x);
  const slope=vert?x/y:y/x;
  const long=Math.max(2,Math.round(r*(count===1?4.25:2.9)*Math.max(Math.abs(x),Math.abs(y))));
  const short=Math.max(1,Math.round(long*.23));
  sweep(src,temp,w,h,short,vert,slope);
  sweep(temp,work,w,h,short,vert,slope);
  add(out,work,.33/count);
  sweep(work,temp,w,h,long,vert,slope);
  sweep(temp,work,w,h,long,vert,slope);
  add(out,work,.58/count);
 }
}
function illuminate(field,opt,workspace,guard){
 const {gw:w,gh:h,light,source}=field;
 const {pfStyle:style}=opt;
 const {seed:a,tmp:b,work}=workspace;
 const out=new Float32Array(light.length);
 const k=opt.pfKnee*.0048+.008,threshold=opt.pfGate*.01;
 const r=Math.max(.85,opt.pfRadius*Math.max(w,h)/4000);
 // Smooth in brightness, never a binary threshold. A highlight smaller than
 // a display cell still contributes its energy to the plate.
 for(let i=0;i<a.length;i+=3){
  const l=.2126*source[i]+.7152*source[i+1]+.0722*source[i+2];
  const peak=Math.max(source[i],source[i+1],source[i+2]);
  const level=(l*.62+peak*.38)/65535;
  const emit=field.peak?Math.max(level,field.peak[i/3]*.86):level;
  let gate=ease(clip((emit-threshold+k)/(1.45*k)));
  if(style===0)gate*=gate;
  else if(style===2)gate=.06+.94*gate;
  else if(style===3)gate=.32+.68*gate;
  else if(style>=4)gate*=gate*emit;
  a[i]=light[i]*gate;a[i+1]=light[i+1]*gate;a[i+2]=light[i+2]*gate;
 }
 guard();
 if(style>=4)rays(a,b,work,out,w,h,opt,r);
 else{
  // Nested diffusion radii share all preceding convolutions. The relative
  // weights control the shoulder independently from the distant halo.
  const weights=[[.48,.39,.13],[.19,.38,.43],[.52,.36,.12],[.25,.39,.36]][style];
  const reach=[.82,1.35,.95,1.18][style]*r;
  for(let j=0;j<3;j++){
   soften(a,b,w,h,Math.max(.68,reach*[.17,.52,1.27][j]));
   add(out,a,weights[j]);guard();
  }
 }
 return out;
}
// Evaluate the same lighting plate in preview and export. Only the additive
// light is interpolated. A full-resolution pixel always starts from its own
// 16-bit value, never from a rescaled proxy of the photograph.
function blend(input,out,plate,field,layer,box,preview,scope,sx=1,sy=1){
 const {gw,gh,w,h,tf:{lin,inv}}=field;
 const d=layer.detail,style=d.pfStyle,amt=d.pfAmount/100,protect=d.pfBlack/100;
 const gain=[.57,.94,.38,.49,1.55,1.84][style];
 const warm=d.pfWarm/100,sat=d.pfColor/100;
 const shiftR=1+.53*warm,shiftG=1-.06*Math.abs(warm),shiftB=1-.56*warm;
 const mask=scope?new Uint16Array(box.w*box.h).fill(65535):null;
 if(mask)scope(box,mask,preview?w/gw:sx,preview?h/gh:sy);
 const stepX=preview?1:sx*gw/w,stepY=preview?1:sy*gh/h;
 for(let y=0,i=0,p=0;y<box.h;y++){
  const gy=Math.min(gh-1,Math.max(0,(box.y+y+.5)*stepY-.5)),y0=gy|0,dy=gy-y0;
  const row=3*y0*gw,bt=y0+1<gh?gw*3:0;
  for(let x=0;x<box.w;x++,i+=3,p++){
   const opacity=mask?mask[p]/65535:1;
   const r=input[i],g=input[i+1],b=input[i+2];
   if(!opacity){out[i]=r;out[i+1]=g;out[i+2]=b;continue}
   const gx=Math.min(gw-1,Math.max(0,(box.x+x+.5)*stepX-.5)),x0=gx|0,dx=gx-x0;
   const q=row+3*x0,t=x0+1<gw?3:0;
   let R=plate[q],G=plate[q+1],B=plate[q+2];
   if(!preview){
    const a=(1-dx)*(1-dy),z=dx*(1-dy),c=(1-dx)*dy,f=dx*dy;
    R=R*a+plate[q+t]*z+plate[q+bt]*c+plate[q+bt+t]*f;
    G=G*a+plate[q+t+1]*z+plate[q+bt+1]*c+plate[q+bt+t+1]*f;
    B=B*a+plate[q+t+2]*z+plate[q+bt+2]*c+plate[q+bt+t+2]*f;
   }
   const L=.2126*R+.7152*G+.0722*B;
   const y0p=(.2126*r+.7152*g+.0722*b)/65535;
   const dark=1-ease(clip(y0p*3));
   const density=1-protect*dark;
   const shadow=style===2?.09+.91*ease(clip(y0p*3.5)):1;
   const exposure=amt*density*shadow;
   const veil=style===3?.0105*(1-.6*y0p):0;
   const loss=style===2?.10:style===3?.16:style===0?.035:0;
   for(let k=0;k<3;k++){
    const value=input[i+k],v=lin[value];
    const color=k===0?R:k===1?G:B;
    const halo=Math.max(0,L+(color-L)*sat)*(k===0?shiftR:k===1?shiftG:shiftB);
    const energy=exposure*(gain*halo+veil);
    if(energy<=1e-12){out[i+k]=value;continue}
    const rolled=v+(1-v)*energy/(1+energy);
    const soften=exposure*loss*Math.min(1,9*L);
    const dest=encoded(inv,rolled+(Math.min(v,halo)-v)*soften);
    out[i+k]=Math.round(value+(dest*65535-value)*opacity);
   }
  }
 }
}
function scopeField(f){
 const d=Math.max(1,Math.ceil(Math.max(f.gw,f.gh)/384));
 const gw=Math.ceil(f.gw/d),gh=Math.ceil(f.gh/d);
 const rgb=new Uint8Array(gw*gh*3),lum=new Float32Array(gw*gh);
 for(let y=0,i=0;y<gh;y++){
  for(let x=0;x<gw;x++,i++){
   let r=0,g=0,b=0,n=0;
   for(let j=y*d;j<Math.min(f.gh,y*d+d);j++)for(let k=x*d;k<Math.min(f.gw,x*d+d);k++){
    const p=3*(j*f.gw+k);r+=f.source[p];g+=f.source[p+1];b+=f.source[p+2];n++;
   }
   lum[i]=(.2126*r+.7152*g+.0722*b)/(65535*n);
   rgb[i*3]=Math.round(r/(257*n));rgb[i*3+1]=Math.round(g/(257*n));rgb[i*3+2]=Math.round(b/(257*n));
  }
 }
 return {gw,gh,w:f.w,h:f.h,lum,previewRgb:rgb};
}
function display(v){
 const buf=Buffer.allocUnsafe(v.length);
 for(let i=0;i<v.length;i++)buf[i]=Math.round(v[i]/257);
 return buf;
}
class PhotoSession{
 constructor(session){
  this.host=session;
  const {w,h}=session;
  // Keep this sampling scale deterministic across hosts, memory settings
  // and re-opened projects. The floor map also covers partial edge pixels.
  const d=this.divisor=Math.ceil(Math.max(Math.sqrt(w*h/1600000),w/2560,h/2560));
  const gw=Math.ceil(w/d),gh=Math.ceil(h/d),n=gw*gh;
  const source=new Uint16Array(n*3),light=new Float32Array(n*3);
  const peak=d>1?new Float32Array(n):null;
  const tf=transfer(session.meta.profile);
  const acc=d>1?new Float64Array(gw*3):null;
  const xidx=Int32Array.from({length:w},(_,i)=>Math.min(gw-1,Math.floor((i+.5)*gw/w)));
  const count=new Int32Array(gw);
  for(const col of xidx)count[col]++;
  let last=-1,lines=0;
  const finish=()=>{
   if(d===1||last<0)return;
   for(let x=0,k=0;x<gw;x++){
    const size=count[x]*lines;
    for(let c=0;c<3;c++,k++){
     const j=last*gw*3+k;
     source[j]=Math.round(acc[k]/size);light[j]/=size;
    }
   }
   lines=0;acc.fill(0);
  };
  this.field={w,h,gw,gh,source,light,peak,tf};
  this.addBand=(y,raw)=>{
   if(d===1){
    source.set(raw,3*w*y);
    for(let j=0;j<raw.length;j++)light[3*w*y+j]=tf.lin[raw[j]];
   }else for(let j=0;j<raw.length;y++){
    const row=Math.min(gh-1,Math.floor((y+.5)*gh/h));
    if(row!==last){finish();last=row}
    lines++;
    for(let x=0;x<w;x++,j+=3){
     const k=xidx[x]*3,p=k+row*gw*3;
     const r=raw[j],g=raw[j+1],b=raw[j+2];
     acc[k]+=r;acc[k+1]+=g;acc[k+2]+=b;
     light[p]+=tf.lin[r];light[p+1]+=tf.lin[g];light[p+2]+=tf.lin[b];
     const v=(.62*(.2126*r+.7152*g+.0722*b)+.38*Math.max(r,g,b))/65535;
     if(peak[p/3]<v)peak[p/3]=v;
    }
   }
  };
  this.prepare=()=>{
   finish();this.addBand=this.prepare=null;
   const f=this.mask=scopeField(this.field);
   session.cat={f,grid:[]};
   fs.writeFileSync(session.file('before.rgb'),display(source));
  };
  this.cache=new Map();
  this.limit=process.env.STARSOFT_LOW_MEMORY==='1'?1:Math.min(5,Math.max(1,Math.floor(40000000/(n*12))));
 }
 // A separate, bounded gesture cache. The precise preview/print plates
 // remain valid while the pointer moves and live frames never touch history.
 proxy(){
  if(this.draft)return this.draft;
  const f=this.field,{w,h,tf}=f;
  const d=Math.ceil(Math.sqrt(f.gw*f.gh/190000));
  const scene=Object.create(PhotoSession.prototype);
  scene.host=this.host;scene.mask=this.mask;scene.cache=new Map();scene.limit=5;
  if(d===1){scene.field=f;this.draft=scene;return scene}
  const gw=Math.ceil(f.gw/d),gh=Math.ceil(f.gh/d);
  const source=new Uint16Array(3*gw*gh),light=new Float32Array(3*gw*gh);
  const peak=new Float32Array(gw*gh);
  for(let y=0,i=0;y<gh;y++)for(let x=0;x<gw;x++,i++){
   let r=0,g=0,b=0,n=0;
   const a=3*i;
   const x0=Math.round(x*f.gw/gw),x1=Math.round((x+1)*f.gw/gw);
   const y0=Math.round(y*f.gh/gh),y1=Math.round((y+1)*f.gh/gh);
   for(let yy=y0;yy<y1;yy++)for(let xx=x0;xx<x1;xx++){
    const j=3*(yy*f.gw+xx);
    r+=f.source[j];g+=f.source[j+1];b+=f.source[j+2];n++;
    for(let c=0;c<3;c++)light[a+c]+=f.light[j+c];
    const t=f.peak?f.peak[j/3]:Math.max(f.source[j],f.source[j+1],f.source[j+2])/65535;
    if(t>peak[i])peak[i]=t;
   }
   source[a]=Math.round(r/n);source[a+1]=Math.round(g/n);source[a+2]=Math.round(b/n);
   for(let c=0;c<3;c++)light[a+c]/=n;
  }
  scene.field={gw,gh,light,source,peak,w,h,tf};
  this.draft=scene;
  return scene;
 }
 plate(d,guard){
  const key=plateKey(d);
  let v=this.cache.get(key);
  if(v)this.cache.delete(key);
  else{
   const n=this.field.light.length;
   this.workspace??={seed:new Float32Array(n),tmp:new Float32Array(n),work:new Float32Array(n)};
   if(this.cache.size>=this.limit)this.cache.delete(this.cache.keys().next().value);
   v=illuminate(this.field,d,this.workspace,guard);
  }
  this.cache.set(key,v);return v;
 }
 active(o){return o.filters.filter(f=>f.on&&f.opacity&&f.detail.pfAmount)}
 inspect(box,req,atomic){
  const s=this.host,{o,frame}=s.current;
  const pixels=sampledPlane(s.folder,'in',s.w,box,1);
  let global=null;
  for(const layer of this.active(o)){
   const plate=this.plate(layer.detail,()=>{});
   const scope=zones.scopeMasks(this.mask,layer.masks,layer.opacity);
   if(req.compare&&layer.selected&&layer.masks?.length){
    global=pixels.slice();
    blend(global,global,plate,this.field,layer,box,false,zones.scopeMasks(this.mask,[],layer.opacity));
   }else if(global)blend(global,global,plate,this.field,layer,box,false,scope);
   blend(pixels,pixels,plate,this.field,layer,box,false,scope);
  }
  if(req.compare)atomic(s.file('reference.rgb'),display(global||pixels));
  if(req.raw!==false)atomic(s.file('inspect.u16'),bytes(pixels));
  atomic(s.file('inspect.rgb'),display(pixels));
  return {kind:'native',...box,outW:box.w,outH:box.h,frame};
 }
 live(o,view,atomic){
  const s=this.host,{w,h}=s,proxy=this.proxy();
  let {box:b,d,outW,outH}=view,pixels,box,sx,sy;
  if(b.w*b.h<w*h/4&&b.w*b.h<=4000000){
   // Read a bounded, zoomed area once. The illumination is always evaluated
   // with the whole frame as context, including light from off-screen.
   const key=JSON.stringify([b,d]);
   if(proxy.roi?.key!==key)proxy.roi={key,data:sampledPlane(s.folder,'in',w,b,d)};
   pixels=proxy.roi.data.slice();
   box={x:(b.x+.5)/d-.5,y:(b.y+.5)/d-.5,w:outW,h:outH};
   sx=sy=d;
  }else{
   const f=proxy.field;
   pixels=f.source.slice();outW=f.gw;outH=f.gh;sx=w/outW;sy=h/outH;
   b={x:0,y:0,w,h};box={x:0,y:0,w:outW,h:outH};
  }
  for(const layer of this.active(o)){
   // An intensity, colour or mask drag needs no new blur. Read the
   // settled light directly. Only a changed optical shape needs a proxy.
   const ready=this.cache.get(plateKey(layer.detail));
   const plate=ready||proxy.plate(layer.detail,()=>{});
   const scope=zones.scopeMasks(this.mask,layer.masks,layer.opacity);
   blend(pixels,pixels,plate,ready?this.field:proxy.field,layer,box,false,scope,sx,sy);
  }
  atomic(s.file('live.rgb'),display(pixels));
  return {kind:'draft',...b,outW,outH,frame:s.current.frame};
 }
 render(o,input,atomic){
  const t=performance.now(),s=this.host,{w,h}=s,{gw,gh,source}=this.field;
  const box={x:0,y:0,w:gw,h:gh},layers=this.active(o);
  const result=layers.length?source.slice():source;
  for(const layer of layers){
   const plate=this.plate(layer.detail,()=>{});
   const scope=zones.scopeMasks(this.mask,layer.masks,layer.opacity);
   blend(result,result,plate,this.field,layer,box,true,scope);
  }
  atomic(s.file('after.rgb'),display(result));
  const frame=++s.sequence;
  s.current={o,frame};s.pendingHistory={o,index:input.historyIndex};
  const persistent=input.deferHistory?false:s.commitHistory();
  return {kind:'ready',photo:true,frame,w,h,divisor:this.divisor,stream:true,persistent,
   timing:{totalMs:performance.now()-t,pixels:gw*gh,mode:'photo'},soft:layers.length,
   params:o,points:[],localMaskCounts:{},preSoftVersion:0,preBoostVersion:0,gpu:'',gpuError:''};
 }
 export(kind,guard,atomic){
  const s=this.host,{w,h}=s,layers=this.active(s.current.o);
  const need=w*h*6,stat=fs.statfsSync(s.folder);
  check(stat.bavail*stat.bsize>=need+128*1024*1024,'通用柔焦临时盘空间不足，请更换暂存盘。');
  // The sole scratch file is reused in place across the stack. No second
  // full-sized RGB image lives in RAM, even for an arbitrary layer count.
  const tmp=s.file('photo-next.u16'),passes=Math.max(1,layers.length);
  let fd=fs.openSync(tmp,'w+');
  try{
   const chunk=Math.max(1,Math.min(128,Math.floor(700000/w)));
   const scratch=Buffer.allocUnsafe(chunk*w*6);
   for(let n=0;n<passes;n++){
    const layer=layers[n];
    guard();
    const plate=layer?this.plate(layer.detail,guard):null;
    const scope=layer?zones.scopeMasks(this.mask,layer.masks,layer.opacity):null;
    for(let y=0;y<h;y+=256){
     let src=n===0?fs.openSync(s.file('in-'+y+'.bin'),'r'):fd;
     try{
      for(let row=y;row<Math.min(y+256,h);row+=chunk){
       guard();
       const rows=Math.min(y+256,h,row+chunk)-row,sz=6*w*rows;
       const buf=scratch.subarray(0,sz),at=row*w*6;
       check(fs.readSync(src,buf,0,sz,n===0?(row-y)*w*6:at)===sz,'读取照片分块失败。');
       if(plate){
        const rgb=word(buf);
        blend(rgb,rgb,plate,this.field,layer,{x:0,y:row,w,h:rows},false,scope);
       }
       check(fs.writeSync(fd,buf,0,sz,at)===sz,'写入照片分块失败。');
       s.notify(Math.round(99*(n+(row+rows)/h)/passes),'合成原尺寸照片 · '+(n+1)+' / '+passes);
      }
     }finally{if(!n)fs.closeSync(src)}
    }
   }
   fs.closeSync(fd);fd=null;guard();
   if(kind==='tiff')fs.renameSync(tmp,s.file('composite.u16'));
   else{
    const handle=fs.openSync(tmp,'r');
    try{
     for(let y=0;y<h;y+=256){
      guard();
      const span=Buffer.allocUnsafe(w*Math.min(h-y,256)*6);
      check(fs.readSync(handle,span,0,span.length,6*w*y)===span.length,'读取 Photoshop 图层失败。');
      fs.writeFileSync(s.file('photo-'+y+'.bin'),span);
     }
    }finally{fs.closeSync(handle)}
    atomic(s.file('output.json'),JSON.stringify({photo:true,labels:layers.map(f=>labels[f.detail.pfStyle])}));
   }
   return {kind};
  }finally{if(fd!==null)fs.closeSync(fd);fs.rmSync(tmp,{force:true})}
 }
}
module.exports={PhotoSession,controls,keys,labels};
