// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Standalone local QA code appended to the compiled production handler.
async function desktopNativeCheck(cfg,ctx){
 const io=require('fs'),base=cfg.root+'/',start=Date.now(),report={real:cfg.real,steps:[],good:false,closed:false};
 const save=()=>io.writeFileSync(base+'native.json',JSON.stringify(report));
 const oldIds=Array.from(app.documents).map(d=>d.id);
 let doc=null,g=null,main=null,count=0;
 const note=(what,details)=>{report.steps.push({what,details,ms:Date.now()-start});save()};
 const ensure=()=>check(doc&&doc.id===app.activeDocument.id&&!oldIds.includes(doc.id),'QA document has changed');
 const read=n=>JSON.parse(String(io.readFileSync(base+n,'utf8')));
 const copy=(from,to,keys)=>{for(const k of keys)io.writeFileSync(base+to+'/'+k+'.json',JSON.stringify(read(from+'/'+k+'.json')))};
 const run=async(slot,action,cancel=false)=>{
  if(action!=='new')ensure();
  const dir=base+slot,id=cfg.id.slice(0,26)+('000000'+(++count)).slice(-6);
  const job={dir,id,action,links:base+'links'};
  let writing=false,checks=0;
  const mockCancel={
   get isCancelled(){return ctx.isCancelled||(writing&&++checks>2)},
   hostControl:{
    async suspendHistory(q){writing=q.name.includes('更新柔焦');return await ctx.hostControl.suspendHistory(q)},
    async resumeHistory(sid,done){writing=false;return await ctx.hostControl.resumeHistory(sid,done)}
   }
  };
  io.writeFileSync(dir+'/active.txt',id);
  await starsoftDesktop(job,cancel?mockCancel:ctx);
  const r=read(slot+'/reply-'+id+'.json');
  if(cancel){
   check(!r.ok&&String(r.message).includes('取消'),'Expected cancellation, received '+JSON.stringify(r));
   note('rolled back',r.message);return;
  }
  check(r.ok,action+' '+r.message+' '+r.detail);
  note(action,{slot,doc:r.result.doc||r.result.docId,group:r.result.group,updated:r.result.updated,kept:r.result.kept,bands:r.result.bands});
  return r.result;
 };
 async function command(q){
  ensure();const [r]=await ps.action.batchPlay([q],{});
  check(r&&r._obj!=='error',q._obj+' failed '+JSON.stringify(r));return r;
 }
 const select=l=>command({_obj:'select',_target:[{_ref:'layer',_id:l.id}],makeVisible:false});
 const detail=l=>command({_obj:'get',_target:[{_ref:'layer',_id:l.id}]});
 const order=()=>Array.from(g.layers).map(l=>l.id).join('-');
 async function maskTag(){
  const src=commonDoc(),m=await imaging.getLayerMask({documentID:doc.id,layerID:main.id,kind:'user',
   sourceBounds:{left:0,top:0,width:src.w,height:src.h},componentSize:16});
  try{return desktopRasterTag(await m.imageData.getData({chunky:true,fullRange:true}))}finally{m.imageData.dispose()}
 }
 async function state(){
  const d=await detail(main);
  return {order:order(),ids:Array.from(doc.layers).map(l=>l.id).join('-'),name:main.name,visible:d.visible,
   opacity:d.opacity,mask:d.hasUserMask&&d.userMaskEnabled?await maskTag():'absent'};
 }
 async function userEdit(){
  const src=commonDoc(),w=src.w,h=src.h;
  const curve=await addClippedCurves(doc,main,'用户调整 · 测试曲线');
  check(curve&&curve.isClippingMask,'clip layer missing');report.curve=curve.id;
  await select(main);
  const data=Uint16Array.from({length:w*h},(_,i)=>i%w<100?0:i%w<200?32767:65535);
  const m=await imaging.createImageDataFromBuffer(data,{width:w,height:h,components:1,chunky:true,componentSize:16,fullRange:true,colorSpace:'Grayscale',colorProfile:''});
  try{await imaging.putLayerMask({documentID:doc.id,layerID:main.id,kind:'user',imageData:m,targetBounds:{left:0,top:0},replace:true})}finally{m.dispose()}
  await command({_obj:'set',_target:[{_ref:'layer',_id:main.id}],to:{_obj:'layer',name:'用户命名 · 保护',opacity:{_unit:'percentUnit',_value:73}}});
  await select(main);
  const sample=async label=>{
   const d=await detail(main);
   note(label,{dom:main.opacity,opacity:d.opacity,mode:d.mode,fill:d.fillOpacity,visible:d.visible,group:d.group});
  };
  await sample('set combined');
  await command({_obj:'set',_target:[{_ref:'layer',_id:main.id}],to:{_obj:'layer',opacity:{_unit:'percentUnit',_value:73}}});
  await sample('set opacity');
  main.opacity=73;
  await sample('DOM opacity');
  main.visible=false;
  const info=await state();note('user edit',info);
  check(info.mask!=='absent'&&info.visible===false&&info.opacity>=184&&info.opacity<=188,'user edits missing');
 }
 async function composite(key){
  if(!cfg.real)return;
  ensure();const src=commonDoc(),w=src.w,h=src.h;
  for(let y=0;y<h;y+=256){
   const rows=Math.min(256,h-y);
   const r=await getPixelsSafe(src,{documentID:doc.id,sourceBounds:{left:0,top:y,width:w,height:rows},
    componentSize:16,colorSpace:'RGB',applyAlpha:false});
   const im=r.imageData;
   try{
    check(im.width===w&&im.height===rows,'composite incomplete');
    const p=await im.getData({chunky:true,fullRange:true});
    const rgb=im.components===3?p:new Uint16Array(w*rows*3);
    if(im.components===4)for(let j=0,i=0;j<p.length;j+=4){rgb[i++]=p[j];rgb[i++]=p[j+1];rgb[i++]=p[j+2]}
    io.writeFileSync(base+'captures/'+key+'-'+y+'.bin',new Uint8Array(rgb.buffer,rgb.byteOffset,rgb.byteLength));
   }finally{im.dispose()}
  }
  note('composite',key);
 }
 try{
  note('start',cfg.real?'4283':'640x480');
  const created=await run('initial','new');
  const d=app.activeDocument;
  check(d.id===created.doc&&!oldIds.includes(d.id)&&d.name.indexOf('MingStarSoft Desktop')===0,'QA document not created');
  doc=d;g=doc.layers[0];
  main=Array.from(g.layers).filter(l=>/^星点柔焦/.test(l.name)).slice(-1)[0];
  check(main,'main layer missing');report.main=main.id;
  await composite('initial');
  if(!cfg.real)await userEdit();
  const before=await state();report.before=before;
  const assertUser=async tag=>{
   const after=await state();note(tag,after);
   check(JSON.stringify(before)===JSON.stringify(after),'User state changed: '+tag);
  };
  if(!cfg.real){
   const store=require('uxp').storage.localFileSystem;
   const filename='QA-'+cfg.id+'.psd',url=(base.startsWith('/')?'file://':'file:/')+base+filename;
   const file=await store.createEntryWithUrl(url,{overwrite:false});
   await doc.saveAs.psd(file,{maximizeCompatibility:true},true);
   const oldDocId=doc.id,groupId=g.id,mainId=main.id;
   ensure();await doc.closeWithoutSaving();doc=null;
   const reopened=await app.open(file);
   check(!oldIds.includes(reopened.id)&&reopened.name===filename,'unexpected document opened');
   doc=reopened;g=Array.from(doc.layers).find(l=>l.id===groupId);
   check(g,'group ID not saved');main=Array.from(g.layers).find(l=>l.id===mainId);
   note('reopened PSD',{oldDocId,newDocId:doc.id,filename});
   await assertUser('reopened');
  }
  await select(cfg.real?g:main);
  const meta=await run('half','read');
  check(meta.linked,'read did not restore linked document');
  if(!cfg.real)await run('half','update',true);
  await assertUser('before write');
  const half=await run('half','update');
  check(half.updated===1,'half did not update main only');
  await assertUser('after half');
  await composite('half');
  if(!cfg.real){
   const again=await run('half','update');check(again.updated===0,'duplicate write');
  }
  copy('half','full',['source','ps-link']);
  const full=await run('full','update');check(full.updated===1,'full did not update main only');
  await assertUser('after full');
  await composite('full');
  note('history',doc.activeHistoryState.name);
  await command({_obj:'select',_target:[{_ref:'historyState',_enum:'ordinal',_value:'previous'}]});
  await assertUser('after undo');
  await select(g);await run('returned','read');
  const saved=read('returned/ps-return.json');
  check(saved.settings.localMasks[0].op===50,'single undo did not restore 50');
  if(!cfg.real){
   copy('returned','initial',['source','ps-link']);
   const back=await run('initial','update');check(back.updated===1,'return to 0');
   await assertUser('after zero');
  }
  report.good=true;
 }catch(e){report.error=String(e);report.stack=String(e.stack).slice(0,480)}
 finally{
  if(doc&&!oldIds.includes(doc.id)&&doc.id===app.activeDocument.id){
   try{await doc.closeWithoutSaving();report.closed=true}catch(e){report.closeError=String(e)}
  }
  note('finish',report.good);
 }
}
