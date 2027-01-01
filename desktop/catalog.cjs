// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
// Chunked, lossless cache for dense fields. Never serialize the entire catalogue at once.
const fs=require('node:fs'),v8=require('node:v8'),zlib=require('node:zlib'),crypto=require('node:crypto');
const magic=Buffer.from('SSv1'),step=4096,maxBlock=16*1024*1024;
function save(file,id,data){
 const tmp=file+'.'+process.pid+'.part';
 try{
  const fd=fs.openSync(tmp,'w');
  try{
   const key=data.refs?'refs':'all',list=data[key];
   fs.writeFileSync(fd,magic);
   function block(obj){
    const buf=zlib.deflateRawSync(v8.serialize(obj),{level:1});
    if(buf.length>maxBlock)throw Error('星表分块超限');
    const header=Buffer.alloc(36);header.writeUInt32LE(buf.length);
    crypto.createHash('sha256').update(buf).digest().copy(header,4);
    fs.writeFileSync(fd,header);fs.writeFileSync(fd,buf);
   }
   block({id,key,length:list.length,data:{...data,[key]:undefined}});
   for(let i=0;i<list.length;i+=step)block(list.slice(i,i+step));
  }finally{fs.closeSync(fd)}
  fs.renameSync(tmp,file);
 }finally{if(fs.existsSync(tmp))fs.unlinkSync(tmp)}
}
function load(file,id){
 const fd=fs.openSync(file,'r');
 try{
  function read(n){
   const b=Buffer.allocUnsafe(n);
   if(fs.readSync(fd,b,0,n,null)!==n)throw Error('星表缓存不完整');
   return b;
  }
  if(!read(4).equals(magic)){
   if(fs.fstatSync(fd).size>96*1024*1024)return null;
   const b=fs.readFileSync(file);
   if(!crypto.createHash('sha256').update(b.subarray(32)).digest().equals(b.subarray(0,32)))return null;
   const old=v8.deserialize(b.subarray(32));
   return old.id===id?old.data:null;
  }
  function block(){
   const header=read(36),n=header.readUInt32LE();
   if(!n||n>maxBlock)throw Error('星表分块超限');
   const buf=read(n);
   if(!crypto.createHash('sha256').update(buf).digest().equals(header.subarray(4)))throw Error('星表分块校验失败');
   return v8.deserialize(zlib.inflateRawSync(buf,{maxOutputLength:maxBlock}));
  }
  const head=block();
  if(head.id!==id||!['refs','all'].includes(head.key)||!Number.isSafeInteger(head.length)||head.length<0)return null;
  const list=[];
  while(list.length<head.length){
   const chunk=block();
   if(!Array.isArray(chunk)||chunk.length!==Math.min(step,head.length-list.length))return null;
   list.push(...chunk);
  }
  head.data[head.key]=list;
  return head.data;
 }finally{fs.closeSync(fd)}
}
module.exports={save,load};
