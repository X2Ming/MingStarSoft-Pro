// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Full size regression driver. Pass an isolated job containing two original TIFF planes.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict'),crypto=require('node:crypto');
const {Session}=require('../dist/worker.cjs');
const dir=path.resolve(process.argv[2]),file=n=>path.join(dir,n);
const profile=process.argv[3]||'full';
const digest=a=>crypto.createHash('sha256').update(a).digest('hex');
const trials=[
 {shrink:0,boost:0,soft:0,range:100,sat:100,follow:false},
 {shrink:35,boost:35,soft:35,range:115,sat:100,follow:false},
 {shrink:50,boost:50,soft:50,range:125,sat:100,follow:false},
 {shrink:75,boost:65,soft:50,range:105,sat:150,follow:false},
 {shrink:75,boost:65,soft:50,range:105,sat:150,follow:true}
];
(async()=>{
 let start=performance.now();
 const log=[],s=await Session.open(dir);
 const run=async(o,restore=false)=>{
  const {points,...stats}=await s.render(o,restore);
  const seconds=+(0.001*(performance.now()-start)).toFixed(3);
  const sha256=digest(s.current.composite);
  log.push({...stats,seconds,sha256});
  console.log([path.basename(dir),profile,stats.cache,stats.scan,stats.refs,stats.boost,stats.soft,seconds,sha256.slice(0,9)].join(' '));
  start=performance.now();
  return sha256;
 };
 if(profile==='restore'){
  const hash=await run(trials[0],true);
  assert.equal(hash,JSON.parse(fs.readFileSync(process.argv[4],'utf8')).at(-1).sha256);
  assert.deepEqual(s.current.o,{...trials[4],coreStyle:0,coreStrength:100,coreBlend:60,quickLimit:0});
  assert.equal(s.history.entries.length,trials.length);
 }else if(profile==='full'){
  await run(trials[0]);
  for(let y=0;y<s.h;y+=256){
   const input=fs.readFileSync(file('in-'+y+'.bin'));
   const pixels=Buffer.from(s.current.composite.buffer,y*6*s.w,input.length);
   assert.ok(input.equals(pixels),'zero must restore input');
  }
  assert.equal(digest(fs.readFileSync(file('after.rgb'))),digest(fs.readFileSync(file('before.rgb'))));
  for(const o of trials.slice(1))await run(o);
  const check=await run({...trials[2],historyIndex:2});
  assert.equal(check,log[2].sha256);
  assert.equal(await run({...trials[4],historyIndex:4}),log[4].sha256);
  assert.equal(s.history.entries.length,trials.length);
  s.export('ps');s.export('tiff');
 }else{
  await run(trials[2]);
  await run({...trials[2],soft:55});
 }
 fs.writeFileSync(file('test-'+profile+'.json'),JSON.stringify(log,null,2));
})().catch(e=>{console.error(e);process.exitCode=1});
