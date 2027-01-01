// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const slots=['localMasks','boostMasks','zoneMasks'];
const ranked=require('./ranked-stars.cjs');
const {slots:byStep,exclusive}=require('./filters.cjs');
const identity=['anchor','include','exclude','sx','sy'];
const layout=['cx','cy','rx','ry','angle','gap','id','group','name','on',...identity];
const ensure=(ok,msg)=>{if(!ok)throw Error(msg)};
const without=(obj,keys)=>Object.fromEntries(Object.entries(obj).filter(([key])=>!keys.includes(key)));
const count=x=>slots.reduce((n,k)=>n+(x[k]?.length||0),0)+(x.filters||[]).reduce((n,f)=>n+(f.masks?.length||0),0);
const valid=/^[a-f0-9]{32}$/;
const uid=()=>crypto.randomUUID().replaceAll('-','');
const cap=4*1024*1024;

function mergeLayout(items,current,stats){
 // Match lines to lines and points to points. Never transfer an old star key.
 const result=current.map(m=>({...m})),used=new Set();
 for(const raw of items){
  const values=without(raw,layout);
  const idx=current.findIndex((m,i)=>m.kind===raw.kind&&!used.has(i));
  if(idx>=0){
   used.add(idx);
   result[idx]={...current[idx],...values};
  }else{
   ensure(result.length<32,'当前步骤已有 32 个局部区域，请先腾出位置。');
   const j=result.length;
   result.push({...values,id:uid(),on:false,cx:.2+.12*(j%6),cy:.2+.12*Math.floor(j/6),rx:.08,ry:.08,gap:.12,angle:0,
    name:'待定位 · '+(raw.kind==='line'?'线 ':'点 ')+(j+1)});
   stats.disabled++;
  }
 }
 return result;
}
function maskRecipe(m,positions){return positions?m:without(m,layout)}
function projectFilters(target,current,item,transfer){
 const {data,scope}=item;
 if(!data.filters&&!current.filters)return;
 const rows=[];
 for(let step=1;step<=3;step++){
  const k=byStep[step],saved=data.filters?.filter(f=>f.step===step)||[];
  const now=current.filters?.filter(f=>f.step===step)||[];
  if(!saved.length&&!now.length)continue;
  const selected=now.findIndex(f=>f.selected);
  // A legacy single-row preset applies to the selected row. No other row
  // should accidentally inherit its positions, optical recipe or star pins.
  if(!saved.length&&scope!=='both'){
   for(const [i,row] of now.entries()){
    if(i!==selected){rows.push(row);continue}
    if(scope==='local')rows.push({...row,masks:transfer(data[k]||[],row.masks||[])});
    else rows.push({...row,detail:data.global.detail||row.detail,
     ...(step===1?{inCurve:data.global.inCurve,outCurve:data.global.outCurve}:{})});
   }
  }else if(saved.length){
   const n=scope==='both'?saved.length:Math.max(saved.length,now.length);
   for(let i=0;i<n;i++){
    const prior=now[i],incoming=saved[i];
    if(!incoming){rows.push(prior);continue}
    const before=prior?.masks||(i===0?current[k]:null)||[];
    const row=scope==='local'?(prior||{step,id:uid(),legacy:incoming.legacy||false,
     name:incoming.name,detail:current.detail||target.detail}):incoming;
    const masks=scope==='global'?before:transfer(incoming.masks||[],before);
    const legacy=masks.length&&(scope==='global'?prior?.legacy??!!(i===0&&current[k]):incoming.legacy);
    rows.push({...row,legacy:!!legacy,masks,selected:i===(scope!=='both'&&selected>=0?selected:saved.findIndex(f=>f.selected))});
   }
  }
  if(rows.some(f=>f.step===step))delete target[k];
 }
 if(rows.length)target.filters=rows;
 else delete target.filters;
}
function applyPreset(item,current,same,req,normalize){
 const {scope,positions,data}=item;
 if(positions&&!same&&req.confirm!==true)
  return {confirmation:true,message:'预设来自另一张图像。按画幅比例迁移后，预设中的局部区域将被替换并停用，旧取样和手选名单将清空。'};
 const target=scope==='local'?{...current}:{...data.global};
 const stats={disabled:0};
 const transfer=(saved,now)=>{
  if(!positions)return mergeLayout(saved,now,stats);
  if(same)return saved;
  return saved.map(m=>{stats.disabled++;return {...without(m,identity),on:false,id:uid()}});
 };
 projectFilters(target,current,item,transfer);
 for(const slot of slots){
  if(target.filters?.some(f=>byStep[f.step]===slot))continue;
  const now=current[slot]||[],saved=data[slot]||[];
  if(scope==='global'||(slot==='zoneMasks'&&!Object.hasOwn(data,slot)))target[slot]=now;
  else target[slot]=transfer(saved,now);
 }
 if(count(target)||target.filters?.length){
  target.detail=target.detail||current.detail||req.detail;
  ensure(target.detail,'请先进入分步精调。');
  if(scope==='local'){
   target.manual=true;
   target.step=Math.max(...(data.filters||[]).filter(f=>f.masks?.length).map(f=>f.step),
    data.localMasks?.length?3:data.boostMasks?.length?2:data.zoneMasks?.length?1:0)||current.step;
  }
  target.step=target.step||3;
 }
 return {...stats,settings:normalize(target)};
}
function library(session,req,normalize){
 const dir=path.join(path.dirname(session.cacheDir),'presets-v1');
 const source=session.sourceHash;
 const filename=id=>{
  ensure(typeof id==='string'&&valid.test(id),'预设编号无效。');
  return path.join(dir,id+'.json');
 };
 const load=id=>{
  const f=filename(id);
  const stat=fs.lstatSync(f);
  ensure(stat.isFile()&&!stat.isSymbolicLink()&&stat.size<=cap,'预设文件异常或过大。');
  const bytes=fs.readFileSync(f);
  const obj=JSON.parse(bytes);
  ensure(obj&&[1,2,3,5].includes(obj.version)&&obj.id===id&&typeof obj.name==='string'&&obj.name.length<=48&&
   ['global','local','both'].includes(obj.scope)&&typeof obj.positions==='boolean'&&obj.data&&
   Number.isInteger(obj.w)&&Number.isInteger(obj.h)&&obj.w>0&&obj.h>0,'预设格式或版本不支持。');
  for(const key of slots)ensure(!obj.data[key]||Array.isArray(obj.data[key])&&obj.data[key].length<=32,'局部区域过多。');
  if(obj.data.filters)ensure(Array.isArray(obj.data.filters)&&obj.data.filters.every(f=>f&&[1,2,3].includes(f.step)&&
   (!f.masks||Array.isArray(f.masks)&&f.masks.length<=32)),'滤镜预设格式不正确。');
  if(obj.scope!=='local')ensure(obj.data.global&&typeof obj.data.global==='object','预设缺少全局配方。');
  obj.revision=crypto.createHash('sha256').update(bytes).digest('hex');
  return obj;
 };
 const info=obj=>({
  id:obj.id,revision:obj.revision,name:obj.name,date:obj.date,scope:obj.scope,
  w:obj.w,h:obj.h,count:count(obj.data),positions:obj.positions,
  same:obj.w===session.w&&obj.h===session.h&&obj.source===source
 });
 if(req.op==='list'){
  const items=[];let ignored=0;
  for(const n of fs.existsSync(dir)?fs.readdirSync(dir):[]){
   if(!/^[a-f0-9]{32}\.json$/.test(n))continue;
   try{items.push(info(load(n.slice(0,-5))))}catch{ignored++}
  }
  items.sort((a,b)=>String(b.date).localeCompare(String(a.date)));
  return {items,ignored};
 }
 const current=session.current?.o;
 ensure(current,'请先载入照片并完成预览。');
 if(req.op==='save'){
  const name=String(req.name||'').trim(),scope=req.scope;
  ensure(name&&name.length<=48&&!/[\x00-\x1f]/.test(name),'请输入 1 到 48 个字符的预设名称。');
  ensure(['global','local','both'].includes(scope),'请选择预设范围。');
  ensure(scope!=='local'||count(current)>0,'当前工程没有局部区域。');
  const positions=scope!=='global'&&!!req.positions&&count(current)>0;
  const data={};
  if(scope!=='local')data.global=without(current,[...slots,'filters']);
  if(current.filters)data.filters=current.filters.map(f=>({
   ...(scope==='local'?{step:f.step,selected:f.selected,legacy:f.legacy,name:f.name}:without(f,['masks'])),
   ...(scope==='global'?{}:{masks:(f.masks||[]).map(m=>maskRecipe(m,positions))})
  }));
  if(scope!=='global')for(const k of slots)
   data[k]=(current[k]||[]).map(m=>maskRecipe(m,positions));
  const id=uid(),target=filename(id),temp=target+'.part';
  const json=JSON.stringify({version:scope!=='local'&&ranked.usesSmall(current)?5:scope!=='local'&&(current.shoulderFit||current.opticalKnee||exclusive(current)||ranked.used(current))?3:data.filters?2:1,id,name,scope,date:new Date().toISOString(),positions,
   w:session.w,h:session.h,source,data});
  ensure(Buffer.byteLength(json)<=cap,'手选记录过多，请关闭「携带位置」后重试。');
  fs.mkdirSync(dir,{recursive:true});
  try{fs.writeFileSync(temp,json,{flag:'wx'});fs.renameSync(temp,target)}
  finally{if(fs.existsSync(temp))fs.unlinkSync(temp)}
  return {item:info(load(id))};
 }
 const item=load(req.id);
 ensure(item.revision===req.revision,'预设已变化，请重新打开列表。');
 if(req.op==='delete'){fs.unlinkSync(filename(item.id));return {deleted:true}}
 ensure(req.op==='apply','不支持的预设操作。');
 return applyPreset(item,current,info(item).same,req,normalize);
}
module.exports={library};
