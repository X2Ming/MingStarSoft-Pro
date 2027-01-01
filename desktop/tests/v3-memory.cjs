// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

const assert=require('node:assert/strict');
const {budget}=require('../bands.cjs');
const MiB=1024**2,GiB=1024*MiB;
delete process.env.STARSOFT_LOW_MEMORY;
const thumbnail=700*500,photo=5504*8256;
for(const total of [8,16,64]){
 const small=budget(thumbnail,1200*MiB,total*GiB);
 assert(!small.stream,'avoid reserving all free RAM for a 30 MB buffer set');
 assert.equal(small.threads,1);
 assert(budget(thumbnail,200*MiB,total*GiB).stream,'very low memory stays tiled');
 assert(budget(1800000,1200*MiB,total*GiB).stream,'keep the reserved headroom');
 assert(budget(photo,1200*MiB,total*GiB).stream);
 assert(budget(photo,4*GiB,total*GiB).stream);
 assert(budget(300000000,64*GiB,total*GiB).stream);
}
assert.equal(budget(photo,8*GiB,16*GiB).stream,false);
process.env.STARSOFT_LOW_MEMORY='1';
assert(budget(thumbnail,16*GiB,32*GiB).stream,'explicit preference wins');
console.log('PASS small and 45/300 MP memory budgets with 8, 16, 64 GB and explicit low memory');