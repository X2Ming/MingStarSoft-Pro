// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
// Run with a writable QA folder and an optional raw RGB16 frame.
// In Photoshop the emitted script uses only new, scoped, unsaved documents.
const fs=require('node:fs'),path=require('node:path'),cp=require('node:child_process'),crypto=require('node:crypto'),assert=require('node:assert/strict');
const os=require('node:os');
const defaultLab=process.env.STARSOFT_LAB_BACKEND
 ||(process.platform==='darwin'&&fs.existsSync(path.join(os.homedir(),'Library/Application Support/StarSoftDesktop/Lab/InDeBackend'))
  ?path.join(os.homedir(),'Library/Application Support/StarSoftDesktop/Lab/InDeBackend')
  :path.resolve(__dirname,'../../../Lab/InDeBackend'));
const root=path.resolve(process.argv[2]),dist=path.resolve(__dirname,'../dist'),lab=path.resolve(defaultLab);
const at=(...names)=>path.join(root,...names);
const w=480,h=384;
const configs=[
 {key:'full16',depth:16,conv:true,noise:true,separate:true,unscreen:false},
 {key:'one8',depth:8,conv:true,noise:false,separate:false,correctOnly:true},
 {key:'alpha16',depth:16,conv:false,noise:false,separate:true,unscreen:true,alpha:true}
];
async function nativeLab(cfg,ctx){
 const io=require('fs'),base=cfg.root+'/',initial=Array.from(app.documents).map(d=>d.id),start=Date.now();
 const log={start,rows:[]},save=()=>io.writeFileSync(base+'native.json',JSON.stringify(log));
 const {w,h}=cfg;
 let doc=null,serial=0;
 const guard=()=>check(doc&&doc.id===app.activeDocument.id&&!initial.includes(doc.id)&&!ctx.isCancelled,'Unexpected active document');
 const read=n=>JSON.parse(String(io.readFileSync(n,'utf8')));
 async function wait(stage){
  guard();io.writeFileSync(base+'ask-'+stage,'1');
  const t=Date.now();
  for(;;){
   guard();
   let msg='';
   try{msg=String(io.readFileSync(base+'ok-'+stage,'utf8'))}catch(_){}
   if(msg){check(msg==='ok',msg);return}
   check(Date.now()-t<160000,'local worker timeout');
   await new Promise(r=>setTimeout(r,75));
  }
 }
 try{
  save();
  for(const plan of cfg.cases){
   const dir=base+plan.key,row={key:plan.key,ok:false,closed:false,actions:[]};
   log.rows.push(row);save();
   async function run(action,expect=true){
    guard();
    const id=cfg.token.slice(0,26)+String(100000+(++serial));
    io.writeFileSync(dir+'/active.txt',id);
    await starsoftDesktop({action,dir,id,links:base+'links'},ctx);
    const r=read(dir+'/reply-'+id+'.json');
    row.actions.push({action,ok:r.ok,ms:Date.now()-start,error:r.message,detail:r.detail});save();
    check(r.ok===expect,r.message||'unexpected success for stale input');
    return r.ok?r.result:r;
   }
   try{
    doc=await app.createDocument({name:'StarSoft-Lab-QA-'+plan.key,width:w,height:h,resolution:300,mode:'RGBColorMode',fill:'black',colorProfileName:SRGB_PROFILE});
    guard();doc.bitsPerChannel=plan.depth===16?C.BitsPerChannelType.SIXTEEN:C.BitsPerChannelType.EIGHT;
    const src=commonDoc(),input=await doc.createLayer(C.LayerKind.NORMAL,{name:'测试输入 · 单张原图'});
    const b=io.readFileSync(base+'test.bin'),rgb=new Uint16Array(b.buffer||b,b.byteOffset||0,b.byteLength/2);
    let pixels=rgb;
    if(plan.alpha){
     pixels=new Uint16Array(w*h*4);
     for(let y=3;y<h-10;y++)for(let x=7;x<w-7;x++){
      const i=y*w+x;
      pixels[4*i+3]=x<22?32768:65535;
      for(let k=0;k<3;k++)pixels[4*i+k]=rgb[3*i+k];
     }
    }
    await putRgbTileSafe(src,doc,input.id,{x:0,y:0,w,h},plan.alpha?4:3,pixels);
    const meta=await run('lab-read');
    check(meta.depth===plan.depth&&meta.transparent===!!plan.alpha&&meta.inId===input.id,'depth or transparency mismatch');
    row.input={depth:meta.depth,alpha:meta.transparent,profile:meta.profile};
    await wait(plan.key);
    const orig=doc.layers.length;
    const result=await run('lab-write');
    row.layers=result.layers;row.linked=result.linked;
    const n=(plan.conv?1:0)+(plan.noise?1:0)+(plan.separate?2:0);
    check(doc.layers.length===orig+n&&result.layers.length===n,'unexpected Lab layer count');
    check(input.visible!==!!plan.alpha,'original visibility');
    const top=doc.layers[0];
    check(doc.activeLayers[0].id===top.id,'selection');
    check(top.blendMode===(plan.separate?blendConst(plan.unscreen?'screen':'linearDodge'):C.BlendMode.NORMAL),'blend mode');
    for(let k=0;k<n;k++)check(doc.layers[k].visible===(k<(plan.separate?2:1)),'intermediate visibility');
    if(plan.alpha){
     const q=await getPixelsSafe(src,{documentID:doc.id,layerID:top.id,sourceBounds:{left:0,top:0,width:w,height:h},colorSpace:'RGB',componentSize:16,applyAlpha:false});
     try{
      check(q.imageData&&q.imageData.components===4,'missing alpha');
      const a=await q.imageData.getData({chunky:true,fullRange:true});
      const x=q.sourceBounds.left,y=q.sourceBounds.top,i=4*((20-y)*q.imageData.width+12-x)+3;
      row.edge={x,y,half:a[i]};check(Math.abs(a[i]-32768)<4&&x===7&&y===3,'changed alpha');
     }finally{if(q.imageData)q.imageData.dispose()}
    }
    if(result.linked){
     check(result.mode==='stars'&&result.inId===top.id,'missing paired source');
     await wait('edit');
     const wr=await run('write'); row.editor=wr.layers;
     check(wr.group&&wr.layers.length>0,'missing Desktop group');
    }
    await ps.action.batchPlay([{_obj:'select',_target:[{_ref:'layer',_id:input.id}],makeVisible:false}],{});
    input.visible=true;
    await putRgbTileSafe(src,doc,input.id,{x:48,y:60,w:1,h:1},3,new Uint16Array([65535,100,99]));
    const before=doc.layers.length,stale=await run('lab-write',false);
    check(/原图像素|原图透明度/.test(stale.message)&&doc.layers.length===before,'stale source was accepted');
    row.ok=true;
   }finally{
    if(doc&&!initial.includes(doc.id)){await doc.closeWithoutSaving();doc=null;row.closed=true;}
    save();
   }
  }
  log.passed=true;
 }catch(e){log.failure=errorText(e);log.trace=(e.stack||'').slice(0,650)}
 finally{log.ms=Date.now()-start;log.finished=true;save()}
}

