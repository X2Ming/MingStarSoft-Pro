// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
// The descriptor crosses into UXP. Only small, normalized settings and digests
// persist there. Hash bytes as the normal and low-memory writers emit them.
const crypto=require('node:crypto'),fs=require('node:fs');
const {outputBlend,layers}=require('./optical-mix.cjs');
const {region}=require('./frame-cache.cjs');
const hash=()=>crypto.createHash('sha256');
const digest=x=>hash().update(JSON.stringify(x)).digest('hex');
// Keep only the previous star selections and checksums. Photoshop verifies
// the original pixels and group independently, even for a no-op update.
function remember(s){
 const {baseKey,globalKey,step,items,bo,blackMask,haloPasses,o}=s.current;
 if(step!==3||haloPasses.length!==1||haloPasses[0].uid!=='main'||outputBlend(haloPasses[0],true)!=='screen')return null;
 const key=digest([s.key,baseKey,globalKey,bo,blackMask,items.length]);
 return {key,recipe:digest([key,o]),haloPasses};
}
function stamp(state,base,bands){return digest([state.recipe,base,bands])}
class LayerManifest{
 constructor(){this.hashes=new Map();this.halos=new Map()}
 band(key,data,y){
  if(key!=='colour'&&!key.startsWith('halo')){
   if(!this.hashes.has(key))this.hashes.set(key,hash());
   this.hashes.get(key).update(data);return;
  }
  // The worker can use smaller slabs. Match the bridge's 256-row files.
  if(!this.halos.has(key))this.halos.set(key,[]);
  const rows=this.halos.get(key);
  if(y%256===0)rows.push(hash());
  rows.at(-1).update(data);
 }
 // A verified Photoshop receipt supplies the old hashes even after a PSD
 // reopen. Never write a partial plan to a new document or a new group.
 refresh(s,E,previous,guard){
  if(!previous||remember(s)?.key!==previous.key)return false;
  const file=s.file('ps-link.json');
  if(!fs.existsSync(file))return false;
  const old=JSON.parse(fs.readFileSync(file,'utf8')).cache;
  if(!old||stamp(previous,old.base,old.bands)!==old.stamp)return false;
  const {w,h,current}=s,{haloPasses,bo,items,starBlend}=current;
  const box=region(E,previous.haloPasses,haloPasses,w,h,1);
  if(!box)return false;
  const key=haloPasses[0].key,rows=s.bands?.rows||256;
  this.halos.set(key,[]);
  for(let y=0;y<h;y+=256){
   guard();
   const target=s.file(key+'-'+y+'.bin'),end=Math.min(y+256,h);
   const outside=!box.h||end<=box.y||y>=box.y+box.h;
   if(outside){
    this.halos.get(key).push(old.bands[y/256]);
   }else for(let j=y;j<end;j+=rows){
    const b={x:0,y:j,w,h:Math.min(rows,end-j)};
    layers(E,haloPasses,b,()=>s.tileBase(b,bo,items,starBlend),(_,rgb)=>{
     this.band(key,rgb,j);
     fs.writeFileSync(target,rgb,{flag:j===y?'w':'a'});
    },true);
   }
   s.notify(Math.round(95*end/h),'准备 Photoshop 柔焦层');
  }
  this.base=old.base;this.parent=old.stamp;
  return true;
 }
 finish(session,plan){
  const planes=new Map(Array.from(this.hashes,([k,h])=>[k,h.digest('hex')]));
  const {haloPasses,o}=session.current;
  const layers=haloPasses.map(p=>{
   const parts=this.halos.get(p.key);
   if(parts?.length!==Math.ceil(session.h/256)||!p.uid)throw Error('柔焦输出分带记录不完整。');
   const uid=p.isLocal?'local:'+digest(p.uid):p.uid;
   const bands=parts.map(h=>typeof h==='string'?h:h.digest('hex'));
   return {key:p.key,uid,digest:digest(bands),bands,blend:outputBlend(p,true),name:p.name};
  });
  if(new Set(layers.map(l=>l.uid)).size!==layers.length)throw Error('柔焦输出身份重复。');
  const {negative,starBlend,boost,blackMask,opacity,layers:copies,boostBlend,userCurves}=plan;
  const base=this.base||digest([session.sourceHash,negative,starBlend,boost,blackMask,opacity,copies,boostBlend,
   plan.plan,userCurves,...(plan.shrinks||plan.boosts?[plan.shrinks,plan.boosts]:[]),[...planes.entries()].sort(([a],[b])=>a.localeCompare(b))]);
  const edit={v:1,source:session.sourceHash,base,settings:o,layers,icc:fs.existsSync(session.file('icc.bin'))};
  const state=remember(session);
  if(state)edit.stamp=stamp(state,base,layers[0].bands);
  if(this.parent)edit.parent=this.parent;
  session.psCache=state;
  return edit;
 }
}
function readGroup(session){
 const file=session.file('ps-return.json');
 if(session.project||!session.meta.docId||!fs.existsSync(file))return null;
 const r=JSON.parse(fs.readFileSync(file,'utf8'));
 if(r.v!==1||!/^[a-f0-9]{24}$/.test(r.token)||r.source!==session.sourceHash)
  throw Error('Photoshop 来源内容或配置已改变。请选中原始来源重新读取，另建结果组。');
 return r;
}
module.exports={LayerManifest,readGroup,remember};
