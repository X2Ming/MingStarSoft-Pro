// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';
const assert=require('node:assert/strict');
const E=require('../../plugin/engine.js');
const {circleInPixels,project,unproject,ownerAt,dragPoint,spatialWeight,localStars}=require('./circle.js');
const initial=Object.freeze({cx:.63,cy:.37,radius:.1,feather:.5});
const frames=[[20000,15000],[15000,20000],[8256,5504],[5504,8256],[65535,1001],[699,517],[1000,1000]];
function near(a,b) {assert.ok(Math.abs(a-b)<1e-7,a+' != '+b);}
let cases=0;
for (const [w,h] of frames) {
  const frame={w,h};
  const c=circleInPixels(initial,frame);
  const r=Math.min(w,h)*.1;
  near(c.r,r);
  for (const divisor of [1,2,4,8]) for(const zoom of [.07,1,1.25,8]) {
    const view={panX:521.23,panY:-170.89,divisor,zoom};
    const s=project(c,view);
    for(const angle of [0,Math.PI/2,Math.PI/4,Math.PI,3*Math.PI/2]) {
      const pos={x:s.x+s.r*Math.cos(angle),y:s.y+s.r*Math.sin(angle)};
      const p=unproject(pos,view);
      near(Math.hypot(p.x-c.x,p.y-c.y),r);
      near(spatialWeight(c,p.x-.5,p.y-.5),0);
      assert.equal(ownerAt(pos,s),'radius');
    }
    const start=unproject(s,view);
    const moved=dragPoint(initial,frame,'move',start,{x:c.x+2,y:c.y+3});
    near(moved.cx*w,c.x+2); near(moved.cy*h,c.y+3);
    const grow=dragPoint(initial,frame,'radius',{x:c.x+r,y:c.y},{x:c.x+2*r,y:c.y});
    near(grow.radius,.2);
    assert.equal(ownerAt(s,s),'move');
    assert.equal(ownerAt(s,s,s.x),'split');
    assert.equal(ownerAt({x:s.x+s.r+13,y:s.y},s),'pan');
    cases++;
  }
}
const frame={w:20000,h:15000};
const c=circleInPixels(initial,frame);
near(c.r,1500);
near(spatialWeight(c,c.x-.5,c.y-.5+.75*c.r),.5);
const hard=circleInPixels({...initial,feather:0},frame);
near(spatialWeight(hard,c.x-.5,c.y-.5+c.r),0);
near(spatialWeight(hard,c.x-.5,c.y-.5+c.r-1),1);
assert.throws(()=>circleInPixels({...initial,cx:NaN},frame),RangeError);
assert.throws(()=>circleInPixels({...initial,radius:0},frame),RangeError);
const fixed=Object.freeze({x:35.5,y:35.5,r:4,flux:580,color:[.5,.7,1],p:1,select:.5});
const tiny=circleInPixels({...initial,cx:.5,cy:.5,radius:2/72},{w:72,h:72});
const stars=localStars([fixed,{...fixed,x:50}],tiny);
assert.equal(stars.length,1);
near(stars[0].select,.5);
assert.notEqual(stars[0],fixed);
const halo=E.paint(stars,{x:39,y:30,w:32,h:10},{model:'filter',amount:4.8,range:1.58,coreSwell:1.6,starSat:1.5});
assert.ok(halo.touched);
console.log('PASS',cases,'view combinations, gesture priority, feather, catalog immutability and halo outside circle');
