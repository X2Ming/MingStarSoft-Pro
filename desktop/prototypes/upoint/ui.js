// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const labels={size:['整体大小','大小'],op:['不透明度','Op'],lm:['亮度','Lm'],chr:['色度','Chr'],df:['扩散','Df']};
const undoStack=[],redoStack=[];
const svg=n=>'<svg><use href="#i-'+n+'"/></svg>';
const pointKeys=['size','op','lm','chr','df'],lineKeys=['op','lm','chr'];
const keysFor=m=>m.kind==='point'?pointKeys:lineKeys;
const valueFor=(m,key)=>key==='size'?Math.sqrt(m.rx*m.ry)*200/W:m[key];
const defaultGuide='拖圆心移动，拉四个手柄调整宽高。<br>拖外圈等比缩放，按住 Alt 拖外圈旋转。<br><strong>拖虚线内圈调扩散，向内拖过渡更宽。</strong>';
const lineGuide='拖虚线平移，拖实线调整渐变宽度。<br>拖实线上的圆点可旋转渐变方向。';
function updateButtonState(){
  el('undo').disabled=!undoStack.length;
  el('redo').disabled=!redoStack.length;
  el('overlay').setAttribute('aria-pressed',showUI);
  el('float').setAttribute('aria-pressed',expanded);
  for(const kind of ['point','line']) el(kind).setAttribute('aria-pressed',adding===kind);
  for(const [i,b] of Array.from(el('grades').children).entries())b.setAttribute('aria-pressed',state.grade===i+1);
}
function snapshot(){return JSON.stringify(state);}
function saveChange(old){
  if(old===snapshot())return false;
  undoStack.push(old);
  if(undoStack.length>80)undoStack.shift();
  redoStack.length=0;
  return true;
}
function commit(old){
  const changed=saveChange(old);
  refresh();
  if(changed)compose();
}
function restore(from,to){
  if(!from.length||drag)return;
  adding='';to.push(snapshot());state=JSON.parse(from.pop());refresh();compose();
}
function changeSelected(m){
  state.masks[state.masks.findIndex(v=>v.id===m.id)]=m;
}
function activate(id){
  adding='';showUI=true;state.active=id;refresh();
}
function addMask(p){
  const kind=adding;
  const count=state.masks.filter(m=>m.kind===kind).length;
  const title=kind==='point'?'控制点 ':'控制线 ';
  let n=count+1;
  while(state.masks.some(m=>m.name===title+n))n++;
  const size=clamp(Math.min(canvas.clientHeight,canvas.clientWidth)*.23/view.k,MIN,W*.35);
  const m={...pointDefault,id:++serial,name:title+n,kind,...p,rx:size,ry:size,gap:size,a:kind==='line'?-5*rad:0};
  if(kind==='line'&&p.y*view.k+view.y<size*view.k)m.a+=Math.PI;
  const old=snapshot();
  state.masks.push(m);state.active=m.id;adding='';showUI=true;expanded=true;
  commit(old);
}
function removeActive(){
  if(drag||!selected())return;
  const old=snapshot(),idx=state.masks.indexOf(selected());
  state.masks.splice(idx,1);
  state.active=state.masks[Math.min(idx,state.masks.length-1)]?.id??null;
  commit(old);
}
function duplicate(){
  const m=selected();
  if(drag||!m)return;
  const old=snapshot(),delta=35/view.k;
  const next={...m,id:++serial,name:(m.kind==='point'?'控制点 ':'控制线 ')+serial,
    x:m.x+delta>W?Math.max(0,m.x-delta):m.x+delta,y:m.y+delta>H?Math.max(0,m.y-delta):m.y+delta};
  state.masks.push(next);state.active=next.id;showUI=true;commit(old);
}
function refresh(){
  updateButtonState();
  const m=selected();
  el('number').textContent=state.masks.length+' 个蒙版';
  el('params').hidden=!m;
  el('duplicate').disabled=el('remove').disabled=el('float').disabled=!m;
  el('list').innerHTML=state.masks.map(v=>'<div class="item '+(v===m?'active':'')+'"><button data-id="'+v.id+'">'+svg(v.kind)+v.name+'</button><input type="checkbox" aria-label="启用'+v.name+'" data-id="'+v.id+'" '+(v.on?'checked':'')+'></div>').join('')||'<p>点击上方按钮添加蒙版</p>';
  el('list').querySelector('.active')?.scrollIntoView({block:'nearest'});
  el('guide').innerHTML=!m?'选择工具后，在画面上单击放置。':m.kind==='line'?lineGuide:defaultGuide;
  el('fly').replaceChildren(); el('sliders').replaceChildren();
  if(m){
    el('paramHead').innerHTML=svg(m.kind)+m.name+'<small id="dimensions"></small>';
    for(const key of keysFor(m)){
      for(const mini of [false,true])appendSlider(key,mini);
    }
    syncSliders();
  }
  paintSoon();
}
function appendSlider(key,mini){
  const row=document.createElement('label'),input=document.createElement('input');
  row.className=mini?'mini '+key:'slider';
  input.type='range';input.dataset.key=key;
  input.min=key==='size'?'0.1':'0';input.max=key==='size'?'150':'100';
  input.step=key==='size'?'0.1':'1';input.setAttribute('aria-label',(mini?'画布':'蒙版')+labels[key][0]);
  const label=document.createElement('span');label.textContent=labels[key][mini?1:0];
  if(mini){
    input.onpointerenter=()=>{label.textContent=labels[key][0];};
    input.onpointerleave=()=>{label.textContent=labels[key][1];};
    row.append(input);
    if(key!=='size')row.append(label);
  }else row.append(label,input,document.createElement('output'));
  input.onpointerdown=sliderDown;
  input.oninput=slide;
  input.onpointerup=finish;
  input.onpointercancel=lost;
  input.onlostpointercapture=lost;
  el(mini?'fly':'sliders').append(row);
}
function syncSliders(){
  const m=selected();if(!m)return;
  el('dimensions').textContent=dimension(m);
  for(const input of document.querySelectorAll('input[data-key]')){
    const key=input.dataset.key,v=valueFor(m,key);
    if(key==='size'){
      const span=MAX/Math.max(m.rx,m.ry)*v;
      input.max=Math.min(200,span).toFixed(1);
      if(v>+input.max)input.max=v.toFixed(1);
      input.min=(v*MIN/Math.min(m.rx,m.ry)).toFixed(1);
    }
    input.value=v;
    input.style.setProperty('--value',100*(v-input.min)/(input.max-input.min)+'%');
    const out=input.parentElement.querySelector('output');
    if(out)out.textContent=Math.round(v)+'%';
  }
}
function dimension(m){
  if(m.kind==='line')return Math.round(m.gap)+' px';
  return Math.round(2*m.rx)+' × '+Math.round(2*m.ry)+' px';
}
function flyLocation(p,w,h,length){
  const line=p.kind==='line',left=p.x>w-210&&p.x>w/2,delta=line?25:0;
  const below=p.y+delta+length+18<h;
  const x=clamp(p.x+(left?-1:1)*40,left?160:86,w-(left?86:160));
  const y=clamp(p.y+(below?delta:-delta)-(below?0:length),14,h-length-14);
  if(line)return {x,y,left,below};
  // An ellipse is convex. If every corner clears the edge, the whole panel fits.
  let inside=true;
  for(const px of [x+(left?6:-6),x+(left?-161:161)]){
    for(const py of [y-14,y+length+14]){
      const q=local({x:px,y:py},p);
      if(Math.hypot(q.x/p.rx,q.y/p.ry)>.98)inside=false;
    }
  }
  if(inside)return {x,y,left,below};
  const halfW=Math.hypot(p.rx*Math.cos(p.a),p.ry*Math.sin(p.a));
  const halfH=Math.hypot(p.rx*Math.sin(p.a),p.ry*Math.cos(p.a));
  const edge=halfW+57;
  if(p.x+edge+157<=w)return {x:p.x+edge,y,left:false,below};
  if(p.x-edge-157>=0)return {x:p.x-edge,y,left:true,below};
  if(p.y+halfH+length+47<h)return {x,y:p.y+halfH+30,left,below:true};
  if(p.y-halfH-length-47>0)return {x,y:p.y-halfH-30-length,left,below:false};
  return {x,y,left,below};
}
function positionFly(visible){
  const fly=el('fly');
  fly.hidden=!visible;
  if(!visible||drag?.action==='slide')return;
  const p=display(selected()),w=canvas.clientWidth,h=canvas.clientHeight;
  if(p.x<0||p.x>w||p.y<0||p.y>h){fly.hidden=true;return;}
  const length=(fly.children.length-1)*25;
  const {x,y,left,below}=flyLocation(p,w,h,length);
  fly.classList.toggle('left',left);
  Object.assign(fly.style,{left:(x-(left?156:0))+'px',top:y+'px',height:length+'px'});
  for(const [i,row] of Array.from(fly.children).entries())row.style.top=((below?i*25:length-i*25)-11)+'px';
  if(p.kind==='point' && Math.abs(x-p.x)<65 && Math.abs((below?y:y+length)-p.y)<12){
    ctx.beginPath();ctx.moveTo(p.x+(left?-9:9),p.y);ctx.lineTo(x,below?y:y+length);strokePath();
  }
}
function slide(e){
  const m=selected(),key=e.target.dataset.key,value=e.target.valueAsNumber;
  if(!m||drag&&drag.target!==e.target)return;
  const old=drag?.old??snapshot();
  changeSelected(key==='size'?scaleAxes(m,value/valueFor(m,'size')):{...m,[key]:value});
  syncSliders();
  if(!drag){saveChange(old);updateButtonState();compose();}
  else paintSoon();
}
function sliderDown(e){
  if(drag||e.button!==0)return;
  drag={action:'slide',old:snapshot(),target:e.target,id:e.pointerId};
  e.target.setPointerCapture(e.pointerId);paintSoon();
}
function listClick(e){
  const target=e.target.closest('[data-id]');
  if(!target||drag)return;
  const id=+target.dataset.id;
  if(target.type==='checkbox'){
    const old=snapshot();state.masks.find(v=>v.id===id).on=target.checked;
    commit(old);
  } else activate(id);
}
