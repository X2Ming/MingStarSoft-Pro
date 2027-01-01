// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

// Companion detector for undersampled stars. Input is an ORIGINAL, linear
// positive star residual with at least a four-pixel apron around this tile.
// The resolved-star index, pre-shrink measurements and old projects stay intact.
const clamp=x=>x<=0?0:x>=1?1:x;
const stride=8;
// The positive residual clips negative values at zero. On noisy skies a
// single 16-sample ring can have zero MAD. A robust high-pass estimate in
// each 32x32 patch also sees clipped noise, without fitting a sloping sky.
// Use a fixed histogram, bounded work and memory independent of star count.
function localNoise(Y,w,dx,dy,t){
 const width=Math.ceil(t.w/32),height=Math.ceil(t.h/32);
 const noise=new Float32Array(width*height),hist=new Uint16Array(512);
 for(let row=0;row<height;row++)for(let col=0;col<width;col++){
  const x0=dx+Math.min(col*32,Math.max(0,t.w-32)),x1=Math.min(x0+32,dx+t.w);
  const y0=dy+Math.min(row*32,Math.max(0,t.h-32)),y1=Math.min(y0+32,dy+t.h);
  hist.fill(0);
  for(let y=y0;y<y1-1;y++)for(let x=x0,i=y*w+x0;x<x1-1;x++,i++){
   const high=Math.abs((Y[i]-Y[i+1])-(Y[i+w]-Y[i+1+w]));
   hist[Math.min(511,Math.round(4096*high))]++;
  }
  let n=Math.ceil(.60*(x1-x0-1)*(y1-y0-1)),i=0;
  while(i<511&&(n-=hist[i])>0)i++;
  noise[row*width+col]=i/4096;
 }
 return noise;
}
function scan(rgb,b,t,known,E,field){
 const {w,h}=b,dx=t.x-b.x,dy=t.y-b.y;
 const Y=new Float32Array(w*h),covered=new Uint8Array(w*h);
 for(let p=0,i=0;p<Y.length;p++,i+=3)Y[p]=(.24*rgb[i]+.52*rgb[i+1]+.24*rgb[i+2])/65535;
 // Exclude original detections even when their centre lies in another tile.
 for(let k=0;k<known.length;k+=3){
  const x=known[k]-b.x,y=known[k+1]-b.y,r=1.15*known[k+2]+.75;
  if(x+r<dx||y+r<dy||x-r>=dx+t.w||y-r>=dy+t.h)continue;
  const lo=Math.max(0,Math.ceil(x-r)),hi=Math.min(w-1,x+r);
  for(let v=Math.max(0,Math.ceil(y-r));v<=Math.min(h-1,y+r);v++){
   const r2=r*r-(y-v)*(y-v);
   for(let u=lo;u<=hi;u++)if((x-u)*(x-u)<=r2)covered[v*w+u]=1;
  }
 }
 const ring=new Float32Array(16),noiseMap=localNoise(Y,w,dx,dy,t),columns=Math.ceil(t.w/32);
 const offsets=[4,4+2*w,3+3*w,2+4*w,4*w,4*w-2,3*w-3,2*w-4,-4,-4-2*w,-3-3*w,-2-4*w,-4*w,2-4*w,3-3*w,4-2*w];
 let out=new Float32Array(2048*stride),k=0;
 const xr=Math.min(w-4,dx+t.w),yr=Math.min(h-4,dy+t.h);
 for(let y=Math.max(dy,4);y<yr;y++)for(let x=Math.max(dx,4),i=y*w+x;x<xr;x++,i++){
  const v=Y[i];
  if(v<.029||covered[i]||v<=Y[i-1]||v<Y[i+1]||v<=Y[i-w]||v<Y[i+w]||
     v<=Y[i-w-1]||v<=Y[i-w+1]||v<Y[i+w-1]||v<Y[i+w+1])continue;
  // A lone sensor defect, a one-pixel trail or a colour-only impulse
  // cannot pass by virtue of a high central pixel alone.
  if(Math.min(Y[i-1]+Y[i+1],Y[i-w]+Y[i+w])<.105*v)continue;
  for(let j=0;j<16;j++)ring[j]=Y[i+offsets[j]];
  ring.sort();
  const floor=(ring[5]+ring[6])*.5,peak=v-floor;
  if(peak<.027||ring[2]>.46*v)continue;
  for(let j=0;j<16;j++)ring[j]=Math.abs(ring[j]-floor);
  ring.sort();
  const highPass=noiseMap[((y-dy)>>5)*columns+((x-dx)>>5)];
  const noise=Math.max(.0032,1.4826*ring[7],highPass),snr=peak/noise;
  if(snr<6.2)continue;
  const low=Math.max(.085*peak,1.8*noise),th=.20*peak;
  let n=0,high=0,flux=0,sx=0,sy=0,xx=0,yy=0,xy=0,red=0,green=0,blue=0;
  for(let j=-1;j<=1;j++)for(let a=-1;a<=1;a++){
   const z=i+j*w+a,p=Y[z]-floor;
   if(p<low)continue;
   n++;if(p>th)high++;
   flux+=p;sx+=a*p;sy+=j*p;xx+=a*a*p;yy+=j*j*p;xy+=a*j*p;
   const c=3*z;
   red+=rgb[c];green+=rgb[c+1];blue+=rgb[c+2];
  }
  if(n<4||high<2||flux<1.46*peak||flux<.09)continue;
  const ux=sx/flux,uy=sy/flux;
  xx=xx/flux-ux*ux;yy=yy/flux-uy*uy;xy=xy/flux-ux*uy;
  const s2=xx+yy,e=Math.sqrt((xx-yy)**2+4*xy*xy)/s2;
  if(!(s2>.22&&e<.67)||Math.abs(ux)>.58||Math.abs(uy)>.58)continue;
  // The longer baseline distinguishes a round PSF from diagonal or
  // resampled satellite trails and extended textured background.
  let tail=0,bright=0;
  for(let j=-2;j<=2;j++)for(let a=-2;a<=2;a++){
   if(Math.abs(j)!==2&&Math.abs(a)!==2)continue;
   const p=Y[i+j*w+a]-floor;
   if(p>.43*peak)bright++;
   if(p>low)tail+=Math.min(peak,p);
  }
  if(bright>=7||tail>1.08*flux)continue;
  if((Y[i-2]>.55*v&&Y[i+2]>.55*v)||(Y[i-2*w]>.55*v&&Y[i+2*w]>.55*v)||
     (Y[i-2*w-2]>.55*v&&Y[i+2*w+2]>.55*v)||(Y[i-2*w+2]>.55*v&&Y[i+2*w-2]>.55*v))continue;
  const scale=Math.max(red,green,blue);
  if(red+green+blue<1.29*scale)continue;
  const ink=(Math.round(255*red/scale)<<16)|(Math.round(255*green/scale)<<8)|Math.round(255*blue/scale);
  const X=b.x+x+ux,Yp=b.y+y+uy;
  const bg=field?E.sampleGrid(field.lum,field.gw,field.gh,field.w,field.h,X,Yp):0;
  const mass=flux+Math.min(.65*flux,.78*tail);
  const r=Math.max(.54,Math.min(1.88,Math.sqrt(.221*mass/peak)));
  const power=mass/Math.max(.32,1-bg)*(.75+.25*peak);
  const confidence=.48+.24*clamp((snr-6)/16)+.18*(1-e)+.10*clamp((n-4)/4);
  if(k===out.length){const more=new Float32Array(k*2);more.set(out);out=more}
  out[k++]=X;out[k++]=Yp;out[k++]=r;out[k++]=power;
  out[k++]=peak;out[k++]=ink;out[k++]=confidence;out[k++]=bg;
 }
 return out.slice(0,k);
}

