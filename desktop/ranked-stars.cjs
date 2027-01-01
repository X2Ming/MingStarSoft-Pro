// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

// Keep selection in original-star coordinates. The same catalogue drives both
// steps, all filters, automatic ranges, U Point samples and explicit pins.
const stops=[0,5,20,60,150,350,800,1600,3200,5800,10000];
const clamp=x=>Math.max(0,Math.min(1,x));
const smooth=t=>{t=clamp(t);return t*t*(3-2*t)};
const keys=prefix=>['Range','Count','Fade','Fine'].map(k=>prefix+k)
 .concat(prefix==='soft'?['softGentle','softSmall','softRest']:[]);
// Only the optional fine-star layer carries these parameters. Regular
// filters retain the original prefix selection and its one-sided fade.
const controls={softGentle:[0,1,0],softSmall:[0,1,0],softRest:[0,2,0]};
for(const prefix of ['boost','soft']){
 // A missing position and count denotes a legacy score-based recipe.
 controls[prefix+'Range']=[-1,10000,-1];
 controls[prefix+'Count']=[-1,2147483647,-1];
 controls[prefix+'Fade']=[0,100,15];
 controls[prefix+'Fine']=[0,1,0];
}
const active=(d,step)=>step===2?d?.boostRange>=0||d?.boostCount>=0:d?.softRange>=0||d?.softCount>=0;
const used=o=>!o?.photo&&([2,3].some(j=>active(o?.detail,j))||o?.filters?.some(f=>f.step>1&&active(f.detail,f.step)));
const usesSmall=o=>!o?.photo&&[o,...(o?.filters||[])].some(f=>f?.detail?.softGentle||f?.detail?.softSmall||f?.detail?.softRest);
function countAt(total,position){
 if(!total||position<=0)return 0;
 if(position>=10000)return total;
 const t=position/10000,i=Math.floor(position/1000);
 const f=(stops[i]+(stops[i+1]-stops[i])*(position/1000-i))/10000;
 // A tiny crop still has useful travel in the lower half of the slider.
 const small=Math.min(100,total)*clamp((10000-total)/9900);
 return Math.max(1,Math.min(total,Math.round((total-small)*f+small*t*t)));
}
function positionAt(total,n){
 if(n<=0||!total)return 0;
 if(n>=total)return 10000;
 let a=0,b=10000;
 while(b-a>1){const mid=(a+b)>>1;if(countAt(total,mid)<n)a=mid;else b=mid}
 return b;
}
function edgeWeight(i,n,total,fade){
 if(i>=n)return 0;
 if(!fade||n===total||n<=1)return 1;
 const span=Math.min(n-1,Math.max(1,Math.round(Math.min(n,total-n)*fade/100)));
 return i<n-span?1:Math.max(1/255,smooth((n-i-.5)/span));
}
function classify(s){
 const a=s.shape;
 if(!a||!(s.power>1.25&&s.trust>=.28&&s.r>=1.46&&a.snr>=5&&a.ecc<.86&&a.ha<.65&&a.p>0))return 0;
 if(a.ext>.54&&s.trust<.65||a.ecc>.78&&a.snr<8)return 0;
 return s.r<1.96||s.power<3.6||a.snr<7||a.ecc>.75?1:2;
}

