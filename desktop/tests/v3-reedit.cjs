// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
// Execute the real UXP handler against an in-memory document, including rollback.
const a=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto'),os=require('node:os');
const {makeSky}=require('./sky.cjs'),{Session,grades}=require('../worker.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'ps-link-')),links=path.join(root,'links');
process.env.STARSOFT_DATA_ROOT=path.join(root,'cache');
fs.mkdirSync(links);const source=path.join(root,'input');makeSky(source);
const w=640,h=480,rgb=()=>new Uint16Array(w*h*3),profile='sRGB IEC61966-2.1';
const checksum=p=>crypto.createHash('sha256').update(p).digest('hex');
const readPlane=(dir,k)=>new Uint16Array(Buffer.concat([0,256].map(y=>fs.readFileSync(path.join(dir,k+'-'+y+'.bin')))).buffer.slice(0,w*h*6));
const fw=fs.readFileSync(path.join(__dirname,'../photoshop.js'),'utf8').split('await starsoftDesktop(DESKTOP_REQUEST')[0];
const flat=layers=>layers.flatMap(l=>[l,...flat(l.layers||[])]);
const C={LayerKind:{NORMAL:'normal',GROUP:'group'},BlendMode:{NORMAL:'normal',SCREEN:'screen',SUBTRACT:'subtract',PASSTHROUGH:'passThrough'},BitsPerChannelType:{SIXTEEN:16},ElementPlacement:{PLACEBEFORE:'before'}};
let id=10,doc,writes=[],since=0,fault='',simulatePrecision=false;
function layer(name,kind='normal'){
 return {name,id:++id,kind,visible:true,fillOpacity:100,opacity:100,blendMode:'normal',data:rgb(),
  async duplicate(){const copy={...this,data:this.data.slice(),id:++id};doc.layers.unshift(copy);return copy},
  async move(){throw Error('unexpected move')}};
}
function newDoc(){
 const bg=layer('背景'),input=layer('星野原图');
 input.data.set(readPlane(source,'in'));bg.data.set(readPlane(source,'bg'));
 doc={id:++id,name:'sample.psd',resolution:300,layers:[input,bg],activeLayers:[input,bg],
  async createLayer(k,{name}){const l=layer(name,k);this.layers.unshift(l);return l},
  async createLayerGroup({name,blendMode,fromLayers}){
   const g={...layer(name,'group'),blendMode,layers:[...fromLayers]};
   this.layers=[g,...this.layers.filter(l=>!fromLayers.includes(l))];return g;
  },async closeWithoutSaving(){this.closed=true}};
 return doc;
}
const app={get activeDocument(){return doc},async createDocument(){newDoc();doc.layers=[layer('Background')];doc.name='MingStarSoft Desktop';return doc}};
const list=()=>flat(doc.layers),find=n=>list().find(l=>l.id===n);
let snapshot,undo=[],rollbacks=0;
const ctx={isCancelled:false,hostControl:{
 async suspendHistory({documentID,name}){a.equal(documentID,doc.id);if(!name.includes('核验'))since++;snapshot=list().map(l=>[l,l.data.slice(),l.visible,l.opacity,l.blendMode,l.name,l.disabled]);return since},
 async resumeHistory(n,commit){a.equal(n,since);if(commit)undo.push(snapshot);else{if(fault&&writes.length)rollbacks++;revert(snapshot)}}
}};
function revert(state){for(const [l,data,visible,opacity,blendMode,name,disabled] of state)Object.assign(l,{data,visible,opacity,blendMode,name,disabled})}
const env={require:n=>n==='fs'?fs:{},app,C,SRGB_PROFILE:profile,
 check:(ok,msg)=>{if(!ok)throw Error(msg)},commonDoc:()=>({doc,w,h,bitDepth:16,profile}),
 blendConst:b=>b,blendLabel:b=>b,identifyPair:async src=>{src.pairCertain=true},errorText:e=>e.message,
 ps:{action:{batchPlay:async([q])=>{const ref=q._target?.[0]||q.null?.[0],l=find(ref?._id);
  if(q._obj==='select')doc.activeLayers=[l];
  if(q._obj==='hide')l.visible=false;
  if(q._obj==='set'&&q.to.userMaskEnabled!=null)l.disabled=!q.to.userMaskEnabled;
  return [{_obj:'ok',hasUserMask:!!l?.brush,userMaskEnabled:!l?.disabled}];
 }}},
 getPixelsSafe:async(_s,q)=>{
  const l=find(q.layerID),{left:x,top:y,width:W,height:H}=q.sourceBounds;
  const data=new Uint16Array(W*H*3);
  for(let j=0;j<H;j++){const i=3*((y+j)*w+x);data.set(l.data.subarray(i,i+3*W),3*j*W)}
  if(l.brush&&!l.disabled)data.fill(0,0,128);
  return {sourceBounds:q.sourceBounds,imageData:{width:W,height:H,components:3,async getData(){return data},dispose(){}}};
 },
 putRgbTileSafe:async(_s,d,n,b,c,p)=>{
  a.equal(d.id,doc.id);const l=find(n);
  l.data.set(simulatePrecision?Uint16Array.from(p,x=>Math.min(65535,2*Math.round(x/2))):p,3*b.y*w);
  writes.push(n);
  if(fault==='error')throw Error('injected write failure');
  if(fault==='cancel')ctx.isCancelled=true;
 },
 imaging:{async createImageDataFromBuffer(){return {dispose(){}}},async putLayerMask(){}},
 addClippedCurves:async(_d,_l,name)=>({...layer(name,'curve'),isClippingMask:true}),setNaturalCurve:async()=>{}
};
const bridge=Function(...Object.keys(env),fw+';return starsoftDesktop')(...Object.values(env));
const json=(dir,n)=>JSON.parse(fs.readFileSync(path.join(dir,n),'utf8'));
async function run(dir,action,expect=true){
 fs.mkdirSync(dir,{recursive:true});
 const token=crypto.randomUUID().replaceAll('-','');
 fs.writeFileSync(path.join(dir,'active.txt'),token);writes=[];ctx.isCancelled=false;
 await bridge({dir,id:token,links,action},ctx);
 const r=json(dir,'reply-'+token+'.json');
 a.equal(r.ok,expect,action+' '+JSON.stringify(r).slice(0,350));
 if(!expect){console.log('refused',action,r.message);return r}
 return r.result;
}
const lens=i=>({amount:grades[i-1][0],size:grades[i-1][1],swell:grades[i-1][2],model:2});
const point={kind:'point',id:'main1',name:'局部',source:'inherit',cx:160.5/w,cy:120.5/h,rx:.035,ry:.035,lm:100,chr:100,df:0,polarity:'replace',...lens(4)};
const opts=(op,extra={})=>({shrink:25,boost:40,soft:50,range:112,sat:100,step:3,manual:true,gpu:false,
 detail:{inner:25,outer:25,profile:2,coreStyle:1,opacity:40,core:115,keep:55,...lens(2),...extra},
 localMasks:[{...point,op},{...point,id:'add',cx:480.5/w,polarity:'add',op:47,smode:0,...lens(1)}]});
async function plan(s,n,extra){
 await s.render(opts(n,extra));s.export('ps',true,'',fs.existsSync(s.file('ps-link.json')));const p=json(s.folder,'output.json');
 a.ok(p.edit&&p.edit.v===1&&p.edit.source===s.sourceHash,'missing edit receipt');
 return p.edit;
}
async function restore(dir,op){
 const session=await Session.open(dir);await session.render({},true);
 a.equal(session.current.o.localMasks[0].op,op,'restore exact group recipe');
 return session;
}
(async()=>{
 newDoc();
 const dir=path.join(root,'first'),input=doc.layers[0],bg=doc.layers[1];
 const meta=await run(dir,'read');
 a.equal(meta.mode,'pair');const s=await Session.open(dir),first=await plan(s,0);
 a.equal(first.layers.length,2);
 await run(dir,'write');
 const g=doc.layers[0],halos=g.layers.filter(l=>l.name.startsWith('星点柔焦'));
 a.match(g.name,/^MingStarSoft Desktop · D \[MSF:[a-f0-9]{24}\]$/);
 a.equal(halos.length,2);a.ok(fs.existsSync(s.file('ps-link.json')));
 const main=halos.find(l=>l.name.includes('全局')),other=halos.find(l=>l!==main);
 a.ok(main&&other);main.visible=false;main.opacity=73;main.brush=[1,28,39,255];main.name='用户给柔焦改名';
 const adj=layer('我的曲线','curves');g.layers.splice(1,0,adj);
 const order=g.layers.map(l=>l.id),keep=checksum(other.data),initial=checksum(main.data);
 const checkUser=()=>{
  a.deepEqual(g.layers.map(l=>l.id),order);a.equal(checksum(other.data),keep);
  a.equal(main.name,'用户给柔焦改名');a.equal(main.opacity,73);a.equal(main.visible,false);
  a.deepEqual(main.brush,[1,28,39,255]);a.ok(!main.disabled);a.equal(g.layers[1],adj);
 };
 const second=await plan(s,50);a.equal(first.base,second.base);
 a.notEqual(first.layers[0].digest,second.layers[0].digest);
 a.equal(first.layers[1].digest,second.layers[1].digest);
 // A Save As or source rename preserves the same document, IDs and pixels.
 input.name='重命名的原图';bg.name='重命名的去星';doc.name='new-title.psd';
 const initialSteps=undo.length;
 const r=await run(dir,'update');a.equal(r.updated,1);a.equal(main.blendMode,'screen');
 a.equal(writes.length,r.bands);a.ok(writes.length>=1&&writes.every(id=>id===main.id));a.equal(undo.length,initialSteps+1);checkUser();
 const half=checksum(main.data);a.notEqual(half,initial);
 a.equal((await run(dir,'update')).updated,0);a.equal(writes.length,0);a.equal(undo.length,initialSteps+1);
 await plan(s,100);
 for(const failure of ['cancel','error']){
  fault=failure;await run(dir,'update',false);fault='';
  a.equal(checksum(main.data),half);checkUser();
 }
 a.equal(rollbacks,2);
 a.equal((await run(dir,'update')).updated,1);a.ok(writes.length>=1&&writes.every(n=>n===main.id));checkUser();
 a.notEqual(checksum(main.data),half);
 // Photoshop Undo must re-bind the recipe which matches the actual raster.
 revert(undo.pop());a.equal(checksum(main.data),half);
 doc.id++;doc.name='saved-again.psd';doc.activeLayers=[main];
 await run(dir,'update',false);a.equal(writes.length,0);
 const follow=path.join(root,'follow');
 const back=await run(follow,'read');a.equal(back.inId,input.id);a.equal(back.bgId,bg.id);
 const t=await restore(follow,50);
 await plan(t,0);a.equal((await run(follow,'update')).updated,1);a.equal(checksum(main.data),initial);
 a.equal(main.blendMode,'screen');checkUser();
 console.log('PASS Photoshop pair, group, mask, hidden, opacity, order, rename, no-op, 3 updates, undo, rollback and exact restore');
 const fail=async(change,repair)=>{
  const before=since;change();await run(follow,'update',false);a.equal(since,before);a.equal(writes.length,0);repair();checkUser();
 };
 await plan(t,100);
 await fail(()=>input.data[0]++,()=>input.data[0]--);
 await fail(()=>bg.opacity=42,()=>bg.opacity=100);
 await fail(()=>bg.brush=[0],()=>delete bg.brush);
 await fail(()=>main.data[0]++,()=>main.data[0]--);
 await fail(()=>main.id+=300,()=>main.id-=300);
 await fail(()=>main.blendMode='normal',()=>main.blendMode='screen');
 await fail(()=>doc.layers.unshift({...g,id:++id,layers:[]}),()=>doc.layers.shift());
 const label=g.name;await fail(()=>g.name='Changed',()=>g.name=label);
 await plan(t,100,{smode:1});a.equal((await run(follow,'update')).updated,1);
 a.equal(main.blendMode,'linearDodge');checkUser();
 await plan(t,100,{outer:74});await run(follow,'update',false);a.equal(writes.length,0);
 await run(follow,'write');a.notEqual(doc.layers[0],g);checkUser();
 const safe=doc.layers[0];doc.activeLayers=[g];
 await run(path.join(root,'older'),'read');a.equal(doc.layers[0],safe);
 console.log('PASS ambiguous group, stale layers, source content and settings, safe new group');
 // Simulate TIFF -> Photoshop 15+1 bit storage. The local correction must
 // recover the original data and ICC bytes without putting a star table in PSD.
 const tif=path.join(root,'tif');makeSky(tif);fs.writeFileSync(path.join(tif,'icc.bin'),Buffer.from('local ICC fixture'));
 const z=await Session.open(tif);await plan(z,50);simulatePrecision=true;
 await run(tif,'new');
 const newG=doc.layers[0];
 a.match(newG.name,/\[MSF:[a-f0-9]{24}\]$/);
 // Verify backward-compatible re-read of legacy [SS:...] group markers.
 newG.name=newG.name.replace('[MSF:','[SS:');
 doc.activeLayers=[newG];
 const next=path.join(root,'from-tif');
 await run(next,'read');const tt=await restore(next,50);
 a.equal(z.sourceHash,tt.sourceHash);await plan(tt,100);
 a.equal((await run(next,'update')).updated,1);
 a.ok(writes.length>=1&&new Set(writes).size===1);
 console.log('PASS TIFF local precision recovery, ICC, exact anchor identity, localized update',root);
})().catch(e=>{console.error(e);process.exitCode=1});
