// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const byId=id=>document.getElementById(id);
const canvas=document.querySelector('canvas');
const ctx=canvas.getContext('2d');
const before=document.createElement('canvas');
const after=document.createElement('canvas');
const defaults=Object.freeze({cx:.5,cy:.5,radius:.265,feather:.45});
let view, frame, stars, gesture=null, point=defaults, seed;
const filter={model:'filter',amount:4.8,range:1.58,coreSwell:1.6,starSat:1.5,coreBlend:.6};

function rand() {
  seed=(Math.imul(1664525,seed)+1013904223)>>>0;
  return seed/4294967296;
}

function makeField() {
  const {w,h}=frame;
  seed=883;
  before.width=after.width=w;
  before.height=after.height=h;
  const b=before.getContext('2d');
  const sky=b.createLinearGradient(0,h,w,0);
  sky.addColorStop(0,'#091121');
  sky.addColorStop(.52,'#222438');
  sky.addColorStop(1,'#080e1a');
  b.fillStyle=sky; b.fillRect(0,0,w,h);
  for (let i=0;i<5600;i++) {
    b.fillStyle='rgba(202,220,255,'+(.08+.65*rand())+')';
    const r=.2+rand()**4*1.45;
    b.fillRect(rand()*w,rand()*h,r,r);
  }
  stars=[];
  for (let i=0;i<114;i++) {
    const x=rand()*w,y=rand()*h,r=1.2+rand()**3*4.2;
    const color=rand()<.3?[1,.67,.43]:[.47,.72,1];
    stars.push({x:x-.5,y:y-.5,r,p:.97,flux:80+20*r*r,color});
    b.fillStyle=color[0]===1?'#ffe3be':'#d5e4ff';
    b.beginPath(); b.arc(x,y,r*.65,0,Math.PI*2); b.fill();
  }
}

function renderEffect() {
  const {w,h}=frame;
  const chosen=localStars(stars,circleInPixels(point,frame));
  const layer=StarSoft.paint(chosen,{x:0,y:0,w,h},filter);
  const data=before.getContext('2d').getImageData(0,0,w,h);
  const pixels=data.data;
  for (let i=0,j=0;i<pixels.length;i+=4,j+=3) {
    for(let k=0;k<3;k++) pixels[i+k]+=(255-pixels[i+k])*layer.rgb[j+k]/65535;
  }
  after.getContext('2d').putImageData(data,0,0);
  byId('stats').textContent='柔焦 '+chosen.length+' / '+stars.length+' 颗候选星';
}

function ring(c,r,dashed) {
  ctx.beginPath();
  ctx.arc(c.x,c.y,r,0,Math.PI*2);
  ctx.setLineDash(dashed?[3,5]:[]);
  ctx.strokeStyle=dashed?'#ffe3a588':'#ffcf79';
  ctx.lineWidth=dashed?1:1.5; ctx.stroke();
}

function draw() {
  const scale=window.devicePixelRatio;
  ctx.setTransform(scale,0,0,scale,0,0);
  ctx.clearRect(0,0,canvas.clientWidth,canvas.clientHeight);
  const comparing=gesture!==null;
  const k=view.zoom/view.divisor;
  ctx.drawImage(comparing?before:after,view.panX,view.panY,frame.w*k,frame.h*k);
  const circle=circleInPixels(point,frame);
  const c=project(circle,view);
  if (gesture?.owner!=='pan') {
    if(circle.inner>0 && circle.inner<circle.r) ring(c,circle.inner*k,true);
    ring(c,c.r,false);
    ctx.fillStyle='#ffcf79';
    for (const x of [c.x,c.x+c.r]) {
      ctx.beginPath();ctx.arc(x,c.y,5,0,Math.PI*2);ctx.fill();
      ctx.strokeStyle='#11151f';ctx.stroke();
    }
  }
  byId('status').textContent=comparing?'柔焦前 · 松开查看效果':'柔焦后';
  byId('pixels').value=Math.round(circle.r)+' px';
  byId('percent').value=Math.round(point.feather*100)+'%';
  byId('radius').value=point.radius*100;
  byId('feather').value=point.feather*100;
  byId('size').textContent=frame.w+' × '+frame.h+'　'+Math.round(k*100)+'%';
}

