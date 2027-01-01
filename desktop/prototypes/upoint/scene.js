// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const el=id=>document.getElementById(id);
const canvas=el('scene'),ctx=canvas.getContext('2d');
const hitCtx=document.createElement('canvas').getContext('2d');
const photo=el('photo'),tau=2*Math.PI;
const pointDefault={id:1,name:'控制点 1',kind:'point',x:2670,y:2110,rx:1240,ry:1240,
  a:0,op:100,lm:50,chr:50,df:50,on:true};
let state={masks:[{...pointDefault}],active:1,grade:4};
let view={k:1,x:0,y:0},drag=null,adding='',showUI=true,expanded=true,space=false,ready=false;
let serial=1,frame=0,patches=[];
const selected=()=>state.masks.find(m=>m.id===state.active);
const pixels=p=>({x:(p.x-view.x)/view.k,y:(p.y-view.y)/view.k});
const display=m=>({...m,x:m.x*view.k+view.x,y:m.y*view.k+view.y,rx:m.rx*view.k,ry:m.ry*view.k,gap:(m.gap||0)*view.k});
const previewBefore=()=>space||!!drag;
const ease=t=>t*t*(3-2*t);
function weightAt(s,m,ref){
  const p=local(s,m);
  let w;
  if(m.kind==='line') w=ease(clamp(1+p.y/m.gap,0,1));
  else {
    const r=ellipseRadius(p,m),inner=innerScale(m);
    if(r>=1)return 0;
    w=r<=inner?1:ease((1-r)/(1-inner));
  }
  if(!w)return 0;
  const dl=Math.abs(Math.log(Math.max(1,s.flux)/Math.max(1,ref.flux)));
  const dc=Math.hypot(s.color[0]-ref.color[0],s.color[1]-ref.color[1],s.color[2]-ref.color[2]);
  const lum=(100-m.lm)/(3+3*m.lm),chr=(100-m.chr)/(2+1.4*m.chr);
  return w*m.op/100*Math.exp(-.5*((dl*lum)**2+(dc*chr)**2));
}
function nearest(m){
  let best=stars[0];
  for(const star of stars)if(distance(m,star)<distance(m,best))best=star;
  return best;
}
// Paint complete halos in original pixel coordinates, caching only their finite footprints.
function makePatch(s,weight,opt){
  const extent=Math.ceil(StarSoft.HALO_CUT*opt.range*1.11*(s.rangeScale||1)*s.r)+2;
  const size=2*extent+1,x=Math.floor(s.x)-extent,y=Math.floor(s.y)-extent;
  const tile=StarSoft.paint([{...s,select:weight*(s.select??1)}],{x,y,w:size,h:size},opt);
  const c=document.createElement('canvas');c.width=c.height=size;
  const b=c.getContext('2d'),data=b.createImageData(size,size);
  for(let i=0,j=0;i<data.data.length;i+=4,j+=3){
    data.data[i]=tile.rgb[j]/257;data.data[i+1]=tile.rgb[j+1]/257;data.data[i+2]=tile.rgb[j+2]/257;
    data.data[i+3]=255;
  }
  b.putImageData(data,0,0);
  return {c,x,y};
}
function compose(){
  const masks=state.masks.filter(m=>m.on).map(m=>({m,ref:nearest(m)}));
  const grade=StarSoft.FILTER_GRADES[state.grade];
  const opt={model:'filter',amount:grade.amt/100,range:grade.size/100,coreSwell:grade.swell/100,coreBlend:.6,starSat:1.5,blendMode:'screen'};
  patches=[];
  for(const s of stars){
    let weight=0;
    for(const pair of masks)weight=Math.max(weight,weightAt(s,pair.m,pair.ref));
    if(weight>.002)patches.push(makePatch(s,weight,opt));
  }
  el('count').textContent='柔焦 '+patches.length+' / '+stars.length+' 颗';
  paintSoon();
}
function paintSoon(){
  if(!frame)frame=requestAnimationFrame(draw);
}
function strokePath(dashed=false) {
  ctx.setLineDash([]);ctx.strokeStyle='#101010e8';ctx.lineWidth=2.4;ctx.stroke();
  if(dashed)ctx.setLineDash([6,6]);
  ctx.strokeStyle='#ffffffef';ctx.lineWidth=dashed?1.55:1;ctx.stroke();ctx.setLineDash([]);
}
function dot(p,r,color) {
  ctx.beginPath();ctx.arc(p.x,p.y,r,0,tau);
  ctx.fillStyle=color;ctx.fill();ctx.lineWidth=1.35;ctx.strokeStyle='#121212';ctx.stroke();
}
function boundary(m){
  ctx.beginPath();
  if(m.kind==='point'){
    ctx.ellipse(m.x,m.y,m.rx,m.ry,m.a,0,tau);strokePath();
    const k=innerScale(m);
    if(k>0&&k<1){
      ctx.save();
      ctx.beginPath();ctx.ellipse(m.x,m.y,m.rx*k,m.ry*k,m.a,0,tau);
      ctx.setLineDash([5,5]);
      ctx.lineWidth=2.6;ctx.strokeStyle='#000000c0';ctx.stroke();
      ctx.lineWidth=1.25;ctx.strokeStyle='#fff';ctx.stroke();
      ctx.restore();
    }
  } else {
    const span=2*Math.hypot(canvas.clientWidth,canvas.clientHeight)+distance(m,{x:0,y:0})+m.gap;
    for(const p of [m,handles(m)[0]]){
      const a=along(p,m.a,-span),b=along(p,m.a,span);
      ctx.beginPath();ctx.moveTo(a.x,a.y);ctx.lineTo(b.x,b.y);strokePath(p===m);
    }
  }
  for(const p of handles(m))dot(p,6.6,'#f5f5f5');
}
const background=document.createElement('canvas');
let lastView=null;
function drawBackdrop(){
  if(view!==lastView||background.width!==canvas.width||background.height!==canvas.height){
    background.width=canvas.width;background.height=canvas.height;
    const back=background.getContext('2d'),d=window.devicePixelRatio;
    back.imageSmoothingQuality='high';
    back.drawImage(photo,view.x*d,view.y*d,W*view.k*d,H*view.k*d);
    lastView=view;
  }
  ctx.drawImage(background,0,0,canvas.clientWidth,canvas.clientHeight);
}
function draw(){
  frame=0;
  if(!ready)return;
  const d=window.devicePixelRatio;
  ctx.setTransform(d,0,0,d,0,0);
  ctx.clearRect(0,0,canvas.clientWidth,canvas.clientHeight);
  drawBackdrop();
  ctx.save();
  ctx.translate(view.x,view.y);ctx.scale(view.k,view.k);
  ctx.imageSmoothingQuality='high';
  if(!previewBefore()){
    ctx.beginPath();ctx.rect(0,0,W,H);ctx.clip();
    ctx.globalCompositeOperation='screen';
    for(const patch of patches)ctx.drawImage(patch.c,patch.x,patch.y);
  }
  ctx.restore();
  const visible=showUI&&!space&&drag?.action!=='pan';
  const active=selected();
  if(visible){
    if(active)boundary(display(active));
    for(const m of state.masks){
      const p=display(m);
      ctx.globalAlpha=m.on?1:.55;
      if(m===active)dot(p,10,'#fff');
      dot(p,7,m===active?'#111':'#eee');dot(p,3.5,m===active?'#fff':'#333');
      ctx.globalAlpha=1;
    }
  }
  el('zoom').textContent=Math.round(view.k*100)+'%';
  positionFly(visible&&expanded&&!!active&&!adding);
  const tip=el('hint');
  tip.hidden=!(adding||previewBefore());
  tip.textContent=adding?'单击画面放置'+(adding==='point'?'控制点':'控制线')+'　·　Esc 取消':'柔焦前　·　松开查看效果';
}
function resize(){
  const d=window.devicePixelRatio;
  canvas.width=Math.round(canvas.clientWidth*d);canvas.height=Math.round(canvas.clientHeight*d);
  if(ready)fitView(false);
}
function fitView(whole){
  const w=canvas.clientWidth,h=canvas.clientHeight;
  const k=whole?Math.min(w/W,h/H)*.97:Math.max(w/W,h/H);
  view={k,x:(w-k*W)/2,y:whole?(h-k*H)/2:clamp(h/2-k*2110,h-H*k,0)};
  paintSoon();
}
function zoomAt(p,f){
  if(drag||!ready)return;
  const q=pixels(p),k=clamp(view.k*f,Math.min(canvas.clientWidth/W,canvas.clientHeight/H)*.6,4);
  view={k,x:p.x-k*q.x,y:p.y-k*q.y};paintSoon();
}
