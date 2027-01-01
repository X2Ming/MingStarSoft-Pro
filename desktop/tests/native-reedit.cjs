// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
// Prepare isolated full-resolution layers. The generated script only edits
// a new unsaved test document and closes it in a finally block.
const fs=require('node:fs'),path=require('node:path'),a=require('node:assert/strict'),crypto=require('node:crypto');
const {Session,grades}=require('../dist/worker.cjs'),{makeSky}=require('./sky.cjs');
const [cmd,where,material]=process.argv.slice(2);
const root=path.resolve(where),at=(...p)=>path.join(root,...p),real=!!material;
const read=(dir,file)=>JSON.parse(fs.readFileSync(path.join(dir,file),'utf8'));
const lens=i=>({amount:grades[i-1][0],size:grades[i-1][1],swell:grades[i-1][2],model:2});
const point={kind:'point',id:'main1',name:'局部',source:'inherit',cx:160.5/640,cy:120.5/480,rx:.035,ry:.035,lm:100,chr:100,df:0,polarity:'replace',...lens(4)};
const opts=(op)=>({shrink:25,boost:40,soft:50,range:112,sat:100,step:3,manual:true,gpu:false,
 detail:{inner:25,outer:25,profile:2,coreStyle:1,opacity:40,core:115,keep:55,...lens(2)},
 localMasks:[{...point,op},{...point,id:'add',cx:480.5/640,polarity:'add',op:47,...lens(1)}]});
const dist=n=>fs.readFileSync(path.resolve(__dirname,'../dist',n),'utf8');
process.env.STARSOFT_DATA_ROOT=at('cache');
function link(from,to){
 try{fs.linkSync(from,to)}catch(e){if(e.code==='EXDEV')fs.copyFileSync(from,to);else throw e}
}
async function prepare(){
 a.ok(!fs.existsSync(at('initial')),'Use a fresh QA directory');
 for(const d of ['initial','half','full','returned','links','captures'])fs.mkdirSync(at(d),{recursive:true});
 if(real){
  const input=path.resolve(material,'jobs/4283');
  for(const n of fs.readdirSync(input)){
   if(n==='source.json'||n==='icc.bin'||/^(in|bg)-[0-9]+\.bin$/.test(n))link(path.join(input,n),at('initial',n));
  }
  if(fs.existsSync(path.resolve(material,'release/cache/catalog-v1')))
   fs.cpSync(path.resolve(material,'release/cache/catalog-v1'),at('cache','catalog-v1'),{recursive:true});
  process.env.STARSOFT_LOW_MEMORY='1';
 }else makeSky(at('initial'));
 const s=await Session.open(at('initial')),plans={};
 for(const [op,base] of [[50,'half'],[100,'full'],[0,'initial']]){
  let settings=opts(op);
  if(real){
   const h=read(material,'release/replace'+op+'.json');settings={...h.entries[h.active].settings,gpu:true};
  }
  const r=await s.render(settings);s.export('ps',true);
  const plan=read(at('initial'),'output.json');
  if(real&&op)a.equal(r.localMaskCounts[0].count,1);
  plans[base]=plan.edit;
  if(op){
   for(const name of fs.readdirSync(at('initial')))if(name==='output.json'||/^halo.*\.bin$/.test(name))
    fs.renameSync(at('initial',name),at(base,name));
  }
  console.log(base,r.gpu||'CPU',plan.edit.base,r.localMaskCounts);
 }
 a.equal(plans.half.base,plans.full.base);
 a.equal(plans.half.base,plans.initial.base);
 for(const n of fs.readdirSync(at('initial')))if(/^(in|bg)-[0-9]+\.bin$/.test(n))link(at('initial',n),at('full',n));
 if(s.gpu)s.gpu.release();
 fs.writeFileSync(at('plans.json'),JSON.stringify(plans,null,2));
 const cfg={root:root.replace(/\\/g,'/'),id:crypto.randomUUID().replaceAll('-',''),real};
 const steps=fs.readFileSync(path.join(__dirname,'native-steps.js'),'utf8');
 fs.writeFileSync(at('QA.psjs'),dist('ps-preamble.js')+'\n'+dist('photoshop.js').split('await starsoftDesktop(DESKTOP_REQUEST')[0]+
  '\nconst QAConfig='+JSON.stringify(cfg)+';\n'+steps+'\nawait desktopNativeCheck(QAConfig,require("uxp").script.executionContext);');
}
async function verify(){
 const log=read(root,'native.json'),plans=read(root,'plans.json');
 a.ok(log.good&&log.closed,JSON.stringify(log).slice(-500));
 for(const [name,base] of [['half','initial'],['returned','half']]){
  const s=await Session.open(at(name));a.equal(s.sourceHash,plans[base].source);
  await s.render({gpu:log.real},true);
  a.deepEqual(s.current.o,plans[base].settings);
  console.log('PASS readback',name,s.sourceHash,s.current.o.localMasks[0].op);
  if(s.gpu)s.gpu.release();
 }
 console.log('PASS native update and rollback',log.steps);
}
(cmd==='make'?prepare():verify()).catch(e=>{console.error(e);process.exitCode=1});
