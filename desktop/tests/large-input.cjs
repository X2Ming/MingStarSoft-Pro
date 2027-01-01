// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Generate a 300MP stress fixture by repeating the supplied source bands.
'use strict';
const fs=require('node:fs'),path=require('node:path');
const input=process.argv[3]||'4289',root=process.argv[2],src=path.join(root,'jobs',input),dst=path.join(root,'jobs','300');
const meta=JSON.parse(fs.readFileSync(path.join(src,'source.json'),'utf8'));
const {w,h}=meta,W=20000,H=15000;
fs.mkdirSync(dst);
for(const key of ['in','bg']){
 let base=-1,buf;
 for(let y=0;y<H;y+=256){
  const out=Buffer.allocUnsafe(6*W*Math.min(256,H-y));
  for(let j=y;j<Math.min(y+256,H);j++){
   const r=j%h,off=r%256;
   if(base!==r-off){base=r-off;buf=fs.readFileSync(path.join(src,key+'-'+base+'.bin'))}
   for(let x=0;x<W;x+=w)buf.copy(out,6*((j-y)*W+x),6*w*off,6*(w*off+Math.min(w,W-x)));
  }
  fs.writeFileSync(path.join(dst,key+'-'+y+'.bin'),out);
 }
}
fs.writeFileSync(path.join(dst,'source.json'),JSON.stringify({...meta,w:W,h:H,input:input+' repeated',background:input+' bg repeated'}));
