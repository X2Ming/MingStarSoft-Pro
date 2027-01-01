// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

// A star's global and replacement profiles are mutually exclusive alternatives.
// Integrate complete compositions between successive per-star weight boundaries.
// Work only on intersecting profiles; never crop light at a selection contour.
const rank=require('./ranked-stars.cjs');
const inBox=(E,list,opts,b)=>rank.inBox(E,list,opts,b,intersects);
const clamp16=x=>Math.min(65535,Math.max(0,Math.round(x)));
function blend(E,b,v,mode){
 if(mode==='subtract')return Math.max(0,b-v);
 return mode==='screen'?Math.round(b+(65535-b)*v/65535):
  mode==='linearDodge'?Math.min(65535,b+v):Math.round(65535*E.blendPx(b/65535,v/65535,mode));
}
function support(E,s,o){
 const scale=o.model==='filter'?1.18:1;
 return Math.ceil(E.HALO_CUT*scale*(o.range||1)*(s.rangeScale||1)*s.r)+2;
}
function intersects(E,s,o,b){
 const r=support(E,s,o);
 return s.x+r>=b.x&&s.y+r>=b.y&&s.x-r<b.x+b.w&&s.y-r<b.y+b.h;
}
function clip(E,list,b){
 return list.map(p=>({...p,chosen:p.chosen.filter(s=>intersects(E,s,p.fo,b))})).filter(p=>p.chosen.length);
}
function scalePass(p,d,ox=0,oy=0){
 if(d===1&&!ox&&!oy)return p;
 // Keep densely populated layers in original coordinates and project only
 // visible cells, without cloning the catalogue at every zoom level.
 if(p.fo.micro)return {...p,projection:{d,ox,oy}};
 const scale=s=>({...s,x:(s.x-ox+.5)/d-.5,y:(s.y-oy+.5)/d-.5,r:s.r/d});
 const sources=p.sources?.map(q=>({...q,chosen:q.chosen.map(scale)}));
 return {...p,cores:p.cores?.map(scale),chosen:sources?sources.flatMap(q=>q.chosen):rank.scaled(p.chosen,p.chosen.map(scale),d,ox,oy),sources};
}
function cut(src,box,b){
 if(box.w===b.w&&box.h===b.h&&box.x===b.x&&box.y===b.y)return src;
 const target=new Uint16Array(b.w*b.h*3);
 for(let y=0;y<b.h;y++){
  const off=3*((b.y-box.y+y)*box.w+b.x-box.x);
  target.set(src.subarray(off,off+3*b.w),y*3*b.w);
 }
 return target;
}
function blit(dst,box,b,src){
 for(let j=0;j<b.h;j++)dst.set(src.subarray(3*j*b.w,3*(j+1)*b.w),3*((b.y-box.y+j)*box.w+b.x-box.x));
}
function active(s,t){
 if(s.intervals){
  const v=s.intervals;
  for(let k=0;k<v.length;k+=2)if(t>=v[k]&&t<v[k+1])return true;
  return false;
 }
 return s.from===undefined||t>=s.from&&t<s.to;
}
function edges(groups){
 const ts=new Set([0,1]);
 for(const g of groups)for(const s of g.chosen){
  if(s.intervals)for(const a of s.intervals)ts.add(a);
  else if(s.from!==undefined){ts.add(s.from);ts.add(s.to)}
 }
 return [...ts].sort((a,b)=>a-b);
}
function endpoint(E,groups,box,base,t){
 const dst=new Uint16Array(base);
 for(const g of groups){
  const picked=g.chosen.filter(s=>active(s,t));
  if(!picked.length)continue;
  const top=E.paint(picked,box,g.fo).rgb;
  for(let j=0;j<dst.length;j++)if(top[j])dst[j]=blend(E,dst[j],top[j],g.fo.blendMode);
 }
 return dst;
}
function integrate(E,groups,b,base,ts){
 if(ts.length===2)return endpoint(E,groups,b,base,.5);
 const sum=new Float64Array(base.length);
 for(let k=1;k<ts.length;k++){
  const v=endpoint(E,groups,b,base,(ts[k-1]+ts[k])*.5),delta=ts[k]-ts[k-1];
  for(let j=0;j<sum.length;j++)sum[j]+=delta*v[j];
 }
 const out=new Uint16Array(base.length);
 for(let i=0;i<out.length;i++)out[i]=clamp16(sum[i]+1e-8);
 return out;
}
function mixBox(E,groups,box,base,out,b){
 const visible=clip(E,groups,b);if(!visible.length)return;
 const ts=edges(visible);
 if((b.w>256||b.h>256)||(ts.length>4&&(b.w>64||b.h>64))){
  const wide=b.w>=b.h,side=wide?'w':'h',axis=wide?'x':'y',n=b[side]>>1;
  mixBox(E,visible,box,base,out,{...b,[side]:n});
  mixBox(E,visible,box,base,out,{...b,[side]:b[side]-n,[axis]:b[axis]+n});
  return;
 }
 const src=cut(base,box,b),combined=integrate(E,visible,b,src,ts);
 for(let i=0;i<combined.length;i++)combined[i]=Math.max(0,combined[i]-src[i]);
 blit(out,box,b,combined);
}
function paint(E,p,b,base){
 if(p.cores)return E.coreCorrection(p.cores,b,base);
 if(p.fo.micro){
  const {d=1,ox=0,oy=0}=p.projection||{};
  const src=p.projection?{x:b.x*d+ox-d,y:b.y*d+oy-d,w:(b.w+2)*d,h:(b.h+2)*d}:b;
  return require('./micro-stars.cjs').paint(E,inBox(E,p.chosen,p.fo,src),b,p.fo,d,ox,oy);
 }
 if(!p.sources)return E.paint(inBox(E,p.chosen,p.fo,b),b,p.fo).rgb;
 if(!base||base.length!==3*b.w*b.h)throw Error('局部替换缺少同尺寸柔焦前底图。');
 const out=new Uint16Array(base.length);
 mixBox(E,p.sources,b,base,out,b);
 return out;
}
function renderTo(E,passes,b,dst,emit){
 for(const p of passes){
  const hp=p.draftHalo?(p.opacity==null?p.draftHalo:p.draftHalo.slice()):paint(E,p,b,dst);
  if(p.opacity!=null){
   // Filter opacity mixes the completed endpoint. A saturated or dodge
   // highlight must fade linearly too; write its exact delta to Photoshop.
   for(let j=0;j<hp.length;j++)if(hp[j]){
    const result=blend(E,dst[j],hp[j],p.fo.blendMode);
    hp[j]=Math.round(Math.abs(result-dst[j])*p.opacity);
   }
  }
  if(emit)emit(p,hp);
  const mode=p.opacity!=null&&!p.cores?'linearDodge':p.fo.blendMode;
  if(dst)for(let j=0;j<dst.length;j++)if(hp[j])dst[j]=blend(E,dst[j],hp[j],mode);
 }
 return dst;
}
function stack(E,passes,b,base){return renderTo(E,passes,b,new Uint16Array(base))}
// A tracked Photoshop screen layer should retain its original samples when a
// different star is edited. Switching the entire layer to Add can move distant
// stars by several codes in Photoshop's 15+1-bit renderer. For a changed
// channel only, solve Screen(base, top) = desired. The nearest integer top
// reproduces the requested 16-bit composite because Screen's slope is <= 1.
function outputBlend(p,tracked){
 if(p.opacity!=null&&!p.cores)return 'linearDodge';
 return tracked&&p.sources&&p.sources[0].fo.blendMode==='screen'?'screen':p.fo.blendMode;
}
function screenPlane(E,p,b,base,delta){
 const natural=paint(E,p.sources[0],b);
 for(let i=0;i<natural.length;i++){
  const span=65535-base[i];
  if(!span||Math.round(span*natural[i]/65535)===delta[i])continue;
  natural[i]=clamp16(65535*delta[i]/span);
 }
 return natural;
}
function layers(E,passes,b,getBase,emit,tracked=false){
 const dst=passes.some(p=>p.cores||p.sources||p.opacity!=null)?getBase():null;
 return renderTo(E,passes,b,dst,(p,h)=>{
  const native=p.opacity==null&&outputBlend(p,tracked)!==p.fo.blendMode;
  emit(p,native?screenPlane(E,p,b,dst,h):h);
 });
}
module.exports={inBox,outputBlend,endpoint,blend,layers,renderTo,support,intersects,cut,blit,scalePass,paint,stack,clip};
