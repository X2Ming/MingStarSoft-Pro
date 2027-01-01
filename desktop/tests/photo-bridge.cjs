// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Exercise the real UXP entry and worker with a two-band, in-memory host.
'use strict';
const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),assert=require('node:assert/strict');
const {Session}=require('../worker.cjs');
const script=fs.readFileSync(path.resolve(__dirname,'../photoshop.js'),'utf8').split('await starsoftDesktop(DESKTOP_REQUEST')[0];
const dir=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'photo-host-'));
const file=n=>path.join(dir,n);
process.env.STARSOFT_DATA_ROOT=file('data');
const C={LayerKind:{NORMAL:'pixel'},BlendMode:{NORMAL:'normal'},BitsPerChannelType:{SIXTEEN:16}};
const layer={name:'photo',id:13,visible:true,kind:'pixel',opacity:100,fillOpacity:100,blendMode:'normal'};
let created=0,changed=false,alpha=false,fail=false,placed=0,rows=0;
const doc={id:20,name:'light',resolution:240,layers:[layer],activeLayers:[layer],createLayer:async(kind,opts)=>{
 assert.equal(kind,'pixel');assert.ok(opts.name.includes('辉光'));created++;return {id:27};
}};
const src={profile:'sRGB IEC61966-2.1',bitDepth:16,w:80,h:267,doc};
const app={activeDocument:doc,async createDocument(opts){
 assert.equal(opts.width,src.w);assert.equal(opts.height,src.h);
 assert.equal(opts.resolution,doc.resolution);assert.equal(opts.colorProfileName,src.profile);
 const target={id:80,bitsPerChannel:8,layers:[{id:81}],closed:false,
  async createLayer(kind,{name}){
   assert.equal(kind,'pixel');assert.ok(name.includes('辉光'));
   const result={name,id:82};this.layers.unshift(result);return result;
  },
  async closeWithoutSaving(){this.closed=true}
 };
 this.activeDocument=target;
 return target;
}};
const ps={action:{batchPlay:async()=>[{hasUserMask:false}]}};
const place=async(d,l,a)=>{assert.equal(d,doc);assert.equal(a,layer);assert.equal(l.id,27);placed++};
const get=async(s,{sourceBounds:b})=>{
 const {width,height,top}=b,components=alpha?4:3;
 const p=new Uint16Array(width*height*components).fill(5200);
 if(!top)p.fill(64000,components*(width*100+25),components*(width*100+35));
 if(changed&&top)p[0]++;
 return {sourceBounds:b,imageData:{components,width,height,getData:async()=>p,dispose(){}}};
};
const put=async(s,d,id,b,n,buf)=>{
 assert.equal(d,app.activeDocument);assert.equal(id,d===doc?27:82);assert.equal(n,3);
 assert.equal(buf.length,n*b.w*b.h);
 if(fail&&b.y)throw Error('last band rejected');
 assert.equal(b.y,rows);rows+=b.h;
 const original=fs.readFileSync(file('composite.u16')).subarray(b.y*b.w*6,rows*b.w*6);
 assert.ok(original.equals(Buffer.from(buf.buffer,buf.byteOffset,buf.byteLength)));
};
const execute=Function('require','C','check','commonDoc','getPixelsSafe','blendConst','errorText','ps','app','placeAboveAnchor','putRgbTileSafe',script+';return starsoftDesktop')(
 require,C,(ok,msg)=>{if(!ok)throw Error(msg)},()=>({...src,doc:app.activeDocument,bitDepth:app.activeDocument.bitsPerChannel||src.bitDepth}),get,m=>m,e=>e.message,ps,app,place,put);
const events=[];
const hostControl={suspendHistory:async()=>{events.push('begin');return 42},resumeHistory:async(id,ok)=>{assert.equal(id,42);events.push(ok?'commit':'rollback')}};
async function run(id,action='photo-write'){
 fs.writeFileSync(file('active.txt'),id);
 await execute({dir,id,action},{hostControl});
 return JSON.parse(fs.readFileSync(file('reply-'+id+'.json'),'utf8'));
}
(async()=>{
 alpha=true;assert.ok(!(await run('partial','photo-read')).ok);alpha=false;
 const read=await run('single','photo-read');assert.ok(read.ok,read.message);assert.equal(read.result.mode,'photo');
 const s=await Session.open(dir);
 await s.render({manual:true,step:1,shrink:50,boost:50,soft:50,range:112,sat:100,detail:{},filters:[{id:'1',step:1,detail:{pfStyle:1}}]});
 s.export('tiff');s.export('ps');
 changed=true;assert.ok(!(await run('stale')).ok);changed=false;
 assert.equal(created,0);assert.deepEqual(events,[]);
 const write=await run('full');assert.ok(write.ok,write.message);assert.equal(rows,src.h);
 assert.deepEqual(events,['begin','commit']);assert.equal(placed,1);
 fail=true;rows=0;const failed=await run('failure');assert.match(failed.message,/last band rejected/);
 assert.deepEqual(events,['begin','commit','begin','rollback']);
 fail=false;rows=0;changed=true;
 const local=await run('local','new');assert.ok(local.ok,local.message);
 const target=app.activeDocument;
 assert.equal(local.result.docId,target.id);assert.notEqual(target,doc);
 assert.equal(target.bitsPerChannel,16);assert.equal(target.closed,false);
 assert.equal(target.layers.length,2);assert.equal(rows,src.h);
 assert.equal(created,2);assert.equal(placed,2);
 assert.deepEqual(events.slice(-2),['begin','commit']);
 fail=true;rows=0;
 const bad=await run('local-failure','new');assert.match(bad.message,/last band rejected/);
 assert.equal(app.activeDocument.closed,true);assert.equal(target.closed,false);
 assert.deepEqual(events.slice(-2),['begin','rollback']);
 console.log('PASS local photo new 16-bit document, matching bands and failure cleanup');
 console.log('PASS single-source UXP mock, transparency, stale pixels, matching TIFF bands, new layer and rollback');
})().catch(e=>{console.error(e.stack);process.exitCode=1});
