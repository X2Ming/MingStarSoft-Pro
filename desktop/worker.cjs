// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const fs=require('node:fs'),path=require('node:path'),v8=require('node:v8'),crypto=require('node:crypto');
const modulePath=require.resolve(fs.existsSync(path.join(__dirname,'engine.js'))?'./engine.js':'../plugin/engine.js');
const E=require(modulePath);
const {Worker,isMainThread,parentPort,workerData}=require('node:worker_threads');
const os=require('node:os');
const catalog=require('./catalog.cjs'),psPlan=require('./ps-plan.cjs');
const zones=require('./zone-masks.cjs'),filters=require('./filters.cjs'),photo=require('./photo.cjs');
const selection=require('./selection.cjs'),mix=require('./optical-mix.cjs'),frames=require('./frame-cache.cjs');
function schema(o){
 if(ranked.usesSmall(o))return 7;
 if(o.shoulderFit||o.opticalKnee||filters.exclusive(o)||ranked.used(o))return 5;
 if(o.filters?.length||o.coreBridge)return 4;
 if(o.graded||o.rescue||o.zoneMasks?.length||o.boostMasks?.length||o.localMasks?.some(m=>m.source||m.polarity==='replace'||m.warmth||m.hue))return 3;
 if(o.detail&&['graded',...magnitudeKeys,'rescue','colorBlend'].some(k=>o.detail[k]!==controls[k][2]))return 3;
 return o.localMasks?.length?2:1;
}
const {Bands,budget,scanBlock,exportSpace,sampledPlane,availableMemory}=require('./bands.cjs');
const interactive=require('./interactive.cjs'),ranked=require('./ranked-stars.cjs');
const cacheVersion='desktop-5/'+process.versions.v8+'/'+crypto.createHash('sha256').update(fs.readFileSync(modulePath)).digest('hex');
const emit=o=>process.stdout.write(JSON.stringify(o)+'\n');
const size=256;
const bytes=v=>Buffer.from(v.buffer,v.byteOffset,v.byteLength);
const word=b=>new Uint16Array(b.buffer,b.byteOffset,b.byteLength/2);
const check=(ok,msg)=>{if(!ok)throw Error(msg)};
// Photoshop composite curves use smooth interpolation between the editable points.
// Solve for second derivatives with zero curvature at the two endpoints.
function lut(nodes){
 const n=nodes.length,k=new Float64Array(n),u=new Float64Array(n);
 for(let j=1;j<n-1;j++){
  const [a,x]=nodes[j-1],[b,y]=nodes[j],[c,z]=nodes[j+1];
  const t=(b-a)/(c-a),p=2+t*k[j-1];
  k[j]=(t-1)/p;
  u[j]=(6*((z-y)/(c-b)-(y-x)/(b-a))/(c-a)-t*u[j-1])/p;
 }
 for(let j=n-2;j>=0;j--)k[j]=k[j]*k[j+1]+u[j];
 const r=new Float32Array(65536);
 const x0=nodes[0][0]*257,y0=Math.max(0,Math.min(65535,257*nodes[0][1]));
 const xN=nodes[n-1][0]*257,yN=Math.max(0,Math.min(65535,257*nodes[n-1][1]));
 for(let i=0;i<x0;i++)r[i]=y0;
 for(let j=1;j<n;j++){
  const [a,x]=nodes[j-1],[b,y]=nodes[j];
  for(let i=a*257;i<=b*257;i++){
   const t=(i/257-a)/(b-a),s=1-t;
   const value=x*s+y*t+((s*s*s-s)*k[j-1]+(t*t*t-t)*k[j])*(b-a)**2/6;
   r[i]=Math.max(0,Math.min(65535,257*value));
  }
 }
 for(let i=xN+1;i<65536;i++)r[i]=yN;
 return r;
}
function composeLut(base,user){
 if(!user)return base;
 const out=new Float32Array(65536);
 for(let i=0;i<65536;i++)out[i]=user[Math.max(0,Math.min(65535,Math.round(base[i])))];
 return out;
}
function cleanCurve(pts){
 if(!Array.isArray(pts)||pts.length<2)return null;
 check(pts.length<=16,'自定义曲线控制点最多 16 个。');
 const out=[];
 for(let i=0;i<pts.length;i++){
  const p=pts[i];
  check(Array.isArray(p)&&p.length===2,'曲线点格式不正确。');
  const x=p[0],y=p[1];
  check(Number.isInteger(x)&&Number.isInteger(y)&&x>=0&&x<=255&&y>=0&&y<=255,'曲线点超出范围。');
  if(i>0)check(x>out[i-1][0],'曲线点横坐标需严格递增。');
  out.push([x,y]);
 }
 if(out.length===2&&out[0][0]===0&&out[0][1]===0&&out[1][0]===255&&out[1][1]===255)return null;
 return out;
}
const INNER_MAX=[[0,0],[46,0],[112,6],[176,28],[228,96],[255,255]];
const OUTER_MAX=[[0,0],[68,0],[132,2],[192,14],[238,62],[255,255]];
function autoCurvePts(base,amountPct,which){
 if(amountPct<=100)return base.map(p=>p.slice());
 const hi=which==='inner'?INNER_MAX:OUTER_MAX;
 const e=Math.min(1,(amountPct-100)/100);
 return base.map(([x,y],i)=>[Math.round(x+(hi[i][0]-x)*e),Math.round(y+(hi[i][1]-y)*e)]);
}
function fixedPoints(d,prefix){
 const points=[1,2,3,4].map(i=>d[prefix+i]??-1);
 if(points.every(v=>v===-1))return null;
 check(points.every((v,i)=>Number.isInteger(v)&&v>=0&&v<=255&&(!i||v>=points[i-1])),'曲线点需要按亮度递增排列。');
 return points;
}
const levelKeys=['black','white','gamma','smooth','grad'];
function maskLevels(opt){
 return [Math.round(opt.bgBlack*100),Math.round(opt.bgWhite*100),Math.round(opt.bgGamma*100),
   Math.round(opt.smoothness),Math.round((opt.gradSub||0)*100)];
}
function manualMask(cfg,preset){
 // Keep the exact measured levels when switching to manual just to adjust feathering.
 const levels=preset&&maskLevels(preset);
 const black=levels&&cfg.black===levels[0]?preset.bgBlack:cfg.black/100;
 const white=levels&&cfg.white===levels[1]?preset.bgWhite:cfg.white/100;
 return {bgBlack:black,bgWhite:Math.max(black+.05,white),bgGamma:cfg.gamma/100,smoothness:cfg.smooth,gradSub:cfg.grad/100};
}
function blendStarPx(bgVal,starVal,mode){
 if(mode===1)return Math.round(bgVal+(65535-bgVal)*starVal/65535);
 if(mode===2)return Math.max(bgVal,starVal);
 if(mode===3)return Math.round(65535*E.blendPx(bgVal/65535,starVal/65535,'dodge'));
 return Math.min(65535,bgVal+starVal);
}
function cut(arr,w,b,n=3){
 const dst=new Uint16Array(n*b.w*b.h);
 for(let j=0;j<b.h;j++){
  const k=n*((b.y+j)*w+b.x);dst.set(arr.subarray(k,k+n*b.w),j*n*b.w)
 }
 return dst
}
function atomic(file,buf){
 const tmp=file+'.'+process.pid+'.part';
 try{fs.writeFileSync(tmp,buf);fs.renameSync(tmp,file)}finally{if(fs.existsSync(tmp))fs.unlinkSync(tmp)}
}
async function diskCache(dir,key,fn){
 const file=path.join(dir,key+'.v8');
 try{
  const saved=catalog.load(file,key);
  if(saved){fs.utimesSync(file,new Date(),new Date());return [saved,'命中']}
 }catch{}
 const data=await fn();
 if(availableMemory()<512*1024*1024)return [data,'仅本次'];
 try{
  fs.mkdirSync(dir,{recursive:true});
  const volume=fs.statfsSync(dir);
  if(volume.bavail*volume.bsize<850*1024*1024)return [data,'仅本次'];
  if((data.refs||data.all||[]).length>80000)catalog.save(file,key,data);
  else{
   const b=v8.serialize({id:key,data});
   atomic(file,Buffer.concat([crypto.createHash('sha256').update(b).digest(),b]));
  }
  const files=fs.readdirSync(dir).filter(s=>/^[a-f0-9]{64}\.v8$/.test(s)).map(name=>{
    const p=path.join(dir,name),s=fs.statSync(p);return {p,age:s.mtimeMs,bytes:s.size}
  }).sort((a,b)=>b.age-a.age);
  let total=0;
  for(const f of files)if((total+=f.bytes)>768*1024*1024&&f.p!==file)fs.unlinkSync(f.p);
  return [data,'新建'];
 }catch{return [data,'仅本次']}
}
const shared=n=>new Uint16Array(new SharedArrayBuffer(n*2));
function tileWork(data,t){
 if(data.bandDir)return scanBlock(E,data,t);
 const {w,h,raw,orig,bg,field,grid,boost,keep,core,coreStyle,halo,chosen,fo}=data;
 if(halo){
  const visible=fo.ranked?mix.inBox(E,chosen,fo,t):chosen;
  const rgb=fo.micro?require('./micro-stars.cjs').paint(E,visible,t,fo):E.paint(visible,t,fo).rgb;
  for(let i=0;i<t.h;i++)halo.set(rgb.subarray(i*3*t.w,(i+1)*3*t.w),3*((i+t.y)*w+t.x));
  return [];
 }
 if(boost){
  const pad=E.corePad,x=Math.max(0,t.x-pad),y=Math.max(0,t.y-pad);
  const b={x,y,w:Math.min(w,t.x+t.w+pad)-x,h:Math.min(h,t.y+t.h+pad)-y};
  const pixels=E.boostPixels(cut(raw,w,b),keep??.6,core??0,b.w,coreStyle);
  for(let j=0;j<t.h;j++){
   const a=3*((t.y+j-y)*b.w+t.x-x);
   boost.set(pixels.subarray(a,a+3*t.w),3*((t.y+j)*w+t.x));
  }
  return [];
 }
 const b=E.bounds(t,w,h),pixels=cut(raw,w,b);
 if(data.compact)return require('./micro-stars.cjs').scan(pixels,b,t,data.compact,E,field);
 return grid?E.measureReferences(pixels,b,t,field,grid,orig?cut(orig,w,b):null,orig?cut(bg,w,b):null,true,true)
   :E.scan(pixels,b.w,b.h,b.x,b.y,t,null,null,field);
}
if(!isMainThread&&workerData&&workerData.starsoft){
 const {tiles,index,count}=workerData;
 for(let i=index;i<tiles.length;i+=count)parentPort.postMessage({i,items:tileWork(workerData,tiles[i])});
}
async function sweep(data,tiles,progress){
 const limit=Math.min(budget(data.w*(data.h||1)).threads,data.bandDir?4:8,Math.max(1,Math.floor(os.availableParallelism()/2)));
 const count=Math.min(tiles.length,limit,Math.max(1,Number.parseInt(process.env.STARSOFT_THREADS,10)||limit));
 if(count===1||tiles.length<6)return tiles.flatMap((t,i)=>{
  const result=tileWork(data,t);progress(i+1);return result;
 });
 const batches=new Array(tiles.length),jobs=[];
 let done=0;
 try{
  await Promise.all(Array.from({length:count},(_,index)=>new Promise((ok,fail)=>{
   const job=new Worker(__filename,{workerData:{...data,starsoft:true,tiles,index,count}});
   jobs.push(job);
   job.on('message',({i,items})=>{batches[i]=items;progress(++done)});
   job.once('error',fail);
   job.once('exit',code=>code?fail(Error('并行计算失败 '+code)):ok());
  })));
  check(done===tiles.length,'分块计算不完整');
  return batches.flat();
 }finally{await Promise.all(jobs.map(j=>j.terminate()))}
}
// Shared with WPF at build time. [minimum, maximum, default] in displayed units.
const coreStyles=E.CORE_STYLES||{tight:{layers:3,core:0,keep:.60},full:{layers:5,core:1.15,keep:.55}};
const BOOST_ADAPTIVE_CAP=20000;
const magnitudeKeys=['magMain','magBright','magMiddle','magFine','magDust'];
const curveMagnitudeKeys=magnitudeKeys.map(k=>'curveM'+k.slice(1));
const controls={
 ...photo.controls,...ranked.controls,
 graded:[0,1,0],magMain:[0,200,5],magBright:[0,200,30],magMiddle:[0,200,72],magFine:[0,200,100],magDust:[0,200,135],
 rescue:[0,100,0],colorBlend:[0,100,65],warmth:[-100,100,0],hue:[-45,45,0],
 inCurveMode:[0,2,0],outCurveMode:[0,2,0],curveGraded:[0,1,0],
 curveMagMain:[0,200,5],curveMagBright:[0,200,30],curveMagMiddle:[0,200,72],curveMagFine:[0,200,100],curveMagDust:[0,200,135],
 inner:[0,200,50],outer:[0,200,50],sblend:[0,3,0],sky:[0,3,0],skyBase:[-1,2,-1],profile:[0,3,2],balance:[0,100,65],
 black:[0,75,20],white:[15,98,60],gamma:[40,250,122],smooth:[0,24,4],grad:[0,100,0],
 opacity:[0,100,50],coreStyle:[0,1,0],layers:[1,10,coreStyles.tight.layers],bmode:[0,3,0],blackMask:[0,1,0],
 limit:[0,3000,0],grade:[0,100,78],radius:[5,80,22],strength:[1,100,100],
 core:[0,200,Math.round(coreStyles.tight.core*100)],keep:[0,100,Math.round(coreStyles.tight.keep*100)],cut:[15,100,28],
 model:[0,2,2],amount:[0,1000,E.FILTER_GRADES[2].amt],size:[55,300,E.FILTER_GRADES[2].size],swell:[0,200,E.FILTER_GRADES[2].swell],
 coreStrength:[0,200,100],coreBlend:[0,100,60],midResponse:[0,100,45],sat:[0,200,100],
 follow:[0,1,0],transition:[0,100,50],threshold:[15,100,19],far:[0,100,28],tint:[0,100,85],
 lock:[0,1,1],adaptive:[0,1,1],repair:[0,1,1],smode:[0,3,0],comp:[0,200,100]
};
for(const prefix of ['inY','outY'])for(let i=1;i<=4;i++)controls[prefix+i]=[-1,255,-1];
const grades=Object.values(E.FILTER_GRADES).map(g=>[g.amt,g.size,g.swell]);
const blends=['screen','linearDodge','dodge','lighten'];
const starBlends=['auto','linearDodge','screen','lighten'];
const modelLabels={moffat:'经典柔焦',psf:'PSF 星晕',filter:'光学扩散'};
const localSoftKeys=['model','amount','size','swell','coreStrength','coreBlend','midResponse','sat','threshold','transition','smode','far','tint','comp','lock','adaptive','repair','warmth','hue'];
const uEase=t=>t*t*(3-2*t);
const uClamp=(v,lo,hi)=>Math.max(lo,Math.min(hi,v));
function starEnergy(s){
 if(s.reference&&s.reference.power>0)return s.reference.power;
 if(s.power>0)return s.power;
 return Math.max(1,(s.flux||(s.r*s.r*Math.max(.1,s.p||0)*3.4))/Math.max(.32,1-uClamp(s.bg||0,0,1)));
}
function nearestStar(list,cxPx,cyPx){
 if(!list.length)return null;
 let best=list[0],bestD2=(best.x+.5-cxPx)**2+(best.y+.5-cyPx)**2;
 for(let i=1;i<list.length;i++){
  const s=list[i],d2=(s.x+.5-cxPx)**2+(s.y+.5-cyPx)**2;
  if(d2<bestD2||(d2===bestD2&&(s.y<best.y||(s.y===best.y&&s.x<best.x)))){best=s;bestD2=d2}
 }
 return best;
}
function weightAtStar(s,m,ref,w,h){
 if(!m.on||m.op<=0)return 0;
 const unit=Math.min(w,h);
 const cxPx=m.cx*w,cyPx=m.cy*h;
 const dx=s.x+.5-cxPx,dy=s.y+.5-cyPx;
 const cos=Math.cos(m.angle),sin=Math.sin(m.angle);
 const lx=dx*cos+dy*sin,ly=-dx*sin+dy*cos;
 let wGeo;
 if(m.kind==='line'){
  const gapPx=Math.max(1,m.gap*unit);
  wGeo=uEase(uClamp(1+ly/gapPx,0,1));
 }else{
  const rxPx=Math.max(1,m.rx*unit),ryPx=Math.max(1,m.ry*unit);
  const r=Math.hypot(lx/rxPx,ly/ryPx);
  if(r>=1)return 0;
  const inner=1-uClamp(m.df,0,100)/100;
  wGeo=inner>=1?1:(r<=inner?1:uEase((1-r)/(1-inner)));
 }
 if(wGeo<=0)return 0;
 let wSel=1;
 if(ref&&(m.lm<100||m.chr<100)){
  const fS=starEnergy(s),fR=starEnergy(ref);
  const dl=Math.abs(Math.log(Math.max(1,fS)/Math.max(1,fR)));
  const cS=s.color||s.shape?.rgb||[1,1,1],cR=ref.color||ref.shape?.rgb||[1,1,1];
  const dc=Math.hypot(cS[0]-cR[0],cS[1]-cR[1],cS[2]-cR[2]);
  const lum=(100-m.lm)/(3+3*m.lm),chr=(100-m.chr)/(2+1.4*m.chr);
  wSel=Math.exp(-.5*((dl*lum)**2+(dc*chr)**2));
 }
 return wGeo*(m.op/100)*wSel;
}
function cleanLocalMasks(list,fallbackDetail,scopeOnly=false){
 if(list===undefined||list===null)return null;
 check(Array.isArray(list),'局部蒙版列表格式不正确。');
 check(list.length<=32,'每个滤镜最多支持 32 个子蒙版。');
 if(!list.length)return null;
 const seen=new Set(),out=[];
 for(let i=0;i<list.length;i++){
  const m=list[i];
  check(m&&typeof m==='object','局部蒙版格式不正确。');
  const id=typeof m.id==='string'?m.id.trim():'';
  check(id.length>0&&id.length<=64&&!seen.has(id),'局部蒙版编号无效或重复。');
  seen.add(id);
  const kind=m.kind==='line'?'line':'point';
  check(m.kind==='point'||m.kind==='line','局部蒙版类型不正确。');
  const polarity=m.polarity===undefined?'add':m.polarity;
  check(['add','replace','exclude'].includes(polarity),'局部蒙版作用模式不正确。');
  const rawName=typeof m.name==='string'?m.name.trim():'';
  const name=(rawName||((kind==='line'?'控制线 ':'控制点 ')+(i+1))).slice(0,48);
  const cx=Number(m.cx),cy=Number(m.cy);
  check(Number.isFinite(cx)&&cx>=0&&cx<=1&&Number.isFinite(cy)&&cy>=0&&cy<=1,'局部蒙版中心坐标超出范围。');
  const rx=m.rx===undefined?.18:Number(m.rx),ry=m.ry===undefined?rx:Number(m.ry);
  const gap=m.gap===undefined?.12:Number(m.gap),angle=m.angle===undefined?0:Number(m.angle);
  check(Number.isFinite(rx)&&rx>=.0005&&rx<=3&&Number.isFinite(ry)&&ry>=.0005&&ry<=3,'局部蒙版半径超出范围。');
  check(Number.isFinite(gap)&&gap>=.0005&&gap<=3,'局部控制线过渡宽度超出范围。');
  check(Number.isFinite(angle)&&Math.abs(angle)<=Math.PI*4,'局部蒙版旋转角度超出范围。');
  const op=m.op===undefined?100:m.op,lm=m.lm===undefined?50:m.lm,chr=m.chr===undefined?50:m.chr,df=m.df===undefined?50:m.df;
  check(Number.isInteger(op)&&op>=0&&op<=100,'局部蒙版不透明度超出范围。');
  check(Number.isInteger(lm)&&lm>=0&&lm<=100,'局部蒙版亮度选择性超出范围。');
  check(Number.isInteger(chr)&&chr>=0&&chr<=100,'局部蒙版色度选择性超出范围。');
  check(Number.isInteger(df)&&df>=0&&df<=100,'局部蒙版扩散度超出范围。');
  const item={id,name,kind,polarity,on:m.on===undefined?true:Boolean(m.on),cx,cy,rx,ry,gap,angle,op,lm,chr,df};
  if(scopeOnly)check(polarity!=='replace','子蒙版只支持添加或减去。');
  else for(const k of localSoftKeys){
   const [lo,hi,def]=controls[k];
   const v=m[k]===undefined?(fallbackDetail?.[k]??def):m[k];
   check(Number.isInteger(v)&&v>=lo&&v<=hi,'局部蒙版柔焦参数不正确 '+k);
   item[k]=v;
  }
  selection.extras(m,item);
  out.push(item);
 }
 return out;
}
function makeSoftOptions(baseAuto,cal,follow,src){
 return {
  ...baseAuto,
  model:['moffat','psf','filter'][src.model],
  natural:true,
  amount:src.amount/100,
  range:src.size/100,
  coreSwell:src.swell/100,
  coreStrength:src.coreStrength/100,
  coreBlend:src.coreBlend/100,
  midResponse:(src.midResponse===undefined?45:src.midResponse)/100,
  tint:src.tint/100,
  starSat:src.sat/100,
  warmth:src.warmth||0,hue:src.hue||0,
  threshold:src.threshold/10,
  transition:src.transition/100,
  far:src.far/100,
  lockCore:!!src.lock,
  adaptive:!!src.adaptive,
  repairHalo:!!src.repair,
  repairAll:false,
  followMask:follow,
  blendMode:blends[src.smode],
  bgBoost:src.comp/100,
  filterScale:cal.filterScale,
  kneeScale:cal.kneeScale
 };
}
function stacked(base,value,opacity,mode,count){
 const s=value/65535;
 if(mode==='screen'&&count===2)return Math.round(base+opacity*(65535-base)*s*(2-s));
 let v=base/65535;
 for(let i=0;i<count;i++)v=E.blendPx(v,s,mode);
 return Math.round(base+opacity*(65535*v-base))
}
// A v7 file may also come from HD+. Do not silently discard edits
// that cannot be represented by the original U4 Photo controls.
function needsHD(o){
 return !o?.photo&&[o,...(o?.filters||[])].some(f=>{
  const d=f?.detail;
  return d&&(d.whole||d.globalCurveMode||f.globalCurve||d.shrinkLaw||d.boostSmall||
   d.boostStart>1||d.softStart>1||d.softSkip>0||d.boostSkip>0||d.boostRest||
   d.softAdaptive||(d.softWings??50)!==50);
 });
}
function settings(o,saved=false,photoMode=false){
 check(!needsHD(o),'此设置含有 Photo R1 无法还原的 HD+ 调整，请使用 HD+ 打开。');
 if(photoMode){
  check(!saved||o.photo===true,'照片工程与历史类型不符。');
  o={...o,manual:true,step:1,detail:o.detail||{}};
 }else check(!o.photo,'照片设置不能用于星空工程。');
 for(const [name,max] of Object.entries({shrink:200,boost:100,soft:100,range:200,sat:200}))
  check(Number.isInteger(o[name])&&o[name]>=0&&o[name]<=max,'参数范围不正确');
 check(o.range>=50,'扩散范围过小');
 const coreStyle=o.coreStyle===undefined?0:o.coreStyle;
 const coreStrength=o.coreStrength===undefined?100:o.coreStrength;
 const coreBlend=o.coreBlend===undefined?60:o.coreBlend;
 const midResponse=o.midResponse===undefined?45:o.midResponse;
 check(Number.isInteger(coreStyle)&&coreStyle>=0&&coreStyle<=1,'星核风格不正确');
 check(Number.isInteger(coreStrength)&&coreStrength>=0&&coreStrength<=200,'星核强度范围不正确');
 check(Number.isInteger(coreBlend)&&coreBlend>=0&&coreBlend<=100,'核晕过渡范围不正确');
 check(Number.isInteger(midResponse)&&midResponse>=0&&midResponse<=100,'中暗星响应范围不正确');
 // Unversioned quick snapshots predate adaptive selection. sblend was introduced
 // together with adaptive selection and identifies snapshots with newer detail.
 const legacy=saved&&o.detail?.sblend===undefined;
 const quickLimit=o.quickLimit??(legacy?150:0);
 check(quickLimit===0||quickLimit===150,'快速模式选星上限无效。');
 const result={shrink:o.shrink,boost:o.boost,soft:o.soft,range:o.range,sat:o.sat,
  coreStyle,coreStrength,coreBlend,follow:!!o.follow,quickLimit};
 if(!photoMode&&o.opticalKnee)result.opticalKnee=true;
 if(!photoMode&&(o.opticalKnee||o.midResponse!==undefined))result.midResponse=midResponse;
 for(const key of ['graded','rescue']){
  if(o[key]!==undefined)check(typeof o[key]==='boolean','快速参数不正确 '+key);
  if(o[key])result[key]=true;
 }
 if(o.detail||o.manual){
  check(o.detail&&Number.isInteger(o.step)&&o.step>=1&&o.step<=3,'工程中的精调步骤不正确。');
  result.manual=!!o.manual;result.step=o.step;result.detail={};
  for(const [k,[lo,hi,def]] of Object.entries(controls)){
   if(!photoMode&&k.startsWith('pf'))continue;
   const v=o.detail[k]??(legacy&&k==='limit'?150:def);
   check(Number.isInteger(v)&&v>=lo&&v<=hi,'精调参数不正确 '+k);
   result.detail[k]=v;
  }
  if(!photoMode)filters.readCurves(result,o,cleanCurve);
  const lm=cleanLocalMasks(o.localMasks,result.detail);
  if(lm)result.localMasks=lm;
  const bm=cleanLocalMasks(o.boostMasks,result.detail);
  if(bm)result.boostMasks=bm;
  const zm=zones.cleanZoneMasks(o.zoneMasks);
  if(zm)result.zoneMasks=zm;
  if(photoMode){
   result.photo=true;
   const rows=o.filters?.length?o.filters:[{step:1,id:'base-1',name:'通用柔焦 1',selected:true,masks:result.zoneMasks}];
   filters.clean(rows,result,controls,cleanCurve,cleanLocalMasks);
   return result;
  }
  filters.clean(o.filters,result,controls,cleanCurve,cleanLocalMasks);
 }
 // Old project entries reopen at their saved optical transfer. New edits use
 // the continuous shoulder. Only affected snapshots need the v4 marker.
 const partial=m=>m&&m.coreStrength>0&&m.coreStrength<100&&m.coreBlend>0&&m.model===2;
 if((!saved||o.coreBridge)&&((!result.manual&&coreStrength>0&&coreStrength<100&&coreBlend)||
    partial(result.detail)||result.localMasks?.some(partial)||result.filters?.some(f=>partial(f.detail)||f.masks?.some(partial))))
  result.coreBridge=true;
 // No standard glass preset exceeds the #4 spread. Preserve previously
 // saved wide settings, including U Point 4, until a new adjustment.
 const wide=m=>m?.model===2&&m.repair&&m.size>158&&m.coreStrength&&m.coreBlend&&m.swell&&m.amount>140;
 if((!saved||o.shoulderFit)&&((!result.manual&&o.range>158&&o.soft&&coreStrength&&coreBlend)||
    wide(result.detail)||result.localMasks?.some(wide)||result.filters?.some(f=>wide(f.detail)||f.masks?.some(wide))))
  result.shoulderFit=true;
 return result;
}
function boostOptions(auto,o,d,layer){
 const style=(d?d.coreStyle:o.coreStyle)===1?'full':'tight',cs=coreStyles[style];
 const bo={...auto,threshold:2.8,limit:o.quickLimit||BOOST_ADAPTIVE_CAP,grade:.78,feather:2.2,strength:1,
  coreStyle:style,core:cs.core,keep:cs.keep,layers:cs.layers,blendMode:'screen',opacity:o.boost/100};
 if(d)Object.assign(bo,{threshold:d.cut/10,limit:d.limit||BOOST_ADAPTIVE_CAP,grade:d.grade/100,feather:d.radius/10,
  strength:d.strength/100,core:(style==='full'?d.core:Math.min(100,d.core))/100,keep:d.keep/100,layers:d.layers,
  blendMode:blends[d.bmode],opacity:d.opacity/100,manual:!!d.blackMask});
 if(layer)bo.opacity*=layer.on?layer.opacity/100:0;
 return bo;
}
function curveInputs(d,row){
 // Include only active inputs in render/cache keys. Dormant parameters
 // remain on the filter for non-destructive switching and undo.
 const cfg={};
 for(const [prefix,name] of [['in','inner'],['out','outer']]){
  const key=prefix+'Curve',curve=row[key],mode=d[key+'Mode']??(curve?2:0);
  if(mode===1){
   cfg[name+'Custom']=curve||[[0,0],[255,255]];
  }else{
   cfg[name]=d[name];
   const points=fixedPoints(d,prefix+'Y');
   if(points)cfg[name+'Y']=points;
   if(mode===2&&curve)cfg[key]=curve;
  }
 }
 return cfg;
}
function addMagnitude(cfg,d,quick){
 if(cfg.profile===3)return;
 const slider=(d?d.graded:quick)?magnitudeKeys.map(k=>d?d[k]:controls[k][2]):null;
 const custom=d?.curveGraded?curveMagnitudeKeys.map(k=>d[k]):null;
 const inner=cfg.innerCustom?custom:slider,outer=cfg.outerCustom?custom:slider;
 if(!inner&&!outer)return;
 cfg.magnitude=inner||[100,100,100,100,100];
 if(inner!==outer)cfg.outerMagnitude=outer||[100,100,100,100,100];
}
function shrinkConfig(o,d,f){
 const cfg=d?{...curveInputs(d,f||o),profile:d.profile,balance:d.profile===0?d.balance:65,sky:d.sky}
  :{inner:o.shrink,outer:o.shrink,profile:2,balance:65,sky:0};
 addMagnitude(cfg,d,o.graded);
 if(d&&d.sky===3)for(const key of [...levelKeys,'skyBase'])cfg[key]=d[key];
 if(f){
  cfg.opacity=f.on?f.opacity:0;
  if(f.masks)cfg[f.legacy?'zoneMasks':'scope']=f.masks;
 }else if(d&&o.zoneMasks)cfg.zoneMasks=o.zoneMasks;
 return cfg;
}
class Session{
 static async open(folder,notify=()=>{}){
  const s=new Session();await s.load(folder,notify);return s
 }
 async load(folder,notify){
  this.folder=folder;this.notify=notify;
  this.choices=new frames.SelectionCache(E);this.sequence=0;
  this.rangeFile={};
  const meta=JSON.parse(fs.readFileSync(this.file('source.json'),'utf8').replace(/^\uFEFF/,''));
  this.meta=meta;const {w,h}=meta;
  check(!meta.transparent&&!meta.masked?.length,'此透明工程需要使用 HD+ 打开。');
  check([w,h].every(n=>Number.isSafeInteger(n)&&n>0&&n<=65535)&&w*h<=320000000,'支持最多 3.2 亿像素，单边上限 65535 像素。');
  this.w=w;this.h=h;this.tiles=[...E.tiles(w,h)];this.box={x:0,y:0,w,h};
  const dataRoot=process.env.STARSOFT_DATA_ROOT||path.resolve(folder,'../..');
  this.cacheDir=path.join(dataRoot,'catalog-v1');
  const policy=budget(w*h);
  if(meta.mode==='photo')this.photo=new photo.PhotoSession(this);
  else if(policy.stream)this.bands=new Bands(this,E,stacked,atomic,policy);
  this.notify(4,'读取 16 位图层');
  check(['pair','stars','photo'].includes(meta.mode)&&(!meta.screen||meta.mode==='stars'),'输入图层模式错误');
  const hash=crypto.createHash('sha256').update(JSON.stringify([w,h,meta.mode,!!meta.screen,meta.profile]));
  if(fs.existsSync(this.file('icc.bin')))hash.update(fs.readFileSync(this.file('icc.bin')));
  const read=key=>{
   const arr=this.bands||this.photo?null:shared(3*w*h);
   for(let y=0;y<h;y+=size){
    const b=fs.readFileSync(this.file(key+'-'+y+'.bin'));
    check(b.length===w*Math.min(size,h-y)*6,'图像数据不完整，请重新读取。');
    hash.update(b);if(arr)arr.set(word(b),3*y*w);
    if(this.photo)this.photo.addBand(y,word(b));
   }return arr
  };
  const first=read('in');if(!this.photo)this.bg=read('bg');this.sourceHash=hash.digest('hex');
  this.key=crypto.createHash('sha256').update(cacheVersion+this.sourceHash).digest('hex');
  let historyName=this.sourceHash+'.json';
  const embedded=this.file('history.json');
  this.project=fs.existsSync(embedded);
  this.history={version:1,source:this.sourceHash,active:-1,entries:[]};
  // A project keeps its own edit history even after an unsaved window is closed.
  if(this.project){
   const version=crypto.createHash('sha256').update(fs.readFileSync(embedded)).digest('hex');
   historyName='project-'+version+'.json';
  }
  const linked=this.photo?null:psPlan.readGroup(this);
  if(linked)historyName='ps-'+linked.token+'.json';
  // The old client and HD+ share history-v1. Import a compatible history
  // once without overwriting either client's last session.
  this.historyFile=path.join(dataRoot,'history-photo-r1',historyName);
  const legacyPath=path.join(dataRoot,'history-v1',historyName);
  const readHistory=file=>{
   const hist=JSON.parse(fs.readFileSync(file,'utf8'));
   if(Number.isInteger(hist?.version)&&hist.version>5&&hist.version!==7)throw Error('此工程需要更新版本的 MingStarSoft Desktop 打开。');
   check([1,2,3,4,5,7].includes(hist?.version)&&hist.source===this.sourceHash&&Array.isArray(hist.entries)&&Number.isInteger(hist.active)&&hist.entries[hist.active],'工程记录与源图像不符。');
   for(const entry of hist.entries)entry.settings=settings(entry.settings,true,!!this.photo);
   return hist;
  };
  let hist;
  if(fs.existsSync(this.historyFile))hist=readHistory(this.historyFile);
  else if(fs.existsSync(legacyPath)){
   // This file belongs to an older client. A failed optional import must
   // not mask the embedded project or overwrite the original autosave.
   try{hist=readHistory(legacyPath)}catch{hist=null}
  }
  if(!hist&&this.project)hist=readHistory(embedded);
  if(hist)this.history=hist;
  // A Photoshop Undo or a restored PSD may refer to an older, verified
  // receipt. Keep its exact recipe authoritative over the last local window.
  if(linked){
   this.restoringPS=true;
   const target=settings(linked.settings,true),key=JSON.stringify(target);
   const rows=this.history.entries;
   let index=rows.findIndex(v=>JSON.stringify(v.settings)===key);
   if(index<0)index=rows.push({at:new Date().toISOString(),parent:this.history.active,settings:target})-1;
   this.history.active=index;
  }
  if(this.photo){this.photo.prepare();return}
  if(this.bands)this.bands.before();
  else{
  this.raw=meta.mode==='stars'?first:shared(first.length);
  this.base=this.bg;
  if(meta.mode==='pair'){
   // Keep negative residuals out of the star detector and both effects.
   const floor=new Uint16Array(first.length);let negative=false;
   for(let i=0;i<first.length;i++){
    const d=first[i]-this.bg[i];
    if(d<0)negative=true;
    this.raw[i]=Math.max(0,d);floor[i]=Math.min(first[i],this.bg[i]);
   }
   if(negative)this.base=floor;
  }
  const display=Buffer.allocUnsafe(first.length);
  for(let i=0;i<first.length;i++){
   const v=meta.mode!=='stars'?first[i]:(meta.screen?Math.round(this.bg[i]+(65535-this.bg[i])*first[i]/65535):Math.min(65535,first[i]+this.bg[i]));
   display[i]=Math.min(255,Math.round(v/257));
  }
  fs.writeFileSync(this.file('before.rgb'),display);
  }
  this.notify(8,'检查本地星表');
  const [cat,status]=await diskCache(this.cacheDir,this.key,()=>this.measure(meta.mode==='stars'?null:first));
  const stars=E.prepareField(cat.refs,w,h,.65,'rich',true);
  this.cat={...cat,stars,rows:E.referenceRows(stars)};this.cache=status;
  this.curveCache=new Map();
  this.presets=['auto','summer','winter'].map(name=>E.resolvePreset(name,cat.f));
  this.levels=this.presets.map(maskLevels);
  for(const entry of this.history.entries)this.syncSettings(entry.settings);
  this.points=stars.filter(s=>s.trust>.45).sort((a,b)=>b.power-a.power).slice(0,100).map(s=>[Math.round(s.x),Math.round(s.y)]);
  this.preSoftVersion=0;
  this.preBoostVersion=0;
  check(stars.length>0,'没有定位到可靠星点，请检查有星原图和去星背景的顺序与配准。');
 }
 file(name){return path.join(this.folder,name)}
 async measureSmall(){
  if(this.smallRows)return;
  const {w,h,raw,tiles,cat}=this;
  const compact=new Float32Array(new SharedArrayBuffer(cat.stars.length*12));
  for(let i=0,j=0;i<cat.stars.length;i++){
   const s=cat.stars[i];compact[j++]=s.x;compact[j++]=s.y;compact[j++]=s.r;
  }
  const blocks=await sweep({w,h,raw,field:cat.f,compact,...this.bands?.scan('raw')},tiles,
   i=>this.notify(44+Math.floor(12*i/tiles.length),'原尺寸识别微小星点'));
  const candidates=require('./micro-stars.cjs').points(blocks);
  this.rankPool=new ranked.Catalog(E,this.index,candidates);
  this.smallRows=candidates;
  atomic(this.file('small.idx'),this.index.binary(candidates));
 }
 async measure(orig){
  const {w,h,tiles,bg,raw}=this,f=E.createBgField(w,h,256);
  for(const t of tiles)E.accumulateBgField(f,this.bands?this.bands.read('bg',t):cut(bg,w,t),null,t.x,t.y,t.w,t.h,t);
  E.finalizeBgField(f);
  const grid=E.buildMaskGrid(f,E.resolvePreset('auto',f));
  const refs=await sweep({w,h,raw,orig,bg,field:f,grid,...this.bands?.scan('raw')},tiles,i=>this.notify(10+Math.floor(31*i/tiles.length),'测量星点与银河密度'));
  return {f,grid,refs}
 }
 configureGpu(use){
  if(!use&&this.gpu){this.gpu.release();this.gpu=null}
  if(!use)this.gpuError='';
  if(use&&!this.gpu&&!this.gpuError){
   try{this.gpu=require('./gpu.cjs').create()}
   catch(e){this.gpuError=String(e.message||e)}
  }
 }
 accelerated(run){
  if(!this.gpu)return false;
  try{run(this.gpu);return true}
  catch(e){
   this.gpuError=String(e.message||e);
   this.gpu.release();this.gpu=null;
   this.notify(50,'显卡计算不可用，已自动切换 CPU');
   return false
  }
 }
 acceleratedFilter(pass,box,output){
  if(!this.gpu||!pass||pass.sources||pass.cores||pass.fo.micro||pass.fo.model!=='filter'||
     process.env.STARSOFT_OPTICAL_CPU==='1'||box.w*box.h<200000)return false;
  let used=false;
  const start=performance.now();
  this.accelerated(g=>{used=g.paintFilter(E,pass.chosen,box,pass.fo,output)});
  if(used&&this.metrics){
   this.metrics.optical=process.platform==='darwin'?'Native FP64':'OpenCL';
   this.metrics.opticalMs=(this.metrics.opticalMs||0)+performance.now()-start;
  }
  return used;
 }
 starBlendInfo(sblend){
  const name=sblend===1?'linearDodge':sblend===2?'screen':sblend===3?'lighten':(this.meta.screen?'screen':'linearDodge');
  const code=name==='screen'?1:name==='lighten'?2:name==='dodge'?3:0;
  const negative=code!==1&&(this.bands?this.bands.negative:this.base!==this.bg);
  return {name,code,negative};
 }
 syncSettings(o){
  this.syncLevels(o.detail);
  for(const f of o.filters||[])if(f.step===1)this.syncLevels(f.detail);
 }
 syncLevels(d){
  if(!d||d.sky===3)return;
  const levels=this.levels[d.sky];
  for(let i=0;i<levelKeys.length;i++)d[levelKeys[i]]=levels[i];
  d.skyBase=d.sky;
 }
 curvePlan(cfg){
  const plan={};
  for(const name of ['inner','outer']){
   if(cfg[name+'Custom']){plan[name]=cfg[name+'Custom'];continue}
   const pct=cfg[name],amount=Math.min(100,pct);
   if(!this.curveCache.has(amount))
    this.curveCache.set(amount,E.naturalCurves(this.cat.stars,amount/100,this.w,this.h));
   const points=autoCurvePts(this.curveCache.get(amount)[name],pct,name);
   const fixed=cfg[name+'Y'];
   if(fixed)fixed.forEach((v,i)=>points[i+1][1]=v);
   plan[name]=points;
  }
  return plan;
 }
 zoneGrid(cfg,only=null,scratch=null){
  const {cat,presets}=this;
  const opt=cfg.sky===3?manualMask(cfg,presets[cfg.skyBase]):presets[cfg.sky];
  // Never paint into the cached auto grid. Both paths use the original
  // field and the same preset calibration, including manual skyBase.
  let grid=cfg.sky?(scratch?zones.liveGrid(E,cat.f,opt,scratch):E.buildMaskGrid(cat.f,opt)):cat.grid;
  if(cfg.zoneMasks||only!=null){
   if(grid===cat.grid){
    grid=scratch?.a||new Float32Array(cat.grid.length);
    grid.set(cat.grid);
   }
   zones.applyZoneMasks(grid,cat.f,cfg.zoneMasks,only);
  }
  return {grid,opt};
 }
 liveMask(req){
  check(this.cat?.f,'请等待银河网格就绪。');
  const cfg={zoneMasks:zones.cleanZoneMasks(req.zoneMasks)};
  for(const k of ['sky','skyBase',...levelKeys]){
   const [lo,hi,def]=controls[k],v=req[k]??def;
   check(Number.isInteger(v)&&v>=lo&&v<=hi,'银河蒙版参数无效 '+k);
   cfg[k]=v;
  }
  const dim=req.maxDim??1280;
  check(Number.isInteger(dim)&&dim>0,'蒙版预览尺寸无效。');
  if(req.solo)check(cfg.zoneMasks?.some(m=>m.id===req.activeId),'请选择银河控制点。');
  const n=this.cat.grid.length;
  this.maskScratch??={a:new Float32Array(n),b:new Float32Array(n)};
  if(req.scope||this.photo){
   const scale=Math.min(1,Math.min(dim,1280)/Math.max(this.w,this.h));
   const w=Math.max(1,Math.round(this.w*scale)),h=Math.max(1,Math.round(this.h*scale));
   const bytes=this.maskBytes?.length===w*h?this.maskBytes:Buffer.allocUnsafe(w*h);
   const masks=req.solo?cfg.zoneMasks.filter(m=>m.id===req.activeId).map(m=>({...m,polarity:'add'})):cfg.zoneMasks;
   bytes.fill(req.solo&&!masks[0].on?0:255);
   zones.scopeMasks(this.cat.f,masks)?.({x:0,y:0,w,h},bytes,this.w/w,this.h/h);
   this.maskBytes=bytes;
   atomic(this.file('live-mask.gray'),bytes);this.touchLiveIdle();
   return {kind:'liveMask',outW:w,outH:h};
  }
  const {grid}=this.zoneGrid(cfg,req.solo?req.activeId:null,this.maskScratch);
  const {bytes,outW,outH}=zones.preview(grid,this.cat.f,dim,this.maskBytes);
  this.maskBytes=bytes;
  atomic(this.file('live-mask.gray'),bytes);
  // Solo/live preview can close without a subsequent render. Drop scratch planes on idle.
  this.touchLiveIdle();
  return {kind:'liveMask',outW,outH};
 }
 touchLiveIdle(){
  if(this.maskIdle)this.maskIdle.refresh();
  else this.maskIdle=setTimeout(()=>{
   this.maskIdle=this.maskScratch=this.maskBytes=this.hitsBytes=this.hitScratch=this.dragCache=null;
   if(this.photo)this.photo.draft=null;
  },1200).unref();
 }
 writeHits(hits){
  const packed=selection.packHitsInto(hits,this.hitsBytes);
  this.hitsBytes=packed.buf;
  atomic(this.file('hits.bin'),packed.view);
 }
 curveTables(cfg){
  const plan=this.curvePlan(cfg);
  const userCurves={inner:cfg.inCurve||null,outer:cfg.outCurve||null};
  const table=name=>composeLut(lut(plan[name]),userCurves[name]?lut(userCurves[name]):null);
  return {plan,userCurves,u:table('inner'),v:table('outer')};
 }
 prepareShrink(cfg,viewport=null){
  const {w,h,cat}=this;
  const {profile,balance,sky}=cfg;
  let {stars,rows}=cat;
  const {grid,opt:resolvedOpt}=this.zoneGrid(cfg);
  const maskOpt=maskLevels(resolvedOpt);
  if(grid!==cat.grid||profile!==2){
   const {gw,gh}=cat.f;
   // prepareField(natural=true) already clones each reference. Avoid another
   // catalogue-sized clone. No await or callbacks while the sample is in use.
   const rezone=g=>{for(const s of cat.refs)s.zone=E.sampleGrid(g,gw,gh,w,h,s.x,s.y)};
   try{
    if(grid!==cat.grid)rezone(grid);
    stars=E.prepareField(cat.refs,w,h,balance/100,['auto','clean','rich','rich'][profile],true);
   }finally{if(grid!==cat.grid)rezone(cat.grid)}
   if(profile!==2)rows=E.referenceRows(stars);
  }
  if(viewport)stars=profile===3?[]:interactive.projectStars(stars,viewport);
  if(cfg.magnitude){
   if(!cat.anchors)cat.anchors=E.gradeAnchors(cat.stars);
   stars=E.gradeField(stars,cfg.magnitude,cat.anchors,cfg.outerMagnitude);
  }
  const scope=zones.scopeMasks(cat.f,cfg.scope,cfg.opacity);
  const maskKey=JSON.stringify([profile,balance,sky,resolvedOpt,cfg.magnitude,cfg.outerMagnitude,cfg.zoneMasks,cfg.scope,cfg.opacity]);
  return {...this.curveTables(cfg),maskOpt,rows,grid,stars:profile===3?[]:stars,scope,maskKey,off:cfg.opacity===0};
 }
 applyShrink(pass,src,zone,prot,dst){
  const {u,v}=pass;
  if(pass.off){dst.set(src);return}
  if(this.accelerated(g=>g.shrink(src,zone,prot,u,v,dst)))return;
  for(let i=0,j=0;i<zone.length;i++){
   const z=zone[i]/65535,q=prot[i]/65535;
   for(let c=0;c<3;c++,j++){const a=src[j];dst[j]=Math.round(a+q*(v[a]+z*(u[a]-v[a])-a))}
  }
 }
 shrinkBlock(passes,b,src,active,write){
  // Two RGB strips at most, independent of the number of filters.
  let dst=new Uint16Array(src.length),swap,selected;
  for(let i=0;i<passes.length;i++){
   const p=passes[i],stars=p.groups?p.groups[b.y/this.bands.rows]:p.stars;
   const zone=E.renderMaskTile(p.grid,this.cat.f,b),prot=E.protectionTile(stars,b);
   if(p.scope)p.scope(b,prot);
   if(i===active)selected={zone,prot};
   if(write&&!p.off){
    // Photoshop mixes this layer back over the preceding filter with q.
    const top=new Uint16Array(src.length);
    for(let k=0,j=0;k<zone.length;k++){
     const z=zone[k]/65535;
     for(let c=0;c<3;c++,j++){const a=src[j];top[j]=Math.round(p.v[a]+z*(p.u[a]-p.v[a]))}
    }
    write('shrink-'+i,top);write('scope-'+i,prot);
   }
   this.applyShrink(p,src,zone,prot,dst);
   if(i+1<passes.length){if(!swap)swap=new Uint16Array(src.length);src=dst;dst=swap;swap=src}
  }
  return {...selected,star:dst};
 }
 async shrink(configs,id,active){
  const {w,h,cat,raw}=this;
  const passes=configs.map(cfg=>this.prepareShrink(cfg)),p=passes[active];
  const rows=passes.findLast(f=>!f.off)?.rows||cat.rows;
  const stage={passes,active,plan:p.plan,userCurves:p.userCurves,maskOpt:p.maskOpt,id,rows,status:'待强化'};
  if(this.bands){
   this.bands.shrink(passes,active);
   this.stage=stage;return;
  }
  const star=shared(raw.length),zone=new Uint16Array(w*h),prot=new Uint16Array(w*h);
  if(passes.length>1){
   for(let y=0;y<h;y+=size){
    const b={x:0,y,w,h:Math.min(size,h-y)},i=y*w;
    const out=this.shrinkBlock(passes,b,raw.subarray(i*3,(i+w*b.h)*3),active);
    star.set(out.star,i*3);zone.set(out.zone,i);prot.set(out.prot,i);
    this.notify(43+Math.floor(11*(y+b.h)/h),'分区缩星 · '+passes.length+' 个滤镜');
   }
  }else{
   let idx=0;
   for(const t of this.tiles){
    const g=E.renderMaskTile(p.grid,cat.f,t),m=E.protectionTile(p.stars,t);
    if(p.scope)p.scope(t,m);
    for(let y=0;y<t.h;y++){
     const pos=(y+t.y)*w+t.x,k=y*t.w;
     zone.set(g.subarray(k,k+t.w),pos);prot.set(m.subarray(k,k+t.w),pos);
    }
    this.notify(43+Math.floor(11*++idx/this.tiles.length),'分区缩星 · '+['自动平衡','主星与中亮星','D 细星保护','关闭保护'][configs[0].profile])
   }
   this.applyShrink(p,raw,zone,prot,star);
  }
  this.stage={...stage,star,zone,prot};
 }
 selectShrink(active){
  const stage=this.stage,p=stage.passes[active];
  Object.assign(stage,{active,plan:p.plan,userCurves:p.userCurves,maskOpt:p.maskOpt});
  if(this.bands){this.bands.selectShrink(p);return}
  for(const t of this.tiles){
   const zone=E.renderMaskTile(p.grid,this.cat.f,t),prot=E.protectionTile(p.stars,t);
   if(p.scope)p.scope(t,prot);
   for(let y=0;y<t.h;y++){
    const pos=(y+t.y)*this.w+t.x,k=y*t.w;
    stage.zone.set(zone.subarray(k,k+t.w),pos);stage.prot.set(prot.subarray(k,k+t.w),pos);
   }
  }
 }
 liveCurve(req){
  check(this.stage,'请先完成预览。');
  const {w,h}=this;
  const inner=Math.max(0,Math.min(200,Math.round(req.inner||0)));
  const outer=Math.max(0,Math.min(200,Math.round(req.outer||0)));
  const inCurve=cleanCurve(req.inCurve),outCurve=cleanCurve(req.outCurve);
  const sb=this.starBlendInfo(req.sblend||0);
  const d=req.detail||this.current?.o.detail||{};
  const cfg=curveInputs({...d,inner,outer},{inCurve,outCurve});
  const {u,v}=this.curveTables(cfg);
  const rect=Array.isArray(req.rect)&&req.rect.length===4?req.rect:[0,0,w,h];
  const rx=Math.max(0,Math.min(w-1,Math.floor(rect[0])));
  const ry=Math.max(0,Math.min(h-1,Math.floor(rect[1])));
  const rw=Math.max(1,Math.min(w-rx,Math.ceil(rect[2])));
  const rh=Math.max(1,Math.min(h-ry,Math.ceil(rect[3])));
  const maxDim=Math.max(256,Math.min(1800,Math.round(req.maxDim||1200)));
  if(this.stage.passes.length>1||this.bands&&this.stage.passes[0].scope){
   const layers=filters.stage(this.current?.o||{},1),last=layers.findLast(f=>f.on&&f.opacity);
   const code=last?.selected?sb.code:this.starBlendInfo(last?.detail.sblend||0).code;
   return this.liveShrink({x:rx,y:ry,w:rw,h:rh},maxDim,u,v,code);
  }
  if(this.bands)return this.bands.liveCurve(u,v,sb.code,rx,ry,rw,rh,maxDim,blendStarPx);
  const step=Math.max(1,Math.ceil(Math.max(rw,rh)/maxDim));
  const outW=Math.ceil(rw/step),outH=Math.ceil(rh/step);
  const buf=Buffer.allocUnsafe(3*outW*outH);
  const {raw,stage}=this,{zone,prot}=stage;
  const bgBase=sb.code===1?this.bg:this.base;
  let k=0;
  for(let oy=0;oy<outH;oy++){
   const y=Math.min(h-1,ry+oy*step),rowOff=y*w;
   for(let ox=0;ox<outW;ox++){
    const x=Math.min(w-1,rx+ox*step),p=rowOff+x,j=3*p;
    const z=zone[p]/65535,q=prot[p]/65535;
    for(let c=0;c<3;c++){
     const a=raw[j+c],st=Math.round(a+q*(v[a]+z*(u[a]-v[a])-a));
     buf[k++]=Math.round(blendStarPx(bgBase[j+c],st,sb.code)/257);
    }
   }
  }
  atomic(this.file('live.rgb'),buf);
  return {kind:'live',x:rx,y:ry,w:rw,h:rh,outW,outH};
 }
 // Reapply the other layers at viewport resolution. Reusing the active curve
 // on the raw source would temporarily erase preceding or following filters.
 liveShrink(box,maxDim,u,v,mode){
  const {w,h,cat,stage}=this,{gw,gh}=cat.f;
  const step=Math.max(1,Math.ceil(Math.max(box.w,box.h)/maxDim));
  const outW=Math.ceil(box.w/step),outH=Math.ceil(box.h/step),n=outW*outH;
  let star,bg;
  if(this.bands){
   star=sampledPlane(this.folder,'in',w,box,step);bg=sampledPlane(this.folder,'bg',w,box,step);
   if(this.meta.mode==='pair')for(let i=0;i<star.length;i++){
    const orig=star[i];star[i]=Math.max(0,orig-bg[i]);if(mode!==1)bg[i]=Math.min(orig,bg[i]);
   }
  }else{
   star=new Uint16Array(3*n);bg=new Uint16Array(3*n);
   const floor=mode===1?this.bg:this.base;
   for(let y=0,i=0;y<outH;y++)for(let x=0;x<outW;x++){
    const p=3*((box.y+y*step)*w+box.x+x*step);
    for(let c=0;c<3;c++,i++){star[i]=this.raw[p+c];bg[i]=floor[p+c]}
   }
  }
  const zone=new Uint16Array(n);
  for(const [idx,p] of stage.passes.entries()){
   if(p.off)continue;
   const stars=step===1?p.stars:p.stars.map(s=>({x:(s.x-box.x)/step,y:(s.y-box.y)/step,r:s.r/step,sigma:s.sigma/step,keep:s.keep,crown:s.crown}));
   const prot=E.protectionTile(stars,step===1?box:{x:0,y:0,w:outW,h:outH});
   if(p.scope)p.scope({x:(box.x+.5)/step-.5,y:(box.y+.5)/step-.5,w:outW,h:outH},prot,step,step);
   for(let y=0,i=0;y<outH;y++)for(let x=0;x<outW;x++)
    zone[i++]=Math.round(65535*E.sampleGrid(p.grid,gw,gh,w,h,box.x+x*step,box.y+y*step));
   const inner=idx===stage.active?u:p.u,outer=idx===stage.active?v:p.v;
   for(let i=0,j=0;i<n;i++){
    const z=zone[i]/65535,q=prot[i]/65535;
    for(let c=0;c<3;c++,j++){const a=star[j];star[j]=Math.round(a+q*(outer[a]+z*(inner[a]-outer[a])-a))}
   }
  }
  const out=Buffer.allocUnsafe(star.length);
  for(let j=0;j<star.length;j++)out[j]=Math.round(blendStarPx(bg[j],star[j],mode)/257);
  atomic(this.file('live.rgb'),out);
  return {kind:'live',...box,outW,outH};
 }
 async scanStage(){
  const {w,h,cat,stage}=this,{star,rows,id}=stage;
  const key=crypto.createHash('sha256').update(this.key+'|'+id).digest('hex');
  const [scan,status]=await diskCache(this.cacheDir,key,async()=>{
   const cal={};
   const all=await sweep({w,h,raw:star,field:cat.f,...this.bands?.scan('star')},this.tiles,i=>this.notify(55+Math.floor(18*i/this.tiles.length),'匹配缩星前后的星点'));
   E.attachBgField(all,cat.f);E.matchReferences(all,rows,cal);
   return {all,cal}
  });
  stage.status=status;stage.scan=scan;
 }
 get index(){
  if(!this.starIndex)this.starIndex=new selection.StarIndex(this.cat.stars,this.sourceHash);
  return this.starIndex;
 }
 get pool(){
  if(!this.rankPool)this.rankPool=new ranked.Catalog(E,this.index);
  return this.rankPool;
 }
 async originalScan(){
  if(!this.original){
   const key=crypto.createHash('sha256').update(this.key+'|raw-v1').digest('hex');
   const [data]=await diskCache(this.cacheDir,key,async()=>{
    const {w,h,raw,tiles}=this;
    const all=await sweep({w,h,raw,field:this.cat.f,...this.bands?.scan('inputStars')},tiles,
     i=>this.notify(55+Math.floor(18*i/tiles.length),'复核缩星前星点'));
    E.attachBgField(all,this.cat.f);
    const cal={};E.matchReferences(all,this.cat.rows,cal);
    return {all,cal};
   });
   this.original=data;
  }
  return this.original;
 }
 preset(req){
  return {kind:'preset',...require('./presets.cjs').library(this,req,settings)};
 }
 inspect(req){
  check(this.current,'请等待预览完成。');
  if(this.photo)return this.photo.inspect(frames.rect(req.rect,this.w,this.h),req,atomic);
  return frames.nativeView(this,E,this.current,req,atomic);
 }
 async draft(input){
  check(this.current,'请等待初始预览完成。');
  this.touchLiveIdle();
  if(this.photo)return this.photo.live(settings(input,false,true),interactive.viewport(input.rect,this.w,this.h),atomic);
  // An in-progress drag may change every slider or mask. Borrow the committed
  // scans and caches, but never replace an accepted stage or commit history.
  const view=Object.create(this);
  view.stage={...this.stage};
  view.dragCache=this.dragCache??={};
  return view.render({...input,picker:false,gpu:!!this.gpu,compare:false},false,'draft');
 }
 async liveSoft(input){
  check(this.current&&this.stage,'请等待预览完成。');
  frames.rect(input.rect,this.w,this.h);
  const prev=this.current.o;
  const stable=o=>filters.liveKey(o,3);
  const next=settings(input);this.syncSettings(next);
  check(stable(next)===stable(prev),'全局参数变化，请等待完整计算。');
  return this.render({...input,gpu:!!this.gpu,picker:!!input.maskHits},false,true);
 }
 async liveHits(input){
  check(this.current&&this.stage&&input.manual&&[2,3].includes(input.step),'请等待局部预览就绪。');
  const step=input.step;
  const cur=this.current;
  check(cur.step===step,'请等待全局调整完成。');
  const o=settings(input);this.syncSettings(o);
  const stableKey=filters.liveKey(o,step);
  if(cur.hitsBaseKey===undefined)cur.hitsBaseKey=filters.liveKey(cur.o,step);
  check(stableKey===cur.hitsBaseKey,'请等待全局调整完成。');
  const stage=this.stage,baseScan=stage.scan||{all:[],cal:{}},all=baseScan.all;
  const masks=filters.masks(o,step),focus=filters.active(o,step);
  if(ranked.active(o.detail,step)){
   const view=Object.create(this);
   view.stage={...this.stage};
   this.touchLiveIdle();
   return view.render({...input,gpu:!!this.gpu,picker:true},false,'hits');
  }
  if(!masks.length){
   this.writeHits([]);this.touchLiveIdle();
   return {kind:'liveHits'};
  }
  const needRaw=this.needsRaw(masks,all);
  if(needRaw&&!this.original)throw Error('正在等待原始星表。');
  const rawScan=needRaw?this.original:null;
  if(!this.wroteIndex){atomic(this.file('stars.idx'),this.index.binary());this.wroteIndex=true}
  this.hitScratch??={f:new Float32Array(4096),ord:new Int32Array(1024),tmp:new Float32Array(4096)};
  const context={E,w:this.w,h:this.h,weightAtStar,nearestStar,preview:true,hitsOnly:true,hitScratch:this.hitScratch,
   choose:(list,opt)=>this.choices.choose(list,opt,true),base:all,legacy:all,raw:rawScan?.all||[],index:this.index};
  let hits=[];
  if(step===2){
   const bo=cur.focusBo;
   if(bo.opacity>0&&!bo.manual){
    const eligible=cur.boostEligible||(cur.boostEligible=context.choose(all,bo));
    ({hits}=focus&&!focus.legacy?selection.scopeStars(context,masks,eligible,bo,true):selection.boostSelection(context,masks,bo,eligible));
   }
  }else{
   const d=o.detail,fo=cur.fo,items=cur.items;
   const follow=!!fo.followMask;
   const needFollow=follow||masks.some(m=>m.on&&m.source==='follow');
   if(needFollow&&items.length&&!stage.followScan)throw Error('正在等待强化星表。');
   const scan=follow&&items.length?stage.followScan:baseScan;
   const softAuto=cur.softAuto||(cur.softAuto=this.choices.auto(scan.all));
   const beforeFollow=masks.some(m=>m.on&&m.include?.length)?new WeakMap():null;
   let boostBuckets=null;
   const applyFollowMask=list=>{
    if(!items.length)return [];
    if(this.bands&&!boostBuckets){
     boostBuckets=Array.from({length:Math.ceil(this.h/256)},()=>[]);
     for(const it of items){
      const a=Math.max(0,Math.floor((it.y-it.R)/256)),z=Math.min(boostBuckets.length-1,Math.floor((it.y+it.R)/256));
      for(let j=a;j<=z;j++)boostBuckets[j].push(it);
     }
    }
    return list.map(s=>{
     const x=Math.min(this.w-1,Math.max(0,Math.round(s.x))),y=Math.min(this.h-1,Math.max(0,Math.round(s.y)));
     const m=boostBuckets?E.renderBoostMaskTile(boostBuckets[y>>8],{x,y,w:1,h:1},16)[0]:stage.mask[y*this.w+x];
     const hit={...s,select:s.select*m/65535};
     if(beforeFollow)beforeFollow.set(hit,s);
     return hit;
    }).filter(s=>s.select>0);
   };
   let global=cur.globalList;
   if(!global){
    const initial=fo.amount&&(!follow||items.length)?context.choose(scan.all,fo):[];
    global=cur.globalList=follow?applyFollowMask(initial):initial;
   }
   const globalIds=cur.globalIds||(cur.globalIds=new Map(global.map(s=>[this.index.id(s),s])));
   const makeOptions=(m,list,follows)=>{
    const field=list===scan.all?softAuto:this.choices.auto(list);
    const cal=follows?stage.followScan?.cal:list===rawScan?.all?rawScan.cal:baseScan.cal;
    return makeSoftOptions(field,cal||baseScan.cal,follows,m);
   };
   if(focus&&!focus.legacy){
    ({hits}=selection.scopeStars({...context,items,global,fo,beforeFollow,globalFollow:follow,
     follow:items.length&&stage.followScan?stage.followScan.all:[],followMask:applyFollowMask},masks,global,fo));
   }else ({hits}=selection.softSelection({...context,items,global,globalIds,fo,beforeFollow,
    masks,makeOptions,globalFollow:follow,
    follow:items.length&&stage.followScan?stage.followScan.all:[],legacy:scan.all,
    labels:modelLabels,followMask:applyFollowMask}));
  }
  this.writeHits(hits);
  this.touchLiveIdle();
  return {kind:'liveHits'};
 }
 needsRaw(masks,all){
  for(const m of masks){
   if(!m.on||!m.op)continue;
   if(m.source==='original')return true;
   for(const key of m.include||[]){
    const ref=this.index.byId.get(key);
    if(!ref)continue;
    if(!all.some(s=>Math.abs(s.x-ref.x)<=7&&Math.abs(s.y-ref.y)<=7&&this.index.id(s)===key))return true;
   }
  }
  return false;
 }
 async render(input,restore=false,live=false){
  const started=performance.now(),timing=this.metrics={};
  let last=this.current;
  const draft=live==='draft';
  if(!live){this.dragCache=null;this.pendingHistory=null;this.current=null;this.maskScratch=this.maskBytes=this.hitsBytes=this.hitScratch=null}
  const {w,h,bg,base:floor,history}=this;
  // On an explicit undo/redo use the original snapshot. WPF can round-trip a
  // double through Decimal with a 1-ULP difference, creating a spurious branch.
  const target=restore?history.active:(!live&&input.restoreEntry?input.historyIndex:-1);
  if(target>=0)check(Number.isInteger(target)&&history.entries[target],'历史记录已失效。');
  const o=settings(target>=0?history.entries[target].settings:input,target>=0,!!this.photo);
  if(this.photo)return this.photo.render(o,input,atomic);
  this.syncSettings(o);
  const d=o.manual?o.detail:null,step=d?o.step:3;
  const shrinkLayers=filters.stage(o,1),active=Math.max(0,shrinkLayers.findIndex(f=>f.selected));
  const configs=shrinkLayers.length?shrinkLayers.map(f=>shrinkConfig(o,f.detail,f)):[shrinkConfig(o,d)];
  const finalLayer=shrinkLayers.findLast(f=>f.on&&f.opacity);
  const starBlend=this.starBlendInfo(shrinkLayers.length?(finalLayer?.detail.sblend||0):(d?d.sblend:0));
  this.configureGpu(input.gpu??(process.env.STARSOFT_GPU==='1'));
  const id=JSON.stringify([configs.length===1?configs[0]:configs,this.gpu?this.gpu.name:'cpu']);
  if(live&&!draft)check(this.stage?.id===id,'图像已变化，请等待最新预览。');
  if(!draft&&(!this.stage||this.stage.id!==id)){last=null;this.stage=null;await this.shrink(configs,id,active)}
  if(!draft&&this.stage.active!==active)this.selectShrink(active);
  const stage=this.stage,{star}=stage;
  const boostLayers=step>=2?filters.stage(o,2):[],softLayers=step===3?filters.stage(o,3):[];
  const needsSmall=step===3&&(softLayers.length?
   softLayers.some(f=>f.detail.softFine&&f.detail.softSmall):d?.softFine&&d?.softSmall);
  if(needsSmall&&!this.smallRows){
   if(live)throw Error('正在识别微小星点。');
   await this.measureSmall();
   // Rank indices changed once. Do not compare the old transient buffers.
   last=null;this.endpoints=null;
  }
  const needsScan=(layers,j)=>layers.length?layers.some(f=>f.on&&f.opacity&&!ranked.active(f.detail,j)):!ranked.active(d,j);
  // Original-rank filters need no second detection pass on the shrunken image.
  if(!draft&&step>1&&!stage.scan&&(needsScan(boostLayers,2)||step===3&&needsScan(softLayers,3)))await this.scanStage();
  const baseScan=stage.scan||{all:[],cal:{}},all=baseScan.all;
  const selectionStart=performance.now();
  timing.prepareMs=selectionStart-started;
  const auto=this.choices.auto(all);
  const boostMasks=d&&step>=2?filters.masks(o,2):[],localMasks=d&&step===3?filters.masks(o,3):[];
  const allSoftMasks=softLayers.length?softLayers.filter(f=>f.on).flatMap(f=>f.masks||[]):localMasks;
  const maskList=(boostLayers.length?boostLayers.filter(f=>f.on).flatMap(f=>f.masks||[]):boostMasks).concat(allSoftMasks);
  const legacyMasks=(layers,step,flat)=>layers.length?
   layers.filter(f=>f.on&&!ranked.active(f.detail,step)).flatMap(f=>f.masks||[]):ranked.active(d,step)?[]:flat;
  const oldSoftMasks=legacyMasks(softLayers,3,localMasks);
  const needRaw=this.needsRaw(legacyMasks(boostLayers,2,boostMasks).concat(oldSoftMasks),all);
  if(live&&!draft&&needRaw&&!this.original)throw Error('正在等待原始星表。');
  const rawScan=needRaw?(draft?(this.original||baseScan):await this.originalScan()):null;
  if(input.picker&&d&&step>=2&&!this.wroteIndex){
   atomic(this.file('stars.idx'),this.index.binary());this.wroteIndex=true;
  }
  const hitsOnly=live==='hits';
  const context={E,w,h,weightAtStar,nearestStar,hitsOnly,choose:(list,opt)=>this.choices.choose(list,opt,hitsOnly),base:all,legacy:all,raw:rawScan?.all||[]};
  if(maskList.length)context.index=this.index;
  let selectedRange=null,followWeights=null,rangeGuideStamp=0;
  // One temporary float per candidate only if a later filter needs it.
  const priorFor=(layers,key)=>layers.some((f,i)=>i&&f.on&&f.opacity&&f.detail[key])?
   new Float32Array(this.pool.all.length):null;
  const prior=[null,null,null,priorFor(softLayers,'softRest')];
  const markLegacy=(map,stars)=>{
   if(!map)return;
   for(const t of stars){
    const ri=t.ri??this.index.snap(t.x+.5,t.y+.5,5)?.ri;
    if(ri!=null)map[ri]=1;
   }
  };
  const rangeFor=(stepNo,layer,settings,opts,masks,muted,followAll=false)=>{
   const focus=step===stepNo&&(!layer||layer.selected);
   const limit=stepNo===3&&(followAll||masks.some(m=>m.on&&m.source==='follow'));
   if(limit)followWeights??=this.pool.follow(activeBoosts,this.index);
   if(focus&&!live&&input.picker&&input.rangeGuide){
    // Only the active filter owns a drag table. Selection endpoints and
    // transition strength do not change eligibility. Invalidate on any
    // dependency that can affect a mask, follow or prior-filter coverage.
    const pre=stepNo===2?'boost':'soft',rest=settings[pre+'Rest'];
    const layers=stepNo===2?boostLayers:softLayers;
    const preceding=rest&&layer?layers.slice(0,layers.indexOf(layer)):null;
    const guideKey=JSON.stringify([stepNo,layer?.id,muted,settings[pre+'Fine'],settings[pre+'Small'],rest,
     masks,followAll,limit||rest?[stepNo===3?beforeKey:id,stepNo===3?boostLayers:null,preceding]:null]);
    const file=this.rangeFile;
    if(file.guideKey!==guideKey||file.epoch!==this.pool.all.length){
     const bytes=this.pool.guide(stepNo,settings,masks,{index:this.index,w,h,weightAtStar,muted,
      followAll,prior:prior[stepNo],follow:limit?followWeights:null});
     atomic(this.file('range-guide.bin'),bytes);
     file.guideKey=guideKey;file.epoch=this.pool.all.length;file.guideStamp=(file.guideStamp||0)+1;
    }
    rangeGuideStamp=file.guideStamp;
   }
   const result=this.pool.select(stepNo,settings,opts,masks,{
    ...context,index:this.index,focus,muted,draft,followAll,prior:prior[stepNo],follow:limit?followWeights:null,
    compare:!!(focus&&!live&&masks.some(m=>m.on)),weights:!!(stepNo===3&&settings.rescue),
    hits:!!(focus&&(input.picker||hitsOnly))});
   if(focus)selectedRange={id:stepNo+':'+(layer?.id||''),stats:result.stats,points:result.points};
   return result;
  };
  const boosts=(boostLayers.length?boostLayers:[null]).map(layer=>{
   const settings=layer?.detail||d;
   const bo=boostOptions(step>=2&&ranked.active(settings,2)?this.pool.auto:auto,o,settings,layer);
   const masks=layer?(layer.masks||[]):boostMasks;
   let items=[],hits=[];
   if(step>=2&&ranked.active(settings,2)){
    bo.rank=ranked.keys('boost').map(k=>settings[k]);
    ({items,hits}=rangeFor(2,layer,settings,bo,masks,bo.opacity<=0||bo.manual));
   }else if(step>=2&&bo.opacity>0&&!bo.manual){
    const eligible=context.choose(all,bo);
    if(!masks.some(m=>m.on))items=E.prepareBoost(eligible,bo);
    else if(layer&&!layer.legacy)({items,hits}=selection.scopeStars({...context,preview:input.picker&&layer.selected},masks,eligible,bo,true));
    else ({items,hits}=selection.boostSelection(context,masks,bo,eligible));
   }
   return {bo,items,hits,layer,black:step>=2&&bo.opacity>0&&!!bo.manual};
  });
  const focus=boosts.find(p=>p.layer?.selected)||boosts[0];
  const activeBoosts=boosts.filter(p=>p.items.length||p.black);
  const multi=activeBoosts.length>1;
  const bo=(activeBoosts[0]||focus).bo,boostHits=focus.hits;
  const items=multi?activeBoosts.flatMap(p=>p.items):(activeBoosts[0]?.items||[]);
  const blackMask=activeBoosts.some(p=>p.black);
  stage.boosts=multi?activeBoosts:null;
  const multiKey=multi?JSON.stringify(activeBoosts.map(p=>[p.bo,p.layer.masks])):null;
  const boostKey=multi?JSON.stringify([multiKey,starBlend.code]):JSON.stringify([bo.coreStyle,bo.keep,bo.core]);
  const maskKey=multiKey||JSON.stringify([bo.manual,bo.threshold,bo.limit,bo.grade,bo.feather,bo.strength,...(bo.rank?[bo.rank]:[]),
   ...(activeBoosts[0]?.layer?['selection-4',activeBoosts[0].layer.legacy,activeBoosts[0].layer.masks]:boostMasks.length?['selection-2',boostMasks]:[])]);
  if(!draft&&!hitsOnly&&!this.bands&&(items.length||blackMask)&&stage.boostKey!==boostKey){
   stage.boost=null;stage.boostKey=null;
   const boost=shared(star.length);
   if(multi)this.boostFrame(boost,starBlend.code);
   else if(!this.accelerated(g=>g.boost(star,bo,w,h,boost)))await sweep({w,h,raw:star,boost,core:bo.core,keep:bo.keep,coreStyle:bo.coreStyle},this.tiles,i=>this.notify(73+Math.floor(3*i/this.tiles.length),'生成星核与分级蒙版'));
   stage.boost=boost;stage.boostKey=boostKey;
  }
  if(!draft&&!hitsOnly&&!this.bands&&(items.length||blackMask)&&stage.maskKey!==maskKey){
   stage.mask=E.renderBoostMaskTile(items,this.box,16);stage.maskKey=maskKey;
  }
  const gf=E.guidedFilter?E.guidedFilter(o.soft/100):{amount:o.soft*.048,range:o.range/100,coreSwell:1};
  const amount=step===3?(d?d.amount/100:gf.amount):0;
  const hasLocalAdd=localMasks.some(m=>m.on&&m.polarity!=='exclude'&&m.amount>0&&m.op>0);
  const anySoft=step===3&&(amount>0||hasLocalAdd);
  const follow=!!(anySoft&&(d?d.follow:o.follow&&items.length));
  const needFollow=(!softLayers.length&&!ranked.active(d,3)&&follow)||oldSoftMasks.some(m=>m.on&&m.source==='follow')||
   softLayers.some(f=>f.on&&f.opacity&&!ranked.active(f.detail,3)&&f.detail.follow&&f.detail.amount);
  const preBoostKey=JSON.stringify([id,starBlend.code]);
  const beforeKey=JSON.stringify([id,starBlend.code,items.length?[boostKey,maskKey,bo.opacity,bo.layers,bo.blendMode]:null]);
  let scan=baseScan;
  if(needFollow&&items.length){
   // Re-measure the boosted star group on black, never the sky composite.
   const key=crypto.createHash('sha256').update(this.key+'|follow|'+JSON.stringify([id,boostKey,maskKey,bo.opacity,bo.layers,bo.blendMode])).digest('hex');
   if(draft){stage.followScan??=baseScan}
   else if(stage.followKey!==key){
    if(live)throw Error('正在等待强化星表。');
    stage.followScan=null;stage.followKey=null;
    const [next]=await diskCache(this.cacheDir,key,async()=>{
     let boosted;
     if(this.bands){
      try{this.bands.follow(bo,items,beforeKey,starBlend.code)}
      catch(e){this.bands.clearFollow();throw e}
     }
     else{
     boosted=shared(star.length);
     if(multi)this.boostFrame(boosted,-1);
     else if(!this.accelerated(g=>g.compose(star,null,-1,stage.mask,stage.boost,bo,null,null,boosted,null))){
      boosted.set(star);
      for(let i=0;i<stage.mask.length;i++){
      if(!stage.mask[i])continue;
      const m=stage.mask[i]*bo.opacity/65535;
      for(let j=3*i;j<3*i+3;j++){
       boosted[j]=stacked(star[j],stage.boost[j],m,bo.blendMode,bo.layers)
      }
     }
     }
     }
     let list;
     try{
      list=await sweep({w,h,raw:boosted,field:this.cat.f,...this.bands?.scan('follow')},this.tiles,i=>this.notify(76+Math.floor(4*i/this.tiles.length),'匹配强化后的星点'));
     }finally{if(this.bands)this.bands.clearFollow()}
     const field={};E.attachBgField(list,this.cat.f);E.matchReferences(list,stage.rows,field);
     return {all:list,cal:field};
    });
    stage.followScan=next;stage.followKey=key;
   }
   if(follow&&!ranked.active(d,3)&&stage.followScan)scan=stage.followScan;
  }
  const softAuto=step===3&&ranked.active(d,3)?this.pool.auto:follow?this.choices.auto(scan.all):auto;
  const fo=d?makeSoftOptions(softAuto,scan.cal,follow,d):{...softAuto,model:'filter',natural:true,blendMode:'screen',
    amount,range:o.range/100,coreSwell:gf.coreSwell,coreStrength:o.coreStrength/100,coreBlend:o.coreBlend/100,
    midResponse:(o.midResponse===undefined?45:o.midResponse)/100,opticalKnee:!!o.opticalKnee,
    tint:.85,starSat:o.sat/100,threshold:follow?3.6:1.9,transition:.5,followMask:follow,repairHalo:true,repairAll:false,
    filterScale:scan.cal.filterScale,kneeScale:scan.cal.kneeScale};
  let boostBuckets=null;
  // Forced stars bypass mask attenuation, not their own optical falloff.
  const beforeFollow=allSoftMasks.some(m=>m.on&&m.include?.length)?new WeakMap():null;
  const applyFollowMask=list=>{
   if(!items.length)return [];
   if((draft||this.bands)&&!boostBuckets){
    boostBuckets=Array.from({length:Math.ceil(h/256)},()=>[]);
    for(const it of items){
     const a=Math.max(0,Math.floor((it.y-it.R)/256)),z=Math.min(boostBuckets.length-1,Math.floor((it.y+it.R)/256));
     for(let j=a;j<=z;j++)boostBuckets[j].push(it);
    }
   }
   return list.map(s=>{
    const x=Math.min(w-1,Math.max(0,Math.round(s.x))),y=Math.min(h-1,Math.max(0,Math.round(s.y)));
    const m=boostBuckets?E.renderBoostMaskTile(boostBuckets[y>>8],{x,y,w:1,h:1},16)[0]:stage.mask[y*w+x];
    const hit={...s,select:s.select*m/65535};
    if(beforeFollow)beforeFollow.set(hit,s);
    return hit;
   }).filter(s=>s.select>0);
  };
  const haloPasses=[],globalPasses=[];
  let hasLocalPasses=!!softLayers.length,hits=[],corrected=0;
  const recipe=m=>JSON.stringify(localSoftKeys.map(k=>m[k]));
  for(const layer of softLayers.length?softLayers:[null]){
   const settings=layer?.detail||d,masks=layer?(layer.masks||[]):localMasks;
   const byRank=step===3&&ranked.active(settings,3);
   const off=layer&&(!layer.on||!layer.opacity);
   if(off&&!byRank)continue;
   const scoped=layer&&!layer.legacy;
   const follows=layer?!!settings.follow:follow;
   const currentScan=!byRank&&follows&&items.length?stage.followScan:baseScan;
   const options=layer?makeSoftOptions(byRank?this.pool.auto:this.choices.auto(currentScan.all),currentScan.cal,follows,settings):fo;
   if(options.coreStrength<1&&!o.coreBridge)options.coreBridge=false;
   if(o.shoulderFit)options.shoulderFit=true;
   if(o.opticalKnee)options.opticalKnee=true;
   if(byRank){
    options.filterScale=this.pool.scale;options.kneeScale=this.pool.kneeScale;options.ranked=true;
    if(settings.softSmall&&settings.softFine)options.micro=true;
    if(settings.softGentle&&options.model==='filter')options.gentle=true;
   }
   const range=byRank?rangeFor(3,layer,settings,options,masks,!!off||!options.amount,follows):null;
   if(off)continue;
   const initial=!byRank&&(layer?options.amount:amount)&&(!follows||items.length)?context.choose(currentScan.all,options):[];
   const global=range?range.global:follows?applyFollowMask(initial):initial;
   const ctx={...context,items,global,fo:options,beforeFollow,globalFollow:follows,
    follow:items.length&&stage.followScan?stage.followScan.all:[],legacy:currentScan.all,followMask:applyFollowMask};
   const label='星点柔焦 · '+modelLabels[options.model];
   const unmasked={fo:options,chosen:global,uid:'main',key:'halo',name:label,isLocal:false};
   let passes=global.length?[unmasked]:[],marks=[];
   if(range){
    passes=range.items.length?[{...unmasked,chosen:range.items,ranked:true,focus:!layer||layer.selected}]:[];
    marks=range.hits;
    if(masks.length)hasLocalPasses=true;
   }else if(scoped&&masks.some(m=>m.on)){
    const selected=selection.scopeStars({...ctx,preview:input.picker&&layer.selected},masks,global,options);
    passes=selected.items.length?[{...unmasked,chosen:selected.items}]:[];
    marks=selected.hits;
   }else if(!scoped&&masks.length){
    const makeOptions=(m,list,followed)=>{
     const cal=followed?stage.followScan?.cal:list===rawScan?.all?rawScan.cal:baseScan.cal;
     const opt=makeSoftOptions(this.choices.auto(list),cal||baseScan.cal,followed,m);
     if(opt.coreStrength<1&&!o.coreBridge)opt.coreBridge=false;
     if(o.shoulderFit)opt.shoulderFit=true;
     if(o.opticalKnee)opt.opticalKnee=true;
     return opt;
    };
    const result=selection.softSelection({...ctx,globalRecipe:recipe(settings),masks,recipe,makeOptions,labels:modelLabels});
    passes=result.haloPasses;marks=result.hits;hasLocalPasses||=result.hasLocalPasses;
   }
   if(!range&&prior[3])for(const p of passes)markLegacy(prior[3],p.chosen);
   if(!layer||layer.selected)hits=marks;
   const opacity=layer?layer.opacity/100:1;
   const weighted=p=>opacity===1?p:{...p,opacity};
   if(!layer||layer.selected){if(global.length)globalPasses.push(weighted(unmasked))}
   else globalPasses.push(...passes.map(weighted));
   for(const p of passes){
    if(!layer){haloPasses.push(p);continue}
    haloPasses.push({...weighted(p),key:'halo-'+haloPasses.length,uid:layer.id+'|'+p.uid,
     name:layer.name+' · '+(p.isLocal?p.name:modelLabels[options.model]),isLocal:true});
   }
   const rescue=step===3?(settings?settings.rescue:o.rescue?65:0):0;
   if(!rescue)continue;
   if(!this.clipped)this.clipped=this.cat.stars.filter(s=>s.clipPeak>.94&&s.quality>.22);
   const transition=settings?settings.colorBlend:65;
   const cacheKey=rescue+':'+transition;
   if(this.coreKey!==cacheKey){this.cores=E.colorCores(this.clipped,rescue,transition);this.coreKey=cacheKey}
   let cores=this.cores;
   const corePass={uid:'cores',key:'colour',name:'星核保色 · 星肩估色',cores,chosen:[],fo:{blendMode:'subtract'}};
   if(range||scoped&&masks.some(m=>m.on)){
    const {weights}=range||selection.scopeStars(ctx,masks,this.clipped,options);
    cores=cores.flatMap(s=>{
     const key=this.index.id(s);
     const weight=(range?weights[this.index.byId.get(key)?.ri]:weights.get(key))||0;
     return weight?[{...s,weight:s.weight*weight}]:[];
    });
   }
   if(this.cores.length)globalPasses.push(weighted({...corePass,cores:range||layer&&!layer.selected?cores:this.cores}));
   if(cores.length){
    corrected+=cores.length;hasLocalPasses=true;
    haloPasses.push(layer?weighted({...corePass,cores,uid:layer.id+'|cores',key:'halo-'+haloPasses.length,
     isLocal:true,name:layer.name+' · 星核保色'}):{...corePass,cores});
   }
  }
  const chosen=draft?[]:haloPasses.length===1?haloPasses[0].chosen:haloPasses.flatMap(p=>p.chosen);
  if(step===2)hits=boostHits;
  const localMaskCounts=hits.filter(row=>row.id).map(row=>({id:row.id,count:row.stars.length,missing:row.missing,lost:row.lost}));
  if(input.picker)this.writeHits(hits);
  const range=selectedRange?.stats;
  if(selectedRange&&(draft?!input.localRange:input.picker)){
   const previous=last?.selectedRange;
   const dots=this.pool.overlay(selectedRange.points,previous?.id===selectedRange.id?previous.points:null);
   atomic(this.file('range.bin'),dots);
  }
  if(live==='hits')return {kind:'liveHits',range};
  const bgEvalCache=stage.bgEval||(stage.bgEval=new Map());
  const supportPasses=haloPasses.flatMap(p=>p.sources||[p]);
  if(localMasks.length||softLayers.length)supportPasses.push(...globalPasses);
  for(const pass of supportPasses){
   const bright=pass.fo.ranked?pass.chosen.filter(s=>s.measureBg):
    pass.chosen.filter(s=>s.r>=5.2).sort((a,b)=>b.r-a.r||a.y-b.y||a.x-b.x).slice(0,80);
   for(const s of bright){
    if(s.bgEval)continue;
    const ck=s.x+','+s.y+','+s.r;
    if(bgEvalCache.has(ck)){s.bgEval=bgEvalCache.get(ck);continue}
    const b=E.evalBgBounds(s,w,h);
    const ev=E.measureStarBgResidual(s,this.bands?this.bands.read('bg',b):cut(bg,w,b),b.w,b.h,b.x,b.y);
    if(bgEvalCache.size>=400)bgEvalCache.delete(bgEvalCache.keys().next().value);
    bgEvalCache.set(ck,ev);s.bgEval=ev;
   }
  }
  let softCount=chosen.length;
  if(!draft&&hasLocalPasses&&haloPasses.filter(p=>!p.cores).length>1){
   const uniq=new Set();
   // Count a star once even if the original and boosted scans moved its centroid.
   const index=this.index;
   for(const pass of haloPasses)for(const s of pass.chosen)uniq.add(s.small?s.ri:index.id(s));
   softCount=uniq.size;
  }
  const rescue=step===3?(d?d.rescue:o.rescue?65:0):0;
  // Cache the actual images entering boost and halo passes. No second render on mouse-down.
  const compare=input.compare&&step===3&&(haloPasses.length>0||localMasks.length>0);
  const compareBoost=input.compare&&step>=2;
  const preKey=compare||this.bands?beforeKey:null;
  const globalKey=softLayers.length?JSON.stringify(softLayers.map(f=>[f.id,f.on,f.opacity,f.detail,f.detail.rescue?f.masks:null]))
   :JSON.stringify([fo,rescue,d?.colorBlend]);
  const plan={fo,bo,focusBo:focus.bo,o,hits,blackMask,chosen,selectedRange,haloPasses,globalPasses,hasLocalPasses,softCount,items,starBlend,
   view:input.view||0,step,active,baseKey:beforeKey,globalKey,compare,compareBoost,preBoostKey};
  if(draft)return {...interactive.draw(this,E,plan,configs,activeBoosts,input,stage.id!==id,blendStarPx,stacked,atomic),range};
  if(live)return frames.nativeView(this,E,plan,input,atomic,true);
  const selected=performance.now();
  timing.selectionMs=selected-selectionStart;
  const dirty=frames.patchBox(this,E,last,plan,input);
  timing.diffMs=performance.now()-selected;
  const renderStart=performance.now();
  if(!dirty){last=null;this.endpoints=null;}
  let composite,patch;
  if(dirty){
   patch={...dirty,parent:last.frame};
   composite=frames.applyPatch(this,E,last,plan,dirty,atomic);
   timing.endpointHit=plan.endpointHit;
   timing.mode=dirty.w?'patch':'reuse';timing.pixels=dirty.w*dirty.h;
  }else if(this.bands){
   const view=d&&(step===1&&[1,2].includes(input.view)||step===2&&input.view===3)?input.view:0;
   this.bands.preview(preKey,compare,preBoostKey,compareBoost,view,{bo,items,focusItems:focus.items,chosen,fo,haloPasses,starMode:starBlend.code});
  }else{
  const preSoft=compare&&this.preKey!==preKey?Buffer.allocUnsafe(star.length):null;
  const preBoost=compareBoost&&this.preBoostKey!==preBoostKey?Buffer.allocUnsafe(star.length):null;
  const display=Buffer.allocUnsafe(star.length);composite=new Uint16Array(star.length);
  let idx=0;
  const bgPlane=starBlend.code===1?bg:floor;
  const paintPass=async(pass,haloBuf,passIdx)=>{
   const progress=i=>this.notify(80+Math.floor(15*(passIdx+i/this.tiles.length)/Math.max(1,haloPasses.length)),'绘制星晕');
   if(this.acceleratedFilter(pass,this.box,haloBuf)){progress(this.tiles.length);return}
   const data={w,halo:haloBuf,chosen:pass.chosen,fo:pass.fo};
   if(w*h>=8000000&&pass.chosen.length<=4000&&!pass.fo.micro)await sweep(data,this.tiles,progress);
   else{let j=0;for(const t of this.tiles){tileWork(data,t);progress(++j)}}
  };
  let accelerated=false;
  if(this.gpu&&!haloPasses.some(p=>p.sources||p.cores||p.opacity!=null)){
   const haloBuf=haloPasses.length?shared(star.length):null;
   if(haloPasses.length)await paintPass(haloPasses[0],haloBuf,0);
   accelerated=this.accelerated(g=>{
    this.notify(96,(process.platform==='darwin'?'原生多核':'GPU')+' · 合成全尺寸预览');
    // Multiple boost layers already contain the background. Use this plane
    // directly, leaving the GPU free to paint and blend every optical pass.
    if(multi&&preBoost)for(let j=0;j<star.length;j++)preBoost[j]=frames.rgb8[blendStarPx(bgPlane[j],star[j],starBlend.code)];
    const applyBoost=!multi&&items.length;
    g.compose(multi?stage.boost:star,multi?null:bgPlane,multi?-1:starBlend.code,applyBoost?stage.mask:null,
     applyBoost?stage.boost:null,bo,haloBuf,haloPasses[0]?.fo,composite,display,preSoft,multi?null:preBoost);
   });
   for(let pi=1;accelerated&&pi<haloPasses.length;pi++){
    await paintPass(haloPasses[pi],haloBuf,pi);
    accelerated=this.accelerated(g=>{
     this.notify(96,(process.platform==='darwin'?'原生多核':'GPU')+' · 叠加局部柔焦 ('+(pi+1)+'/'+haloPasses.length+')');
     g.blendHalo(composite,haloBuf,haloPasses[pi].fo,composite,pi===haloPasses.length-1?display:null);
    });
   }
  }
  idx=0;
  if(!accelerated)for(const t of this.tiles){
   const special=!!(multi||corrected||haloPasses.length>1||haloPasses.some(p=>p.sources||p.opacity!=null));
   const premix=special?this.tileBase(t,bo,items,starBlend):null;
   const final=special?mix.stack(E,haloPasses,t,premix):null;
   const tops=special?[]:haloPasses.map(pass=>mix.paint(E,pass,t));
   for(let y=0;y<t.h;y++)for(let p=0,j=3*((y+t.y)*w+t.x),i=y*t.w;p<t.w;p++,i++){
    const m=items.length?stage.mask[j/3]*bo.opacity/65535:0;
    for(let c=0;c<3;c++,j++){
     const k=3*i+c;
     if(special){
      if(preBoost)preBoost[j]=Math.round(blendStarPx(bgPlane[j],star[j],starBlend.code)/257);
      if(preSoft)preSoft[j]=Math.round(premix[k]/257);
      composite[j]=final[k];display[j]=frames.rgb8[final[k]];continue;
     }
     let base=blendStarPx(bgPlane[j],star[j],starBlend.code);
     if(preBoost)preBoost[j]=Math.round(base/257);
     if(m)base=stacked(base,stage.boost[j],m,bo.blendMode,bo.layers);
     if(preSoft)preSoft[j]=Math.round(base/257);
     for(let pi=0;pi<haloPasses.length;pi++){
      const bm=haloPasses[pi].fo.blendMode,hv=tops[pi][k];
      base=bm==='screen'?Math.round(base+(65535-base)*hv/65535)
          :Math.round(65535*E.blendPx(base/65535,hv/65535,bm));
     }
     composite[j]=base;display[j]=frames.rgb8[base]
    }
   }
   this.notify(80+Math.floor(19*++idx/this.tiles.length),'渲染全尺寸预览')
  }
  // Mask inspection changes the viewport only. TIFF and layered output always use the actual stage.
  const view=d&&step===1?(input.view===1?stage.zone:input.view===2?stage.prot:null):null;
  if(view||(d&&step===2&&input.view===3)){
   const field=view||(boostLayers.length?E.renderBoostMaskTile(focus.items,this.box,16):items.length?stage.mask:null);
   for(let i=0;i<w*h;i++)display[3*i]=display[3*i+1]=display[3*i+2]=field?Math.round(field[i]/257):0;
  }
  atomic(this.file('after.rgb'),display);
  if(preBoost){
   atomic(this.file('preBoost.rgb'),preBoost);
   this.preBoostKey=preBoostKey;this.preBoostVersion++;
  }
  if(preSoft){
   atomic(this.file('preSoft.rgb'),preSoft);
   this.preKey=preKey;this.preSoftVersion++;
  }
  }
  if(!dirty){timing.mode='full';timing.pixels=this.bands?this.bands.w*this.bands.h:w*h}
  timing.drawMs=performance.now()-renderStart;
  const frame=++this.sequence;
  this.current={...plan,composite,frame};
  if(this.restoringPS){this.psCache=psPlan.remember(this);this.restoringPS=false}
  this.pendingHistory={o,index:input.historyIndex};
  const persistent=input.deferHistory?false:this.commitHistory();
  timing.totalMs=performance.now()-started;
  return {kind:'ready',w,h,timing,range,rangeGuideStamp,frame,patch,divisor:this.bands?.d||1,stream:!!this.bands,refs:this.cat.stars.length+(range?.small||0),cache:this.cache,scan:stage.status,boost:items.length,soft:softCount,corrected,localMaskCounts,
   gpu:this.gpu?this.gpu.name:'',gpuError:this.gpuError||'',curves:[stage.plan.inner,stage.plan.outer],maskOpt:stage.maskOpt,maskPresets:this.levels,
   preSoftVersion:compare?this.preSoftVersion:0,preBoostVersion:compareBoost?this.preBoostVersion:0,points:this.points,params:o,persistent};
 }
 // Every boost samples the same post-shrink stars. Compose in layer order on
 // the current result, using one padded strip rather than N full-frame copies.
 boostBlock(b,mode,write){
  const {bands,stage,w,h}=this,pad=stage.boosts.some(p=>p.bo.coreStyle!=='tight')?E.corePad:0;
  const x=Math.max(0,b.x-pad),y=Math.max(0,b.y-pad);
  const box={x,y,w:Math.min(w,b.x+b.w+pad)-x,h:Math.min(h,b.y+b.h+pad)-y};
  const src=bands?bands.read('star',box):cut(stage.star,w,box);
  const dst=write?null:mix.cut(src,box,b).slice();
  if(!write&&mode!==-1){
   const bg=bands?bands.read('bg',b):cut(mode===1?this.bg:this.base,w,b);
   if(mode!==1&&bands?.negative){
    const orig=bands.read('in',b);
    for(let j=0;j<bg.length;j++)bg[j]=Math.min(bg[j],orig[j]);
   }
   for(let j=0;j<dst.length;j++)dst[j]=blendStarPx(bg[j],dst[j],mode);
  }
  let buf;
  for(const [i,{bo,items}] of stage.boosts.entries()){
   if(this.gpu&&!buf)buf=new Uint16Array(src.length);
   if(!this.accelerated(g=>g.boost(src,bo,box.w,box.h,buf)))buf=E.boostPixels(src,bo.keep,bo.core,box.w,bo.coreStyle);
   const boost=mix.cut(buf,box,b),mask=E.renderBoostMaskTile(items,b,16);
   if(write){write('boost-'+i,boost);write('mask-'+i,mask);continue}
   for(let k=0;k<mask.length;k++){
    if(!mask[k])continue;
    const opacity=mask[k]*bo.opacity/65535;
    for(let j=k*3;j<k*3+3;j++)dst[j]=stacked(dst[j],boost[j],opacity,bo.blendMode,bo.layers);
   }
  }
  return dst;
 }
 boostFrame(dst,mode){
  for(let y=0;y<this.h;y+=size){
   const b={x:0,y,w:this.w,h:Math.min(size,this.h-y)};
   dst.set(this.boostBlock(b,mode),3*y*this.w);
  }
 }
 tileBase(t,bo,items,starBlend){
  if(this.bands)return this.bands.compose(t,bo,items,false,null,null,null,starBlend.code);
  const base=starBlend.code===1?this.bg:this.base,{star,mask,boost}=this.stage;
  if(this.stage.boosts)return cut(boost,this.w,t);
  const result=new Uint16Array(t.w*t.h*3);
  for(let y=0,k=0;y<t.h;y++)for(let i=3*((y+t.y)*this.w+t.x),end=i+3*t.w;i<end;i++,k++){
   const v=blendStarPx(base[i],star[i],starBlend.code);
   const q=items.length?mask[Math.floor(i/3)]*bo.opacity/65535:0;
   result[k]=q?stacked(v,boost[i],q,bo.blendMode,bo.layers):v;
  }
  return result;
 }
 commitHistory(){
  check(this.pendingHistory,'没有可记录的预览。');
  const {o,index}=this.pendingHistory,history=this.history;
  const last=history.entries[history.active];
  const existing=Number.isInteger(index)&&history.entries[index];
  const key=JSON.stringify(o);
  // Two identical snapshots may have different times. Honor the exact selected row.
  if(existing&&JSON.stringify(existing.settings)===key)history.active=index;
  else if(!last||filters.historyKey(last.settings)!==filters.historyKey(o))
   history.active=history.entries.push({at:new Date().toISOString(),parent:history.active,settings:o})-1;
  else if(o.filters)last.settings=o; // update the focused row without branching history
  history.version=history.entries.reduce((max,e)=>Math.max(max,schema(e.settings)),1);
  const json=JSON.stringify(history);
  atomic(this.file('history.json'),json);
  let persistent=true;
  try{
   fs.mkdirSync(path.dirname(this.historyFile),{recursive:true});atomic(this.historyFile,json);
  }catch{persistent=false}
  this.pendingHistory=null;
  return persistent;
 }
 export(kind,track=false,cancelId='',update=false){
  const marker=/^[a-f0-9]{32}$/.test(cancelId)?this.file('cancel-'+cancelId):null;
  const guard=()=>{if(marker&&fs.existsSync(marker))throw Error('已取消输出。')};
  guard();
  check(kind==='ps'||kind==='tiff','无效的输出方式');
  const manifest=track&&kind==='ps'?new psPlan.LayerManifest():null;
  check(this.current,'请先完成预览。');
  if(this.photo)return this.photo.export(kind,guard,atomic);
  const {w,h,stage,raw}=this,{composite,items,chosen,haloPasses,hasLocalPasses,softCount,fo,bo,blackMask,starBlend}=this.current;
  const previous=this.psCache;
  if(kind==='ps')this.psCache=null;
  const refreshed=update&&manifest?.refresh(this,E,previous,guard);
  if(!refreshed&&this.bands){
   this.bands.export(kind,manifest,guard);
   if(kind==='tiff')return {kind};
  }else if(!refreshed){
  exportSpace(this,kind);
  if(kind==='tiff'){
   atomic(this.file('composite.u16'),bytes(composite));
   return {kind:'tiff'}
  }
  for(let y=0;y<h;y+=size){
   const b={x:0,y,w,h:Math.min(size,h-y)};
   guard();
   const write=(key,data)=>{
    if(manifest)manifest.band(key,data,y);
    fs.writeFileSync(this.file(key+'-'+y+'.bin'),bytes(data));
   };
   const emitBand=(name,arr,n)=>write(name,arr.subarray(n*w*y,n*w*(y+b.h)));
   if(starBlend.negative){
    const off=3*w*y,neg=new Uint16Array(3*w*b.h);
    for(let i=0;i<neg.length;i++)neg[i]=this.bg[i+off]-this.base[i+off];
    write('negative',neg);
   }
   emitBand('raw',raw,3);
   if(stage.passes.length>1)this.shrinkBlock(stage.passes,b,raw.subarray(3*w*y,3*w*(y+b.h)),stage.active,write);
   else{emitBand('zone',stage.zone,1);emitBand('protect',stage.prot,1)}
   if(stage.boosts)this.boostBlock(b,starBlend.code,write);
   else if(items.length||blackMask){emitBand('boost',stage.boost,3);emitBand('mask',stage.mask,1)}
   mix.layers(E,haloPasses,b,()=>this.tileBase(b,bo,items,starBlend),
    (p,rgb)=>write(p.key,rgb),!!manifest);
   this.notify(Math.round(95*(y+b.h)/h),'准备 Photoshop 分层数据')
  }
  }
  guard();
  const outMeta={negative:starBlend.negative,plan:stage.plan,userCurves:stage.userCurves,starBlend:starBlend.name,boost:items.length,soft:softCount,blackMask,opacity:Math.round(bo.opacity*10000)/100,layers:bo.layers,boostBlend:bo.blendMode,softBlend:fo.blendMode,
   softLabel:modelLabels[fo.model]||'光学扩散'};
  if(stage.passes.length>1){
   outMeta.shrinks=filters.stage(this.current.o,1).flatMap((f,i)=>stage.passes[i].off?[]:[{name:f.name,key:'shrink-'+i,mask:'scope-'+i}]);
   outMeta.plan=outMeta.userCurves=null;
  }
  if(stage.boosts)outMeta.boosts=stage.boosts.map(({bo,layer},i)=>({name:layer.name,key:'boost-'+i,mask:'mask-'+i,
   boostBlend:bo.blendMode,layers:bo.layers,opacity:Math.round(bo.opacity*10000)/100}));
  if(hasLocalPasses)outMeta.halos=haloPasses.map(p=>({key:p.key,name:p.name,blend:mix.outputBlend(p,!!manifest)}));
  if(manifest)outMeta.edit=manifest.finish(this,outMeta);
  atomic(this.file('output.json'),JSON.stringify(outMeta));
  return {kind:'ps'}
 }
}
module.exports={Session,sweep,controls,grades,coreStyles,filterKeys:filters.keys,weightAtStar,nearestStar,cleanLocalMasks,...zones};
if(isMainThread&&require.main===module){
 let state,last='',tick=0;
 const notify=(percent,message)=>{
  if(message!==last||Date.now()-tick>160){emit({kind:'progress',percent,message});last=message;tick=Date.now()}
 };
 (async()=>{for await(const line of require('node:readline').createInterface({input:process.stdin})){ 
  try{
   const req=JSON.parse(line);
   if(req.cmd==='render'){
    if(!state)state=await Session.open(process.argv[2],notify);
    emit(await state.render(req.settings,req.restore));
   }else if(req.cmd==='draft')emit(await state.draft({...req.settings,rect:req.rect}));
   else if(req.cmd==='preset')emit(state.preset(req));
   else if(req.cmd==='inspect')emit(state.inspect(req));
   else if(req.cmd==='liveSoft')emit(await state.liveSoft({...req.settings,rect:req.rect}));
   else if(req.cmd==='liveMask')emit(state.liveMask(req));
   else if(req.cmd==='liveHits')emit(await state.liveHits(req.settings));
   else if(req.cmd==='liveCurve')emit(state.liveCurve(req));
   else if(req.cmd==='accept')emit({kind:'accepted',persistent:state.commitHistory()});
   else emit(state.export(req.cmd,req.track===true,req.cancelId,req.update===true))
  }catch(e){emit({kind:'error',message:String(e.message||e)})}
 }})();
}