// All measurements stay in one 32-byte record, shared by every layer.
// Never allocate a PSF, colour array, long string key or image per small star.
class Point {
 constructor(data,offset){this.data=data;this.offset=offset;this.ri=-1;this.bin=0;this.select=1}
 toJSON(){return {x:this.x,y:this.y,r:this.r,power:this.power,p:this.p,ink:this.ink,trust:this.trust,bg:this.bg,small:true,select:this.select}}
 get small(){return true}
 get fine(){return true}
 get x(){return this.data[this.offset]}
 get y(){return this.data[this.offset+1]}
 get r(){return this.data[this.offset+2]}
 get power(){return this.data[this.offset+3]}
 get p(){return this.data[this.offset+4]}
 get ink(){return this.data[this.offset+5]}
 get trust(){return this.data[this.offset+6]}
 get bg(){return this.data[this.offset+7]}
 get level(){return clamp(Math.log(Math.max(2,this.power)/2)/Math.log(65))}
 get color(){const c=this.ink;return [(c>>16)/255,(c>>8&255)/255,(c&255)/255]}
 get marker(){
  const c=this.ink,a=.14+.46*clamp(this.p*1.45);
  return (Math.round((c>>16)*a)<<16)|(Math.round((c>>8&255)*a)<<8)|Math.round((c&255)*a);
 }
 withWeight(value){
  const p=new Point(this.data,this.offset);
  p.ri=this.ri;p.bin=this.bin;p.select=value;return p;
 }
}
function points(blocks){
 const rows=[];
 for(const data of blocks)for(let i=0;i<data.length;i+=stride)rows.push(new Point(data,i));
 // A demosaiced hot pixel can have convincing colour and shape. In a
 // genuinely dense field require a little support nearby. Do not infer a
 // horizon, use a fixed crop or penalize genuinely sparse fields.
 if(rows.length<4096)return rows;
 const cells=new Map(),cell=p=>(p.y>>6)*65536+(p.x>>6);
 for(const p of rows){const k=cell(p);cells.set(k,1+(cells.get(k)||0))}
 let dense=0;
 for(const n of cells.values())if(n>=8)dense++;
 if(dense*2<cells.size)return rows;
 return rows.filter(p=>{
  const k=cell(p);
  if(cells.get(k)>3)return true;
  let n=0;
  for(let dy=-1;dy<=1;dy++)for(let dx=-1;dx<=1;dx++){
   n+=cells.get(k+dy*65536+dx)||0;
   if(n>3)return true;
  }
  return false;
 });
}