async function run(){
 const token=crypto.randomBytes(16).toString('hex');
 const conf={root:root.replaceAll('\\','/'),w,h,cases:configs,token};
 assert(!fs.existsSync(root),'Choose an unused QA directory');
 for(const sub of [...configs.map(x=>x.key),'links'])fs.mkdirSync(at(sub),{recursive:true});
 const buf=Buffer.alloc(w*h*6);
 if(process.argv[3]){
  const image=fs.readFileSync(process.argv[3]);assert.equal(image.length,768*640*6);
  for(let y=0;y<h;y++)image.copy(buf,y*w*6,((y+105)*768+150)*6,((y+105)*768+150+w)*6);
 }else{
  const sky=require('./sky.cjs');fs.mkdirSync(at('sky'));
  const size=sky.makeSky(at('sky'));assert(size.w>=w&&size.h>=h);
  for(let y=0;y<h;y+=256){
   const pixels=fs.readFileSync(at('sky','in-'+y+'.bin'));
   for(let j=0;j<Math.min(h-y,256);j++)pixels.copy(buf,(y+j)*w*6,j*size.w*6,(j*size.w+w)*6);
  }
 }
 fs.writeFileSync(at('test.bin'),buf);
 const asset=n=>fs.readFileSync(path.join(dist,n),'utf8');
 const data=asset('ps-preamble.js')+'\n'+asset('photoshop.js').split('await starsoftDesktop(DESKTOP_REQUEST')[0]+'\n'+
  nativeLab.toString()+'\nawait nativeLab('+JSON.stringify(conf)+',require("uxp").script.executionContext);';
 fs.writeFileSync(at('check.psjs'),data);
 console.log('Ready',at('check.psjs'));
 process.env.STARSOFT_DATA_ROOT=at('cache');
 const {Session}=require(path.join(dist,'worker.cjs'));
 const elapsed=Date.now();
 while(Date.now()-elapsed<900000){
  const ask=fs.readdirSync(root).find(x=>x.startsWith('ask-')&&!fs.existsSync(at('ok-'+x.slice(4))));
  if(ask){
   const key=ask.slice(4),out=at('ok-'+key);
   try{
    if(key==='edit'){
     const sess=await Session.open(at('full16'));
     await sess.render({manual:true,step:3,detail:{model:2,profile:2},shrink:45,boost:55,soft:48,range:112,sat:100,gpu:false});
     sess.export('ps',true);
    }else{
     const c=configs.find(x=>x.key===key);assert(c);
     const folder='lab-result-'+token,sub=at(key,folder);
     fs.mkdirSync(sub);
     const params={device:'cpu',ss:.35,sn:.25,ash:0,ansp:true,nsd:3,iterations:1,dn:.5,...c};
     fs.writeFileSync(path.join(sub,'request.json'),JSON.stringify({params}));
     const pyExe=process.platform==='win32'?path.join(lab,'runtime/python.exe')
      :(fs.existsSync(path.join(lab,'runtime/venv/bin/python3'))?path.join(lab,'runtime/venv/bin/python3')
       :(fs.existsSync(path.join(lab,'venv/bin/python3'))?path.join(lab,'venv/bin/python3'):'python3'));
     const result=cp.spawnSync(pyExe,['-I','-B','-u',path.join(dist,'lab_runner.py'),lab,sub],{encoding:'utf8',windowsHide:true,timeout:150000});
     fs.writeFileSync(at(key,'runner.log'),result.stdout+result.stderr);
     assert.equal(result.status,0,result.stderr);
     fs.writeFileSync(at(key,'lab-apply.json'),JSON.stringify({folder}));
    }
    fs.writeFileSync(out,'ok');console.log('PASS '+key);
   }catch(e){fs.writeFileSync(out,String(e));console.error(e.stack)}
  }
  if(fs.existsSync(at('native.json'))){
   let result;
   try{result=JSON.parse(fs.readFileSync(at('native.json')))}catch{}
   if(result&&result.finished){
    console.log(JSON.stringify(result));
    assert(result.passed&&result.rows.length===3&&result.rows.every(r=>r.ok&&r.closed));
    return;
   }
  }
  await new Promise(r=>setTimeout(r,140));
 }
 throw Error('QA timeout');
}
run().catch(e=>{console.error(e);process.exitCode=1});
