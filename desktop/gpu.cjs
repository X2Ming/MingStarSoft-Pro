// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
// Windows x64. Use double precision at the same boundaries as the 16-bit CPU pipeline.
const path=require('node:path'),fs=require('node:fs');
const CL=String.raw`
#pragma OPENCL EXTENSION cl_khr_fp64 : enable
#pragma OPENCL FP_CONTRACT OFF
inline ushort code(double v){return convert_ushort_sat(round(v));}
inline double curve(double a,double b,double x){
 double u=clamp((x-a)/(b-a),0.,1.);return u*u*(3.-2.*u);
}
__kernel void shrink(__global const ushort *src,__global const ushort *zone,__global const ushort *protect,
                     __global const float *inner,__global const float *outer,__global ushort *out){
 int j=get_global_id(0),p=j/3,a=src[j];
 double z=zone[p]/65535.,q=protect[p]/65535.,v=outer[a],u=inner[a];
 out[j]=code(a+q*(v+z*(u-v)-a));
}
inline ushort peak3(__global const ushort *a,int j){return max(a[j],max(a[j+1],a[j+2]));}
__kernel void boost(__global const ushort *a,__global const float *kernelData,__global ushort *out,
                    int width,int height,int taps,double core,double keep,int tight){
 int p=get_global_id(0),j=p*3,x=p%width,y=p/width;
 double hi=peak3(a,j),v=hi/65535.;
 if(tight){
  if(v>0.){
   double focus=clamp(core,0.,1.),protect=clamp(keep,0.,1.);
   double center=curve(.12,.72,v);
   double kt=(.18+.39*center+focus*(.28*center-.12*(1.-center)))*(1.-protect*.72*curve(.36,.97,v));
   out[j]=code(a[j]*kt);out[j+1]=code(a[j+1]*kt);out[j+2]=code(a[j+2]*kt);
  }else{
   out[j]=0;out[j+1]=0;out[j+2]=0;
  }
  return;
 }
 double base=min(1.,core),k=1.-.74*base;
 if(v>.1 && core>0.){
  double peak=hi;
  for(int m=0;m<3*taps;m+=3){
   int xx=x+(int)kernelData[m],yy=y+(int)kernelData[m+1];
   if(xx<0||yy<0||xx>=width||yy>=height)continue;
   double q=peak3(a,3*(yy*width+xx));
   peak=max(peak,q*(double)kernelData[m+2]);
  }
  double focus=curve(.54,.98,hi/peak)*curve(.1,.32,v);
  k=1.+base*(.95*(1.-v)*focus-.74*(1.-focus));
  if(core>1.){
   double z=curve(.32,.88,hi/peak)*curve(.1,.28,v),b=clamp(v*k,0.,1.);
   k=(b+(1.-b)*(1.-exp(-2.2*(core-1.)*z)))/v;
  }
 }
 ushort r=code(a[j]*k),g=code(a[j+1]*k),b=code(a[j+2]*k);
 double h=max(r,max(g,b))/65535.;
 double f=h>.55 ? 1.-keep*(h-.55-.12*(1.-exp(-((h-.55)/.12))))/h:1.;
 out[j]=code(r*f);out[j+1]=code(g*f);out[j+2]=code(b*f);
}
inline double blend(double b,double s,int mode){
 if(mode==1)return min(1.,b+s);
 if(mode==2)return s>=1.?(b>0.?1.:0.):min(1.,b/(1.-s));
 if(mode==3)return max(b,s);
 return 1.-(1.-b)*(1.-s);
}
__kernel void compose(__global const ushort *star,__global const ushort *bg,__global const ushort *mask,
                      __global const ushort *extra,__global const ushort *halo,__global ushort *out,__global uchar *display,
                      __global uchar *preSoft,__global uchar *preBoost,int capture,int screen,int count,int bmode,double opacity,int smode){
 int j=get_global_id(0);
 double raw=star[j],b=screen<0?raw:(screen==1?round(bg[j]+(65535.-bg[j])*raw/65535.):screen==0?min(65535.,raw+bg[j]):screen==2?max((double)bg[j],raw):round(65535.*blend(bg[j]/65535.,raw/65535.,2)));
 if(capture&2)preBoost[j]=(uchar)round(b/257.);
 if(count>0&&mask[j/3]){
  double s=extra[j]/65535.,m=mask[j/3]*opacity/65535.;
  if(bmode==0&&count==2)b=round(b+m*(65535.-b)*s*(2.-s));
  else{
   double t=b/65535.;
   for(int i=0;i<count;i++)t=blend(t,s,bmode);
   b=round(b+m*(65535.*t-b));
  }
 }
 if(capture&1)preSoft[j]=(uchar)round(b/257.);
 if(smode>=0)b=smode==0?round(b+(65535.-b)*halo[j]/65535.):round(65535.*blend(b/65535.,halo[j]/65535.,smode));
 out[j]=code(b);if(capture&4)display[j]=(uchar)round(b/257.);
}
// Each pixel traverses its tile in the same y/x order as the CPU. Keep the
// per-add Float32 round trip and use doubles for radius and interpolation.
__kernel void optical(__global const double *params,__global const float *lut,
                      __global const int *offset,__global const int *stars,
                      __global ushort *out,int width,int top,int columns){
 int p=get_global_id(0),x=p%width,y=p/width+top;
 int cell=(y>>5)*columns+(x>>5);
 float a=0.0f,b=0.0f,c=0.0f;
 for(int k=offset[cell];k<offset[cell+1];k++){
  int i=6*stars[k];
  double dx=x-params[i],dy=y-params[i+1];
  double d2=dx*dx+dy*dy;
  if(d2>=params[i+3])continue;
  double t=sqrt(d2)/params[i+2]*64.;
  int j=(int)t,n=(int)params[i+5];
  if(j+1>=n)continue;
  double f=t-j;
  j+=(int)params[i+4];
  double r=lut[j]+f*((double)lut[j+1]-(double)lut[j]);
  j+=n;double g=lut[j]+f*((double)lut[j+1]-(double)lut[j]);
  j+=n;double z=lut[j]+f*((double)lut[j+1]-(double)lut[j]);
  a=convert_float_rte(a+(1.-a)*r);
  b=convert_float_rte(b+(1.-b)*g);
  c=convert_float_rte(c+(1.-c)*z);
 }
 int dst=p*3;
 out[dst]=code(a*65535.);out[dst+1]=code(b*65535.);out[dst+2]=code(c*65535.);
}
__kernel void blendHalo(__global const ushort *base,__global const ushort *halo,__global ushort *out,__global uchar *display,int smode,int emitDisplay){
 int j=get_global_id(0);
 double b=base[j];
 if(smode>=0)b=smode==0?round(b+(65535.-b)*halo[j]/65535.):round(65535.*blend(b/65535.,halo[j]/65535.,smode));
 out[j]=code(b);
 if(emitDisplay)display[j]=(uchar)round(b/257.);
}
`;
const modes=['screen','linearDodge','dodge','lighten'];
const scalar=v=>new Int32Array([v]),real=v=>new Float64Array([v]),ptr=v=>new BigUint64Array([BigInt(v)]);
const checked=(code,where)=>{if(code!==0)throw Error(where+' ('+code+')')};
const scratch=new Uint16Array(1);
function createMac(){
 const candidates=[
  path.join(__dirname,'starsoft_accel.node'),
  path.join(__dirname,'macos','accel','starsoft_accel.node')
 ];
 const modPath=candidates.find(p=>fs.existsSync(p));
 if(!modPath)throw Error('未找到 macOS 原生加速模块 (starsoft_accel.node)');
 const native=require(modPath);
 const taps=[];
 for(let y=-10;y<=10;y++)for(let x=-10;x<=10;x++){
  const d=Math.hypot(x,y),u=Math.max(0,Math.min(1,(d-3.5)/7));
  if(d<=10)taps.push(x,y,1-u*u*(3-2*u));
 }
 const weights=Float32Array.from(taps);
 return {
  name:native.deviceName(),
  release(){},
  shrink(raw,zone,prot,u,v,out){
   native.shrink(raw,zone,prot,u,v,out);
  },
  boost(star,bo,w,h,out){
   native.boost(star,weights,out,w,h,bo.core,bo.keep,bo.coreStyle==='tight'?1:0);
  },
  compose(star,bg,screen,mask,extra,bo,halo,fo,out,display,preSoft,preBoost){
   const cap=(preSoft?1:0)|(preBoost?2:0);
   native.compose(star,bg||null,mask||null,extra||null,halo||null,out,display||null,preSoft||null,preBoost||null,
    cap,screen,mask?bo.layers:0,modes.indexOf(bo.blendMode),bo.opacity,halo?modes.indexOf(fo.blendMode):-1);
  },
  paintFilter(E,chosen,box,fo,out){
   const {w,h}=box;
   if(w*h*3!==out.length||fo.model!=='filter'||fo.coreSwell<.68||chosen.length>3500)return false;
   const cut=fo.opticalKnee?11.5:9.5;
   const bytes=chosen.length*3*4*(Math.ceil(cut*(fo.range||1)*(fo.opticalKnee?1:1.10)*(fo.ranked?20:64)*1.45)+2);
   if(bytes>48*1024*1024)return false;
   const rows=E.filterProfiles(chosen,box,fo);
   if(!rows)return false;
   if(!rows.length){out.fill(0);return true}
   const nx=Math.ceil(w/32),ny=Math.ceil(h/32),total=nx*ny;
   const begin=new Int32Array(total+1),meta=new Float64Array(rows.length*6);
   let floats=0,links=0;
   const visit=(s,fn)=>{
    const right=Math.min(nx-1,Math.floor((s.u+s.R)/32)),bottom=Math.min(ny-1,Math.floor((s.v+s.R)/32));
    for(let j=Math.max(0,Math.floor((s.v-s.R)/32));j<=bottom;j++)
     for(let i=Math.max(0,Math.floor((s.u-s.R)/32));i<=right;i++)fn(j*nx+i);
   };
   for(const s of rows){
    visit(s,j=>{begin[j+1]++;links++});
    floats+=3*s.lutR.length;
    if(floats>12*1024*1024||links>4*1024*1024)return false;
   }
   if(!links){out.fill(0);return true}
   for(let i=1;i<=total;i++)begin[i]+=begin[i-1];
   const indices=new Int32Array(links),lut=new Float32Array(floats),next=begin.slice();
   let start=0;
   for(let i=0;i<rows.length;i++){
    const s=rows[i],n=s.lutR.length;
    meta.set([s.u,s.v,s.r,s.R*s.R,start,n],i*6);
    lut.set(s.lutR,start);lut.set(s.lutG,start+n);lut.set(s.lutB,start+2*n);
    start+=3*n;visit(s,j=>{indices[next[j]++]=i});
   }
   native.optical(meta,lut,begin,indices,out,w,h,nx);
   return true;
  },
  blendHalo(base,halo,fo,out,display){
   const smode=modes.indexOf(fo.blendMode);
   native.blendHalo(base,halo,out,display||null,smode);
  }
 };
}
function create(){
 if(process.platform==='darwin')return createMac();
 if(process.platform!=='win32'||process.arch!=='x64')throw Error('需要 Windows x64');
 const file='koffi.node',k=require(fs.existsSync(path.join(__dirname,file))?'./koffi.node':'./vendor/koffi-2.16.2-win32-x64/koffi.node');
 const lib=k.load(path.join(process.env.SystemRoot,'System32','OpenCL.dll'));
 const fn=(name,args,returns='int')=>lib.func(name,returns,args.split(' ').map(v=>({P:'void *',U:'uint32_t',H:'uint64_t',S:'str'}[v])));
 const platforms=fn('clGetPlatformIDs','U P P'),devices=fn('clGetDeviceIDs','H H U P P'),info=fn('clGetDeviceInfo','H U H P P');
 const ctx=fn('clCreateContext','P U P P P P','uint64_t'),queue=fn('clCreateCommandQueue','H H H P','uint64_t');
 const program=fn('clCreateProgramWithSource','H U P P P','uint64_t'),build=fn('clBuildProgram','H U P S P P');
 const kernel=fn('clCreateKernel','H S P','uint64_t'),buffer=fn('clCreateBuffer','H H H P P','uint64_t');
 const set=fn('clSetKernelArg','H U H P'),run=fn('clEnqueueNDRangeKernel','H H U P P P U P P');
 const read=fn('clEnqueueReadBuffer','H H U H H P U P P'),free=fn('clReleaseMemObject','H');
 const cleanup=[],release=()=>{while(cleanup.length)cleanup.pop()()};
 const status=new Int32Array(1);
 function own(handle,type){
  checked(status[0],type);
  const drop=fn('clRelease'+type,'H');cleanup.push(()=>drop(handle));
  return handle;
 }
 const ps=new BigUint64Array(12),list=[];
 checked(platforms(ps.length,ps,null),'platforms');
 for(const p of ps)if(p){
  const ds=new BigUint64Array(12);
  if(devices(p,4,ds.length,ds,null))continue;
  for(const d of ds)if(d){
   const name=Buffer.alloc(512),ram=ptr(0),fp=ptr(0);
   if(info(d,0x102b,name.length,name,null)||info(d,0x101f,8,ram,null)||info(d,0x1032,8,fp,null)||!fp[0])continue;
   list.push({id:d,name:name.toString().split('\0')[0],ram:Number(ram[0])});
  }
 }
 if(!list.length)throw Error('未找到支持双精度的 OpenCL 显卡');
 const dev=list.sort((a,b)=>b.ram-a.ram)[0];
 try{
  const c=own(ctx(null,1,ptr(dev.id),null,null,status),'Context');
  const q=own(queue(c,dev.id,0,status),'CommandQueue');
  const src=Buffer.from(CL+'\0');
  const prog=own(program(c,1,ptr(k.address(src)),null,status),'Program');
  if(build(prog,1,ptr(dev.id),'-cl-std=CL1.2',null,null)){
   const msg=Buffer.alloc(8192);
   fn('clGetProgramBuildInfo','H H U H P P')(prog,dev.id,0x1183,msg.length,msg,null);
   throw Error('OpenCL '+msg.toString().split('\0')[0].slice(0,350));
  }
  const kernels={};
  for(const name of ['shrink','boost','compose','blendHalo','optical'])kernels[name]=own(kernel(prog,name,status),'Kernel');
  function dispatch(name,n,inputs,outputs,args=[]){
   const op=kernels[name],mem=[];
   let slot=0;
   const bind=data=>checked(set(op,slot++,data.byteLength,data),'bind '+name);
   try{
    for(const a of [...inputs,...outputs]){
     const input=mem.length<inputs.length;
     const handle=buffer(c,input?36:2,a.byteLength,input?a:null,status);
     checked(status[0],'buffer');mem.push(handle);bind(ptr(handle));
    }
    for(const a of args)bind(a);
    checked(run(q,op,1,null,ptr(n),null,0,null,null),'run '+name);
    outputs.forEach((a,i)=>checked(read(q,mem[inputs.length+i],1,0,a.byteLength,a,0,null,null),'read '+name));
   }finally{for(const handle of mem)free(handle)}
  }
  const taps=[];
  for(let y=-10;y<=10;y++)for(let x=-10;x<=10;x++){
   const d=Math.hypot(x,y),u=Math.max(0,Math.min(1,(d-3.5)/7));
   if(d<=10)taps.push(x,y,1-u*u*(3-2*u));
  }
  const weights=Float32Array.from(taps);
  // Never reserve the entire image on low VRAM cards, including the non-streaming CPU path.
  const maxPixels=Math.max(262144,Math.min(16777216,Math.floor(dev.ram/128)));
  return {
   name:dev.name,release,
   shrink(raw,zone,prot,u,v,out){
    for(let i=0;i<zone.length;i+=maxPixels){
     const end=Math.min(i+maxPixels,zone.length);
     dispatch('shrink',3*(end-i),[raw.subarray(3*i,3*end),zone.subarray(i,end),prot.subarray(i,end),u,v],[out.subarray(3*i,3*end)]);
    }
   },
   boost(star,bo,w,h,out){
    const rows=Math.max(1,Math.floor(maxPixels/w)),pad=bo.coreStyle==='tight'?0:10;
    for(let y=0;y<h;y+=rows){
     const start=Math.max(0,y-pad),bottom=Math.min(h,y+rows),end=Math.min(h,bottom+pad);
     const input=star.subarray(3*w*start,3*w*end);
     const dst=pad?new Uint16Array(input.length):out.subarray(3*w*y,3*w*bottom);
     dispatch('boost',w*(end-start),[input,weights],[dst],[scalar(w),scalar(end-start),scalar(weights.length/3),real(bo.core),real(bo.keep),scalar(bo.coreStyle==='tight'?1:0)]);
     if(pad)out.set(dst.subarray(3*w*(y-start),3*w*(bottom-start)),3*w*y);
    }
   },
   compose(star,bg,screen,mask,extra,bo,halo,fo,out,display,preSoft,preBoost){
    // Transfer bounded bands so a 45 MP frame does not require a full set of VRAM copies.
    const block=3*Math.min(2097152,maxPixels);
    const cap=(preSoft?1:0)|(preBoost?2:0)|(display?4:0);
    for(let start=0;start<star.length;start+=block){
     const end=Math.min(star.length,start+block);
     const part=a=>a?a.subarray(start,end):scratch;
     dispatch('compose',end-start,[part(star),part(bg),mask?mask.subarray(start/3,end/3):scratch,part(extra),part(halo)],
      [part(out),part(display),part(preSoft),part(preBoost)],[scalar(cap),scalar(screen),scalar(mask?bo.layers:0),scalar(modes.indexOf(bo.blendMode)),real(bo.opacity),scalar(halo?modes.indexOf(fo.blendMode):-1)]);
    }
   },
   paintFilter(E,chosen,box,fo,out){
    const {w,h}=box;
    if(w*h*3!==out.length||fo.model!=='filter'||fo.coreSwell<.68||chosen.length>3500)return false;
    const cut=fo.opticalKnee?11.5:9.5;
   const bytes=chosen.length*3*4*(Math.ceil(cut*(fo.range||1)*(fo.opticalKnee?1:1.10)*(fo.ranked?20:64)*1.45)+2);
    if(bytes>48*1024*1024)return false;
    const rows=E.filterProfiles(chosen,box,fo);
    if(!rows)return false;
    if(!rows.length){out.fill(0);return true}
    const nx=Math.ceil(w/32),ny=Math.ceil(h/32),total=nx*ny;
    const begin=new Int32Array(total+1),meta=new Float64Array(rows.length*6);
    let floats=0,links=0;
    const visit=(s,fn)=>{
     const right=Math.min(nx-1,Math.floor((s.u+s.R)/32)),bottom=Math.min(ny-1,Math.floor((s.v+s.R)/32));
     for(let j=Math.max(0,Math.floor((s.v-s.R)/32));j<=bottom;j++)
      for(let i=Math.max(0,Math.floor((s.u-s.R)/32));i<=right;i++)fn(j*nx+i);
    };
    for(const s of rows){
     visit(s,j=>{begin[j+1]++;links++});
     floats+=3*s.lutR.length;
     if(floats>12*1024*1024||links>4*1024*1024)return false;
    }
    if(!links){out.fill(0);return true}
    for(let i=1;i<=total;i++)begin[i]+=begin[i-1];
    const indices=new Int32Array(links),lut=new Float32Array(floats),next=begin.slice();
    let start=0;
    for(let i=0;i<rows.length;i++){
     const s=rows[i],n=s.lutR.length;
     meta.set([s.u,s.v,s.r,s.R*s.R,start,n],i*6);
     lut.set(s.lutR,start);lut.set(s.lutG,start+n);lut.set(s.lutB,start+2*n);
     start+=3*n;visit(s,j=>{indices[next[j]++]=i});
    }
    const block=Math.max(1,Math.floor(maxPixels/w));
    for(let top=0;top<h;top+=block){
     const end=Math.min(h,top+block);
     dispatch('optical',w*(end-top),[meta,lut,begin,indices],[out.subarray(top*w*3,end*w*3)],[scalar(w),scalar(top),scalar(nx)]);
    }
    return true;
   },
   blendHalo(base,halo,fo,out,display){
    const block=3*Math.min(2097152,maxPixels);
    const smode=modes.indexOf(fo.blendMode);
    for(let start=0;start<base.length;start+=block){
     const end=Math.min(base.length,start+block);
     const part=a=>a?a.subarray(start,end):scratch;
     dispatch('blendHalo',end-start,[part(base),part(halo)],[part(out),part(display)],[scalar(smode),scalar(display?1:0)]);
    }
   }
  };
 }catch(e){release();throw e}
}
module.exports={create};