function prepareMask(m,ctx,fine,small){
 const {index,w,h}=ctx;
 const sample=m.anchor?index.resolve(m.anchor,small):index.snap((m.sx??m.cx)*w,(m.sy??m.cy)*h,28,small);
 const unit=Math.min(w,h),a=Math.abs(Math.cos(m.angle)),b=Math.abs(Math.sin(m.angle));
 const x=(a*m.rx+b*m.ry)*unit+1,y=(b*m.rx+a*m.ry)*unit+1;
 const blocked=m.exclude?.length?new Set(m.exclude):null;
 const pins=new Set(),row={id:m.id,stars:[],missing:!!m.anchor&&!sample,lost:0};
 if(m.on&&m.op)for(const key of m.include||[]){
  const ref=index.resolve(key,small);
  if(blocked?.has(key))continue;
  if(!ref||ref.ri==null||(!fine&&ref.fine)){row.lost++;continue}
  pins.add(ref.ri);
 }
 return {m,row,pins,blocked,sample,x,y,cx:m.cx*w,cy:m.cy*h};
}
// Keep one grid for the original field. Only a compact rank-to-slot mapping
// belongs to an individual pass. Scaling a preview reuses the same mapping.
const grids=new WeakMap();
function register(chosen,cells,count){
 if(chosen.length<1024)return;
 const slots=new Uint32Array(count);
 for(let i=0;i<chosen.length;i++)slots[chosen[i].ri]=i+1;
 grids.set(chosen,{cells,slots,d:1,ox:0,oy:0});
}
function scaled(original,chosen,d,ox,oy){
 const g=grids.get(original);
 if(g)grids.set(chosen,{...g,d,ox,oy});
 return chosen;
}
function inBox(E,chosen,opts,b,intersects){
 const g=grids.get(chosen);
 if(!g)return chosen.filter(s=>intersects(E,s,opts,b));
 const {cells,slots,d,ox,oy}=g,result=[];
 const x=ox+b.x*d,y=oy+b.y*d,r=E.HALO_CUT*1.18*1.15*(opts.range||1);
 for(const cell of cells){
  const pad=cell.r*r+4*d;
  if(cell.x+256+pad<x||cell.y+256+pad<y||cell.x-pad>=x+b.w*d||cell.y-pad>=y+b.h*d)continue;
  for(const i of cell.ids){
   const slot=slots[i];if(!slot)continue;
   const s=chosen[slot-1];
   if(intersects(E,s,opts,b))result.push(s);
  }
 }
 return result;
}
class Catalog{
 constructor(E,index,small=null){
  this.E=E;
  // The original field has already been de-duplicated spatially by prepareField.
  // Never resolve a saved pin by "closest" during rendering.
  const primary=Array.from(index.byId.values()).filter(s=>{
   const c=classify(s);
   if(c)s.fine=c===1;
   return c;
  });
  const byFlux=(a,b)=>b.power-a.power||b.trust-a.trust||a.y-b.y||a.x-b.x||a.r-b.r;
  primary.sort(byFlux);
  this.primary=primary;
  this.all=small?.length?primary.concat(small).sort(byFlux):primary;
  if(small)index.extend(small);
  const regular=[],all=this.all;
  this.hist=[Array(36).fill(0),Array(36).fill(0)];
  const hi=Math.log(Math.max(2,primary[0]?.power||2)),lo=Math.log(1.25);
  this.expandedHist=Array(36).fill(0);
  const extent=Math.log(Math.max(2,all[0]?.power||2));
  this.expandedBins=new Uint8Array(all.length);
  const energies=[],cells=new Map();
  for(let i=0;i<all.length;i++){
   const s=all[i];
   s.ri=i;
   const x=Math.floor(s.x/256),y=Math.floor(s.y/256),key=y*4096+x;
   let cell=cells.get(key);
   if(!cell)cells.set(key,cell={x:x*256,y:y*256,r:0,ids:[]});
   cell.r=Math.max(cell.r,s.r);cell.ids.push(i);
   const log=Math.log(s.power);
   const k=Math.min(35,Math.floor(36*clamp((hi-log)/(hi-lo))));
   s.bin=k;
   this.expandedBins[i]=Math.min(35,Math.floor(36*clamp((extent-log)/(extent-Math.log(.065)))));
   this.expandedHist[this.expandedBins[i]]++;
   if(s.small)continue;
   this.hist[1][k]++;
   if(!s.fine){regular.push(s);this.hist[0][k]++}
   if(s.power>28)energies.push(s.power);
   s.repair=s.shape.repair;
   s.level=clamp((log-Math.log(2))/(Math.log(130)-Math.log(2)));
   const color=s.color||s.shape.rgb;
   const code=c=>Math.round(255*(.24+.76*smooth(s.level))*(.38+.62*clamp(c)));
   s.marker=code(color[0])*65536+code(color[1])*256+code(color[2]);
  }
  // Stable sky samples even when adding a very large, low-surface-brightness star.
  for(const s of primary.filter(s=>s.r>=5.2).sort((a,b)=>b.r-a.r||a.y-b.y||a.x-b.x).slice(0,80))s.measureBg=true;
  // Never take automatic sky levels from a previous legacy scan. The
  // optical transfer must be identical on a first load and after edits.
  this.auto=E.resolvePreset('auto',primary.map(s=>s.shape));
  this.scale=E.filterScale(energies);
  this.kneeScale=E.filterScaleKnee(primary.map(s=>s.power));
  // Deterministic, selection-invariant local crowding & close-pair scalars for primary stars.
  const pCells=new Map();
  for(const s of primary){
   const key=(Math.floor(s.y/128)*8192)+Math.floor(s.x/128);
   let bucket=pCells.get(key);
   if(!bucket)pCells.set(key,bucket=[]);
   bucket.push(s);
  }
  for(const s of primary){
   const cx=Math.floor(s.x/128),cy=Math.floor(s.y/128),searchR=Math.min(128,Math.max(24,7*s.r));
   const searchR2=searchR*searchR,minPow=.25*s.power;
   let crowd=0,minD=1e6;
   for(let dy=-1;dy<=1;dy++)for(let dx=-1;dx<=1;dx++){
    const list=pCells.get((cy+dy)*8192+(cx+dx));
    if(!list)continue;
    for(const b of list){
     if(b===s||b.power<minPow)continue;
     const d2=(b.x-s.x)**2+(b.y-s.y)**2;
     if(d2>=searchR2)continue;
     const d=Math.sqrt(d2);
     if(d<minD)minD=d;
     const span=Math.max(1,2.6*(s.r+b.r));
     crowd+=Math.exp(-((d/span)**2));
    }
   }
   s.crowd=1-Math.exp(-.55*crowd);
   const uClose=clamp((minD-2*s.r)/Math.max(1,3.5*s.r));
   s.closePair=1-uClose*uClose*(3-2*uClose);
  }
  this.cells=Array.from(cells.values());
  for(const c of this.cells)c.ids=Uint32Array.from(c.ids);
  this.regular=regular;
  this.profiles=new Array(all.length);
  this.kneeProfiles=new Array(all.length);
 }
 profile(s,opt){
  if(s.small)return s;
  const a=s.shape,i=s.ri;
  const useKnee=Boolean(opt.opticalKnee);
  const standard=opt.bgBoost===1;
  const cache=useKnee?this.kneeProfiles:this.profiles;
  if(standard&&cache[i])return cache[i];
  const rgb=s.color||a.rgb;
  const ref={power:s.power,trust:s.trust,color:rgb,quality:s.quality,balance:s.balance};
  const p={key:s.key,ri:i,measureBg:s.measureBg,x:s.x,y:s.y,r:s.r,reference:ref,color:rgb,score:s.score,p:a.p,flux:a.flux,
   ha:a.ha,ext:a.ext,bg:a.bg,reliability:a.reliability,wingSamples:[a.wing,0,0],repair:s.repair,
   crowd:s.crowd||0,closePair:s.closePair||0,
   select:useKnee?1:.08+.92*smooth(s.level*1.38),contrast:1,haloGain:1};
  const c=this.E.starComp(p,opt);
  p.pEff=c.pEff;p.rangeScale=c.rangeScale;p.haKeep=c.haKeep;p.screenGain=c.screenGain;
  if(standard)cache[i]=p;
  return p;
 }
 select(step,d,opts,masks,ctx){
  const boost=step===2,prefix=boost?'boost':'soft';
  const fine=!!d[prefix+'Fine'],small=fine&&!!d[prefix+'Small'];
  const list=small?this.all:fine?this.primary:this.regular,total=list.length;
  const pos=d[prefix+'Range'],exact=d[prefix+'Count'],fade=d[prefix+'Fade'];
  const n=exact>=0?Math.min(total,exact):countAt(total,pos);
  const position=exact>=0?positionAt(total,n):pos;
  const rest=boost?0:d.softRest||0;
  const stats={step,position,total,automatic:n,actual:0,exact,manual:0,limited:0,previous:0,partial:0,
   extra:this.primary.length-this.regular.length,small:small?this.all.length-this.primary.length:0,hist:small?this.expandedHist:this.hist[+fine],lit:Array(36).fill(0),
   following:!!ctx.followAll,muted:!!ctx.muted};
  const points=ctx.focus?new Uint8Array(this.all.length):null;
  const rows=masks.map(m=>prepareMask(m,ctx,fine,small)),hits=rows.map(z=>z.row);
  const activeRows=rows.filter(r=>r.m.on);
  const restrict=activeRows.some(z=>z.m.polarity==='add');
  const pins=new Set();
  for(const r of activeRows)if(r.m.polarity!=='exclude')for(const i of r.pins)pins.add(i);
  const global=[],items=[],weights=ctx.weights?new Float32Array(this.all.length):null;
  const opacity=opts.strength??1,grade=opts.grade||0,lower=Math.max(.10,1-1.15*grade);
  const weighted=(s,a)=>a===1?s:s.small?s.withWeight(a):{...s,select:s.select*a};
  const visit=(s,auto)=>{
   let allow=restrict?0:auto,deny=0,added=false;
   const follow=ctx.follow?.[s.ri]||0;
   if(ctx.followAll)allow*=follow;
   for(const z of activeRows){
    const {m}=z;
    z.value=0;
    if(!m.op||z.blocked?.has(s.small?ctx.index.id(s):s.key))continue;
    const forced=z.pins.has(s.ri);
    let value=0;
    if(forced)value=m.op/100;
    else if(!z.row.missing&&auto>0&&m.source!=='only'){
     if(m.kind==='point'&&(Math.abs(s.x+.5-z.cx)>z.x||Math.abs(s.y+.5-z.cy)>z.y))continue;
     value=ctx.weightAtStar(s,m,z.sample===s?null:z.sample,ctx.w,ctx.h);
    }
    if(!(value>0))continue;
    if(m.polarity==='exclude'){
     if(m.source==='follow'&&!ctx.followAll)value*=follow;
     deny=Math.max(deny,value);
    }
    else{
     if(!forced)value*=auto;
     if(ctx.followAll||m.source==='follow')value*=follow;
     allow=Math.max(allow,value);
     added||=forced;
    }
    z.value=value;
   }
   // A previous U Point is local to its own filter. Use its actual
   // coverage at the star, not the other filter's nominal rank interval.
   const prior=ctx.prior?.[s.ri]||0;
   const carry=rest===2?1-prior:rest===1&&prior>0?0:1;
   const a=allow*(1-deny)*(added?1:carry);
   const unmasked=ctx.compare?auto*(ctx.followAll?follow:1)*carry:0;
   if(allow>0&&!added&&carry<1&&deny<1){
    if(carry>0)stats.partial++;else stats.previous++;
   }
   // A range-only gesture cannot turn a positive fade weight into zero.
   // Record membership after the very same pins, local masks, follow and
   // previous-filter rules, without creating profiles or changing coverage.
   if(ctx.guide){
    if(!auto){if(a>0)ctx.guide[s.ri]|=4;return;}
    const priorState=allow>0&&!added&&carry<1&&deny<1?(carry>0?16:8):0;
    ctx.guide[s.ri]|=(a>0?(added?3:1):0)|priorState;
    return;
   }
   let p=null;
   if(!boost&&(a>0||unmasked>0))p=this.profile(s,opts);
   if(!boost&&ctx.compare&&auto>0){
    const v=unmasked;
    if(v>0)global.push(weighted(p,v));
   }
   if(ctx.prior&&a>0)ctx.prior[s.ri]=rest===2?Math.min(1,prior+a):Math.max(prior,a);
   if(ctx.hits)for(const z of activeRows)if(z.value>0){
    const v=z.m.polarity==='exclude'?z.value:a;
    if(v>0)z.row.stars.push([s.x,s.y,s.r,v,z.pins.has(s.ri)?1:0]);
   }
   if(!(a>0)){if(auto>0)stats.limited++;return}
   if(added)stats.manual++;
   if(points)points[s.ri]=added?2:1;
   stats.lit[small?this.expandedBins[s.ri]:s.bin]++;
   if(weights)weights[s.ri]=a;
   if(boost){
    const gain=grade?lower+(1-lower)*Math.pow(s.level,1+1.1*grade):1;
    items.push({ri:s.ri,x:Math.round(s.x),y:Math.round(s.y),r:s.r,R:Math.max(2,s.r*opts.feather*1.55),
     rank:s.level,weight:opacity*gain*a});
   }else items.push(weighted(p,a));
  };
  if(ctx.guide){
   for(const id of pins)visit(this.all[id],0);
   for(const s of list)visit(s,1);
   return;
  }
  if(!ctx.muted){
   for(let i=0;i<n;i++){
    const s=list[i];
    if(pins.size)pins.delete(s.ri);
    visit(s,edgeWeight(i,n,total,fade));
   }
   for(const i of [...pins].sort((a,b)=>a-b))visit(this.all[i],0);
  }
  if(ctx.hits){
   for(const z of rows)if(z.m.polarity==='exclude')z.row.stars.sort((a,b)=>Math.fround(a[0])-Math.fround(b[0])||Math.fround(a[1])-Math.fround(b[1]));
   if(!restrict&&activeRows.length)hits.push({id:'',stars:items.map(s=>[s.x,s.y,s.r,s.weight??s.select,0])});
  }
  if(!boost&&(!ctx.draft||ctx.focus)){
   register(items,this.cells,this.all.length);
   if(ctx.compare)register(global,this.cells,this.all.length);
  }
  stats.actual=items.length;
  return {stats,items,hits,weights,points,global:ctx.compare?global:items};
 }
 follow(layers,index){
  const map=new Float32Array(this.all.length);
  for(const {bo,items} of layers)for(const t of items){
   const id=t.ri??index.snap(t.x+.5,t.y+.5,5)?.ri;
   if(id!=null)map[id]=Math.max(map[id],t.weight*bo.opacity);
  }
  return map;
 }
 // One transient table for the focused filter only. The 0.01% lookup
 // keeps native clients in sync with countAt, even on very small crops.
 // Each following record is x, y, radius, bin + eligibility bits, RGB.
 guide(step,d,masks,ctx){
  const prefix=step===2?'boost':'soft',fine=d[prefix+'Fine'],small=fine&&d[prefix+'Small'];
  const list=small?this.all:fine?this.primary:this.regular;
  const flags=!ctx.muted&&(ctx.followAll||ctx.prior&&d[prefix+'Rest']||masks.some(m=>m.on))?
   new Uint8Array(this.all.length):null;
  if(flags)this.select(step,d,{},masks,{...ctx,guide:flags});
  const values=new Float32Array(10001+5*list.length);
  for(let i=0;i<=10000;i++)values[i]=countAt(list.length,i);
  let j=10001;
  for(const s of list){
   const bin=small?this.expandedBins[s.ri]:s.bin;
   const bits=ctx.muted?0:flags?flags[s.ri]:1;
   values[j++]=s.x;values[j++]=s.y;values[j++]=s.r;
   values[j++]=bin+64*bits;values[j++]=s.marker;
  }
  return Buffer.from(values.buffer);
 }
 overlay(now,previous){
  // Five Float32 values per record. Packed 24-bit RGB remains exactly
  // representable, and the two native clients can read it without JSON.
  const out=Buffer.allocUnsafe(now.length*20);
  const values=new Float32Array(out.buffer,out.byteOffset,now.length*5);
  let offset=0;
  for(let i=0;i<now.length;i++){
   if(!now[i]&&!previous?.[i])continue;
   const s=this.all[i];
   values[offset++]=s.x;values[offset++]=s.y;values[offset++]=s.r;
   values[offset++]=!now[i]?-1:previous&&!previous[i]?1:0;
   values[offset++]=s.marker;
  }
  return out.subarray(0,offset*4);
 }
}
module.exports={controls,keys,active,used,usesSmall,countAt,positionAt,edgeWeight,classify,Catalog,scaled,inBox};
