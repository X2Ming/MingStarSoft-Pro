// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

// The zone list is deliberately independent of optical recipes and star IDs.
const allowed=new Set('id name kind polarity on cx cy rx ry gap angle op lm chr df sx sy group'.split(' '));
const valid=(ok,why)=>{if(!ok)throw Error('银河局部蒙版'+why)};
const clamp=v=>Math.max(0,Math.min(1,v));
const ease=v=>v*v*(3-2*v);
function cleanZoneMasks(list){
 if(list==null)return null;
 valid(Array.isArray(list)&&list.length<=32,'最多支持 32 个区域。');
 if(!list.length)return null;
 const ids=new Set();
 return list.map((m,i)=>{
  valid(m&&typeof m==='object','包含无效字段。');
  for(const k in m)if(Object.prototype.hasOwnProperty.call(m,k)&&!allowed.has(k))valid(false,'包含无效字段。');
  const {id,kind,polarity='add',on=true,cx,cy,rx=.16,ry=rx,gap=.12,angle=0,op=100,lm=50,chr=50,df=50}=m;
  valid(typeof id==='string'&&id.trim()===id&&id.length&&id.length<=64&&!ids.has(id),'编号无效或重复。');
  ids.add(id);
  valid(['point','line'].includes(kind)&&['add','exclude'].includes(polarity)&&typeof on==='boolean','类型无效。');
  const name=m.name??((kind==='point'?'控制点 ':'控制线 ')+(i+1));
  valid(typeof name==='string'&&name.length<=48,'名称无效。');
  const unit=x=>Number.isFinite(x)&&x>=0&&x<=1;
  valid(unit(cx)&&unit(cy)&&[rx,ry,gap].every(x=>Number.isFinite(x)&&x>=.0005&&x<=3)
    &&Number.isFinite(angle)&&Math.abs(angle)<=4*Math.PI,'位置或尺寸无效。');
  valid([op,lm,chr,df].every(x=>Number.isInteger(x)&&x>=0&&x<=100),'百分比超出范围。');
  const item={id,name,kind,polarity,on,cx,cy,rx,ry,gap,angle,op,lm,chr,df};
  if(m.sx!=null||m.sy!=null){
   valid(unit(m.sx)&&unit(m.sy),'取样坐标无效。');item.sx=m.sx;item.sy=m.sy;
  }
  if(m.group!=null){
   valid(typeof m.group==='string'&&m.group.length&&m.group.length<=48,'分组无效。');item.group=m.group;
  }
  return item;
 });
}

