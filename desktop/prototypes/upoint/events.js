// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const helpDefault='滚轮缩放 · 拖动画面平移 · 按住空格对比';
const tips={uniform:'等比缩放 · 保持当前长宽比',east:'水平拉伸',west:'水平拉伸',north:'垂直拉伸',south:'垂直拉伸',gap:'调整渐变宽度',angle:'旋转并调整渐变宽度',move:'移动蒙版',rotate:'旋转蒙版'};
function position(e){
  const rect=canvas.getBoundingClientRect();
  return {x:e.clientX-rect.left,y:e.clientY-rect.top};
}
function pick(p,alt){
  if(adding)return {action:'add'};
  if(!showUI||space)return {action:'pan'};
  const m=selected();
  if(m){
    const action=hitMask(p,display(m),alt);
    if(action&&action!=='move')return {action,m};
    if(distance(p,display(m))<=10)return {action:'move',m};
  }
  for(const v of state.masks.slice().reverse())if(distance(p,display(v))<=10)return {action:'move',m:v};
  if(m&&hitMask(p,display(m),alt)==='move')return {action:'move',m};
  return {action:'pan'};
}
function hover(p,alt){
  const {action,m}=pick(p,alt);
  canvas.style.cursor=cursorFor(action,p,m&&display(m));
  el('help').textContent=action==='diffusion'?'调整扩散 · 向内拖动加宽过渡':tips[action]??helpDefault;
}
function pointerDown(e){
  if(!ready||drag||e.button!==0)return;
  const p=position(e),{action,m}=pick(p,e.altKey),at=pixels(p);
  if(action==='add'){
    if(at.x>=0&&at.x<=W&&at.y>=0&&at.y<=H)addMask(at);
    return;
  }
  if(m&&m!==selected())activate(m.id);
  e.preventDefault();
  canvas.setPointerCapture(e.pointerId);
  drag={id:e.pointerId,action,m,view,at,p,target:canvas,old:snapshot()};
  canvas.style.cursor=action==='pan'?'grabbing':cursorFor(action,p,m&&display(m));
  paintSoon();
}
function pointerMove(e){
  const p=position(e);
  if(!drag){hover(p,e.altKey);return;}
  if(drag.id!==e.pointerId||drag.target!==canvas)return;
  if(drag.action==='pan'){
    view={...drag.view,x:drag.view.x+p.x-drag.p.x,y:drag.view.y+p.y-drag.p.y};
  }else{
    const next=changeShape(drag.m,drag.action,drag.at,pixels(p));
    changeSelected(next);
    syncSliders();
    const r=el('readout');
    r.hidden=false;r.textContent=drag.action==='diffusion'?'扩散 '+next.df+'%':dimension(next);
    r.style.left=clamp(p.x+18,10,canvas.clientWidth-142)+'px';
    r.style.top=clamp(p.y+18,10,canvas.clientHeight-40)+'px';
  }
  paintSoon();
}
function endDrag(e,cancel){
  if(!drag||e&&e.pointerId!==drag.id)return;
  const g=drag;
  drag=null;
  if(g.target.hasPointerCapture(g.id))g.target.releasePointerCapture(g.id);
  el('readout').hidden=true;
  if(cancel){
    if(g.view)view=g.view;
    state=JSON.parse(g.old);
    refresh();
  }else if(g.action!=='pan'&&saveChange(g.old)){
    updateButtonState();compose();
  }
  if(e&&g.target===canvas)hover(position(e),e.altKey);
  else canvas.style.cursor='grab';
  paintSoon();
}
function finish(e){
  if(drag?.target===canvas&&drag.id===e.pointerId&&distance(position(e),drag.p)>.1)pointerMove(e);
  endDrag(e,false);
}
function lost(e){endDrag(e,true);}
function cancel(){
  adding='';space=false;endDrag(null,true);updateButtonState();paintSoon();
}
function toggleUI(){
  if(drag)return;
  adding='';showUI=!showUI;updateButtonState();paintSoon();
}
function keyDown(e){
  if(e.key==='Escape'){cancel();return;}
  if(drag)return;
  if(e.code==='Space'){e.preventDefault();space=true;paintSoon();return;}
  if(e.key==='Delete')removeActive();
  if(e.key.toLowerCase()==='h')toggleUI();
  if((e.ctrlKey||e.metaKey)&&e.code==='KeyZ'){
    e.preventDefault();el(e.shiftKey?'redo':'undo').click();
  }
}
function toggleTool(kind){
  if(drag)return;
  adding=adding===kind?'':kind;showUI=true;
  canvas.style.cursor=adding?'crosshair':'grab';
  updateButtonState();paintSoon();
}
function init(){
  if(!photo.naturalWidth){el('hint').textContent='底图未载入';return;}
  ready=true;resize();refresh();compose();
}
for(const type of ['point','line'])el(type).onclick=()=>toggleTool(type);
el('list').onclick=listClick;
el('undo').onclick=()=>restore(undoStack,redoStack);
el('redo').onclick=()=>restore(redoStack,undoStack);
el('duplicate').onclick=duplicate;
el('remove').onclick=removeActive;
el('overlay').onclick=toggleUI;
el('float').onclick=()=>{expanded=!expanded;showUI=true;updateButtonState();paintSoon();};
el('fit').onclick=()=>fitView(true);
el('reset').onclick=()=>{
  cancel();
  const old=snapshot();
  state={masks:[{...pointDefault}],active:1,grade:4};
  showUI=true;expanded=true;fitView(false);commit(old);
};
for(const [i,button] of Array.from(el('grades').children).entries()){
  button.onclick=()=>{const old=snapshot();state.grade=i+1;commit(old);};
}
for(const name of ['plus','minus']){
  el(name).onclick=()=>zoomAt({x:canvas.clientWidth/2,y:canvas.clientHeight/2},name==='plus'?1.4:1/1.4);
}
canvas.onwheel=e=>{e.preventDefault();zoomAt(position(e),e.deltaY<0?1.2:1/1.2);};
// In a narrow viewport the panel can still cross the outline. Give its edge
// and handles precedence at the intersection, even over a range input.
function flyHit(e){
  if(drag||!selected()||selected().kind!=='point')return;
  const p=position(e),m=display(selected()),action=hitMask(p,m,e.altKey);
  if(action==='diffusion'){e.target.style.cursor='pointer';return;}
  if(e.type==='pointermove'){
    e.target.style.cursor=action?cursorFor(action,p,m):'pointer';
    el('help').textContent=tips[action]??helpDefault;
  }else if(action){
    e.stopPropagation();pointerDown(e);
  }
}
el('fly').addEventListener('pointerdown',flyHit,true);
el('fly').addEventListener('pointermove',flyHit,true);
canvas.onpointerdown=pointerDown;canvas.onpointermove=pointerMove;
canvas.onpointerup=finish;canvas.onpointercancel=canvas.onlostpointercapture=lost;
canvas.onpointerleave=()=>{if(!drag)el('help').textContent=helpDefault;};
window.onblur=cancel; window.onkeydown=keyDown;
window.onkeyup=e=>{if(e.code==='Space'){space=false;paintSoon();}};
window.onresize=()=>{cancel();resize();};
if(photo.complete)init();else photo.onload=photo.onerror=init;
