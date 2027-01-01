// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Test the packaged UXP handler with simulated layers. No Photoshop API is called.
const fs=require('node:fs'),path=require('node:path');
const script=fs.readFileSync(path.resolve(__dirname,'../photoshop.js'),'utf8').split('await starsoftDesktop(DESKTOP_REQUEST')[0];
const dir=fs.mkdtempSync(path.join(require('node:os').tmpdir(),'StarSoft-unit-'));
fs.mkdirSync(dir,{recursive:true});
const api={LayerKind:{NORMAL:'pixel',GROUP:'group'},BlendMode:{SCREEN:'screen',NORMAL:'normal'}};
const a={name:'stars',kind:'pixel',opacity:100,fillOpacity:100,visible:true,id:100,blendMode:'screen'};
const b={...a,id:110,name:'bg',blendMode:'normal'};
const source={profile:'sRGB',bitDepth:16,w:1,h:1,doc:{layers:[a,b],activeLayers:[a],id:20,name:'demo'}};
const get=async(src,o)=>{
 const sb=o.sourceBounds||{left:0,top:0,width:1,height:1};
 const w=sb.width||1,h=sb.height||1;
 const data=new Uint16Array(3*w*h);
 if(o.layerID===601){data[0]=data[1]=data[2]=60000;}
 else if(o.layerID===602){data.fill(8000);}
 else{for(let i=0;i<data.length;i+=3){data[i]=o.layerID;data[i+1]=95;data[i+2]=42;}}
 return {sourceBounds:{left:sb.left||0,top:sb.top||0},imageData:{components:3,width:w,height:h,getData:async()=>data,dispose(){}}};
};
const masked=new Set();
const ps={action:{batchPlay:async([q])=>[{hasUserMask:masked.has(q._target[0]._id)}]}};
const execute=Function('require','C','check','commonDoc','getPixelsSafe','blendConst','errorText','ps',script+';return starsoftDesktop')(require,api,(x,m)=>{if(!x)throw Error(m)},()=>source,get,m=>m,e=>e.message,ps);
async function run(id,action){
 fs.writeFileSync(dir+'/active.txt',id);
 let reached=false;
 await execute({dir,id,action},{hostControl:{suspendHistory(){reached=true;throw Error('halt-before-first-write')}}});
 const reply=JSON.parse(fs.readFileSync(dir+'/reply-'+id+'.json','utf8'));
 return {case:id,ok:reply.ok,allowedToWrite:reached,detail:reply.message};
}
(async()=>{
 const result=[await run('initial','read')];
 fs.writeFileSync(dir+'/output.json','{}');
 result.push(await run('valid','write'));
 a.blendMode='linearDodge';result.push(await run('blend-changed','write'));
 a.blendMode='screen'; a.fillOpacity=0;result.push(await run('fill-zero','write'));
 a.fillOpacity=100;b.visible=false;result.push(await run('background-hidden','write'));
 b.visible=true;source.doc.id++;result.push(await run('doc-changed','write'));
 source.doc.id--;fs.writeFileSync(dir+'/in-0.bin',Buffer.alloc(6));result.push(await run('pixels-changed','write'));
 const assert=require('node:assert/strict');
 assert.ok(result[0].ok && result[1].allowedToWrite);
 for(const x of result.slice(2))assert.equal(x.allowedToWrite,false,x.case);
 const raw={...b,id:314,name:'原始星点'},bg={...b,id:315,name:'去星背景 · 快照'};
 const outer={...b,id:410,name:'MingStarSoft Desktop · D',kind:'group',layers:[raw,bg]};
 source.doc.layers=[outer,b];source.doc.activeLayers=[raw];
 assert.ok((await run('nested','read')).ok);
 const meta=()=>JSON.parse(fs.readFileSync(dir+'/source.json','utf8'));
 assert.equal(meta().mode,'stars');assert.equal(meta().bgId,bg.id);
 assert.ok((await run('nested-write','write')).allowedToWrite);
 outer.layers=[{...outer,id:411,layers:[raw]},bg];
 assert.equal((await run('moved','write')).allowedToWrite,false);
 raw.visible=false;
 assert.ok((await run('deep-hidden-raw','read')).ok);
 assert.equal(meta().bgId,bg.id);
 source.doc.activeLayers=[bg,raw];
 assert.ok((await run('explicit-pair','read')).ok);
 assert.equal(meta().inId,raw.id);
 // Single-selecting a Normal-blend star layer extracted from StarSoft group above starless + Background (3 layers)
 const outerStar={...b,id:501,name:'银河外星层 · 强缩星与曲线',blendMode:'normal'};
 const starlessSnap={...b,id:502,name:'去星背景 · 快照',blendMode:'normal'};
 const baseBg={...b,id:503,name:'背景',blendMode:'normal'};
 source.doc.layers=[outerStar,starlessSnap,baseBg];source.doc.activeLayers=[outerStar];
 assert.ok((await run('single-outer-star','read')).ok);
 assert.equal(meta().mode,'stars');assert.equal(meta().inId,outerStar.id);assert.equal(meta().bgId,starlessSnap.id);assert.equal(meta().screen,false);
 // Single-selecting inner star inside a Screen-blended shape group inherits screen=true
 const innerStar={...b,id:504,name:'银河内星层 · 轻缩星保中星',blendMode:'normal'};
 const shapeGrp={...b,id:505,name:'星点分层塑型组 · 滤色',kind:'group',blendMode:'screen',layers:[innerStar]};
 source.doc.layers=[shapeGrp,starlessSnap,baseBg];source.doc.activeLayers=[innerStar];
 assert.ok((await run('single-inner-in-screen-group','read')).ok);
 assert.equal(meta().mode,'stars');assert.equal(meta().inId,innerStar.id);assert.equal(meta().bgId,starlessSnap.id);assert.equal(meta().screen,true);
 const nearest={...b,id:506,name:'Nik 9 Color Efex'};
 shapeGrp.layers.push(outerStar,raw);
 source.doc.layers.splice(1,0,nearest);
 for(const layer of [raw,outerStar]){
  source.doc.activeLayers=[layer];
  assert.ok((await run('nearest-'+layer.id,'read')).ok);
  assert.equal(meta().bgId,nearest.id);assert.equal(meta().screen,true);
  source.doc.activeLayers=[starlessSnap,layer];
  assert.ok((await run('both-'+layer.id,'read')).ok);
  assert.equal(meta().bgId,starlessSnap.id);assert.equal(meta().screen,true);
 }
 masked.add(innerStar.id);source.doc.activeLayers=[innerStar];
 const rejected=await run('masked-inner','read');
 assert.equal(rejected.ok,false);assert.match(rejected.detail,/原始星点/);
 // Single-selecting a generically named Normal-blend black star layer ("图层 2") above lit sky + Background (3 layers)
 source.w=32;source.h=32;
 const genericStar={...b,id:601,name:'图层 2',blendMode:'normal'};
 const genericSky={...b,id:602,name:'图层 1',blendMode:'normal'};
 source.doc.layers=[genericStar,genericSky,baseBg];source.doc.activeLayers=[genericStar];
 assert.ok((await run('single-generic-dark-stars','read')).ok);
 assert.equal(meta().mode,'stars');assert.equal(meta().inId,genericStar.id);assert.equal(meta().bgId,genericSky.id);
 console.log('PASS nested input and parent checks');
 console.log('PASS document, pixel, blend, fill and visibility guards');
})();
