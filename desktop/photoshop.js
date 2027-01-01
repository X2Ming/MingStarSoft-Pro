// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Runs in Photoshop UXP. Receipts are opt-in so older desktop launchers and
// the original single-input and dual-input scripts keep their behavior.
// Local group receipts. The PSD only carries a short marker. The recipe is
// never recovered by display name, by relative layer order or by document ID alone.
function desktopReceiptStore(io,job){
 const valid=t=>typeof t==='string'&&/^[a-f0-9]{24}$/.test(t);
 const marker=l=>{const m=/\[(?:MSF|SS):([a-f0-9]{24})\]$/.exec(String(l.name));return m&&m[1]};
 const path=(t,k)=>{check(valid(t),'无效的结果组标识。');return job.links+'/'+t+'-'+k};
 const bytes=a=>new Uint8Array(a.buffer||a,a.byteOffset||0,a.byteLength);
 const fail='无法核验此结果组。选中原始输入层重新读取，再新建结果组。';
 function revision(t,i){
  if(i<1)return null;
  const file=path(t,i+'.json');let data;
  try{data=io.readFileSync(file,'utf8')}catch(e){return null}
  const r=JSON.parse(String(data));
  check(r&&r.v===1&&r.token===t&&r.version===i&&r.input&&Array.isArray(r.layers),fail);
  return r;
 }
 // The last bound version is a hint. Keep only one receipt in memory and
 // fetch older ones on demand after Photoshop Undo.
 function latest(t,start){
  let r=revision(t,start),next;
  while(r&&(next=revision(t,r.version+1)))r=next;
  return r;
 }
 function append(r){
  const name=path(r.token,r.version+'.json'),json=JSON.stringify(r);
  io.writeFileSync(name,json);
  check(String(io.readFileSync(name,'utf8'))===json,'未能保存本机结果记录。');
 }
 function profile(t,toJob){
  const a=path(t,'icc.bin'),b=job.dir+'/icc.bin';
  const data=io.readFileSync(toJob?a:b);
  check(data.byteLength>0&&data.byteLength<=16777216,'本机色彩配置记录不完整。');
  io.writeFileSync(toJob?b:a,bytes(data));
 }
 // A new Photoshop document may round full-range TIFF samples to 15+1 bits.
 // Keep only the signed +/- 1 residuals of affected bands on this computer.
 function pack(t,key,actual,wanted){
  const delta=new Uint8Array(Math.ceil(actual.length/4));let changed=false;
  for(let i=0;i<actual.length;i++){
   const d=wanted[i]-actual[i];
   if(!d)continue;
   check(d===1||d===-1,'新文档图层的数值变化超过 1 级，无法无损关联源图。');
   delta[i>>2]|=(d===1?1:2)<<((i&3)*2);changed=true;
  }
  if(changed)io.writeFileSync(path(t,key+'.fix'),delta);
  return changed;
 }
 function restore(patch,key,data){
  if(!patch||!patch.bands[key])return;
  const a=bytes(io.readFileSync(path(patch.token,key+'.fix')));
  check(a.length===Math.ceil(data.length/4),fail);
  for(let i=0;i<data.length;i++){
   const q=(a[i>>2]>>((i&3)*2))&3;
   if(q===1)data[i]++;
   else if(q===2)data[i]--;
   else if(q)throw Error(fail);
  }
 }
 return {valid,marker,fail,revision,latest,append,pack,restore,profile};
}
// Two rolling checks over all 16-bit samples detect raster edits in the host.
// Worker SHA-256 digests are computed independently over source and export data.
function desktopRasterTag(data){
 let a=0x811c9dc5,b=0x9e3779b9;
 for(let i=0;i<data.length;i++){
  const v=data[i];a=Math.imul(a^v,16777619);b=Math.imul(b+v,65599);
 }
 return (a>>>0).toString(16)+'-'+(b>>>0).toString(16);
}

