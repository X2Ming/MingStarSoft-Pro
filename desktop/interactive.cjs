// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const {sampledPlane}=require('./bands.cjs');
const ranges=require('./range-draft.cjs');
const {scopeMasks}=require('./zone-masks.cjs');
const mix=require('./optical-mix.cjs'),frames=require('./frame-cache.cjs');

// The viewport can cover a 300 MP image. Constrain the *output* pixel count,
// never the source rectangle. Sample at a fixed phase during each gesture.
function viewport(rect,w,h){
 if(!Array.isArray(rect)||rect.length!==4||!rect.every(Number.isInteger))throw Error('实时预览区域无效。');
 const [x,y,width,height]=rect;
 if(x<0||y<0||width<1||height<1||width>w-x||height>h-y)throw Error('实时预览范围超出画面。');
 const d=Math.ceil(Math.max(Math.sqrt(width*height/230400),width/880,height/880));
 return {box:{x,y,w:width,h:height},d,outW:Math.ceil(width/d),outH:Math.ceil(height/d)};
}
function plane(s,key,b,d,src){
 if(!src)return sampledPlane(s.folder,key,s.w,b,d);
 const out=new Uint16Array(3*Math.ceil(b.w/d)*Math.ceil(b.h/d));
 let k=0;
 for(let y=b.y;y<b.y+b.h;y+=d)for(let x=b.x;x<b.x+b.w;x+=d){
  const p=3*(y*s.w+x);
  out[k++]=src[p];out[k++]=src[p+1];out[k++]=src[p+2];
 }
 return out;
}
function inputs(s,view,mode,dynamic){
 const {box:b,d}=view;
 const key=JSON.stringify([b,d,mode,dynamic,s.current.frame]);
 const cache=s.dragCache;
 if(cache.key===key)return cache;
 const bg=plane(s,'bg',b,d,mode===1?s.bg:s.base);
 let star;
 if(s.bands&&s.meta.mode==='pair'&&(dynamic||mode!==1&&s.bands.negative)){
  const orig=plane(s,'in',b,d);
  if(dynamic)star=new Uint16Array(orig.length);
  for(let i=0;i<orig.length;i++){
   if(dynamic)star[i]=Math.max(0,orig[i]-bg[i]);
   if(mode!==1)bg[i]=Math.min(orig[i],bg[i]);
  }
 }
 star??=dynamic?plane(s,'in',b,d,s.raw):plane(s,'star',b,d,s.stage.star);
 Object.assign(cache,{key,bg,star,baseKey:null,boostKey:null,layout:[],rankBoost:null,rankSoft:null});
 return cache;
}
// Cull a star only if its largest possible protection halo misses every
// sampled pixel. Keep the original position in the brightness distribution.
function projectStars(stars,view){
 const {box:b,d,outW:w,outH:h}=view,out=[];
 for(const a of stars){
  const x=(a.x-b.x)/d,y=(a.y-b.y)/d,r=a.r/d,sigma=a.sigma/d;
  const radius=Math.max(2.65*sigma,2.3*r);
  if(x < -radius||x>=w+radius||y < -radius||y>=h+radius)continue;
  if(radius<.71&&(x-Math.round(x))**2+(y-Math.round(y))**2>radius*radius)continue;
  out.push({x,y,r,sigma,keep:a.keep,crown:a.crown,zone:a.zone,trust:a.trust,power:a.power});
 }
 return out;
}
function shrink(s,E,configs,view,cache,maskIndex=-1,maskView=0){
 const {gw,gh}=s.cat.f,{box:b,d,outW:w,outH:h}=view;
 const src=maskIndex<0?cache.star.slice():null,box={x:0,y:0,w,h};
 for(const [i,cfg] of configs.entries()){
  if(maskIndex<0?cfg.opacity===0:i!==maskIndex)continue;
  const key=JSON.stringify(cfg);
  let item=cache.layout[i];
  if(item?.key!==key){
   // Geometry and stellar protection are unchanged during a curve drag.
   // Keep only the viewport planes. Never cache a second full-size catalogue.
   const {scope:masks,opacity,inner,outer,innerY,outerY,innerCustom,outerCustom,inCurve,outCurve,...field}=cfg;
   const fieldKey=JSON.stringify(field);
   const same=item?.fieldKey===fieldKey;
   const pass=same?s.curveTables(cfg):s.prepareShrink(cfg,view);
   let zone=item?.zone,prot=item?.prot;
   if(!same){
    prot=E.protectionTile(pass.stars,box);zone=new Uint16Array(w*h);
    for(let y=0,k=0;y<h;y++)for(let x=0;x<w;x++)
     zone[k++]=Math.round(65535*E.sampleGrid(pass.grid,gw,gh,s.w,s.h,b.x+x*d,b.y+y*d));
   }
   const scope=same?scopeMasks(s.cat.f,masks,opacity):pass.scope;
   item=cache.layout[i]={key,fieldKey,zone,prot,u:pass.u,v:pass.v,scope};
  }
  const {zone,prot,u,v,scope}=item;
  const mask=scope?scope({x:(b.x+.5)/d-.5,y:(b.y+.5)/d-.5,w,h},prot.slice(),d,d):prot;
  if(maskIndex>=0)return maskView===1?zone:mask;
  for(let j=0,k=0;j<zone.length;j++){
   const z=zone[j]/65535,q=mask[j]/65535;
   for(let c=0;c<3;c++,k++){
    const a=src[k];src[k]=Math.round(a+q*(v[a]+z*(u[a]-v[a])-a));
   }
  }
 }
 return src;
}
function draw(s,E,plan,configs,boosts,req,dynamic,blend,stacked,atomic){
 const view=viewport(req.rect,s.w,s.h),{box:b,d,outW:w,outH:h}=view;
 if(plan.step===1&&(plan.view===1||plan.view===2)){
  const cache=s.dragCache,key=JSON.stringify(['mask',b,d,s.current.frame]);
  if(cache.key!==key)Object.assign(cache,{key,layout:[]});
  const mask=shrink(s,E,configs,view,cache,plan.active,plan.view),rgb=Buffer.allocUnsafe(3*w*h);
  for(let j=0,k=0;j<mask.length;j++,k+=3)rgb[k]=rgb[k+1]=rgb[k+2]=Math.round(mask[j]/257);
  atomic(s.file('live.rgb'),rgb);
  return {kind:'draft',...b,outW:w,outH:h,frame:s.current.frame};
 }
 const mode=plan.starBlend.code,cache=inputs(s,view,mode,dynamic);
 const tile={x:0,y:0,w,h};
 const viewMask=plan.view===3;
 if(cache.baseKey!==plan.baseKey||cache.showMask!==viewMask){
  const star=dynamic?shrink(s,E,configs,view,cache):cache.star;
  const base=new Uint16Array(star.length);
  for(let j=0;j<star.length;j++)base[j]=blend(cache.bg[j],star[j],mode);
  if(viewMask)base.fill(0);
  for(const {bo,items,layer} of boosts){
   if(!items.length||(viewMask&&layer&&!layer.selected))continue;
   const mask=bo.rank?ranges.boostMask(layer&&!layer.selected?{}:cache,E,s.pool,view,items,bo):
    E.renderBoostMaskTile(items.map(a=>({x:(a.x-b.x)/d,y:(a.y-b.y)/d,R:a.R/d,weight:a.weight})),tile,16);
   if(viewMask){
    for(let i=0,k=0;i<mask.length;i++,k+=3)base[k]=base[k+1]=base[k+2]=mask[i];
    continue;
   }
   const boostKey=JSON.stringify([bo.coreStyle,bo.keep,bo.core]);
   if(dynamic||boostKey!==cache.boostKey){
    cache.boost=E.boostPixels(star,bo.keep,bo.core,w,bo.coreStyle);
    cache.boostKey=dynamic?null:boostKey;
   }
   for(let i=0;i<mask.length;i++){
    if(mask[i]===0)continue;
    const q=mask[i]*bo.opacity/65535;
    for(let k=i*3;k<i*3+3;k++)base[k]=stacked(base[k],cache.boost[k],q,bo.blendMode,bo.layers);
   }
  }
  cache.base=base;cache.baseKey=plan.baseKey;cache.showMask=viewMask;
 }
 const box=tile;
 const transient=p=>({...p,fo:{...p.fo,interactive:true}});
 const list=plan.haloPasses.map(p=>{
  if(p.ranked&&!p.fo.micro){
   // Cache just the active row. Older rows do not retain another image.
   const store=p.focus?cache:{};
   return {...p,draftHalo:ranges.halo(store,E,s.pool,view,p)};
  }
  const pass=transient(mix.scalePass(p,d,b.x,b.y));
  if(pass.sources)pass.sources=pass.sources.map(transient);
  return pass;
 });
 const result=list.length?mix.renderTo(E,list,box,cache.base.slice()):cache.base;
 atomic(s.file('live.rgb'),frames.toRgb(result));
 return {kind:'draft',...b,outW:w,outH:h,frame:s.current.frame};
}
module.exports={draw,viewport,projectStars};