// Match sampleGrid's half-pixel convention for both RGB and luminance.
function sample(a,w,h,u,v,stride=1,c=0){
 const x=Math.max(0,Math.min(w-1,u*w-.5)),y=Math.max(0,Math.min(h-1,v*h-.5));
 const i=Math.floor(x),j=Math.floor(y),dx=x-i,dy=y-j;
 const p=(j*w+i)*stride+c,q=i+1<w?stride:0,t=j+1<h?w*stride:0;
 return (a[p]*(1-dx)+a[p+q]*dx)*(1-dy)+(a[p+t]*(1-dx)+a[p+t+q]*dx)*dy;
}
function applyZoneMasks(grid,field,masks,onlyId=null){
 const {gw,gh,w,h,lum,previewRgb:rgb}=field;
 const unit=Math.min(w,h),solo=onlyId!=null;
 if(solo)grid.fill(0);
 for(const m of masks||[]){
  if(!m.on||!m.op||(solo&&m.id!==onlyId))continue;
  const u=m.sx??m.cx,v=m.sy??m.cy;
  const ref=sample(lum,gw,gh,u,v);
  const c0=sample(rgb,gw,gh,u,v,3,0),c1=sample(rgb,gw,gh,u,v,3,1),c2=sample(rgb,gw,gh,u,v,3,2);
  const scale=Math.max(12.75,c0+c1+c2);
  const cr=c0/scale,cg=c1/scale,cb=c2/scale;
  // Inverse sigma drops continuously to zero at 100 (no restriction).
  const lm=(100-m.lm)/(1.5+.19*m.lm),chr=(100-m.chr)/(1.8+.23*m.chr);
  const cos=Math.cos(m.angle),sin=Math.sin(m.angle),line=m.kind==='line';
  const rx=Math.max(1,m.rx*unit),ry=Math.max(1,m.ry*unit),gap=Math.max(1,m.gap*unit);
  const inner=1-m.df/100,op=m.op/100,white=m.polarity==='add';
  const ex=(Math.abs(rx*cos)+Math.abs(ry*sin))/w,ey=(Math.abs(rx*sin)+Math.abs(ry*cos))/h;
  const x0=line?0:Math.max(0,Math.floor((m.cx-ex)*gw)),x1=line?gw:Math.min(gw,Math.ceil((m.cx+ex)*gw));
  const y0=line?0:Math.max(0,Math.floor((m.cy-ey)*gh)),y1=line?gh:Math.min(gh,Math.ceil((m.cy+ey)*gh));
  for(let y=y0;y<y1;y++){
   const dy=((y+.5)/gh-m.cy)*h;
   for(let x=x0;x<x1;x++){
    const dx=((x+.5)/gw-m.cx)*w,ly=-dx*sin+dy*cos,i=y*gw+x;
    let weight;
    if(line)weight=ease(clamp(1+ly/gap));
    else{
     const r2=((dx*cos+dy*sin)/rx)**2+(ly/ry)**2;
     if(r2>=1)continue;
     weight=r2<=inner*inner?1:ease((1-Math.sqrt(r2))/(1-inner));
    }
    if(!weight)continue;
    if(lm||chr){
     let dist=((lum[i]-ref)*lm)**2;
     if(chr){
      const p=3*i,a=rgb[p],b=rgb[p+1],c=rgb[p+2],k=1/Math.max(12.75,a+b+c);
      dist+=chr*chr*((a*k-cr)**2+(b*k-cg)**2+(c*k-cb)**2);
     }
     weight*=Math.exp(-.5*dist);
    }
    weight=clamp(weight*op);
    grid[i]=solo?weight:white?grid[i]+(1-grid[i])*weight:grid[i]*(1-weight);
   }
  }
 }
 return grid;
}

// A long drag must not enqueue three new Float32 arrays per mouse event.
// Same clamped, separable box as engine.buildMaskGrid. The committed path
// still uses the engine, and tests compare the two float grids bit-for-bit.
function boxPass(a,b,lines,len,step,pitch,r){
 const span=2*r+1;
 for(let j=0;j<lines;j++){
  const start=j*pitch;
  let sum=0;
  for(let k=-r;k<=r;k++)sum+=a[start+Math.max(0,Math.min(len-1,k))*step];
  for(let i=0;i<len;i++){
   b[start+i*step]=sum/span;
   sum+=a[start+Math.min(len-1,i+r+1)*step]-a[start+Math.max(0,i-r)*step];
  }
 }
}
function liveGrid(E,field,opt,scratch){
 const {lum,grad,ha,sel,gw,gh}=field,{a,b}=scratch;
 const gs=clamp(opt.gradSub||0),r=Math.max(0,Math.min(24,Math.round(opt.smoothness)));
 for(let i=0;i<a.length;i++){
  const bg=Math.max(0,lum[i]-gs*grad[i]);
  a[i]=E.levelsWeight(bg,opt)*(1-ha[i])*(sel?sel[i]:1);
 }
 for(let k=0;r&&k<3;k++){
  boxPass(a,b,gh,gw,1,gw,r);
  boxPass(b,a,gw,gh,gw,1,r);
 }
 return a;
}