function fit() {
  cancelDrag();
  const w=canvas.clientWidth,h=canvas.clientHeight;
  canvas.width=Math.round(w*devicePixelRatio);
  canvas.height=Math.round(h*devicePixelRatio);
  const zoom=Math.min(w/frame.w,h/frame.h)*.95;
  view={divisor:1,zoom,panX:(w-frame.w*zoom)/2,panY:(h-frame.h*zoom)/2};
  draw();
}

function switchFrame(portrait) {
  cancelDrag();
  frame=portrait?{w:800,h:1200}:{w:1200,h:800};
  byId('wide').setAttribute('aria-pressed',String(!portrait));
  byId('tall').setAttribute('aria-pressed',String(portrait));
  makeField();renderEffect();fit();
}

function ownerFor(pos) {
  return ownerAt(pos,project(circleInPixels(point,frame),view));
}

function beginDrag(e) {
  if (gesture || e.button!==0) return;
  const down={x:e.offsetX,y:e.offsetY};
  const owner=e.target===canvas?ownerFor(down):e.target.id;
  gesture={owner,point,view,down,target:e.target,id:e.pointerId};
  e.target.setPointerCapture(e.pointerId);
  draw();
}

function moveDrag(e) {
  const pos={x:e.offsetX,y:e.offsetY};
  if (!gesture) {
    canvas.style.cursor=({radius:'ew-resize',move:'move',pan:'grab'})[ownerFor(pos)];
    return;
  }
  const g=gesture;
  if(g.id!==e.pointerId || g.target!==canvas) return;
  if(g.owner==='pan') {
    view={...g.view,panX:g.view.panX+pos.x-g.down.x,panY:g.view.panY+pos.y-g.down.y};
  } else {
    point=dragPoint(g.point,frame,g.owner,unproject(g.down,g.view),unproject(pos,g.view));
  }
  draw();
}

function endDrag(cancel,e) {
  const g=gesture;
  if(!g || (e && e.pointerId!==g.id)) return;
  gesture=null;
  if(g.target.hasPointerCapture(g.id)) g.target.releasePointerCapture(g.id);
  if(cancel) {point=g.point; view=g.view;}
  else if(point!==g.point) renderEffect();
  draw();
}
function cancelDrag() {endDrag(true);}

function changeSlider(e) {
  if(gesture && gesture.target!==e.target) {draw();return;}
  point={...point,[e.target.id]:e.target.valueAsNumber/100};
  if(!gesture) renderEffect();
  draw();
}

function zoom(e) {
  e.preventDefault();
  if(gesture) return;
  const anchor=unproject({x:e.offsetX,y:e.offsetY},view);
  const z=clamp(view.zoom*(e.deltaY>0?.8:1.25),.07,8);
  view={...view,zoom:z,panX:e.offsetX-anchor.x*z,panY:e.offsetY-anchor.y*z};
  draw();
}

for(const target of [canvas,byId('radius'),byId('feather')]) {
  target.onpointerdown=beginDrag;
  target.onpointerup=e=>endDrag(false,e);
  target.onpointercancel=target.onlostpointercapture=e=>endDrag(true,e);
}
byId('radius').oninput=byId('feather').oninput=changeSlider;
canvas.onpointermove=moveDrag; canvas.onwheel=zoom;
window.onblur=cancelDrag;
window.onkeydown=e=>{if(e.key==='Escape') cancelDrag();};
byId('fit').onclick=fit;
byId('reset').onclick=()=>{cancelDrag();point=defaults;renderEffect();fit();};
byId('wide').onclick=()=>switchFrame(false);
byId('tall').onclick=()=>switchFrame(true);
switchFrame(false);
new ResizeObserver(fit).observe(canvas.parentElement);
