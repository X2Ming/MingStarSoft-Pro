// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const {Session}=require('../worker.cjs');
const dir=fs.mkdtempSync(path.join(process.argv[2]||os.tmpdir(),'photo-'));
process.env.STARSOFT_DATA_ROOT=path.join(dir,'data');
const W=421,H=291,x0=149,y0=250;
const src=new Uint16Array(W*H*3);
const idx=(x,y)=>3*(y*W+x);
for(let y=0;y<H;y++)for(let x=0;x<W;x++){
 const t=Math.exp(-((x-x0)**2+(y-y0)**2)/12);
 const u=Math.exp(-((x-303)**2+(y-89)**2)/60);
 const base=7000+(x%11)*5+(y%3)*7;
 for(let c=0;c<3;c++)src[idx(x,y)+c]=Math.min(65535,Math.round(base+60000*t+u*[58000,50000,43000][c]));
}
const file=n=>path.join(dir,n);
const bytes=v=>Buffer.from(v.buffer,v.byteOffset,v.byteLength);
const view=b=>new Uint16Array(b.buffer,b.byteOffset,b.byteLength/2);
const same=(a,b)=>assert.ok(bytes(a).equals(bytes(b)));
const params={shrink:50,boost:50,soft:50,range:112,sat:100,step:1,manual:true,detail:{pfRadius:108}};
const row=(id,style,masks=[],extra={})=>({step:1,id,masks,detail:{pfStyle:style},...extra});
const point={id:'p',kind:'point',cx:(x0+.5)/W,cy:(y0+.5)/H,rx:.25,ry:.25,df:50,lm:100,chr:100};
const line={...point,kind:'line',id:'l',cy:.55,gap:.05};
const minus=m=>({...m,id:'minus-'+m.id,polarity:'exclude'});
async function run(){
 fs.writeFileSync(file('source.json'),JSON.stringify({w:W,h:H,mode:'photo',profile:'sRGB IEC61966-2.1',depth:16,dpi:300,input:'light.tif'}));
 for(let y=0;y<H;y+=256)fs.writeFileSync(file('in-'+y+'.bin'),bytes(src.subarray(y*W*3,(y+256)*W*3)));
 const s=await Session.open(dir);
 assert.equal(s.bg,undefined);assert.equal(s.raw,undefined);
 const render=async filters=>{
  const answer=await s.render({...params,filters});
  assert.equal(answer.photo,true);assert.equal(answer.divisor,1);
  s.export('tiff');
  const pix=view(fs.readFileSync(file('composite.u16'))),display=fs.readFileSync(file('after.rgb'));
  assert.equal(pix.length,src.length);
  for(let i=0;i<pix.length;i++)if(Math.round(pix[i]/257)!==display[i])throw Error('preview/export mismatch at '+i);
  return pix;
 };
 const all=[];
 for(let style=0;style<6;style++){
  const pix=await render([row('one',style)]);
  assert.ok(pix[idx(x0+5,y0)]>src[idx(x0+5,y0)]);
  assert.ok(!all.some(a=>bytes(a).equals(bytes(pix))));all.push(pix);
 }
 const diff=(i,x,y)=>all[i][idx(x,y)]-src[idx(x,y)];
 assert.ok(diff(4,x0+19,y0)>diff(4,x0,y0-19)+100);
 assert.ok(diff(5,x0,y0-19)>diff(4,x0,y0-19)+80);
 assert.ok(diff(3,24,21)>diff(2,24,21)+500);
 assert.equal(diff(0,24,21),0);
 same(src,await render([row('off',1,[],{on:false})]));
 same(src,await render([row('zero',1,[],{opacity:0})]));
 same(src,await render([row('amount',1,[],{detail:{pfAmount:0}})]));
 const a=await render([row('A',1,[point])]),b=await render([row('B',1,[minus(point)])]);
 for(let i=0;i<a.length;i++)if(Math.abs(a[i]+b[i]-src[i]-all[1][i])>1)throw Error('scope complement '+i);
 assert.equal(a[idx(306,91)],src[idx(306,91)]);
 const sub=await render([row('A',1,[line,minus(point)])]);
 assert.equal(sub[idx(155,250)],src[idx(155,250)]);
 const m=s.liveMask({scope:true,zoneMasks:[minus(point)]});
 const mask=fs.readFileSync(file('live-mask.gray'));
 assert.equal(mask[(m.outH*.86|0)*m.outW+(m.outW*.35|0)],0);
 assert.equal(mask[0],255);
 const stack=[row('A',1,[point],{selected:true}),row('B',3,[minus(line)])];
 const final=await render(stack),count=s.history.entries.length;
 stack[0].selected=false;stack[1].selected=true;
 same(final,await render(stack));assert.equal(s.history.entries.length,count);
 // Native inspection must match the export on both sides of a band seam.
 const rect=[103,224,97,52],before=fs.readFileSync(file('after.rgb'));
 const roi=s.inspect({rect,compare:true});
 const actual=view(fs.readFileSync(file('inspect.u16')));
 for(let y=0;y<roi.h;y++){
  const k=idx(roi.x,roi.y+y);
  same(final.subarray(k,k+3*roi.w),actual.subarray(y*3*roi.w,(y+1)*3*roi.w));
 }
 const draft=await s.draft({...params,rect,filters:stack});
 assert.equal(draft.w,rect[2]);
 assert.ok(fs.readFileSync(file('live.rgb')).equals(fs.readFileSync(file('inspect.rgb'))));
 assert.ok(before.equals(fs.readFileSync(file('after.rgb'))));
 assert.equal(s.history.entries.length,count);
 const reopened=await Session.open(dir);
 await reopened.render({},true);
 reopened.export('ps');same(final,Buffer.concat([0,256].map(y=>fs.readFileSync(file('photo-'+y+'.bin')))));
 assert.equal(reopened.current.o.filters[1].detail.pfStyle,3);
 const cancelId='a'.repeat(32);fs.writeFileSync(file('cancel-'+cancelId),'');
 assert.throws(()=>reopened.export('tiff',false,cancelId),/取消/);
 assert.equal(fs.existsSync(file('photo-next.u16')),false);
 await assert.rejects(s.render({...params,detail:{pfStyle:12}}),/pfStyle/);
 console.log('PASS six distinct looks, 16-bit preview, PS bands, output, polarity, opacity, history, cancel',dir);
}
run().catch(e=>{console.error(e.stack);process.exitCode=1});
