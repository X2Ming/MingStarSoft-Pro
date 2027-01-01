// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const clamp=(v,lo,hi)=>Math.max(lo,Math.min(hi,v));
const distance=(p,a)=>Math.hypot(p.x-a.x,p.y-a.y);
const angle=(p,a)=>Math.atan2(p.y-a.y,p.x-a.x);
const rad=Math.PI/180;
const W=5504,H=8256,MIN=24,MAX=10000;
// The inner ellipse marks the end of full spatial influence.
const innerScale=m=>1-clamp(m.df,0,100)/100;
const ellipseRadius=(p,m)=>Math.hypot(p.x/m.rx,p.y/m.ry);
function meetsEllipse(q,m,k,width){
  if(k<=0||Math.abs(q.x)>m.rx*k+width/2||Math.abs(q.y)>m.ry*k+width/2)return false;
  hitCtx.lineWidth=width;
  hitCtx.beginPath();hitCtx.ellipse(0,0,m.rx*k,m.ry*k,0,0,Math.PI*2);
  return hitCtx.isPointInStroke(q.x,q.y);
}
function along(m,theta,d){
  return {x:m.x+Math.cos(theta)*d,y:m.y+Math.sin(theta)*d};
}
function local(p,m){
  const c=Math.cos(m.a),s=Math.sin(m.a),x=p.x-m.x,y=p.y-m.y;
  return {x:x*c+y*s,y:y*c-x*s};
}
function handles(m){
  if(m.kind==='line')return [along(m,m.a-Math.PI/2,m.gap)];
  return [along(m,m.a,m.rx),along(m,m.a+Math.PI/2,m.ry),
          along(m,m.a+Math.PI,m.rx),along(m,m.a-Math.PI/2,m.ry)];
}
function scaleAxes(m,factor) {
  const k=clamp(factor,MIN/Math.min(m.rx,m.ry),MAX/Math.max(m.rx,m.ry));
  return {...m,rx:m.rx*k,ry:m.ry*k};
}
function hitMask(p,m,alt=false) {
  if(distance(m,p)<=10)return 'move';
  const q=local(p,m);
  if(m.kind==='line'){
    if(distance(handles(m)[0],p)<11)return 'angle';
    if(Math.abs(q.y+m.gap)<=6)return 'gap';
    if(Math.abs(q.y)<=6)return 'move';
    return '';
  }
  const h=handles(m);
  const tolerance=Math.min(10,.34*Math.min(m.rx,m.ry));
  for(let k=0;k<4;k++)if(distance(p,h[k])<=tolerance)return ['east','south','west','north'][k];
  // Stroke picking uses screen pixels, even for a very eccentric ellipse.
  if(meetsEllipse(q,m,1,14))return alt?'rotate':'uniform';
  if(m.df>0&&meetsEllipse(q,m,innerScale(m),12))return 'diffusion';
  return '';
}
function changeShape(m,action,start,p) {
  if(action==='move')return {...m,x:clamp(m.x+p.x-start.x,0,W),y:clamp(m.y+p.y-start.y,0,H)};
  if(action==='rotate')return {...m,a:m.a+angle(p,m)-angle(start,m)};
  const q=local(p,m),z=local(start,m);
  if(action==='diffusion'){
    const delta=ellipseRadius(q,m)-ellipseRadius(z,m);
    return {...m,df:clamp(Math.round(m.df-100*delta),0,100)};
  }
  if(action==='angle'){
    const endpoint=handles(m)[0];
    const t={x:endpoint.x+p.x-start.x,y:endpoint.y+p.y-start.y};
    return {...m,gap:clamp(distance(m,t),MIN,MAX),a:angle(t,m)+Math.PI/2};
  }
  if(action==='gap')return {...m,gap:clamp(m.gap-q.y+z.y,MIN,MAX)};
  if(action==='east'||action==='west')return {...m,rx:clamp(m.rx+(q.x-z.x)*(action==='east'?1:-1),MIN,MAX)};
  if(action==='north'||action==='south')return {...m,ry:clamp(m.ry+(q.y-z.y)*(action==='south'?1:-1),MIN,MAX)};
  if(action==='uniform'){
    const initial=Math.hypot(z.x/m.rx,z.y/m.ry);
    return scaleAxes(m,Math.hypot(q.x/m.rx,q.y/m.ry)/Math.max(initial,1e-8));
  }
  return m;
}
const arrows=new Map();
function resizeCursor(theta){
  const degrees=(Math.round(theta/rad/5)*5+360)%180;
  if(!arrows.has(degrees)){
    const path='M4 16H28 M10 10L4 16L10 22 M22 10L28 16L22 22';
    const svg='<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32"><g transform="rotate('+degrees+' 16 16)" fill="none" stroke-linecap="round" stroke-linejoin="round"><path d="'+path+'" stroke="black" stroke-width="4.5"/><path d="'+path+'" stroke="white" stroke-width="2.3"/></g></svg>';
    arrows.set(degrees,'url("data:image/svg+xml,'+encodeURIComponent(svg)+'") 16 16, nwse-resize');
  }
  return arrows.get(degrees);
}
function cursorFor(action,p,m){
  switch(action){
    case 'diffusion':case 'uniform':return resizeCursor(angle(p,m));
    case 'east':case 'west':return resizeCursor(m.a);
    case 'north':case 'south':case 'gap':return resizeCursor(m.a+Math.PI/2);
    case 'angle':case 'move':return 'move';
    case 'rotate':case 'add':return 'crosshair';
    default:return 'grab';
  }
}
