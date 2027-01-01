// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const fs=require('node:fs'),os=require('node:os'),path=require('node:path'),a=require('node:assert/strict');
const {makeSky}=require('./sky.cjs'),{Session}=require('../worker.cjs'),rank=require('../ranked-stars.cjs');
const root=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'photo-gentle-'));
function source(dir){
 const {w,h}=makeSky(dir);
 for(let y=0;y<h;y+=256){
  const name=path.join(dir,'in-'+y+'.bin');
  const src=fs.readFileSync(name);
  const rgb=new Uint16Array(src.buffer,src.byteOffset,src.byteLength/2);
  for(let j=23;j<h-12;j+=14)for(let i=14;i<w-8;i+=15){
    for(let py=Math.max(y,j-3);py<=Math.min(h-1,y+255,j+3);py++)for(let px=i-3;px<=i+3;px++){
    const value=18500*Math.exp(-((px-i-.35)**2+(py-j-.38)**2)/.88);
    for(let c=0;c<3;c++){
     const p=3*(px+(py-y)*w)+c;
     rgb[p]=Math.min(65535,rgb[p]+Math.round(value*(.9+.05*c)));
    }
   }
  }
  fs.writeFileSync(name,src);
 }
}
const request={step:3,manual:true,picker:true,rangeGuide:true,gpu:false,shrink:0,boost:50,soft:50,range:112,sat:100,detail:{}};
const layer=(id,d={})=>({id,name:id,step:3,detail:{model:2,softRange:10000,softFine:0,softFade:90,amount:110,...d}});
const extra={softFine:1,softSmall:1,softRest:2,softGentle:1,softFade:0,size:95,swell:72,coreStrength:18,rescue:0};
async function exercise(bands){
 const dir=path.join(root,bands?'bands':'memory');
 source(dir);
 const data=process.env.STARSOFT_DATA_ROOT=path.join(dir,'data');
 process.env.STARSOFT_LOW_MEMORY=bands?'1':'0';
 let s=await Session.open(dir);
 const pixels=()=>{s.export('tiff');return fs.readFileSync(s.file('composite.u16'))};
 const rows=[layer('main')];
 const render=async()=>{
  const r=await s.render({...request,filters:rows.map((f,i)=>({...f,selected:i===rows.length-1}))});
  const stats=r.range;
  a.equal(stats.actual,stats.lit.reduce((a,b)=>a+b,0));
  const guide=fs.readFileSync(s.file('range-guide.bin'));
  a.equal(guide.length,4*(10001+5*stats.total));
  const n=guide.readFloatLE(4*stats.position);
  let live=0;
  for(let i=0;i<stats.total;i++)if((guide.readFloatLE(4*(10001+5*i+3))>>6)&(i<n?1:4))live++;
  a.equal(live,stats.actual,'drag membership and settled selection');
  return stats;
 };
 a.equal(rank.countAt(473,9320),353);
 const base=await render(),original=pixels();
 a.ok(base.total>3&&!s.smallRows);
 const weights=()=>s.current.haloPasses[0].chosen.map(p=>[p.x,p.y,p.select]);
 const initial=weights();
 a.equal(initial[0][2],1);
 a.equal(s.history.version,5);
 rows.push(layer('fine',extra));
 const fine=await render(),added=pixels();
 a.ok(fine.small>500);
 a.equal(fine.previous,base.total);
 a.equal(fine.actual,fine.total-base.total);
 a.deepEqual(weights(),initial);
 a.ok(!added.equals(original));
 a.equal(s.history.version,7);
 const preset=s.preset({op:'save',scope:'both',positions:true,name:'R1'}).item;
 const saved=s.preset({op:'apply',id:preset.id,revision:preset.revision});
 a.deepEqual(saved.settings.filters,s.current.o.filters);
 rows[1].on=false;
 await render();a.ok(pixels().equals(original),'supplement off');
 rows[1].on=true;
 rows.push(layer('光学柔焦 3',{softRange:9320,softFade:0}));
 const independent=await render(),expected=rank.countAt(base.total,9320),three=pixels();
 a.equal(independent.actual,expected);a.equal(independent.previous,0);
 a.ok(!three.equals(added),'third filter contribution missing');
 // This is the old HD+ "+ 添加滤镜" result after switching off tiny stars.
 Object.assign(rows[2].detail,{softStart:1,softSkip:-1,softRest:2,softGentle:1,softSmall:0});
 a.equal((await render()).actual,expected);
 a.ok(pixels().equals(three));
 const hist=JSON.parse(fs.readFileSync(s.file('history.json')));
 const old=hist.entries[hist.active].settings;
 Object.assign(old.filters[2].detail,rows[2].detail);
 Object.assign(old.detail,rows[2].detail);
 // Older autosaves are read-only inputs for R1. Do not replace them.
 const legacy=path.join(data,'history-v1',s.sourceHash+'.json');
 fs.mkdirSync(path.dirname(legacy),{recursive:true});
 fs.unlinkSync(s.file('history.json'));fs.unlinkSync(s.historyFile);
 // Optional legacy autosaves must never block opening the source or
 // replace a valid embedded history. Do not repair them in place.
 for(const content of ['{"entries":[',JSON.stringify({...hist,active:999999}),JSON.stringify({...hist,entries:[null],active:0})]){
  fs.writeFileSync(legacy,content);
  const fresh=await Session.open(dir);
  a.equal(fresh.history.active,-1);
  a.equal(fs.readFileSync(legacy,'utf8'),content);
 }
 const embedded=s.file('history.json'),json=JSON.stringify(hist);
 fs.writeFileSync(embedded,json);
 const projectKey=require('node:crypto').createHash('sha256').update(json).digest('hex');
 const optional=path.join(data,'history-v1','project-'+projectKey+'.json');
 fs.writeFileSync(optional,'{');
 const opened=await Session.open(dir);
 a.equal(opened.history.active,hist.active);
 a.equal(fs.readFileSync(optional,'utf8'),'{');
 fs.writeFileSync(embedded,JSON.stringify({...hist,version:6}));
 await a.rejects(()=>Session.open(dir),/需要更新版本/);
 fs.writeFileSync(embedded,'{');
 await a.rejects(()=>Session.open(dir),SyntaxError);
 fs.unlinkSync(embedded);
 fs.writeFileSync(legacy,json);
 s=await Session.open(dir);
 const result=await s.render({gpu:false,picker:true,rangeGuide:true},true);
 a.equal(result.range.actual,expected);
 a.equal(result.params.filters[1].detail.softGentle,1);
 a.equal(result.params.filters[2].detail.softGentle,0);
 a.ok(pixels().equals(three));
 a.equal(fs.readFileSync(legacy,'utf8'),JSON.stringify(hist));
 a.ok(!s.historyFile.endsWith(path.join('history-v1',s.sourceHash+'.json')));
 console.log('PASS U4, fine, third layer, guide, preset, legacy restore',bands?'bands':'memory');
 return [original,added,three];
}
(async()=>{
 const m=await exercise(false),b=await exercise(true);
 m.forEach((pixels,i)=>a.ok(pixels.equals(b[i]),'16-bit memory/bands mismatch '+i));
 console.log('PASS 16-bit parity');
})().catch(e=>{console.error(e.stack.slice(0,900));process.exitCode=1});