// One reusable byte plane, even when the source is streamed in bands.
function preview(grid,field,maxDim,prev){
 const {gw,gh,w,h}=field;
 const ratio=Math.min(1,Math.min(1280,maxDim)/Math.max(w,h));
 const width=Math.max(1,Math.round(w*ratio)),height=Math.max(1,Math.round(h*ratio));
 const bytes=prev?.length===width*height?prev:Buffer.allocUnsafe(width*height);
 for(let y=0;y<height;y++){
  const gy=Math.max(0,Math.min(gh-1,(y+.5)*gh/height-.5)),j=Math.floor(gy),fy=gy-j;
  const a=j*gw,b=Math.min(gh-1,j+1)*gw;
  for(let x=0;x<width;x++){
   const gx=Math.max(0,Math.min(gw-1,(x+.5)*gw/width-.5)),i=Math.floor(gx),t=Math.min(gw-1,i+1),fx=gx-i;
   const top=grid[a+i]*(1-fx)+grid[a+t]*fx,bot=grid[b+i]*(1-fx)+grid[b+t]*fx;
   bytes[y*width+x]=Math.round(255*(top*(1-fy)+bot*fy));
  }
 }
 return {bytes,outW:width,outH:height};
}
// Filter scopes modulate the strength of the finished curve. Galaxy membership
// stays independent. Sample colour on the shared field, but evaluate geometry
// at pixel centres so even a small point on a panorama survives tiling.
function scopeMasks(field,masks,opacity=100){
 const {gw,gh,w,h,lum,previewRgb:rgb}=field,unit=Math.min(w,h);
 const active=(masks||[]).filter(m=>m.on);
 if(!active.length&&opacity===100)return null;
 const include=active.some(m=>m.polarity==='add');
 const rows=active.filter(m=>m.op>0).map(m=>{
  const sin=Math.sin(m.angle),cos=Math.cos(m.angle),line=m.kind==='line';
  const rx=Math.max(1,m.rx*unit),ry=Math.max(1,m.ry*unit),gap=Math.max(1,m.gap*unit);
  const inner=1-m.df/100,op=m.op/100;
  const ex=Math.hypot(rx*cos,ry*sin),ey=Math.hypot(rx*sin,ry*cos);
  const cx=m.cx*w,cy=m.cy*h;
  let similarity=null;
  if(m.lm<100||m.chr<100){
   const u=m.sx??m.cx,v=m.sy??m.cy;
   const level=sample(lum,gw,gh,u,v),ref=[0,1,2].map(c=>sample(rgb,gw,gh,u,v,3,c));
   const sum=Math.max(12.75,ref[0]+ref[1]+ref[2]);
   const lm=(100-m.lm)/(1.5+.19*m.lm),chr=(100-m.chr)/(1.8+.23*m.chr);
   similarity=new Float32Array(gw*gh);
   for(let i=0;i<similarity.length;i++){
    let dist=((lum[i]-level)*lm)**2;
    if(chr){
     const j=i*3,total=Math.max(12.75,rgb[j]+rgb[j+1]+rgb[j+2]);
     for(let c=0;c<3;c++)dist+=((rgb[j+c]/total-ref[c]/sum)*chr)**2;
    }
    similarity[i]=Math.exp(-.5*dist);
   }
  }
  return {cx,cy,ex,ey,line,rx,ry,gap,inner,cos,sin,op,similarity,negative:m.polarity==='exclude'};
 });
 const veto=rows.some(m=>m.negative);
 return function apply(b,prot,sx=1,sy=1){
  const a=include?new Float32Array(b.w):null,z=veto?new Float32Array(b.w):null;
  const strength=opacity/100;
  for(let y=0,i=0;y<b.h;y++){
   if(a)a.fill(0);
   if(z)z.fill(0);
   const py=(y+b.y+.5)*sy;
   for(const m of rows){
    const dy=py-m.cy;
    if(!m.line&&Math.abs(dy)>=m.ey)continue;
    const x0=m.line?0:Math.max(0,Math.floor((m.cx-m.ex)/sx-b.x));
    const x1=m.line?b.w:Math.min(b.w,Math.ceil((m.cx+m.ex)/sx-b.x));
    const dst=m.negative?z:a;
    for(let x=x0;x<x1;x++){
     const px=(x+b.x+.5)*sx,dx=px-m.cx,ly=dy*m.cos-dx*m.sin;
     let v;
     if(m.line)v=ease(clamp(1+ly/m.gap));
     else{
      const r2=((dx*m.cos+dy*m.sin)/m.rx)**2+(ly/m.ry)**2;
      if(r2>=1)continue;
      v=r2<=m.inner*m.inner?1:ease((1-Math.sqrt(r2))/(1-m.inner));
     }
     if(v&&m.similarity)v*=sample(m.similarity,gw,gh,px/w,py/h);
     dst[x]=Math.max(dst[x],v*m.op);
    }
   }
   for(let x=0;x<b.w;x++,i++)prot[i]=Math.round(prot[i]*strength*(a?a[x]:1)*(z?1-z[x]:1));
  }
  return prot;
 };
}
module.exports={cleanZoneMasks,applyZoneMasks,scopeMasks,liveGrid,preview};
