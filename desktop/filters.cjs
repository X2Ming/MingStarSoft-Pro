// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const zones=require('./zone-masks.cjs');
const {keys:photoKeys}=require('./photo.cjs');
const rank=require('./ranked-stars.cjs');
const slots=[null,'zoneMasks','boostMasks','localMasks'];
// A layer owns only its own controls. The editor projects the selected row into
// the existing slider bank; the worker always renders in list order.
const keys=[[],
 'inner outer inCurveMode outCurveMode curveGraded curveMagMain curveMagBright curveMagMiddle curveMagFine curveMagDust sblend sky skyBase profile balance black white gamma smooth grad graded magMain magBright magMiddle magFine magDust inY1 inY2 inY3 inY4 outY1 outY2 outY3 outY4'.split(' '),
 'opacity coreStyle layers bmode blackMask limit grade radius strength core keep cut'.split(' ').concat(rank.keys('boost')),
 'model amount size swell coreStrength coreBlend midResponse sat follow transition threshold far tint lock adaptive repair smode comp rescue colorBlend warmth hue'.split(' ').concat(rank.keys('soft'))];
const titles=['','缩星','强化','柔焦'];
const check=(ok,msg)=>{if(!ok)throw Error(msg)};
// v1–4 snapshots with an ACR curve applied it after the strength table.
// Only untagged rows inherit that legacy behavior. A new straight curve
// (mode 1, no points) must remain an explicit identity, even after reload.
function readCurves(row,source,cleanCurve){
 for(const prefix of ['in','out']){
  const key=prefix+'Curve',mode=key+'Mode',pts=cleanCurve(source[key]);
  if(pts)row[key]=pts;
  if(source.detail?.[mode]==null)row.detail[mode]=pts?2:0;
 }
}
function exclusive(o){
 if(!o||o.photo)return false;
 return [o,...(o.filters||[]).filter(f=>f.step===1)].some(row=>
  ['in','out'].some(prefix=>{
   const mode=row.detail?.[prefix+'CurveMode'];
   return mode===1||mode===0&&row[prefix+'Curve'];
  }));
}
// HD+ copied every private supplement field when using "+ 添加滤镜".
// Only repair the legacy auto-named normal row after a real fine-star
// layer. A copy, a renamed row or a new Photo recipe keeps its identity.
function repairNormalLayer(f,detail,previous){
 if(f.detail?.softStart!=null&&detail.softGentle&&detail.softRest===2&&
    /^光学柔焦 [0-9]+$/.test(f.name)&&previous.some(p=>p.step===3&&p.detail.softGentle)){
  detail.softGentle=detail.softSmall=detail.softRest=0;
  detail.softFine=0;
 }
 if(!detail.softGentle)detail.softRest=0;
}
function clean(input,o,controls,cleanCurve,cleanMasks){
 if(input==null)return;
 check(Array.isArray(input),'滤镜列表格式不正确。');
 if(!input.length)return;
 const ids=new Set(),rows=[];
 for(const f of input){
  check(f&&[1,2,3].includes(f.step)&&typeof f.id==='string'&&f.id.trim()&&f.id.length<=64&&!ids.has(f.id),'滤镜编号无效或重复。');
  ids.add(f.id);
  const {step,id,on=true,opacity=100,selected=false,legacy=false}=f;
  const name=(typeof f.name==='string'&&f.name.trim()||titles[step]).slice(0,48);
  check([on,selected,legacy].every(v=>typeof v==='boolean')&&Number.isInteger(opacity)&&opacity>=0&&opacity<=100,'滤镜开关或不透明度无效。');
  const detail={};
  if(o.photo)check(step===1&&!legacy,'普通照片仅支持空间子蒙版。');
  for(const k of o.photo?photoKeys:keys[step]){
   const [lo,hi,def]=controls[k];
   const independent=k.startsWith('curve')||(rank.controls[k]&&f.detail);
   const v=f.detail?.[k]??(independent?def:o.detail[k]);
   check(Number.isInteger(v)&&v>=lo&&v<=hi,'滤镜参数不正确 '+k);
   detail[k]=v;
  }
  if(step===3)repairNormalLayer(f,detail,rows);
  const row={step,id,name,on,opacity,selected,detail};
  if(legacy)row.legacy=true;
  if(step===1&&!o.photo)readCurves(row,f,cleanCurve);
  const masks=step===1?zones.cleanZoneMasks(f.masks):cleanMasks(f.masks,detail,!legacy);
  if(masks)row.masks=masks;
  rows.push(row);
 }
 for(let step=1;step<=3;step++){
  const layers=rows.filter(f=>f.step===step);
  if(!layers.length)continue;
  check(layers.filter(f=>f.selected).length<=1,'同一步骤只能选中一个滤镜。');
  const current=layers.find(f=>f.selected)||layers[0];
  current.selected=true;
  Object.assign(o.detail,current.detail);
  // Never store a second copy of the selected mask list or a stale curve.
  delete o[slots[step]];
  if(step===1){delete o.inCurve;delete o.outCurve}
 }
 o.filters=rows;
}
function stage(o,step){
 if(!o.manual)return [];
 return o.filters?.filter(f=>f.step===step)||[];
}
function active(o,step){return stage(o,step).find(f=>f.selected)}
function masks(o,step){return active(o,step)?.masks||o[slots[step]]||[]}
function liveKey(o,step){
 return JSON.stringify({...o,[slots[step]]:null,filters:o.filters?.map(f=>f.step===step&&f.selected?{...f,masks:null}:f)});
}
function historyKey(o){
 if(!o.filters)return JSON.stringify(o);
 // Moving focus between rows is not an edit. Keep the selected row in actual
 // snapshots so opening an undo entry still opens the right controls.
 const detail={...o.detail};
 for(const f of o.filters)if(f.selected)for(const k of o.photo?photoKeys:keys[f.step])delete detail[k];
 return JSON.stringify({...o,detail,filters:o.filters.map(f=>({...f,selected:false}))});
}
module.exports={keys,slots,readCurves,exclusive,clean,stage,active,masks,liveKey,historyKey};
