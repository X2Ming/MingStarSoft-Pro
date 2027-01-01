// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict');
const {StarIndex,boostSelection}=require('../selection.cjs');
const {cleanLocalMasks,weightAtStar}=require('../worker.cjs');
const E=require('../../plugin/engine.js');
const row={x:80,y:80,r:4,power:62,trust:1,color:[.67,.84,1]};
const match={...row,x:98,power:60};
const index=new StarIndex([row,match], '0123456789abcdef1234');
const ref=index.snap(80.5,80.5);
assert.ok(ref&&ref.power===62&&!ref.p&&!ref.flux);
const list=cleanLocalMasks([{id:'m',source:'inherit',kind:'point',cx:80.5/320,cy:80.5/240,lm:50,chr:50}]);
const input=[row,match].map(s=>({...s,score:20,scoreEff:20}));
for(const star of input){
 const w=weightAtStar(star,list[0],ref,320,240);
 assert.ok(Number.isFinite(w)&&w>.99);
}
const ctx={E,index,w:320,h:240,weightAtStar,raw:[],base:input};
const out=boostSelection(ctx,list,{limit:10,strength:1,grade:0},input);
assert.equal(out.hits[0].stars.length,2);
assert.ok(out.hits[0].stars.every(s=>s[3]>.99));
console.log('PASS finite default Lm/Chr for catalog samples, anchor and similar neighbour');