// An undersampled core has no measurable shoulder to repair. Integrate a
// continuous two-width PSF against the original flux instead. The weak wing
// survives at fit zoom, without inventing a resolved white core. The same
// stamp updates the live transmittance cache and the final raster.
const expTab=new Float32Array(1025);
for(let i=0;i<expTab.length;i++)expTab[i]=Math.exp(-i*(8/1024));
function expNeg(v){
 if(v>=8)return 0;
 const t=v*128,i=t|0;
 return expTab[i]+(expTab[i+1]-expTab[i])*(t-i);
}
// Accumulate the two positive lobes separately. Their gains are scalar
// coefficients, so dragging amount/wing balance needs only a screen-sized
// merge. Use the same saturating response for a native tile and a live view.
// Saturating after summing incident light avoids whitening crowded groups.
function coefficients(fo){
 const amount=fo.amount;
 const far=.35+.23*(fo.wingShift||0)+.11*clamp(amount/4.8);
 return {near:amount*(1-far)*(.78+.22*(fo.coreStrength??1)),far:amount*far};
}
function stamp(E,fo,s,x,y,d,buf,w,h,weight,second,gain){
 const c=s.ink,range=fo.range||1,spread=fo.coreSwell??1;
 const r=s.r;
 const sigma=r*(.83+.25*spread)*Math.pow(range,.74);
 const wing=r*(1.77+.22*spread)*range;
 const area=d*d,box=(area-1)/12;
 const v1=(sigma*sigma+box)/area,v2=(wing*wing+box)/area;
 const radius=4*Math.sqrt(Math.max(v1,v2));
 const xmax=Math.min(w-1,x+radius),ymax=Math.min(h-1,y+radius);
 const xmin=Math.max(0,Math.ceil(x-radius)),ymin=Math.max(0,Math.ceil(y-radius));
 if(xmin>xmax||ymin>ymax||!weight)return;
 let cr=(c>>16)/255,cg=(c>>8&255)/255,cb=(c&255)/255;
 if(fo.warmth||fo.hue)[cr,cg,cb]=E.toneStar({color:[cr,cg,cb]},fo).color;
 const sat=1+.43*(fo.starSat||0),tint=fo.tint??.85;
 const l=.24*cr+.52*cg+.24*cb;
 const red=1-tint*(1-clamp(l+(cr-l)*sat)),green=1-tint*(1-clamp(l+(cg-l)*sat)),blue=1-tint*(1-clamp(l+(cb-l)*sat));
 const signal=s.power*(1-clamp(s.bg)*.63)/(Math.max(.36,l)*(.75+.25*s.p));
 const exposure=(.4+.6*s.trust)*(.45+.55*clamp(s.p/.12))*(fo.bgBoost==null?1:1+.45*(fo.bgBoost-1)*s.bg);
 const energy=signal*exposure*weight*(fo.gentle?.66:.77)/(area*2*Math.PI);
 const body=energy/v1,halo=energy/v2;
 const a=.5/v1,b=.5/v2;
 for(let j=ymin;j<=ymax;j++){
  const dy=(j-y)**2;
  for(let i=xmin;i<=xmax;i++){
   const rr=dy+(i-x)**2,u=body*expNeg(a*rr),v=halo*expNeg(b*rr);
   if(!u&&!v)continue;
   const k=(j*w+i)*3,n=second?u:gain.near*u+gain.far*v;
   buf[k]+=n*red;buf[k+1]+=n*green;buf[k+2]+=n*blue;
   if(second){second[k]+=v*red;second[k+1]+=v*green;second[k+2]+=v*blue}
  }
 }
}
function paint(E,chosen,b,fo,d=1,ox=0,oy=0){
 const resolved=[],{w,h}=b;
 let depth;
 const gain=coefficients(fo);
 for(const s of chosen){
  const x=(s.x-ox+.5)/d-.5,y=(s.y-oy+.5)/d-.5;
  if(!s.small){
   resolved.push(d===1&&!ox&&!oy?s:{...s,x,y,r:s.r/d});continue;
  }
  depth??=new Float32Array(3*w*h);
  stamp(E,fo,s,x-b.x,y-b.y,d,depth,w,h,s.select,null,gain);
 }
 const rgb=resolved.length?E.paint(resolved,b,fo).rgb:new Uint16Array(3*w*h);
 if(depth)for(let i=0;i<rgb.length;i++)if(depth[i]>0)rgb[i]=Math.round(65535-(65535-rgb[i])/(1+depth[i]));
 return rgb;
}
module.exports={scan,points,paint,stamp,coefficients};
