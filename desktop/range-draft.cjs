// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
// Bounded transient preview. The original ranked membership is never thinned.
// Exact profiles are used for resolved cores. Unresolved stars share radial
// tables sampled from the same optical model, with individual position,
// colour, radius and mask weight. This module is never used for export.
const mix=require('./optical-mix.cjs');
const block=32,unit=10;
function begin(cache,tag,view,pool,key){
 const {outW:w,outH:h,box:b,d}=view;
 const cols=Math.ceil(w/block),rows=Math.ceil(h/block);
 let state=cache[tag];
 if(!state||state.key!==key){
  state=cache[tag]={key,w,h,b,d,cols,rows,previous:new Float32Array(pool.all.length),
   dirty:new Uint8Array(cols*rows),changed:new Uint32Array(pool.all.length),tables:new Map()};
  state.dirty.fill(1);
 }else state.dirty.fill(0);
 return state;
}
// Include the old footprint of every removed or attenuated star. This also
// handles non-contiguous changes from a manually excluded star or mask.
function invalidate(s,pool,list,boost,radius){
 const {b,d,dirty,previous,w,h,cols}=s;
 const next=s.next||new Float32Array(previous.length);
 next.fill(0);s.changedCount=0;
 for(const p of list)next[p.ri]=boost?p.weight:p.select;
 for(let i=0;i<next.length;i++){
  if(previous[i]===next[i])continue;
  const p=pool.all[i],x=(p.x-b.x)/d,y=(p.y-b.y)/d,r=3+p.r*radius/d;
  if(x+r<0||y+r<0||x-r>=w||y-r>=h)continue;
  s.changed[s.changedCount++]=i;
  const a=Math.max(0,Math.floor((x-r)/block)),z=Math.min(cols,1+Math.floor((x+r)/block));
  for(let j=Math.max(0,Math.floor((y-r)/block));j<s.rows&&j*block<=y+r;j++)
   dirty.fill(1,j*cols+a,j*cols+z);
 }
 s.next=previous;s.previous=next;
 let count=0;for(const v of dirty)count+=v;
 s.full=count>=dirty.length*.6;
 if(s.full)dirty.fill(1);
 return count;
}
function intersects(s,x,y,r){
 if(x+r<0||y+r<0||x-r>=s.w||y-r>=s.h)return false;
 if(s.full)return true;
 const a=Math.max(0,Math.floor((x-r)/block)),z=Math.min(s.cols-1,Math.floor((x+r)/block));
 for(let j=Math.max(0,Math.floor((y-r)/block));j<s.rows&&j*block<=y+r;j++)
  for(let i=a;i<=z;i++)if(s.dirty[j*s.cols+i])return true;
 return false;
}
function boostMask(cache,E,pool,view,items,bo){
 const s=begin(cache,'rankBoost',view,pool,bo.feather),{b,d,w,h}=s;
 if(!s.mask)s.mask=new Uint16Array(w*h);
 if(!invalidate(s,pool,items,true,bo.feather*1.55))return s.mask;
 const scaled=[];
 for(const p of items){
  const x=(p.x-b.x)/d,y=(p.y-b.y)/d,R=p.R/d;
  if(intersects(s,x,y,R))scaled.push({x,y,R,weight:p.weight});
 }
 const fresh=E.renderBoostMaskTile(scaled,{x:0,y:0,w,h},16);
 if(s.full)s.mask=fresh;
 else for(let y=0;y<h;y++)for(let i=0;i<s.cols;i++)if(s.dirty[(y>>5)*s.cols+i]){
  const k=y*w+block*i;
  s.mask.set(fresh.subarray(k,k+Math.min(block,w-block*i)),k);
 }
 return s.mask;
}
function table(s,E,fo,p){
 const {loLog,logSpan}=(fo.opticalKnee&&fo.kneeScale)||fo.filterScale;
 const magnitude=Math.max(0,Math.min(6,Math.round(6*(Math.log(p.reference.power)-loLog)/logSpan)));
 const peak=Math.min(5,Math.floor(p.p*6)),key=magnitude*8+peak;
 let row=s.tables.get(key);
 if(row)return row;
 const color=[1,1,1],power=Math.exp(loLog+magnitude*logSpan/6);
 const ref={power,color,quality:1};
 const lamp={x:0,y:0,r:unit,p:(peak+.5)/6,pEff:(peak+.5)/6,bg:.22,reference:ref,color,
  rangeScale:1,reliability:1,haKeep:1,screenGain:1,contrast:1,select:1};
 const w=mix.support(E,lamp,fo)+2;
 const rgb=E.paint([lamp],{x:0,y:0,w,h:1},{...fo,warmth:0,hue:0,starSat:0,interactive:true}).rgb;
 row=new Float32Array(w);
 for(let i=0;i<w;i++)row[i]=rgb[3*i]/65535;
 s.tables.set(key,row);
 return row;
}
function stamp(s,E,fo,p,x,y,r,oldWeight,newWeight){
 const t=table(s,E,fo,p),q=unit/(r*p.rangeScale),R=(t.length-1)/q;
 let star=p;
 if(fo.warmth||fo.hue)star=E.toneStar(star,fo);
 const color=star.color,tint=fo.tint,sat=fo.model==='filter'?1+.65*fo.starSat:1;
 const a=(p.reliability??.85)*p.haKeep;
 const red=a*Math.pow(1-tint*(1-color[0]),sat);
 const green=a*Math.pow(1-tint*(1-color[1]),sat);
 const blue=a*Math.pow(1-tint*(1-color[2]),sat);
 const {w,h,transmit}=s,x0=Math.max(0,Math.ceil(x-R)),x1=Math.min(w-1,x+R);
 for(let j=Math.max(0,Math.ceil(y-R));j<=Math.min(h-1,y+R);j++){
  const dy2=(j-y)*(j-y);
  for(let i=x0;i<=x1;i++){
   const dist=((i-x)*(i-x)+dy2)*q*q;
   if(dist>=(t.length-1)**2)continue;
   const f=Math.sqrt(dist),k=f|0,v=t[k]+(t[k+1]-t[k])*(f-k);
   const z=(j*w+i)*3;
   const a0=v*red,a1=v*green,a2=v*blue;
   transmit[z]*=Math.max(1e-8,1-newWeight*a0)/Math.max(1e-8,1-oldWeight*a0);
   transmit[z+1]*=Math.max(1e-8,1-newWeight*a1)/Math.max(1e-8,1-oldWeight*a1);
   transmit[z+2]*=Math.max(1e-8,1-newWeight*a2)/Math.max(1e-8,1-oldWeight*a2);
  }
 }
}
function halo(cache,E,pool,view,pass){
 const {fo,chosen}=pass;
 const s=begin(cache,'rankSoft',view,pool,JSON.stringify(fo)),{b,d,w,h}=s;
 const radius=E.HALO_CUT*1.18*1.15*fo.range;
 if(!s.transmit){
  s.transmit=new Float64Array(w*h*3).fill(1);
  s.halo=new Uint16Array(w*h*3);
 }
 if(!invalidate(s,pool,chosen,false,radius))return s.halo;
 // Screen is a product of transmittances. Divide out the previous
 // contribution, then add the new one. The ceiling protects a completely
 // white channel; the difference is below a single 16-bit code.
 let exactDirty=false;
 for(let i=0;i<s.changedCount;i++){
  const index=s.changed[i],ref=pool.all[index],r=ref.r/d;
  if(index<96||r>=1.5||ref.measureBg){exactDirty=true;continue}
  const x=(ref.x-b.x+.5)/d-.5,y=(ref.y-b.y+.5)/d-.5;
  const p=pool.profile(ref,fo);
  stamp(s,E,fo,p,x,y,r,s.next[index],s.previous[index]);
 }
 if(exactDirty){
  const resolved=[];
  for(const p of chosen){
   const r=p.r/d;
   if(p.ri>=96&&r<1.5&&!p.measureBg)continue;
   const x=(p.x-b.x+.5)/d-.5,y=(p.y-b.y+.5)/d-.5;
   if(x+r*radius+3<0||y+r*radius+3<0||x-r*radius-3>=w||y-r*radius-3>=h)continue;
   resolved.push({...p,x,y,r});
  }
  s.high=resolved.length?E.paint(resolved,{x:0,y:0,w,h},{...fo,interactive:true}).rgb:null;
 }
 const {high,transmit}=s;
 for(let y=0;y<h;y++)for(let i=0;i<s.cols;i++)if(s.dirty[(y>>5)*s.cols+i]){
  const k=3*(y*w+block*i),end=k+3*Math.min(block,w-block*i);
  for(let j=k;j<end;j++){
   const v=high?high[j]:0;
   s.halo[j]=Math.min(65535,Math.max(v,Math.round(65535-(65535-v)*transmit[j])));
  }
 }
 return s.halo;
}
module.exports={boostMask,halo};
