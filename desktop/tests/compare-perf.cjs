// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Run only against two isolated, extracted project copies in <scratch>/jobs.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),crypto=require('node:crypto');
const [root,id,build]=process.argv.slice(2);
const dir=path.resolve(root,'jobs',id);
const {Session}=require(build==='baseline'?path.resolve(root,'baseline/worker.cjs'):'../dist/worker.cjs');
const digest=v=>crypto.createHash('sha256').update(v).digest('hex');
(async()=>{
 const start=performance.now(),s=await Session.open(dir);
 const report={id,openMs:Math.round(performance.now()-start),cache:s.cache,trials:[]};
 const quick={shrink:50,boost:50,soft:50,range:125,sat:100,coreStyle:0,coreStrength:100,coreBlend:60,follow:false,gpu:true,compare:true};
 let pre;
 for(const [i,soft] of [50,55,65,70,80,50,0].entries()){
   const t=performance.now();
   const res=await s.render({...quick,soft});
   const ms=Math.round(performance.now()-t);
   const hash=digest(s.current.composite);
   if(build!=='baseline'){
     const file=n=>fs.readFileSync(path.join(dir,n+'.rgb'));
     if(!i){pre=digest(file('preSoft'));assert.notEqual(pre,digest(file('before')));assert.notEqual(pre,digest(file('after')))}
     if(!soft)assert.equal(pre,digest(file('after')));
     if(i&&soft)assert.equal(res.preSoftVersion,report.trials[0].version);
   }
   report.trials.push({soft,ms,hash,gpu:res.gpu,version:res.preSoftVersion,rssMB:Math.round(process.memoryUsage().rss/1048576)});
   console.log(id,soft,ms,res.gpu||res.gpuError||'CPU',hash.slice(0,9));
 }
 const prev=path.join(root,id+'-baseline.json');
 if(build!=='baseline'&&fs.existsSync(prev))assert.deepEqual(report.trials.map(t=>t.hash),JSON.parse(fs.readFileSync(prev)).trials.map(t=>t.hash));
 fs.writeFileSync(path.join(root,id+'-'+build+'.json'),JSON.stringify(report,null,2));
})().catch(e=>{console.error(e);process.exitCode=1});
