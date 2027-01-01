// SPDX-License-Identifier: LicenseRef-MITNC-1.0
// Copyright (c) 2026 X2Ming
'use strict';

// Image space has its origin at the outer corner of pixel (0,0).
// StarSoft catalog coordinates, unlike pointer coordinates, denote pixel centres.
function circleInPixels(point, frame) {
  const {cx, cy, radius, feather} = point;
  const {w, h} = frame;
  if (![cx,cy,radius,feather,w,h].every(Number.isFinite) ||
      cx < 0 || cx > 1 || cy < 0 || cy > 1 || radius <= 0 ||
      feather < 0 || feather > 1 || w <= 0 || h <= 0) {
    throw new RangeError('无效的圆形控制点或画幅');
  }
  const r = radius * Math.min(w,h);
  return {x:cx*w, y:cy*h, r, inner:r*(1-feather)};
}

function project(circle, view) {
  const k = view.zoom / view.divisor;
  return {x:circle.x*k+view.panX, y:circle.y*k+view.panY, r:circle.r*k};
}

function unproject(pos, view) {
  const k = view.divisor / view.zoom;
  return {x:(pos.x-view.panX)*k, y:(pos.y-view.panY)*k};
}

// Pick ONE owner at pointer-down. Never switch from a handle to a pan mid-drag.
function ownerAt(pos, screen, splitX) {
  if (Number.isFinite(splitX) && Math.abs(pos.x-splitX)<=12) return 'split';
  const d = Math.hypot(pos.x-screen.x, pos.y-screen.y);
  if (d <= Math.min(10,screen.r/2)) return 'move';
  if (Math.abs(d-screen.r) <= 7) return 'radius';
  return 'pan';
}

function clamp(value, low, high) {
  return Math.min(high, Math.max(low,value));
}

function dragPoint(start, frame, action, down, current) {
  // Both positions are in original image pixels, with the same view transform.
  if (action==='move') return {...start,
    cx:clamp(start.cx+(current.x-down.x)/frame.w,0,1),
    cy:clamp(start.cy+(current.y-down.y)/frame.h,0,1)};
  if (action!=='radius') return start;
  const c=circleInPixels(start,frame);
  const delta=Math.hypot(current.x-c.x,current.y-c.y)-Math.hypot(down.x-c.x,down.y-c.y);
  return {...start,radius:clamp(start.radius+delta/Math.min(frame.w,frame.h),.01,1)};
}

function spatialWeight(circle, x, y) {
  const dx=x+.5-circle.x, dy=y+.5-circle.y;
  const d2=dx*dx+dy*dy;
  if (d2 >= circle.r*circle.r) return 0;
  if (d2 <= circle.inner*circle.inner) return 1;
  const t=(circle.r-Math.sqrt(d2))/(circle.r-circle.inner);
  return t*t*(3-2*t);
}

// Apply only to this pass's own candidates. No shared catalog mutation.
function localStars(stars, circle) {
  const selected=[];
  for (const s of stars) {
    const select=(s.select ?? 1)*spatialWeight(circle,s.x,s.y);
    if (select>0) selected.push({...s,select});
  }
  return selected;
}

if (typeof module!=='undefined') module.exports={circleInPixels,project,unproject,
  ownerAt,dragPoint,spatialWeight,localStars};
