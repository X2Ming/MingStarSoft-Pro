// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

// Star identities are tied to the pre-shrink catalogue. No nearest-neighbour
// fallback is permitted when resolving a persisted pin or locked sample.
const valid=(ok,msg)=>{if(!ok)throw Error(msg)};
const clamp=x=>Math.max(0,Math.min(1,x));
const cell=48,origin=Symbol.for('StarSoft.selectionOrigin');
function extras(m,item){
 if(!m.source&&!m.include&&!m.exclude&&!m.anchor&&!m.group&&m.sx==null&&m.sy==null&&m.polarity!=='replace')return;
 item.source=m.source||'inherit';
 valid(['inherit','follow','original','only'].includes(item.source),'不支持的选星来源。');
 const key=k=>typeof k==='string'&&k.length>0&&k.length<128&&/^[\w:.-]+$/.test(k);
 for(const k of ['include','exclude']){
  if(m[k]==null)continue;
  valid(Array.isArray(m[k])&&m[k].length<=4096&&m[k].every(key),'单星选择记录无效。');
  if(m[k].length)item[k]=[...new Set(m[k])].sort();
 }
 if(m.anchor){valid(key(m.anchor),'取样星身份无效。');item.anchor=m.anchor}
 if(m.sx!=null||m.sy!=null){
  valid([m.sx,m.sy].every(v=>Number.isFinite(v)&&v>=0&&v<=1),'取样坐标超出范围。');
  item.sx=m.sx;item.sy=m.sy;
 }
 if(m.group){valid(typeof m.group==='string'&&m.group.length<=48,'分组名称过长。');item.group=m.group}
}
function referenceKey(prefix,s){
 return [prefix,Math.round(s.x*1000),Math.round(s.y*1000),Math.round(s.r*1000),Math.round(s.power*100)].join(':');
}
function score(s,x,y,max){
 const dist=Math.hypot(s.x+.5-x,s.y+.5-y),bound=Math.min(max,Math.max(5,2.2*s.r+4));
 if(!Number.isFinite(s.trust)||s.trust<.28||dist>bound||(!s.small&&s.power<=1.25))return -Infinity;
 return .58*(1-dist/bound)+.19*s.trust+.14*clamp(Math.log1p(s.power)/6)+.09*clamp(s.r/9);
}
class StarIndex{
 constructor(catalog,hash){
  this.prefix=hash.slice(0,20);this.byId=new Map();this.bucket=new Map();this.ids=new WeakMap();
  for(const s of catalog){
   const key=referenceKey(this.prefix,s);
   const ref={...s,key};this.byId.set(key,ref);
   const k=this.cell(s.x,s.y);
   if(!this.bucket.has(k))this.bucket.set(k,[]);
   this.bucket.get(k).push(ref);
  }
 }
 cell(x,y){return Math.floor(y/cell)*4096+Math.floor(x/cell)}
 around(x,y,fn,cells=this.bucket){
  const mid=this.cell(x,y);
  for(let j=-1;j<=1;j++)for(let i=-1;i<=1;i++){
   const group=cells.get(mid+j*4096+i);
   if(group)for(const s of group)fn(s);
  }
 }
 extend(small){
  this.tiny=new Map();
  for(const s of small){
   const k=this.cell(s.x,s.y);
   if(!this.tiny.has(k))this.tiny.set(k,[]);
   this.tiny.get(k).push(s);
  }
 }
 resolve(key,small){
  const s=this.byId.get(key);
  if(s||!small||!this.tiny||!key?.startsWith(this.prefix+':'))return s;
  const part=key.split(':');
  if(part.length!==5)return;
  let found;
  this.around(+part[1]/1000,+part[2]/1000,t=>{if(referenceKey(this.prefix,t)===key)found=t},this.tiny);
  return found;
 }
 snap(x,y,limit=28,small=false){
  let best=null,top=-Infinity;
  const visit=s=>{
   let v=score(s,x,y,Math.min(limit,40));
   if(small&&v!==-Infinity)v=.25*v-.75*Math.hypot(s.x+.5-x,s.y+.5-y)/Math.min(10,limit);
   if(v>top||(best&&v===top&&this.id(s)<this.id(best))){best=s;top=v}
  };
  this.around(x,y,visit);
  if(small&&this.tiny)this.around(x,y,visit,this.tiny);
  return best;
 }
 id(s){
  if(s[origin])s=s[origin];
  if(s.key)return s.key;
  if(s.small)return referenceKey(this.prefix,s);
  if(this.ids.has(s))return this.ids.get(s);
  let picked=null,nearest=Infinity,next=Infinity;
  this.around(s.x,s.y,t=>{
   const distance=Math.hypot(s.x-t.x,s.y-t.y);
   if(distance>Math.min(7,Math.max(1.6,.55*t.r))||s.r<t.r*.3||s.r>t.r*2.4)return;
   if(distance<nearest){next=nearest;nearest=distance;picked=t}else if(distance<next)next=distance;
  });
  const key=picked&&next-nearest>.3?picked.key:'scan:'+s.x+':'+s.y;
  this.ids.set(s,key);return key;
 }
 binary(rows=null){
  const out=Buffer.allocUnsafe(20+(rows?rows.length:this.byId.size)*20);
  out.write(this.prefix,0,'ascii');let p=20;
  for(const s of rows||this.byId.values()){
   for(const v of [s.x*1000,s.y*1000,s.r*1000,s.power*100]){out.writeInt32LE(Math.round(v),p);p+=4}
   out.writeFloatLE(s.trust,p);p+=4;
  }
  return out;
 }
}
function pinned(E,s,fo){
 const c=E.starComp(s,fo);
 return {...s,select:1,pEff:c.pEff,scoreEff:c.scoreEff,screenGain:c.screenGain,haKeep:c.haKeep,
  rangeScale:c.rangeScale||1,contrast:1,haloGain:1};
}
function createSelector(ctx){
 const {E,index,w,h,weightAtStar,nearestStar}=ctx;
 const cache=new Map(),sourceCache=new Map();
 function byKey(list){
  if(sourceCache.has(list))return sourceCache.get(list);
  const out=new Map();
  for(const s of list){
   const key=index.id(s);
   if(!out.has(key)||s.score>out.get(key).score)out.set(key,s);
  }
  sourceCache.set(list,out);return out;
 }
 function select(m,candidates,fo,excludeGlobal=false){
  const sample=m.anchor?index.byId.get(m.anchor):m.source?index.snap((m.sx??m.cx)*w,(m.sy??m.cy)*h):
   nearestStar(ctx.legacy,m.cx*w,m.cy*h);
  const missing=!!m.anchor&&!sample;
  const blocked=m.exclude&&m.exclude.length?new Set(m.exclude):null;
  const force=m.include&&m.include.length?new Set(m.include):null;
  const stars=new Map();
  if(!m.on||m.op<=0)return {stars,missing};
  if(!missing&&m.source!=='only'){
   const isPt=m.kind!=='line';
   let cxPx=0,cyPx=0,ex=0,ey=0;
   if(isPt){
    const unit=Math.min(w,h),cos=Math.abs(Math.cos(m.angle)),sin=Math.abs(Math.sin(m.angle));
    const rxPx=Math.max(1,m.rx*unit),ryPx=Math.max(1,m.ry*unit);
    cxPx=m.cx*w;cyPx=m.cy*h;ex=rxPx*cos+ryPx*sin+1;ey=rxPx*sin+ryPx*cos+1;
   }
   const minVal=m.source?0:.002,sampleKey=sample?sample.key:null;
   for(let i=0;i<candidates.length;i++){
    const s=candidates[i];
    if(isPt&&(Math.abs(s.x+.5-cxPx)>ex||Math.abs(s.y+.5-cyPx)>ey))continue;
    const key=index.id(s);
    if((blocked&&blocked.has(key))||(force&&force.has(key)))continue;
    // The same star can have a different measured colour after boosting.
    // Skip only the similarity test, retaining geometry, diffusion and Op.
    const value=weightAtStar(s,m,sampleKey===key?null:sample,w,h);
    if(value>minVal)stars.set(key,{s,value});
   }
  }
  let lost=0;
  if(force)for(const key of force){
   if(blocked&&blocked.has(key))continue;
   if(!index.byId.has(key)){lost++;continue}
   const hit=byKey(excludeGlobal?ctx.global:candidates).get(key);
   const alt=!excludeGlobal&&!hit&&(byKey(ctx.base).get(key)||byKey(ctx.raw).get(key));
   if(hit||alt){
    const s=hit?(ctx.beforeFollow?.get(hit)||hit):pinned(E,alt,fo);
    stars.set(key,{s,value:m.op/100,forced:true});
   }
   else if(!excludeGlobal)lost++;
  }
  return {stars,missing,lost};
 }
 function choose(list,fo,follow){
  if(follow&&!ctx.items.length)return [];
  const k=JSON.stringify([list===ctx.raw?'raw':follow?'follow':'base',fo.threshold,fo.transition,fo.bgBoost,fo.natural,fo.followMask]);
  if(!cache.has(k)){
   const out=ctx.choose?ctx.choose(list,fo):E.choose(list,fo);
   cache.set(k,follow?ctx.followMask(out):out);
  }
  return cache.get(k);
 }
 return {select,choose,byKey};
}
function hitRow(m,{stars,missing,lost},weights,index){
 const marks=[];
 for(const [key,{s,value,forced}] of stars){
  const w=weights?weights.get(key):value;
  // Match the same star across raw/boosted selection sources in Gray8
  // without sending another ID table or moving the rendered star itself.
  const pos=index?.byId.get(key)||s;
  if(w>0)marks.push([pos.x,pos.y,s.r,w,forced?1:0]);
 }
 // The UI searches each veto list in place, with no per-pixel map.
 if(index&&m.polarity==='exclude')marks.sort((a,b)=>Math.fround(a[0])-Math.fround(b[0])||Math.fround(a[1])-Math.fround(b[1]));
 return {id:m.id,stars:marks,missing:!!missing,lost:lost||0};
}
function ensureFloat(scratch,need){
 if(scratch.f.length>=need)return scratch.f;
 let len=Math.max(4096,scratch.f.length);
 while(len<need)len*=2;
 const next=new Float32Array(len);
 next.set(scratch.f);
 scratch.f=next;
 return next;
}
function sortFlatRange(flat,start,count,scratch){
 if(count<=1)return;
 if(scratch.ord.length<count)scratch.ord=new Int32Array(Math.max(count,1024));
 const ord=scratch.ord;
 for(let i=0;i<count;i++)ord[i]=i;
 // Heap-sort in-place on typed index array: zero GC allocations.
 const cmp=(a,b)=>{
  const pa=start+a*5,pb=start+b*5;
  const dx=flat[pa]-flat[pb];
  return dx!==0?dx:flat[pa+1]-flat[pb+1];
 };
 for(let i=(count>>1)-1;i>=0;i--){
  let r=i;
  while(true){
   let c=(r<<1)+1;if(c>=count)break;
   if(c+1<count&&cmp(ord[c+1],ord[c])>0)c++;
   if(cmp(ord[c],ord[r])<=0)break;
   const t=ord[r];ord[r]=ord[c];ord[c]=t;r=c;
  }
 }
 for(let end=count-1;end>0;end--){
  const t=ord[0];ord[0]=ord[end];ord[end]=t;
  let r=0;
  while(true){
   let c=(r<<1)+1;if(c>=end)break;
   if(c+1<end&&cmp(ord[c+1],ord[c])>0)c++;
   if(cmp(ord[c],ord[r])<=0)break;
   const u=ord[r];ord[r]=ord[c];ord[c]=u;r=c;
  }
 }
 if(scratch.tmp.length<count*5)scratch.tmp=new Float32Array(Math.max(count*5,4096));
 const tmp=scratch.tmp;
 for(let i=0;i<count;i++){
  const src=start+ord[i]*5,dst=i*5;
  tmp[dst]=flat[src];tmp[dst+1]=flat[src+1];tmp[dst+2]=flat[src+2];tmp[dst+3]=flat[src+3];tmp[dst+4]=flat[src+4];
 }
 flat.set(tmp.subarray(0,count*5),start);
}
function boostSelection(ctx,masks,bo,chosen){
 const {E,index,raw}=ctx,selector=createSelector(ctx);
 const all=masks.filter(m=>m.on),restrict=all.some(m=>m.polarity!=='exclude');
 const selected=new Map(),denied=new Map(),results=[];
 if(!restrict)for(let i=0;i<chosen.length;i++){const s=chosen[i];selected.set(index.id(s),{s,value:1})}
 const rawEligible=all.some(m=>m.source==='original')?(ctx.choose?ctx.choose(raw,bo):E.choose(raw,bo)):[];
 for(const m of masks){
  const neg=m.polarity==='exclude',list=m.source==='original'?rawEligible:chosen;
  const result=selector.select(m,list,bo);
  results.push(result);
  const dst=neg?denied:selected;
  for(const [key,entry] of result.stars){
   const prev=dst.get(key);
   // Pin priority and maximum opacity are independent across overlapping masks.
   const best=prev&&prev.value>=entry.value?prev:entry;
   dst.set(key,{s:best.s,value:best.value,forced:prev?.forced||entry.forced});
  }
 }
 if(ctx.hitsOnly){
  const actual=new Map();
  if(!bo.manual&&selected.size){
   const list=[];
   let pinnedCount=0;
   for(const [k,e] of selected){
    const sel=(e.s.sel??1)*e.value*(1-(denied.get(k)?.value||0));
    if(sel<=0)continue;
    const pinned=!!e.forced;
    if(pinned)pinnedCount++;
    list.push({k,s:e.s,sel,pinned,scoreEff:e.s.scoreEff});
   }
   list.sort((a,b)=>Number(b.pinned)-Number(a.pinned)||b.scoreEff-a.scoreEff);
   const lim=Math.max(bo.limit,pinnedCount)||30;
   const n=Math.min(list.length,lim);
   if(n>0){
    const grade=Math.max(0,Math.min(1,bo.grade===undefined?0:bo.grade));
    const baseW=Math.max(0,Math.min(1,bo.strength===undefined?.70:bo.strength));
    let hi=0,lo=0,span=1;
    const logOf=s=>Math.log(Math.max(1e-3,s.scoreEff===undefined?(s.score||1):s.scoreEff));
    if(grade>0){
     const logs=new Float64Array(n);
     for(let i=0;i<n;i++)logs[i]=logOf(list[i].s);
     logs.sort();
     hi=n>=3?logs[Math.min(n-2,Math.floor((n-1)*.95))]:logs[n-1];
     lo=Math.min(logs[0],Math.log(Math.max(.5,bo.threshold||1.5)));
     span=Math.max(.35,hi-lo);
    }
    const floor=Math.max(.10,1-1.15*grade),gamma=1+1.1*grade;
    for(let i=0;i<n;i++){
     const item=list[i];
     const u=(grade>0&&n>1)?Math.max(0,Math.min(1,1-(hi-logOf(item.s))/span)):1;
     const magScale=grade>0?(floor+(1-floor)*Math.pow(u,gamma)):1;
     const wv=baseW*magScale*Math.max(0,Math.min(1,item.sel));
     actual.set(item.k,wv);
    }
   }
  }
  const scratch=ctx.hitScratch||{f:new Float32Array(4096),ord:new Int32Array(1024),tmp:new Float32Array(4096)};
  let pos=0;
  const hits=masks.map((m,i)=>{
   const r=results[i],neg=m.polarity==='exclude',start=pos;
   for(const [key,{s,value,forced}] of r.stars){
    const wv=neg?value:actual.get(key);
    if(!(wv>0))continue;
    const f=ensureFloat(scratch,pos+5);
    f[pos]=s.x;f[pos+1]=s.y;f[pos+2]=s.r;f[pos+3]=wv;f[pos+4]=forced?1:0;
    pos+=5;
   }
   return {id:m.id,flat:scratch.f,start,count:(pos-start)/5,missing:!!r.missing,lost:r.lost||0};
  });
  return {items:null,hits};
 }
 const ordered=[...selected].map(([k,e])=>({...e.s,selectionKey:k,sel:(e.s.sel??1)*e.value*(1-(denied.get(k)?.value||0)),pinned:e.forced}))
  .filter(s=>s.sel>0).sort((a,b)=>Number(!!b.pinned)-Number(!!a.pinned)||b.scoreEff-a.scoreEff);
 const limit=Math.max(bo.limit,ordered.filter(s=>s.pinned).length);
 const output=E.prepareBoost(ordered,{...bo,limit});
 // prepareBoost preserves order but rounds centroids. Different scans of
 // the same star can disagree at subpixel precision.
 const actual=new Map(output.map((item,i)=>[ordered[i].selectionKey,item.weight]));
 const hits=masks.map((m,i)=>hitRow(m,results[i],m.polarity==='exclude'?null:actual));
 return {items:output,hits};
}
// A child mask changes membership, never the parent's optical recipe. Select
// complete star profiles before painting, so a point edge cannot cut a halo.
function scopeStars(ctx,masks,chosen,opt,boost=false){
 const {E,index}=ctx,selector=createSelector(ctx);
 const restrict=masks.some(m=>m.on&&m.polarity==='add');
 const selected=new Map(),denied=new Map(),weights=new Map(),results=[];
 const base=boost?chosen.slice(0,opt.limit):chosen;
 const stamps=boost?E.prepareBoost(base,opt):null;
 const stampById=new Map();
 if(!restrict||boost)for(let i=0;i<base.length;i++){
  const s=base[i],key=index.id(s);
  if(!restrict)selected.set(key,{s,value:1});
  if(boost)stampById.set(key,stamps[i]);
 }
 for(const m of masks){
  const negative=m.polarity==='exclude';
  let stars=base;
  if(m.on&&m.op&&m.source==='original')stars=selector.choose(ctx.raw,opt,false);
  if(m.on&&m.op&&!boost&&m.source==='follow'&&!ctx.globalFollow)stars=selector.choose(ctx.follow,{...opt,followMask:true},true);
  if(boost&&stars!==base)stars=stars.slice(0,opt.limit);
  const result=selector.select(m,stars,opt);
  results.push(result);
  const dst=negative?denied:selected;
  for(const [key,entry] of result.stars){
   if(!dst.has(key)||dst.get(key).value<entry.value)dst.set(key,entry);
  }
 }
 const items=[];
 for(const [key,{s,value}] of selected){
  const weight=value*(1-(denied.get(key)?.value||0));
  if(weight<=0)continue;
  if(boost){
   const stamp=stampById.get(key)||E.prepareBoost([s],opt)[0];
   if(!stamp)continue;
   items.push({...stamp,weight:stamp.weight*weight});
   weights.set(key,stamp.weight*weight);
  }else{
   items.push({...s,select:(s.select??1)*weight});
   weights.set(key,weight);
  }
 }
 const hits=masks.map((m,i)=>hitRow(m,results[i],m.polarity==='exclude'?null:weights,index));
 // Only subtracting leaves no positive row to carry the remaining stars.
 // An empty id is reserved for the combined preview, never a child control.
 if(!restrict&&ctx.preview)hits.push(hitRow({id:''},{stars:selected},weights,index));
 return {items,hits,weights};
}
function softSelection(ctx){
 const {index,global,fo,globalRecipe,masks,recipe,makeOptions,globalFollow,base,raw,follow,labels,w,h,weightAtStar,nearestStar}=ctx;
 const selector=createSelector(ctx);
 const globalIds=ctx.globalIds||new Map(global.map(s=>[index.id(s),s]));
 if(ctx.hitsOnly){
  const scratch=ctx.hitScratch||{f:new Float32Array(4096),ord:new Int32Array(1024),tmp:new Float32Array(4096)};
  let pos=0;
  const hits=[];
  for(const m of masks){
   const isExclude=m.polarity==='exclude';
   const follows=m.source==='follow'||((!m.source||m.source==='inherit')&&globalFollow);
   const set=m.source==='original'?raw:follows?follow:base;
   const opt=makeOptions(m,set,follows);
   const start=pos;
   let missing=false,lost=0;
   if(m.on&&m.op>0&&(isExclude||m.amount>0)){
    let candidates;
    if(isExclude&&(!m.source||m.source==='inherit'||m.source==='only'))candidates=global;
    else if(m.source!=='only')candidates=selector.choose(set,opt,follows);
    else candidates=global;
    const sample=m.anchor?index.byId.get(m.anchor):m.source?index.snap((m.sx??m.cx)*w,(m.sy??m.cy)*h):
     nearestStar(ctx.legacy,m.cx*w,m.cy*h);
    missing=!!m.anchor&&!sample;
    const blocked=m.exclude&&m.exclude.length?new Set(m.exclude):null;
    const force=m.include&&m.include.length?new Set(m.include):null;
    const seen=force?new Set():null;
    if(!missing&&m.source!=='only'){
     const isPt=m.kind!=='line';
     let cxPx=0,cyPx=0,ex=0,ey=0;
     if(isPt){
      const unit=Math.min(w,h),cos=Math.abs(Math.cos(m.angle)),sin=Math.abs(Math.sin(m.angle));
      const rxPx=Math.max(1,m.rx*unit),ryPx=Math.max(1,m.ry*unit);
      cxPx=m.cx*w;cyPx=m.cy*h;ex=rxPx*cos+ryPx*sin+1;ey=rxPx*sin+ryPx*cos+1;
     }
     const minVal=m.source?0:.002,sampleKey=sample?sample.key:null;
     const seenNormal=candidates.length>1&&!isExclude?null:null;
     // Use Map only if duplicate keys can exist in a candidate list (preserve exact semantics).
     let dedup=null;
     for(let i=0;i<candidates.length;i++){
      const s=candidates[i];
      if(isPt&&(Math.abs(s.x+.5-cxPx)>ex||Math.abs(s.y+.5-cyPx)>ey))continue;
      const key=index.id(s);
      if((blocked&&blocked.has(key))||(force&&force.has(key)))continue;
      if(isExclude&&!globalIds.has(key))continue;
      const value=weightAtStar(s,m,sampleKey===key?null:sample,w,h);
      if(!(value>minVal))continue;
      if(seen)seen.add(key);
      const refPos=index.byId.get(key)||s;
      if(!dedup)dedup=new Map();
      const prevOff=dedup.get(key);
      if(prevOff!==undefined){
       const f=scratch.f;
       f[prevOff]=refPos.x;f[prevOff+1]=refPos.y;f[prevOff+2]=s.r;f[prevOff+3]=value;f[prevOff+4]=0;
      }else{
       const f=ensureFloat(scratch,pos+5);
       dedup.set(key,pos);
       f[pos]=refPos.x;f[pos+1]=refPos.y;f[pos+2]=s.r;f[pos+3]=value;f[pos+4]=0;
       pos+=5;
      }
     }
    }
    if(force)for(const key of force){
     if(blocked&&blocked.has(key))continue;
     if(!index.byId.has(key)){lost++;continue}
     if(isExclude&&!globalIds.has(key))continue;
     const hit=selector.byKey(isExclude?global:candidates).get(key);
     const alt=!isExclude&&!hit&&(selector.byKey(ctx.base).get(key)||selector.byKey(ctx.raw).get(key));
     if(hit||alt){
      const s=hit?(ctx.beforeFollow?.get(hit)||hit):pinned(ctx.E,alt,opt);
      const refPos=index.byId.get(key)||s;
      const f=ensureFloat(scratch,pos+5);
      f[pos]=refPos.x;f[pos+1]=refPos.y;f[pos+2]=s.r;f[pos+3]=m.op/100;f[pos+4]=1;
      pos+=5;
     }else if(!isExclude)lost++;
    }
   }
   const count=(pos-start)/5;
   if(isExclude&&count>1)sortFlatRange(scratch.f,start,count,scratch);
   hits.push({id:m.id,flat:scratch.f,start,count,missing,lost});
  }
  return {hits};
 }
 const groups=new Map(),excluded=new Map(),hits=[],changes=new Map();
 for(const m of masks){
  const isExclude=m.polarity==='exclude',isReplace=m.polarity==='replace';
  const follows=m.source==='follow'||((!m.source||m.source==='inherit')&&globalFollow);
  const set=m.source==='original'?raw:follows?follow:base;
  const opt=makeOptions(m,set,follows);
  let candidates=[];
  if(m.on&&m.op>0&&(isExclude||m.amount>0)){
   if(isExclude&&(!m.source||m.source==='inherit'||m.source==='only'))candidates=global;
   else if(m.source!=='only')candidates=selector.choose(set,opt,follows);
   else candidates=global;
  }
  const result=selector.select(m,candidates,opt,isExclude);
  if(!m.amount&&!isExclude)result.stars.clear();
  if(isExclude){
   for(const [key,{value}] of result.stars){
    if(!globalIds.has(key)){result.stars.delete(key);continue}
    excluded.set(key,Math.max(value,excluded.get(key)||0));
   }
  }else if(!ctx.hitsOnly&&m.on&&m.op>0&&m.amount){
   const token=recipe(m),id=m.polarity+':'+token;
   if(!groups.has(id))groups.set(id,{id,token,fo:opt,masks:[],picks:new Map(),isReplace});
   const g=groups.get(id);g.masks.push(m);
   for(const [key,entry] of result.stars){
    const prev=g.picks.get(key);
    if(!prev||entry.value*entry.s.select>prev.value*prev.s.select)g.picks.set(key,entry);
   }
  }
  hits.push(hitRow(m,result,null,index));
 }
 if(ctx.hitsOnly)return {hits};
 const chosen=excluded.size?global.map(s=>({...s,select:s.select*(1-(excluded.get(index.id(s))||0))}))
  .filter(s=>s.select>(masks.some(m=>m.source)?0:.002)):global.slice();
 const adds=[],replacements=[];
 for(const g of groups.values()){
  if(!g.picks.size)continue;
  const label=g.masks[0].name+(g.masks.length>1?'等'+g.masks.length+'处':'');
  const p={name:'星点柔焦 · '+label+' · '+labels[g.fo.model],chosen:[],fo:g.fo,isLocal:true,uid:JSON.stringify(g.masks.map(m=>m.id).sort())};
  if(!g.isReplace){
   for(const {s,value} of g.picks.values())p.chosen.push({...s,select:s.select*value});
   adds.push(p);continue;
  }
  const ix=replacements.length;
  for(const [key,{s,value}] of g.picks){
   const same=g.token===globalRecipe&&globalIds.has(key)&&!excluded.has(key);
   if(!changes.has(key))changes.set(key,[]);
   changes.get(key).push({ix,s:same?globalIds.get(key):s,value,same});
  }
  replacements.push(p);
 }
 const windows=new Map();
 for(const [key,z] of changes){
  if(z.every(e=>e.same))continue;
  const cap=Math.max(...z.map(a=>a.value)),sum=z.reduce((v,a)=>v+a.value,0);
  let start=0;
  for(let k=0;k<z.length;k++){
   const {ix,s,value,same}=z[k],end=k===z.length-1?cap:start+cap*value/sum;
   if(!same)replacements[ix].chosen.push({...s,from:start,to:end});
   else windows.set(key,[start,end]);
   start=end;
  }
  windows.set(key,[cap,1,...(windows.get(key)||[])]);
 }
 const passes=[];
 if(windows.size){
  const original=chosen.map(s=>({...s,intervals:windows.get(index.id(s))}));
  const sources=[{fo,chosen:original},...replacements.filter(p=>p.chosen.length)];
  const all=sources.flatMap(p=>p.chosen);
  passes.push({key:'halo-0',uid:'main',name:'星点柔焦 · 全局与局部替换',fo:{...fo,blendMode:'linearDodge'},
   chosen:all,sources,isLocal:false});
 }else if(chosen.length){
  passes.push({key:adds.length?'halo-0':'halo',uid:'main',name:'星点柔焦 · '+(adds.length?'全局 · ':'')+labels[fo.model],fo,chosen,isLocal:false});
 }
 for(const p of adds)passes.push({...p,key:'halo-'+passes.length});
 return {chosen,haloPasses:passes,hasLocalPasses:!!(adds.length||windows.size),hits};
}
function packHitsInto(rows,prev){
 let total=4;
 for(let i=0;i<rows.length;i++){
  const h=rows[i],cnt=h.flat?h.count:h.stars.length;
  total+=9+Buffer.byteLength(h.id)+20*cnt;
 }
 const buf=prev&&prev.length>=total?prev:Buffer.allocUnsafe(Math.max(total,16384));
 let p=0;
 buf.writeUInt32LE(rows.length,p);p+=4;
 for(let i=0;i<rows.length;i++){
  const h=rows[i],len=Buffer.byteLength(h.id);
  buf.writeUInt32LE(len,p);p+=4;
  p+=buf.write(h.id,p,'utf8');
  buf[p++]=h.missing||h.lost?1:0;
  if(h.flat){
   buf.writeUInt32LE(h.count,p);p+=4;
   const f=h.flat,end=h.start+h.count*5;
   for(let j=h.start;j<end;j++){buf.writeFloatLE(f[j],p);p+=4}
  }else{
   buf.writeUInt32LE(h.stars.length,p);p+=4;
   for(let j=0;j<h.stars.length;j++){
    const s=h.stars[j];
    buf.writeFloatLE(s[0],p);buf.writeFloatLE(s[1],p+4);buf.writeFloatLE(s[2],p+8);
    buf.writeFloatLE(s[3],p+12);buf.writeFloatLE(s[4],p+16);p+=20;
   }
  }
 }
 return {buf,view:buf.subarray(0,total)};
}
function packHits(rows){return packHitsInto(rows).view}
module.exports={packHits,packHitsInto,extras,StarIndex,referenceKey,boostSelection,scopeStars,softSelection,score};
