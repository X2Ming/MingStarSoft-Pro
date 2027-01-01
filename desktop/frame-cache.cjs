// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const fs=require('node:fs'),mix=require('./optical-mix.cjs');
const profile=Symbol('immutable star selection'),origin=Symbol.for('StarSoft.selectionOrigin');
const rgb8=new Uint8Array(65536);
for(let j=0;j<65536;j++)rgb8[j]=Math.round(j/257);
const bytes=a=>Buffer.from(a.buffer,a.byteOffset,a.byteLength);
const toRgb=plane=>{
 const out=Buffer.allocUnsafe(plane.length);
 for(let i=0;i<out.length;i++)out[i]=rgb8[plane[i]];
 return out;
};
function rect(a,width,height){
 if(!Array.isArray(a)||a.length!==4||!a.every(Number.isInteger))throw Error('原像素检查范围无效。');
 const [x,y,w,h]=a;
 if(x<0||y<0||w<1||h<1||x+w>width||y+h>height||w*h>4096*2304)throw Error('原像素检查范围超限。');
 return {x,y,w,h};
}
class SelectionCache{
 constructor(E){this.E=E;this.tables=new WeakMap();this.serial=0}
 table(list){
  let slot=this.tables.get(list);
  if(!slot){
   slot={options:this.E.resolvePreset('auto',list),picks:new Map()};
   this.tables.set(list,slot);
  }
  return slot;
 }
 auto(list){return this.table(list).options}
 choose(list,o,readOnly=false){
  const cache=this.table(list).picks;
  // All inputs of choose(), followThreshold(), levelsWeight() and starComp().
  const key=JSON.stringify([o.natural,o.threshold,o.followMask,o.transition,o.bgBoost,o.bgBlack,o.bgWhite,
   o.bgGamma,o.gradSub,o.densityGate,o.hiProtect,o.tailTrim]);
  if(!cache.has(key)){
   const a=this.E.choose(list,o);
   for(const s of a)s[profile]=++this.serial;
   if(cache.size>=5)cache.delete(cache.keys().next().value);
   cache.set(key,a);
  }
  // Local weights and the top 80 background readings are per-pass, never
  // mutate the immutable choices or carry a stale reading across passes.
  return readOnly?cache.get(key):cache.get(key).map(s=>({...s,[origin]:s}));
 }
}
function profiles(E,passes){
 const records=new Map();let add=0;
 for(const pass of passes){
  if(pass.cores)continue; // changes to the colour pass invalidate the frame separately
  const key=pass.isLocal?'add'+(add++):'main';
  for(const group of pass.sources||[pass]){
   const tag=(group===pass||!group.isLocal?key:'replace-'+group.uid)+'|'+JSON.stringify(group.fo);
   for(const s of group.chosen){
    const id=(s[profile]||JSON.stringify([s.x,s.y,s.r,s.p,s.color,s.reference,s.rangeScale]))+
     ':'+s.select+':'+(s.intervals?s.intervals.join('/'):(s.from===undefined?'':s.from+'/'+s.to))+
     ':'+(s.bgEval?1:0);
    // Distinct optical inputs may share a centre. Never alias two recipes.
    const name=tag+'|'+id;
    const n=records.get(name);
    if(n)n.count++;
    else records.set(name,{s,o:group.fo,count:1});
   }
  }
 }
 return records;
}
// Both lists are ordered by immutable original rank, including hand picks.
// Compare without constructing a string/Map entry for every star per layer.
function rangeRegion(E,old,next,w,h,d){
 if(old.length!==next.length)return null;
 let x=w,y=h,x1=0,y1=0;
 for(let k=0;k<old.length;k++){
  const a=old[k],b=next[k];
  if(!a.ranked||!b.ranked||a.uid!==b.uid||a.opacity!==b.opacity||JSON.stringify(a.fo)!==JSON.stringify(b.fo))return null;
  const L=a.chosen,R=b.chosen;
  let i=0,j=0;
  while(i<L.length||j<R.length){
   const p=L[i],q=R[j];
   let s;
   if(!q||p&&p.ri<q.ri){s=p;i++}
   else if(!p||p.ri>q.ri){s=q;j++}
   else{
    i++;j++;
    if(p.select===q.select)continue;
    s=q;
   }
   const r=mix.support(E,s,b.fo)/d+6,cx=(s.x+.5)/d-.5,cy=(s.y+.5)/d-.5;
   x=Math.min(x,Math.max(0,Math.floor(cx-r)));y=Math.min(y,Math.max(0,Math.floor(cy-r)));
   x1=Math.max(x1,Math.min(w,Math.ceil(cx+r+1)));y1=Math.max(y1,Math.min(h,Math.ceil(cy+r+1)));
   if((x1-x)*(y1-y)>w*h*.68)return null;
  }
 }
 return x1<=x||y1<=y?{x:0,y:0,w:0,h:0}:{x,y,w:x1-x,h:y1-y};
}
function region(E,old,next,w,h,d){
 if(old.some(p=>p.ranked)||next.some(p=>p.ranked))return rangeRegion(E,old,next,w,h,1);
 const left=profiles(E,old),right=profiles(E,next);
 let x=w,y=h,x1=0,y1=0;
 const grow=({s,o})=>{
  const r=mix.support(E,s,o)+4;
  x=Math.min(x,Math.max(0,Math.floor(s.x-r)));
  y=Math.min(y,Math.max(0,Math.floor(s.y-r)));
  x1=Math.max(x1,Math.min(w,Math.ceil(s.x+r+1)));
  y1=Math.max(y1,Math.min(h,Math.ceil(s.y+r+1)));
 };
 for(const [key,row] of left)if(right.get(key)?.count!==row.count)grow(row);
 for(const [key,row] of right)if(left.get(key)?.count!==row.count)grow(row);
 if(x1<=x||y1<=y)return {x:0,y:0,w:0,h:0};
 if((x1-x)*(y1-y)>w*h*.68)return null;
 return {x,y,w:x1-x,h:y1-y};
}
function scaled(passes,d){return d===1?passes:passes.map(p=>mix.scalePass(p,d))}
function frameBox(s){
 const d=s.bands?.d||1;
 return {x:0,y:0,w:Math.ceil(s.w/d),h:Math.ceil(s.h/d)};
}
function patchBox(s,E,last,plan,input){
 if(input.forceFull||!last||input.frame!==last.frame||last.view||plan.view||plan.step!==3||
    last.step!==3||last.baseKey!==plan.baseKey)return null;
 const ranked=last.haloPasses.some(p=>p.ranked)||plan.haloPasses.some(p=>p.ranked);
 if(!ranked&&last.globalKey!==plan.globalKey)return null;
 if(plan.compare&&s.preKey!==plan.baseKey||plan.compareBoost&&s.preBoostKey!==plan.preBoostKey)return null;
 if(s.bands&&(!s.bands.pre||s.bands.key!==plan.baseKey))return null;
 const {w,h}=frameBox(s),d=s.bands?.d||1;
 // A scratch cleaner or a previous interrupted write may remove the canvas.
 // Rebuild it from source rather than applying a partial patch to a bad file.
 try{if(fs.statSync(s.file('after.rgb')).size!==w*h*3)return null}catch{return null}
 if(ranked)return rangeRegion(E,last.haloPasses,plan.haloPasses,w,h,d);
 return region(E,scaled(last.haloPasses,d),scaled(plan.haloPasses,d),w,h,d);
}
function baseFor(s,plan,b,native=false){
 if(!native&&s.bands)return mix.cut(s.bands.pre,frameBox(s),b);
 return s.tileBase(b,plan.bo,plan.items,plan.starBlend);
}
function renderRegion(s,E,plan,b,native=false){
 const base=baseFor(s,plan,b,native);
 const d=native?1:s.bands?.d||1;
 if(d>1&&plan.haloPasses.every(p=>p.ranked)){
  const area={x:b.x*d-4*d,y:b.y*d-4*d,w:(b.w+8)*d,h:(b.h+8)*d};
  const list=plan.haloPasses.map(p=>mix.scalePass({...p,chosen:mix.inBox(E,p.chosen,p.fo,area)},d));
  return mix.renderTo(E,list,b,base);
 }
 return mix.renderTo(E,scaled(plan.haloPasses,d),b,base);
}
// With one hit there are exactly two complete RGB16 outcomes. The maximum
// retained endpoints are 12 MiB combined; larger edits stream as usual.
function endpoints(s,E,plan,b){
 const masks=plan.o.localMasks;
 if(masks?.length!==1||masks[0].polarity!=='replace'||b.w*b.h>1024*1024)return null;
 const pass=plan.haloPasses[0],groups=pass?.sources;
 if(!groups||groups.length!==2||groups[1].chosen.length!==1)return null;
 const star=groups[1].chosen[0],weight=star.to;
 if(star.from!==0||!(weight>0))return null;
 const d=s.bands?.d||1;
 const {op,...attributes}=masks[0];
 const key=JSON.stringify([plan.baseKey,plan.globalKey,d,b,attributes,star.x,star.y,star.r,star.select,groups[1].fo]);
 let pair=s.endpoints;
 if(!pair||pair.key!==key){
  const base=baseFor(s,plan,b),parts=mix.clip(E,mix.scalePass(pass,d).sources,b);
  const left=weight===1?new Uint16Array(base):mix.endpoint(E,parts,b,base,1-Number.EPSILON);
  if(weight===1){
   // No non-zero global interval remains in this frame. Reconstruct the
   // unmodified global directly; for a single replacement it is independent
   // of the local recipe. Keep both outputs until the edited star changes.
   const original=scaled(plan.globalPasses.filter(p=>!p.cores),d);
   mix.renderTo(E,original,b,left);
  }
  const right=mix.endpoint(E,parts,b,base,0);
  pair=s.endpoints={key,left,right};
  plan.endpointHit=false;
 }else plan.endpointHit=true;
 const out=new Uint16Array(pair.left.length);
 if(weight>=1)out.set(pair.right);
 else for(let i=0;i<out.length;i++)out[i]=Math.round(pair.left[i]*(1-weight)+pair.right[i]*weight+1e-8);
 for(const p of plan.haloPasses)if(p.cores)mix.renderTo(E,[mix.scalePass(p,d)],b,out);
 return out;
}
function applyPatch(s,E,old,plan,b,atomic){
 if(!b.w||!b.h)return old.composite;
 const values=endpoints(s,E,plan,b)||renderRegion(s,E,plan,b);
 const frame=frameBox(s),data=toRgb(values);
 atomic(s.file('patch.rgb'),data);
 // Keep the complete on-disk frame for recovery, omitted frame IDs,
 // regression fixtures, and the next full refresh. It is private per job.
 const fd=fs.openSync(s.file('after.rgb'),'r+');
 try{
  if(fs.fstatSync(fd).size!==frame.w*frame.h*3)throw Error('预览缓存已失效。');
  for(let j=0;j<b.h;j++){
   const n=fs.writeSync(fd,data,3*j*b.w,3*b.w,3*((b.y+j)*frame.w+b.x));
   if(n!==3*b.w)throw Error('局部预览写入不完整。');
  }
 }finally{fs.closeSync(fd)}
 // Only clients explicitly sending the matching frame ID opt into reuse.
 if(!s.bands)mix.blit(old.composite,frame,b,values);
 return old.composite;
}
function nativeView(s,E,plan,req,atomic,live=false){
 const b=rect(req.rect,s.w,s.h);
 const base=baseFor(s,plan,b,true);
 if(!live&&req.compare){
  const global=mix.stack(E,plan.globalPasses,b,base);
  atomic(s.file('reference.rgb'),toRgb(global));
 }
 const v=mix.renderTo(E,plan.haloPasses,b,base);
 if(!live&&req.raw!==false)atomic(s.file('inspect.u16'),bytes(v));
 atomic(s.file(live?'live.rgb':'inspect.rgb'),toRgb(v));
 return {kind:live?'live':'native',...b,outW:b.w,outH:b.h,frame:plan.frame};
}
module.exports={SelectionCache,rect,region,patchBox,applyPatch,nativeView,toRgb,rgb8,profiles};
