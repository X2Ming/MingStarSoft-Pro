// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const fs=require('fs'),path=require('path');
function makeSky(dir,w=640,h=480){
 fs.mkdirSync(dir,{recursive:true});
 const bg=new Uint16Array(3*w*h),orig=new Uint16Array(3*w*h);
 for(let y=0;y<h;y++)for(let x=0;x<w;x++){
  const j=3*(y*w+x);
  bg[j]=orig[j]=2600+Math.round(800*Math.sin(x/120)**2);
  bg[j+1]=orig[j+1]=2900+Math.round(700*Math.cos(y/110)**2);
  bg[j+2]=orig[j+2]=3600+Math.round(900*Math.sin((x+y)/180)**2);
 }
 // 4 bright stars in distinct quadrants + 24 medium stars so catalog & filterScale calibrate cleanly
 const stars=[
  {x:160,y:120,r:5.4,c:[0.62,0.82,1.0],a:61000},  // top-left blue bright star
  {x:480,y:120,r:5.6,c:[1.0,0.74,0.46],a:61000},  // top-right orange bright star
  {x:160,y:360,r:5.5,c:[0.95,0.96,1.0],a:60500},  // bottom-left white bright star
  {x:480,y:360,r:5.3,c:[0.70,0.88,1.0],a:60000}   // bottom-right blue bright star
 ];
 for(let gy=0;gy<4;gy++)for(let gx=0;gx<6;gx++){
  const sx=50+gx*104+(gy%2)*22,sy=55+gy*115;
  if(stars.some(s=>Math.hypot(s.x-sx,s.y-sy)<42))continue;
  stars.push({x:sx,y:sy,r:2.6+((gx+gy)%3)*0.6,c:[0.85,0.9,1.0],a:28000+((gx*7+gy*13)%18000)});
 }
 for(const s of stars){
  const R=Math.ceil(s.r*4.5);
  for(let y=Math.max(0,Math.floor(s.y-R));y<=Math.min(h-1,Math.ceil(s.y+R));y++)
   for(let x=Math.max(0,Math.floor(s.x-R));x<=Math.min(w-1,Math.ceil(s.x+R));x++){
    const d2=(x-s.x)**2+(y-s.y)**2;
    const g=Math.exp(-0.5*d2/(s.r*s.r*0.52));
    if(g<1e-4)continue;
    const j=3*(y*w+x);
    for(let c=0;c<3;c++)orig[j+c]=Math.min(65535,orig[j+c]+Math.round(s.a*s.c[c]*g));
   }
 }
 for(let y=0;y<h;y+=256){
  const rows=Math.min(256,h-y);
  const slice=arr=>Buffer.from(arr.buffer,arr.byteOffset+y*w*6,rows*w*6);
  fs.writeFileSync(path.join(dir,'in-'+y+'.bin'),slice(orig));
  fs.writeFileSync(path.join(dir,'bg-'+y+'.bin'),slice(bg));
 }
 fs.writeFileSync(path.join(dir,'source.json'),JSON.stringify({
  docId:99,name:'upoint-test.tif',w,h,depth:16,profile:'sRGB IEC61966-2.1',mode:'pair',screen:false,dpi:300
 }));
 return {w,h};
}

module.exports={makeSky};