async function starsoftDesktop(job,ctx){
 const io=require('fs'),file=n=>job.dir+'/'+n,read=n=>JSON.parse(String(io.readFileSync(file(n),'utf8')).replace(/^\uFEFF/,''));
 const save=(n,v)=>io.writeFileSync(file(n),JSON.stringify(v));
 const report=pct=>{try{io.writeFileSync(file('progress-'+job.id+'.txt'),String(Math.max(0,Math.min(100,Math.floor(pct)))))}catch(_){}};
 const bandSize=256,M=C.BlendMode;
 const store=job.links?desktopReceiptStore(io,job):null;
 let safeGroup=false;
 const checkJob=()=>{
  check(!ctx.isCancelled,'已取消。');
  check(String(io.readFileSync(file('active.txt'),'utf8')).replace(/^\uFEFF/,'').trim()===job.id,'此桌面任务已经结束。');
 };
 const full=l=>l.kind===C.LayerKind.NORMAL&&!l.isClippingMask&&Number(l.opacity)===100&&
  (l.fillOpacity==null||Number(l.fillOpacity)===100);
 const signature=l=>[String(l.blendMode),l.visible!==false,Number(l.fillOpacity==null?100:l.fillOpacity)];
 async function hasMask(l){
  if(typeof ps==='undefined'||!ps.action)return false;
  const [d]=await ps.action.batchPlay([{_obj:'get',_target:[{_ref:'layer',_id:l.id}]}],{});
  check(d&&d._obj!=='error','无法读取输入图层属性。');
  return Boolean(d.hasUserMask||d.hasVectorMask);
 }
 const pixelsOf=async(src,b,l,allowSparse)=>{
  const bx=b.x||0;
  const res=await getPixelsSafe(src,{documentID:src.doc.id,layerID:l.id,sourceBounds:{left:bx,top:b.y,width:b.w,height:b.h},componentSize:src.bitDepth,colorSpace:'RGB',applyAlpha:false});
  const im=res.imageData,out=new Uint16Array(3*b.w*b.h);
  check(im||allowSparse,'原图与背景必须铺满画布，请先盖印。');
  if(!im)return out;
  try{
   const n=im.components,ox=res.sourceBounds.left-bx,oy=res.sourceBounds.top-b.y;
   check((n===3||n===4)&&ox>=0&&oy>=0&&ox+im.width<=b.w&&oy+im.height<=b.h,'图层像素区域异常。');
   check(allowSparse||(im.width===b.w&&im.height===b.h),'请使用无透明边缘的整幅背景和原图。');
   const a=await im.getData(src.bitDepth===8?{chunky:true}:{chunky:true,fullRange:true});
   const m=src.bitDepth===8?257:1;
   if(n===3&&im.width===b.w&&im.height===b.h&&m===1){out.set(a);return out}
   if(n===4&&m===1&&im.width===b.w&&im.height===b.h&&!allowSparse){
    for(let j=0,i=0;j<a.length;j+=4){
     if(a[j+3]!==65535)throw Error('背景和原图中含有透明像素，请先处理透明边缘。');
     out[i++]=a[j];out[i++]=a[j+1];out[i++]=a[j+2];
    }
    return out;
   }
   for(let y=0,k=0;y<im.height;y++)for(let x=0;x<im.width;x++,k+=n){
    let j=3*((y+oy)*b.w+x+ox),alpha=n===4?a[k+3]*m/65535:1;
    check(allowSparse||alpha===1,'背景和原图中含有透明像素，请先处理透明边缘。');
    for(let c=0;c<3;c++)out[j+c]=Math.round(a[k+c]*m*alpha)
   }
   return out;
  }finally{im.dispose()}
 };
 function buffer(n,len){
  const a=io.readFileSync(file(n));
  check(a.byteLength===2*len,'数据不完整，请重新输出。');
  return new Uint16Array(a.buffer||a,a.byteOffset||0,len)
 }
 // Keep sibling boundaries so a nested star never picks another group's background.
 function layerTree(doc){
  const nodes=[];
  function visit(parent,owner){
   const row=Array.from(parent.layers).map(l=>({l,owner}));
   for(const n of row){
    n.row=row;nodes.push(n);
    if(n.l.kind===C.LayerKind.GROUP)visit(n.l,n);
   }
  }
  visit(doc,null);return nodes;
 }
 function sourceState(n,ownGroup){
  const state=signature(n.l);
  for(let p=n.owner;p;p=p.owner)if(p.l.id!==ownGroup)state.push([p.l.id,Number(p.l.opacity),...signature(p.l)]);
  return state;
 }
 async function transfer(src,meta,verify,linked=false,onRead=report){
  const doc=src.doc,layers=layerTree(doc);
  check(doc.id===meta.docId&&src.w===meta.w&&src.h===meta.h&&src.bitDepth===meta.depth&&src.profile===meta.profile,'文档已切换或属性已改变，请重新从 Photoshop 读取。');
  const hasSel=(()=>{try{return Boolean(doc.selection&&doc.selection.bounds)}catch(_){return false}})();
  check(!hasSel,'请先取消 Photoshop 选区。');
  for(const key of ['in','bg']){
   const node=layers.find(a=>a.l.id===meta[key+'Id']),l=node&&node.l;
   check(l&&full(l),'请使用填充和不透明度均为 100% 的像素图层，重新读取。');
   check(!await hasMask(l),key==='in'&&meta.mode==='stars'?
    '当前星层带有蒙版。请选同组的「原始星点」，或先在副本上应用蒙版。':
    '请先复制并应用输入层蒙版，或选择无蒙版的像素层。');
   if(verify||linked)check(JSON.stringify(meta[key+'State'])===JSON.stringify(sourceState(node,meta.ownGroup)),'输入层或所在组的状态已改变，请重新读取。');
   else meta[key+'State']=sourceState(node);
   if(linked)meta[key==='in'?'input':'background']=l.name;
   for(let y=0;y<src.h;y+=bandSize){
    checkJob();
    const b={x:0,y,w:src.w,h:Math.min(bandSize,src.h-y)};
    const a=await pixelsOf(src,b,l,key==='in'&&meta.mode==='stars'),name=key+'-'+y+'.bin';
    if(store&&meta.patch)store.restore(meta.patch,name,a);
    if(verify){
     const prev=buffer(name,a.length);
     for(let i=0;i<a.length;i++)if(a[i]!==prev[i])throw Error('输入图层的像素已修改。请重新读取，或改为新建文档。')
     report(10*((key==='bg'?1:0)+(y+b.h)/src.h));
    }else{
     io.writeFileSync(file(name),new Uint8Array(a.buffer,a.byteOffset,a.byteLength));
     onRead(50*((key==='bg'?1:0)+(y+b.h)/src.h));
    }
   }
  }
 }
 function alive(src){
  checkJob();
  check(app.activeDocument&&app.activeDocument.id===src.doc.id,'文档已切换，请重新读取。');
 }
 const modeOf=hs=>hs.blend==='subtract'?M.SUBTRACT:blendConst(hs.blend||'screen');
 async function raster(src,layer,expected,keep){
  const tags=[];
  for(let y=0;y<src.h;y+=bandSize){
   alive(src);
   const b={x:0,y,w:src.w,h:Math.min(bandSize,src.h-y)};
   if(keep&&keep[y/bandSize]){tags.push(keep[y/bandSize]);continue}
   const plane=await pixelsOf(src,b,layer,false);
   if(expected){
    const wanted=buffer(expected+'-'+y+'.bin',plane.length),tol=src.bitDepth===8?128:1;
    for(let i=0;i<plane.length;i++)if(Math.abs(plane[i]-wanted[i])>tol)
     throw Error('柔焦层写后校验失败，请检查图层状态。');
   }
   tags.push(desktopRasterTag(plane));
  }
  return tags.join('.');
 }
 function validatePlan(plan,hs){
  const edit=plan.edit;
  check(store&&edit&&edit.v===1&&edit.settings&&/^[0-9a-f]{64}$/.test(edit.source)&&
   /^[0-9a-f]{64}$/.test(edit.base)&&Array.isArray(edit.layers)&&edit.layers.length===hs.length&&
   new Set(edit.layers.map(l=>l.uid)).size===hs.length,'输出身份不完整，请重新准备分层数据。');
  for(let i=0;i<hs.length;i++){
   const p=edit.layers[i];
   check(p.key===hs[i].key&&p.blend===hs[i].blend&&/^(colour|halo(-\d+)?)$/.test(p.key)&&
    /^(main|cores|local:[0-9a-f]{64})$/.test(p.uid)&&/^[0-9a-f]{64}$/.test(p.digest),'输出配方与柔焦层不一致。');
  }
  return edit;
 }
 async function maskFlags(l){
  const [d]=await ps.action.batchPlay([{_obj:'get',_target:[{_ref:'layer',_id:l.id}]}],{});
  check(d&&d._obj!=='error','无法验证图层蒙版。');
  const keys=[];
  if(d.hasUserMask&&d.userMaskEnabled)keys.push('userMaskEnabled');
  if(d.hasVectorMask&&d.vectorMaskEnabled)keys.push('vectorMaskEnabled');
  return keys;
 }
 async function toggleMasks(l,keys,on){
  if(!keys.length)return;
  const to={_obj:'layer'};
  for(const key of keys)to[key]=on;
  const [d]=await ps.action.batchPlay([{_obj:'set',_target:[{_ref:'layer',_id:l.id}],to}],{});
  check(d&&d._obj!=='error','不能安全读取带蒙版的柔焦层，请改为新建结果组。');
  const now=await maskFlags(l);
  check(keys.every(k=>now.includes(k)===on),'蒙版状态未恢复，已中止。');
 }
 // Photoshop crops getPixels to the enabled mask's bounds even when
 // applyAlpha is false. Inspect the full raster in a discarded history state.
 async function measureManaged(src,rows,own){
  const map=new Map();
  for(const r of rows){
   const actual=own.get(r.id);
   check(actual.kind===C.LayerKind.NORMAL&&!actual.isClippingMask,store.fail);
   map.set(r.uid,{actual,keys:await maskFlags(actual)});
  }
  let sid;
  try{
   if(Array.from(map.values()).some(x=>x.keys.length))
    sid=await ctx.hostControl.suspendHistory({documentID:src.doc.id,name:'MingStarSoft Desktop · 核验蒙版下的像素'});
   for(const value of map.values()){
    alive(src);
    await toggleMasks(value.actual,value.keys,false);
    value.fp=await raster(src,value.actual);
   }
  }finally{
   if(sid!==undefined)await ctx.hostControl.resumeHistory(sid,false);
  }
  return map;
 }

 async function resolveResult(src,token,start=1){
  alive(src);
  const nodes=layerTree(src.doc);
  const roots=nodes.filter(n=>store.marker(n.l)===token);
  check(roots.length===1&&!roots[0].owner&&roots[0].l.kind===C.LayerKind.GROUP,store.fail);
  const g=roots[0].l,r=store.latest(token,start);
  check(r&&r.groupId===g.id&&r.input.w===src.w&&r.input.h===src.h&&
    r.input.profile===src.profile&&r.input.depth===src.bitDepth,store.fail);
  const own=new Map(Array.from(g.layers).map(l=>[l.id,l]));
  // Allow additional adjustment layers, masks, new opacity, names and stacking
  // order. Require the same actual members to still belong to this group.
  check(r.foundation.every(id=>own.has(id))&&r.layers.every(l=>own.has(l.id)),store.fail);
  const managed=await measureManaged(src,r.layers,own);
  for(let prev=r;prev;prev=store.revision(token,prev.version-1)){
   if(prev.groupId!==g.id||prev.source!==r.source||prev.base!==r.base||prev.layers.length!==managed.size)continue;
   if(prev.layers.every(l=>{
    const hit=managed.get(l.uid);
    return hit&&l.id===hit.actual.id&&l.fp===hit.fp&&modeOf(l)===hit.actual.blendMode;
   }))return {g,prev,managed,next:r.version+1};
  }
  throw Error('柔焦层的像素或混合模式已由外部修改。保留现有图层，请新建结果组。');
 }
 function bind(r,reading){
  const p={v:1,token:r.token,groupId:r.groupId,version:r.version,source:r.source};
  if(reading)save('ps-return.json',{...p,settings:r.settings});
  if(r.stamp)p.cache={stamp:r.stamp,base:r.base,bands:r.layers[0].bands};
  save('ps-link.json',p);
 }
 async function loadLinked(src,node){
  if(!store||!node)return null;
  const token=store.marker(node.l)||(node.owner&&store.marker(node.owner.l));
  if(!token)return null;
  const {prev}=await resolveResult(src,token);
  if(node.l.id!==prev.groupId&&!prev.layers.some(l=>l.id===node.l.id))return null;
  const meta={...prev.input,docId:src.doc.id,name:src.doc.name,dpi:Number(src.doc.resolution)||300,linked:true};
  await transfer(src,meta,false,true);
  if(prev.icc)store.profile(token,true);
  save('source.json',meta);bind(prev,true);
  return meta;
 }
 async function newInputs(src,meta,token,first,bg,groupId){
  const nodes=layerTree(src.doc);
  const patch={token,bands:{}};
  const recorded={...meta,docId:src.doc.id,name:src.doc.name,depth:src.bitDepth,profile:src.profile,
   inId:first.id,bgId:bg.id,input:first.name,background:bg.name,ownGroup:groupId,patch};
  for(const key of ['in','bg']){
   const node=nodes.find(n=>n.l.id===recorded[key+'Id']);
   check(node&&node.owner&&node.owner.l.id===groupId,store.fail);
   recorded[key+'State']=sourceState(node,groupId);
   for(let y=0;y<src.h;y+=bandSize){
    alive(src);
    const b={x:0,y,w:src.w,h:Math.min(bandSize,src.h-y)};
    const a=await pixelsOf(src,b,node.l,false),keyName=key+'-'+y+'.bin';
    if(store.pack(token,keyName,a,buffer(keyName,a.length)))patch.bands[keyName]=true;
   }
  }
  return recorded;
 }
 async function initialRecord(src,out,meta,edit,ids,first,bg,token){
  const input=first?await newInputs(src,meta,token,first,bg,out.id):meta;
  const layers=[];
  for(const desc of edit.layers){
   const l=ids.get(desc.key);
   check(l&&l.blendMode===modeOf(desc),'柔焦输出层混合模式异常。');
   layers.push({...desc,id:l.id,fp:await raster(src,l,desc.key)});
  }
  const foundation=Array.from(out.layers).filter(l=>!layers.some(h=>h.id===l.id)).map(l=>l.id);
  const r={...edit,token,groupId:out.id,input,foundation,layers,version:1};
  if(edit.icc)store.profile(token,false);
  check(!store.revision(token,1),'本机结果标记重复，请重试。');
  return r;
 }
 async function updateManaged(src,edit,put){
  const link=read('ps-link.json');
  check(link&&store.valid(link.token)&&link.source===edit.source,store.fail);
  const {prev,g,managed,next}=await resolveResult(src,link.token,link.version);
  check(link.groupId===g.id&&link.version===prev.version,'已在 Photoshop 中撤销或更新，请重新读取结果组。');
  check(!edit.parent||edit.parent===prev.stamp,'结果组已变化，请重新读取。');
  check(prev.base===edit.base,'缩星或强化层已变化。为保留手工调整，请新建结果组。');
  check(edit.layers.length===managed.size&&edit.layers.every(l=>managed.has(l.uid)),
   '柔焦分层结构已改变。为保留现有蒙版，请新建结果组。');
  const changes=[],layers=[];let bands=0;
  for(const desc of edit.layers){
   const target=managed.get(desc.uid),actual=target.actual;
   const old=prev.layers.find(l=>l.uid===desc.uid);
   const row={...desc,id:actual.id,fp:target.fp};
   layers.push(row);
   if(desc.digest===old.digest&&desc.blend===old.blend)continue;
   check(!actual.allLocked&&!actual.pixelsLocked,'柔焦层已锁定，请解锁或新建结果组。');
   // The full host raster was already verified. Leave unchanged stripes
   // untouched and reuse their tags in the post-write verification.
   const tags=target.fp.split('.');
   const keep=desc.bands.map((hash,i)=>old.bands&&old.bands[i]===hash?tags[i]:null);
   bands+=keep.filter(x=>!x).length;
   changes.push({actual,row,keys:target.keys,keep,repaint:desc.digest!==old.digest});
  }
  let sid,done=false;
  const r={...prev,version:next,settings:edit.settings,layers,stamp:edit.stamp};
  const changed=changes.length>0||JSON.stringify(prev.settings)!==JSON.stringify(edit.settings);
  try{
   alive(src);
   if(changes.length)sid=await ctx.hostControl.suspendHistory({documentID:src.doc.id,name:'MingStarSoft Desktop · 更新柔焦'});
   for(const {actual,row,keys,keep,repaint} of changes){
    alive(src);
    const visible=actual.visible,opacity=actual.opacity,fill=actual.fillOpacity;
    await toggleMasks(actual,keys,false);
    if(repaint)await put(actual,row.key,false,false,keep);
    alive(src);
    if(actual.blendMode!==modeOf(row))actual.blendMode=modeOf(row);
    if(actual.opacity!==opacity)actual.opacity=opacity;
    if(fill!=null&&actual.fillOpacity!==fill)actual.fillOpacity=fill;
    if(actual.visible!==visible)actual.visible=visible;
    check(actual.blendMode===modeOf(row)&&actual.visible===visible,'未能保留图层状态，已中止。');
    if(repaint)row.fp=await raster(src,actual,row.key,keep);
    await toggleMasks(actual,keys,true);
   }
   alive(src);
   if(changed)store.append(r);
   alive(src);done=true;
  }finally{
   if(sid!==undefined)await ctx.hostControl.resumeHistory(sid,done);
  }
  if(changed)bind(r,false);
  return {doc:src.doc.id,group:g.id,bands,updated:changes.length,kept:managed.size-changes.length};
 }

 async function labReadTile(src,{x,y,w,h}){
  const res=await getPixelsSafe(src,{documentID:src.doc.id,layerID:src.layer.id,sourceBounds:{left:x,top:y,width:w,height:h},colorSpace:'RGB',componentSize:src.bitDepth,applyAlpha:false});
  const im=res.imageData,bytes=new Uint16Array(w*h*3);
  try{
    if(!im||!im.width||!im.height)return {bytes,alpha:new Uint16Array(w*h),empty:true};
    const n=im.components,dx=res.sourceBounds.left-x,dy=res.sourceBounds.top-y;
    check((n===3||n===4)&&dx>=0&&dy>=0&&dx+im.width<=w&&dy+im.height<=h,'Photoshop 返回了异常像素范围。');
    const eight=(im.componentSize||src.bitDepth)===8,mul=eight?257:1;
    const raw=await im.getData(eight?{chunky:true}:{chunky:true,fullRange:true});
    check(raw.length===im.width*im.height*n,'Photoshop 返回的像素数据不完整。');
    let opaque=im.width===w&&im.height===h,empty=true;
    const alpha=n===4||!opaque?new Uint16Array(w*h):null;
    for(let row=0,i=0;row<im.height;row++){
      let p=(row+dy)*w+dx;
      for(let col=0;col<im.width;col++,i+=n,p++){
        const a=n===4?raw[i+3]*mul:65535;
        if(alpha)alpha[p]=a;
        if(a!==65535)opaque=false;
        if(!a)continue;
        empty=false;
        bytes[3*p]=raw[i]*mul;bytes[3*p+1]=raw[i+1]*mul;bytes[3*p+2]=raw[i+2]*mul;
      }
    }
    return {bytes,alpha:opaque?null:alpha,empty};
  }finally{if(im)im.dispose()}
 }
 // Single-source Lab transfer uses straight RGB and a separate alpha band.
 async function labSource(verify,photo=false){
  const src=commonDoc(),{doc,w,h}=src,selected=Array.from(doc.activeLayers);
  check(w>=8&&h>=8&&w<=65535&&h<=65535&&w*h<=320000000,'Lab 支持最小 8 × 8，最多 3.2 亿像素的图像。');
  check(selected.length===1,photo?'请在 Photoshop 单选一张完整的照片图层。':'在 Photoshop 中单选有星原图或盖印图层。');
  const layer=src.layer=selected[0],node=layerTree(doc).find(n=>n.l.id===layer.id);
  check(node&&full(layer)&&layer.visible&&layer.blendMode===M.NORMAL,'请选择可见、正常混合、填充和不透明度均为 100% 的像素层。');
  check(!await hasMask(layer),'图层有蒙版，请选择无蒙版的副本或盖印图层。');
  const hasSel=(()=>{try{return Boolean(doc.selection&&doc.selection.bounds)}catch(_){return false}})();
  check(!hasSel,'请先取消 Photoshop 选区。');
  const metaName=photo?'source.json':'lab-source.json';
  const meta=verify?read(metaName):{docId:doc.id,inId:layer.id,inState:sourceState(node),
   name:doc.name,input:layer.name,w,h,profile:src.profile,depth:src.bitDepth,dpi:Number(doc.resolution)||300,
   transparent:false,masked:[],blank:[]};
  if(verify)check(doc.id===meta.docId&&meta.inId===layer.id&&w===meta.w&&h===meta.h&&
    src.bitDepth===meta.depth&&src.profile===meta.profile&&meta.dpi===(Number(doc.resolution)||300)&&
    JSON.stringify(sourceState(node))===JSON.stringify(meta.inState),'文档或输入层已改变，请重新读取原图。');
  function storeBand(name,plane){
   if(!verify){io.writeFileSync(file(name),new Uint8Array(plane.buffer,plane.byteOffset,plane.byteLength));return}
   const original=buffer(name,plane.length);
   for(let i=0;i<plane.length;i++)if(plane[i]!==original[i])throw Error('原图像素或透明度已改变，请重新读取。');
  }
  for(let y=0;y<h;y+=bandSize){
   alive(src);
   const rows=Math.min(bandSize,h-y);
   const tile=await labReadTile(src,{x:0,y,w,h:rows});
   if(photo)check(!tile.alpha,'通用柔焦需要铺满画布的无透明度 RGB 图层，请使用盖印图层。');
   storeBand((photo?'in-':'lab-src-')+y+'.bin',tile.bytes);
   if(verify)check(Boolean(tile.alpha)===meta.masked.includes(y),'原图透明度已改变，请重新读取。');
   if(tile.alpha){
    storeBand('alpha-'+y+'.bin',tile.alpha);
    if(!verify){meta.transparent=true;meta.masked.push(y);if(tile.empty)meta.blank.push(y)}
   }
   report((verify?20:100)*(y+rows)/h);
  }
  check(meta.blank.length<Math.ceil(h/bandSize),'所选图层完全透明，请选择星空所在图层。');
  if(photo)Object.assign(meta,{mode:'photo',background:'',screen:false});
  if(!verify)save(metaName,meta);
  return {src,meta};
 }
 function photoTitle(out){
  check(out.photo&&Array.isArray(out.labels),'请先完成普通照片渲染。');
  return 'MingStarSoft · '+(out.labels.slice(0,4).join(' + ')||'通用柔焦');
 }
 async function photoWrite(){
  const out=read('output.json');
  const title=photoTitle(out);
  const {src}=await labSource(true,true),{doc,w,h}=src;
  const ctrl=ctx.hostControl,sid=await ctrl.suspendHistory({documentID:doc.id,name:'MingStarSoft · 通用柔焦'});
  let ok=false;
  try{
   alive(src);
   const layer=await doc.createLayer(C.LayerKind.NORMAL,{name:title,blendMode:M.NORMAL,opacity:100});
   await placeAboveAnchor(doc,layer,src.layer);
   for(let y=0;y<h;y+=bandSize){
    alive(src);
    const rows=Math.min(bandSize,h-y);
    await putRgbTileSafe(src,doc,layer.id,{x:0,y,w,h:rows},3,buffer('photo-'+y+'.bin',w*rows*3));
    report(20+80*(y+rows)/h);
   }
   alive(src);ok=true;
   return {docId:doc.id,layers:[title],linked:false};
  }finally{await ctrl.resumeHistory(sid,ok)}
 }
 async function labWrite(){
  const {folder,exact}=read('lab-apply.json');
  check(/^lab-result-[0-9a-f]{32}$/.test(folder),'无法识别 Lab 处理结果。');
  const data=read(folder+'/result.json'),p=data.params;
  check(!exact||(p.separate&&!p.unscreen),'精确重组需要线性减淡模式。');
  const {src,meta}=await labSource(true),{doc,w,h}=src;
  check(data.version===1&&JSON.stringify(data.region)===JSON.stringify([0,0,w,h]),'仅能写回完整的全图结果。');
  const blend=p.unscreen?'screen':'linearDodge',outputs=[];
  if(p.conv)outputs.push(['conv','InDeConv · '+(p.correctOnly?'仅校正':'星 '+p.ss+' · 非星 '+p.sn+' · 晕 '+p.ash),M.NORMAL]);
  if(p.noise)outputs.push(['noise','InDeNoise · 降噪 '+p.dn+' × '+p.iterations,M.NORMAL]);
  if(p.separate)outputs.push(['bg','InDeStars · 无星背景',M.NORMAL],['in','InDeStars · 星点 · '+blendLabel(blend),blendConst(blend)]);
  check(outputs.length,'没有可写入的 Lab 图层。');
  const ctrl=ctx.hostControl,sid=await ctrl.suspendHistory({documentID:doc.id,name:'MingStarSoft Lab · '+[p.conv?'反卷积':'',p.noise?'降噪':'',p.separate?'去星':''].filter(Boolean).join(' / ')});
  let ok=false,anchor=src.layer,k=0,created={},reply;
  try{
   for(const [plane,name,mode] of outputs){
    alive(src);
    const layer=await doc.createLayer(C.LayerKind.NORMAL,{name,blendMode:mode,opacity:100});
    await placeAboveAnchor(doc,layer,anchor);
    for(let y=0;y<h;y+=bandSize){
     alive(src);
     const rows=Math.min(bandSize,h-y),box={x:0,y,w,h:rows};
     if(meta.blank.includes(y))continue;
     const rgb=buffer(folder+(exact&&plane==='bg'?'/matched/':'/')+plane+'-'+y+'.bin',w*rows*3);
     if(!meta.masked.includes(y))await putRgbTileSafe(src,doc,layer.id,box,3,rgb);
     else{
      const alpha=buffer('alpha-'+y+'.bin',w*rows),rgba=new Uint16Array(w*rows*4);
      for(let i=0;i<alpha.length;i++)if(alpha[i]){
       rgba[4*i]=rgb[3*i];rgba[4*i+1]=rgb[3*i+1];rgba[4*i+2]=rgb[3*i+2];rgba[4*i+3]=alpha[i];
      }
      await putRgbTileSafe(src,doc,layer.id,box,4,rgba);
     }
     report(20+60*(k+(y+rows)/h)/outputs.length);
    }
    layer.blendMode=mode;layer.visible=plane==='bg'||k===outputs.length-1;
    created[plane]=layer;anchor=layer;k++;
   }
   if(meta.transparent)src.layer.visible=false;
   await ps.action.batchPlay([{_obj:'select',_target:[{_ref:'layer',_id:anchor.id}],makeVisible:false}],{});
   check(doc.activeLayers.length===1&&doc.activeLayers[0].id===anchor.id,'选择 Lab 输出层失败。');
   reply={docId:doc.id,layers:outputs.map(o=>o[1]),linked:false};
   if(p.separate&&!meta.transparent){
    // Recapture Photoshop's native 8/16-bit representation for later identity checks.
    const pair={docId:doc.id,name:doc.name,w,h,profile:src.profile,depth:src.bitDepth,dpi:meta.dpi,mode:'stars',
     inId:created.in.id,bgId:created.bg.id,input:created.in.name,background:created.bg.name,screen:Boolean(p.unscreen),
     lab:{version:1,engine:data.engine,params:p,original:meta.input,exact:Boolean(exact)}};
    await transfer(src,pair,false,false,v=>report(80+.19*v));
    save('source.json',pair);
    reply={...pair,layers:reply.layers,linked:true};
   }
   alive(src);report(100);ok=true;
  }finally{await ctrl.resumeHistory(sid,ok)}
  return reply;
 }

 async function readSource(){
  const src=commonDoc(),doc=src.doc,list=layerTree(doc),sel=Array.from(doc.activeLayers);
  check(src.w<=65535&&src.h<=65535&&src.w*src.h<=320000000,'支持最多 3.2 亿像素，单边上限 65535 像素。');
  const selected=list.filter(n=>sel.some(a=>a.id===n.l.id));
  if(store&&selected.length===1){
   const linked=await loadLinked(src,selected[0]);
   if(linked)return linked;
  }
  check(!selected.some(n=>/^星点柔焦/.test(n.l.name)),'当前选中的是柔焦输出层，请选中星点层，或同时选中有星原图与去星背景。');
  let pair=selected.map(n=>n.l);
  const starName=l=>l&&!/去星|starless|^星点柔焦|^星点强化/i.test(l.name)&&
   (/^(InDeStars.*星点|原始星点|银河[内外]星层|星点|星层|stars?\b)/i.test(l.name)||/(星点层?|星层|[_-\s]stars?)$/i.test(l.name));
  const star=l=>l&&(starName(l)||[M.SCREEN,blendConst('linearDodge')].includes(l.blendMode));
  const groupStar=n=>{
   for(let p=n&&n.owner;p;p=p.owner)
    if(/^星点分层塑型组/.test(p.l.name)||[M.SCREEN,blendConst('linearDodge')].includes(p.l.blendMode))return p.l;
   return null;
  };
  const ownerOf=l=>groupStar(selected.find(n=>n.l.id===l.id));
  const isStar=l=>star(l)||Boolean(ownerOf(l));
  if(pair.length===2&&!isStar(pair[0])&&isStar(pair[1]))pair.reverse();
  const findBottom=async node=>{
   for(let n=node;n;n=n.owner){
    if(n.owner&&/^星点分层塑型组/.test(n.owner.l.name))continue;
    for(const {l} of n.row.slice(n.row.indexOf(n)+1)){
     if(l.visible&&full(l)&&l.blendMode===M.NORMAL&&!star(l)&&!await hasMask(l))return l;
    }
   }
   return null;
  };
  const isDarkStars=async(top,bottom)=>{
   if(src.w<16||src.h<16)return false;
   const pw=Math.min(64,src.w),ph=Math.min(64,src.h);
   const xs=Array.from(new Set([.2,.5,.8].map(t=>Math.round(t*(src.w-pw)))));
   const ys=Array.from(new Set([.2,.5,.8].map(t=>Math.round(t*(src.h-ph)))));
   let dark=0,belowBg=0,litBg=0,n=0;
   for(const y of ys)for(const x of xs){
    const pb={x,y,w:pw,h:ph};
    const sa=await pixelsOf(src,pb,top,true),sb=await pixelsOf(src,pb,bottom,true);
    for(let i=0;i<sa.length;i+=3){
     n++;
     const aSum=sa[i]+sa[i+1]+sa[i+2],bSum=sb[i]+sb[i+1]+sb[i+2];
     if(sa[i]<900&&sa[i+1]<900&&sa[i+2]<900)dark++;
     if(bSum>2400){litBg++;if(aSum+1200<bSum)belowBg++;}
    }
   }
   return n>0&&dark>n*0.75&&litBg>n*0.15&&belowBg>litBg*0.75;
  };
  let darkStarDetected=false;
  if(sel.length===1&&pair.length===1&&isStar(pair[0])){
   const bottom=await findBottom(selected[0]);
   if(bottom)pair.push(bottom);
  }else if(sel.length===1&&pair.length===1&&full(pair[0])&&pair[0].blendMode===M.NORMAL&&!/去星|starless|^背景$|^background$/i.test(pair[0].name)){
   const bottom=await findBottom(selected[0]);
   if(bottom&&await isDarkStars(pair[0],bottom)){pair.push(bottom);darkStarDetected=true;}
   else if(list.length===2)pair=list.map(n=>n.l);
  }else if(sel.length===1&&list.length===2)pair=list.map(n=>n.l);
  check(pair.length===2&&pair.every(full),'请选中有星原图和去星背景两个像素层，或单选星点层（滤色 / 线性减淡，或黑底星点层）。单选时请让下方的去星背景可见。');
  let mode=(isStar(pair[0])||darkStarDetected)?'stars':'pair';
  check(pair[1].blendMode===M.NORMAL,'背景请用正常混合模式。');
  src.starry=pair[0];src.starless=pair[1];
  if(mode==='stars')check([M.NORMAL,M.SCREEN,blendConst('linearDodge')].includes(pair[0].blendMode),'星点层仅支持正常、滤色或线性减淡。');
  if(mode==='pair'){
   check(pair[0].blendMode===M.NORMAL,'两张输入图需要正常混合模式。');
   await identifyPair(src,ctx);
   check(src.pairCertain,'无法确定哪张是有星原图。请用桌面窗口依次打开原图和去星 TIFF。');
   if(await isDarkStars(src.starry,src.starless))mode='stars';
  }
  const inStarGroup=ownerOf(src.starry);
  const meta={docId:doc.id,name:doc.name,w:src.w,h:src.h,profile:src.profile,depth:src.bitDepth,mode,dpi:Number(doc.resolution)||300,
    screen:mode==='stars'&&(src.starry.blendMode===M.SCREEN||Boolean(inStarGroup&&inStarGroup.blendMode===M.SCREEN)),inId:src.starry.id,bgId:src.starless.id,input:src.starry.name,background:src.starless.name};
  await transfer(src,meta,false);save('source.json',meta);
  return meta
 }
 async function writeResult(newDoc,testing){
  const meta=read('source.json'),plan=read('output.json');
  checkJob();
  const photo=meta.mode==='photo';
  check(photo===Boolean(plan.photo)&&(!photo||newDoc),'输出类型与工程不一致，请重新渲染。');
  const title=photo?photoTitle(plan):null;
  report(1);
  let doc=null,src,done=false,sid,result,record;
  const shrinks=Array.isArray(plan.shrinks)?plan.shrinks:null;
  const boosts=Array.isArray(plan.boosts)?plan.boosts:plan.boost||plan.blackMask?[plan]:[];
  const custom=Boolean(plan.userCurves&&(plan.userCurves.outer||plan.userCurves.inner));
  const blend=plan.starBlend||(meta.screen?'screen':'linearDodge');
  const subtract=plan.negative&&blend!=='screen';
  const haloSpecs=Array.isArray(plan.halos)&&plan.halos.length
   ?plan.halos
   :(plan.soft?[{key:'halo',name:'星点柔焦 · '+(plan.softLabel||'光学扩散'),blend:plan.softBlend||'screen'}]:[]);
  const updating=job.action==='update';
  const edit=store&&plan.edit&&!testing?validatePlan(plan,haloSpecs):null;
  check(updating||!edit||!edit.parent,'请先准备完整分层数据。');
  check(!updating||edit,'缺少更新所需的结果组关联。');
  const token=edit&&!updating?String(job.id).replace(/-/g,'').slice(0,24):null;
  if(token)check(store.valid(token),'结果组标识错误。');
  const totalPlanes=photo?1:updating?Math.max(1,haloSpecs.length):(edit&&newDoc?1:0)+(shrinks?2+2*shrinks.length:custom?4:5)+(subtract?1:0)+2*boosts.length+haloSpecs.length;
  const basePct=newDoc?5:20,spanPct=95-basePct;
  let donePlanes=0;
  try{
   if(newDoc){
    const wantProfile=meta.profile||SRGB_PROFILE;
    doc=await app.createDocument({name:'MingStarSoft Desktop',width:meta.w,height:meta.h,resolution:meta.dpi||300,mode:'RGBColorMode',fill:'black',colorProfileName:wantProfile});
    if(doc.bitsPerChannel!==C.BitsPerChannelType.SIXTEEN)doc.bitsPerChannel=C.BitsPerChannelType.SIXTEEN;
    src=commonDoc();
    check(src.doc.id===doc.id&&src.w===meta.w&&src.h===meta.h&&src.bitDepth===16,'新建的 16 位文档与工程不匹配，已停止导出。');
    check(src.profile===wantProfile,'无法按源配置文件创建文档。');
   }else{
    src=commonDoc();doc=src.doc;
    await transfer(src,meta,true)
   }
   const {w,h}=src;
   async function select(l){
    const [r]=await ps.action.batchPlay([{_obj:'select',_target:[{_ref:'layer',_id:l.id}],makeVisible:false}],{});
    check(r&&r._obj!=='error','选中结果层失败。')
   }
   async function put(l,key,mask=false,invert=false,keep=null){
    for(let y=0;y<h;y+=bandSize){
     if(keep&&keep[y/bandSize])continue;
     alive(src);
     const b={x:0,y,w,h:Math.min(h-y,bandSize)},buf=buffer(key+'-'+y+'.bin',w*b.h*(mask?1:3));
     if(!mask){await putRgbTileSafe(src,doc,l.id,b,3,buf);}
     else{
      if(invert)for(let j=0;j<buf.length;j++)buf[j]=65535-buf[j];
      const options={width:w,height:b.h,components:1,componentSize:src.bitDepth,chunky:true,colorSpace:'Grayscale',colorProfile:''};
      if(src.bitDepth===16)options.fullRange=true;
      const im=await imaging.createImageDataFromBuffer(src.bitDepth===16?buf:Uint8Array.from(buf,x=>Math.round(x/257)),options);
      try{await imaging.putLayerMask({documentID:doc.id,layerID:l.id,kind:'user',imageData:im,targetBounds:{left:0,top:y},replace:y===0})}finally{im.dispose()}
     }
     report(basePct+spanPct*((donePlanes+(y+b.h)/h)/totalPlanes));
    }
    donePlanes++;
   }
   async function layer(name,key,mode){
    const old=doc.layers[0];await select(old);
    const l=await doc.createLayer(C.LayerKind.NORMAL,{name});
    if(doc.layers[0].id!==l.id)await l.move(old,C.ElementPlacement.PLACEBEFORE);
    check(doc.layers[0].id===l.id,'无法定位输出层。');
    await select(l);await put(l,key);l.blendMode=mode;return l
   }
   async function group(name,kids,mode){
    const g=await doc.createLayerGroup({name,blendMode:mode,fromLayers:kids});
    g.blendMode=mode;g.visible=true;await select(g);return g
   }
   checkJob();
   if(updating){
    safeGroup=true;
    return await updateManaged(src,edit,put);
   }
   sid=await ctx.hostControl.suspendHistory({documentID:doc.id,name:title||'MingStarSoft Desktop · 分层返回'});
   if(photo){
    await layer(title,'photo',M.NORMAL);
    alive(src);
    done=true;
    return {docId:doc.id,layers:[title],linked:false};
   }
   const first=edit&&newDoc?await layer(meta.mode==='stars'?'原始星点 · 输入备份':'有星原图 · 输入备份','in',M.NORMAL):null;
   const bg=await layer('去星背景 · 快照','bg',M.NORMAL);
   const negative=subtract?await layer('背景差值校正 · 减去','negative',M.SUBTRACT):null;
   if(negative)check(M.SUBTRACT&&negative.blendMode===M.SUBTRACT,'无法创建减去校正层，已撤销。');
   const raw=await layer('原始星点','raw',M.NORMAL);
   let shape;
   if(shrinks){
    const base=await raw.duplicate();base.name='缩星输入';base.visible=true;
    const rows=[base,raw];
    for(const spec of shrinks){
     const adjusted=await layer(spec.name,spec.key,M.NORMAL);
     await put(adjusted,spec.mask,true);
     rows.unshift(adjusted);
    }
    shape=await group('分区缩星 · '+blendLabel(blend),rows,blendConst(blend));
    raw.visible=false;
   }else{
   const outer=await raw.duplicate();outer.name='银河外星层 · 强缩星与曲线';
   const inner=await outer.duplicate();inner.name='银河内星层 · 轻缩星保中星';
   // With a custom curve, mix the raw stars back ONCE above both adjusted
   // regions. For protection weight q this yields (1-q)*raw + q*user(auto(raw)).
   const restore=custom?await inner.duplicate():null;
   if(restore)restore.name='星点保护 · 原始亮度';
   shape=await group('星点分层塑型组 · '+blendLabel(blend),restore?[restore,inner,outer,raw]:[inner,outer,raw],blendConst(blend));
   raw.visible=false;outer.visible=true;inner.visible=true;
   if(restore){restore.visible=true;await put(restore,'protect',true,true)}
   await put(inner,'zone',true);
   for(const [l,key,label] of [[outer,'outer','银河外'],[inner,'inner','银河内']]){
    const curve=await addClippedCurves(doc,l,'缩星曲线 · '+label);
    check(curve&&curve.isClippingMask,'创建剪贴曲线失败。');
    await setNaturalCurve(curve,plan.plan[key]);
    if(!restore)await put(curve,'protect',true);
    const uc=plan.userCurves&&plan.userCurves[key];
    if(uc&&uc.length>=2){
     const uCurve=await addClippedCurves(doc,curve,'自定义曲线 · '+label);
     check(uCurve&&uCurve.isClippingMask,'创建自定义剪贴曲线失败。');
     await setNaturalCurve(uCurve,uc);
    }
   }
   }
   const kids=negative?[shape,negative,bg]:[shape,bg];
   if(first)kids.push(first);
   for(const spec of boosts){
    const mode=spec.boostBlend||'screen',count=spec.layers||2;
    check(Number.isInteger(count)&&count>=1&&count<=10,'强化叠层数不正确。');
    const stamp=await layer('星点强化 · 星核',spec.key||'boost',blendConst(mode)),stack=[stamp];
    for(let i=2;i<=count;i++){
     const copy=await stack[0].duplicate();copy.name='星点强化 · 叠层 '+i;stack.unshift(copy)
    }
    const boost=await group((spec.name||'星点强化组')+' · '+count+'层 · '+blendLabel(mode),stack,M.PASSTHROUGH||'passThrough');
    boost.opacity=spec.opacity;await put(boost,spec.mask||'mask',true);kids.unshift(boost)
   }
   const managed=new Map();
   for(const hs of haloSpecs){
    const mode=modeOf(hs);
    const result=await layer(hs.name||'星点柔焦 · 光学扩散',hs.key||'halo',mode);
    if(hs.blend==='subtract')check(mode&&result.blendMode===mode,'无法创建星核保色层，已撤销。');
    managed.set(hs.key,result);kids.unshift(result);
   }
   const out=await group('MingStarSoft Desktop · D'+(token?' [MSF:'+token+']':''),kids,M.NORMAL);
   if(first)first.visible=false;
   // Explicitly hide backup raw star layer via ActionManager after all grouping is finalized
   const rawKid=Array.from(shape.layers).find(l=>l.id===raw.id||l.name==='原始星点');
   if(rawKid){
    rawKid.visible=false;
    await ps.action.batchPlay([{_obj:'hide',null:[{_ref:'layer',_id:rawKid.id}]}],{});
   }
   const ids=Array.from(out.layers).map(l=>l.id);
   check(ids.length===kids.length&&kids.every((l,i)=>l.id===ids[i]),'输出层次已变化。');
   if(edit){
    check(store.marker(out)===token,'结果组标记未能写入。');
    record=await initialRecord(src,out,meta,edit,managed,first,bg,token);
    alive(src);store.append(record);
   }
   result={doc:doc.id,group:out.id,layers:Array.from(out.layers).map(l=>l.name),branch:shape.layers.length};
   report(99);
   checkJob();
   done=true;
  }finally{
   try{if(sid!==undefined)await ctx.hostControl.resumeHistory(sid,done)}
   finally{if(newDoc&&doc&&(!done||testing))await doc.closeWithoutSaving()}
  }
  if(record&&!newDoc)bind(record,false);
  return result
 }
 try{
  checkJob();
  check(['photo-read','photo-write','lab-read','lab-write','read','new','test','write','update'].includes(job.action),'未知 Photoshop 操作。');
  const result=job.action==='photo-read'?(await labSource(false,true)).meta:
   job.action==='photo-write'?await photoWrite():job.action==='lab-read'?(await labSource(false)).meta:
   job.action==='lab-write'?await labWrite():job.action==='read'?await readSource():await writeResult(job.action==='new'||job.action==='test',job.action==='test');
  save('reply-'+job.id+'.json',{ok:true,result})
 }catch(e){save('reply-'+job.id+'.json',{ok:false,safeGroup:safeGroup&&!ctx.isCancelled,message:errorText(e),detail:(e.stack||'').split('\n').slice(0,2).join(' ')})}
}
await starsoftDesktop(DESKTOP_REQUEST,require('uxp').script.executionContext);
