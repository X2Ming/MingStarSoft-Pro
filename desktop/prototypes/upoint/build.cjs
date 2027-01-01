// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
// Build a private, offline preview from the local DSC4283 review files.
const fs=require('node:fs'), path=require('node:path');
const read=file=>fs.readFileSync(path.resolve(__dirname,file),'utf8');
const output=path.resolve(__dirname,'../../../..');
const samples=path.join(output,'4283-match081/lee');
const photo=fs.readFileSync(path.join(samples,'view0.jpg')).toString('base64');
const {followed}=JSON.parse(read(path.join(samples,'list.json')));
const source=['const stars='+JSON.stringify(followed)+';', 'const module={exports:{}};',
  read('../../../plugin/engine.js'),read('geometry.js'),read('scene.js'),read('ui.js'),read('events.js')].join('\n');
const page=read('index.html').replace('/* STYLES */',()=>read('style.css'))
  .replace('/* SCRIPT */',()=>source).replace('PHOTO_DATA',()=>photo);
const dest=path.join(output,'StarSoft-Desktop-0.8.10-Review','StarSoft-UPoint.html');
fs.mkdirSync(path.dirname(dest),{recursive:true});
fs.writeFileSync(dest,page);
console.log(dest,followed.length,'stars');
