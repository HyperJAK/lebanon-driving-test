import * as THREE from 'three';
import { Vehicle } from './vehicle.js';
import { CARS } from './cars.js';
import { COLORS } from './world.js';
import { GRAPHICS as G } from './config.js';
import { lineRel, aligned } from './rules.js';

const D2R = Math.PI / 180;
const right = h => ({ x: -Math.cos(h), z: Math.sin(h) }); // right-hand side of heading h

// ---- Traffic lights -----------------------------------------------------------
// approaches: [{h: traffic heading in degrees, dist: stop line distance from centre, group: 'A'|'B'}]
export function trafficLights(world, layout, x, z, approaches, { greenA = 16, greenB = 10, amber = 3, allRed = 1.5, roadW = 10 } = {}) {
  const cycle = greenA + amber + allRed + greenB + amber + allRed;
  const stateOf = (group, t) => {
    t %= cycle;
    const [g, a, start] = group === 'A' ? [greenA, amber, 0] : [greenB, amber, greenA + amber + allRed];
    const u = t - start; return u >= 0 && u < g ? 'G' : u >= g && u < g + a ? 'A' : 'R';
  };
  const lights = approaches.map(ap => {
    const h = ap.h * D2R, f = { x: Math.sin(h), z: Math.cos(h) }, r = right(h);
    const sx = x - f.x * ap.dist + r.x * roadW / 4, sz = z - f.z * ap.dist + r.z * roadW / 4;
    world.rect(sx, sz, roadW / 2, 0.4, ap.h + 90, COLORS.white);
    const lt = { x: sx, z: sz, h, hw: roadW / 4 + 0.3, group: ap.group, state: 'R' };
    // pole + head
    const px = sx + r.x * (roadW / 4 + 1.2), pz = sz + r.z * (roadW / 4 + 1.2), y0 = world.heightAt(px, pz), grp = new THREE.Group();
    const pole = new THREE.Mesh(new THREE.CylinderGeometry(0.07, 0.07, 3.2, 6), new THREE.MeshLambertMaterial({ color: 0x333333 })); pole.position.y = 1.6;
    const box = new THREE.Mesh(new THREE.BoxGeometry(0.35, 1, 0.25), new THREE.MeshLambertMaterial({ color: 0x1a1a1a })); box.position.y = 3.5;
    grp.add(pole, box);
    lt.mats = ['#ff2020', '#ffb000', '#20ff40'].map((c, i) => {
      const m = new THREE.MeshBasicMaterial({ color: 0x222222 }); m.on = new THREE.Color(c);
      const s = new THREE.Mesh(new THREE.CircleGeometry(0.12, 10), m); s.position.set(0, 3.82 - i * 0.32, -0.13); s.rotation.y = Math.PI; grp.add(s);
      return m;
    });
    grp.position.set(px, y0, pz); grp.rotation.y = h; world.root.add(grp);
    world.colliders.push({ type: 'circle', x: px, z: pz, r: 0.1, kind: 'pole' });
    return lt;
  });
  let t = Math.random() * cycle;
  world.updaters.push(dt => {
    t += dt;
    for (const lt of lights) {
      lt.state = stateOf(lt.group, t);
      lt.mats.forEach((m, i) => m.color.copy('RAG'[i] === lt.state ? m.on : new THREE.Color(0x222222)));
    }
  });
  (layout.lights ||= []).push(...lights);
  return lights;
}

// Stop sign + painted line for traffic heading hDeg, stop line `dist` before (x,z)
export function stopSign(world, layout, x, z, hDeg, dist, roadW = 10) {
  const h = hDeg * D2R, f = { x: Math.sin(h), z: Math.cos(h) }, r = right(h);
  const sx = x - f.x * dist + r.x * roadW / 4, sz = z - f.z * dist + r.z * roadW / 4;
  world.rect(sx, sz, roadW / 2, 0.5, hDeg + 90, COLORS.white);
  world.text(sx - f.x * 2.5, sz - f.z * 2.5, hDeg, 'STOP', 3.2);
  world.sign(sx + r.x * (roadW / 4 + 1.2), sz + r.z * (roadW / 4 + 1.2), hDeg, 'stop');
  (layout.stopSigns ||= []).push({ x: sx, z: sz, h, hw: roadW / 4 + 0.3 });
}

// ---- AI cars ------------------------------------------------------------------
export function densify(pts, step = 3, closed = true) {
  const src = closed ? [...pts, pts[0]] : pts, out = [];
  for (let i = 0; i < src.length - 1; i++) {
    const [ax, az] = src[i], [bx, bz] = src[i + 1], n = Math.max(1, Math.round(Math.hypot(bx - ax, bz - az) / step));
    for (let k = 0; k < n; k++) out.push({ x: ax + (bx - ax) * k / n, z: az + (bz - az) * k / n });
  }
  if (!closed) out.push({ x: src.at(-1)[0], z: src.at(-1)[1] });
  return out;
}
// Offsets a polyline to the right-hand lane (driving on the right).
export function laneOf(pts, offset, closed = true) {
  const n = pts.length, out = [];
  for (let i = 0; i < n; i++) {
    const p = pts[i], prev = pts[(i - 1 + n) % n], next = pts[(i + 1) % n];
    const seg = (a, b) => { const dx = b[0] - a[0], dz = b[1] - a[1], l = Math.hypot(dx, dz); return [-dz / l, dx / l]; };
    const r1 = !closed && i === 0 ? null : seg(prev, p), r2 = !closed && i === n - 1 ? null : seg(p, next);
    const rr = r1 && r2 ? [r1[0] + r2[0], r1[1] + r2[1]] : (r1 || r2), k = r1 && r2 ? 1 / (1 + r1[0] * r2[0] + r1[1] * r2[1]) : 1;
    out.push([p[0] + rr[0] * offset * (r1 && r2 ? k : 1), p[1] + rr[1] * offset * (r1 && r2 ? k : 1)]);
  }
  return out;
}

export class AIDriver {
  constructor(world, layout, path, { speed = 12, spec, color, closed = true, startIndex = 0, ambulance = false, wrap = false, ignoreLights = false } = {}) {
    this.world = world; this.layout = layout; this.path = path; this.closed = closed;
    this.cruise = speed; this.i = startIndex % path.length; this.wrap = wrap; this.ignoreLights = ignoreLights;
    const pool = CARS.filter(c => c !== CARS[0] && (!c.heavy || G.preset === 'ultra')); // heavy models only in traffic on Ultra
    spec ||= pool[Math.floor(Math.random() * pool.length)];
    const palette = ['#e8e8e8', '#1c1c1c', '#9aa3ad', '#7a1d1d', '#1f3d6b', '#c9b28a', '#ffffff', '#335533'];
    this.car = new Vehicle(spec, world, { ai: true, color: color || palette[Math.floor(Math.random() * palette.length)] });
    this.car.engine = true; this.car.gear = 'D'; this.car.handbrake = false; this.car.lights = world.night ? 1 : 0;
    const p = path[this.i], q = path[(this.i + 1) % path.length];
    this.car.place(p.x, p.z, Math.atan2(q.x - p.x, q.z - p.z) / D2R, 'D', true); this.car.handbrake = false;
    world.vehicles.push(this.car);
    this.done = false; this.hold = false;
    if (ambulance) this.makeAmbulance();
    world.updaters.push(dt => this.update(dt));
  }
  makeAmbulance() {
    const bar = new THREE.Group(), r = new THREE.MeshBasicMaterial({ color: 0xff0000 }), b = new THREE.MeshBasicMaterial({ color: 0x0044ff });
    const geo = new THREE.BoxGeometry(0.4, 0.15, 0.25);
    const ml = new THREE.Mesh(geo, r), mr = new THREE.Mesh(geo, b); ml.position.x = 0.25; mr.position.x = -0.25; bar.add(ml, mr);
    bar.position.y = this.car.spec.H + 0.1; this.car.mesh.root.add(bar); this.siren = { ml, mr, t: 0 };
  }
  update(dt) {
    const c = this.car, P = this.path;
    if (this.done) return;
    // follow path
    while (Math.hypot(P[this.i].x - c.x, P[this.i].z - c.z) < 5) {
      this.i++;
      if (this.i >= P.length) { if (this.closed) this.i = 0; else if (this.wrap) { this.i = 1; const a = P[0], b = P[1]; c.place(a.x, a.z, Math.atan2(b.x - a.x, b.z - a.z) / D2R, 'D', true); c.handbrake = false; c.v = this.cruise; } else { this.done = true; this.onDone?.(); return; } }
    }
    const tp = P[this.i], dx = tp.x - c.x, dz = tp.z - c.z;
    let err = Math.atan2(dx, dz) - c.h; err = Math.atan2(Math.sin(err), Math.cos(err));
    c.steer = THREE.MathUtils.clamp(Math.atan(2 * c.spec.wheelbase * Math.sin(err) / Math.max(4, Math.hypot(dx, dz))), -0.6, 0.6);
    // target speed: corners, lights, cars ahead, pedestrians
    const k = P[(this.i + 3) % P.length], k2 = P[(this.i + 6) % P.length];
    const turn = Math.abs(Math.atan2(Math.sin(Math.atan2(k2.x - k.x, k2.z - k.z) - c.h), Math.cos(Math.atan2(k2.x - k.x, k2.z - k.z) - c.h)));
    let target = this.hold ? 0 : turn > 0.5 ? Math.min(this.cruise, 6) : this.cruise;
    const f = c.fwd, stopAt = d => { target = Math.min(target, Math.sqrt(Math.max(0, 2 * 4 * (d - 1.5)))); }; // comfortable 4 m/s² stop
    for (const lt of this.ignoreLights ? [] : this.layout.lights || []) {
      if (lt.state === 'G' || aligned(c, lt.h) < 0.8) continue;
      const r = lineRel(c.frontBumper(), lt);
      if (Math.abs(r.lat) < 3 && r.along < 0 && r.along > -40 && !(lt.state === 'A' && r.along > -6)) stopAt(-r.along);
    }
    for (const v of this.world.vehicles) {
      if (v === c) continue;
      const ox = v.x - c.x, oz = v.z - c.z, along = ox * f.x + oz * f.z, lat = ox * f.z - oz * f.x;
      if (along > 0 && along < 60 && Math.abs(lat) < 2.2) stopAt(along - (c.spec.L + v.spec.L) / 2 - 1);
    }
    for (const p of this.world.pedestrians) {
      if (!p.active || !p.onRoad) continue;
      const ox = p.x - c.x, oz = p.z - c.z, along = ox * f.x + oz * f.z, lat = ox * f.z - oz * f.x;
      if (along > 0 && along < 25 && Math.abs(lat) < 4) stopAt(along - c.spec.L / 2 - 1.5);
    }
    const acc = target > c.v ? 2.5 : -9;
    c.v = target > c.v ? Math.min(target, c.v + acc * dt) : Math.max(target, c.v + acc * dt);
    c.brake = target < c.v - 0.5 || c.v < 0.2 ? 1 : 0;
    c.h += (c.v / c.spec.wheelbase) * Math.tan(c.steer) * dt;
    c.x += Math.sin(c.h) * c.v * dt; c.z += Math.cos(c.h) * c.v * dt;
    c.blink = (c.blink + dt) % 0.7; c.sync(dt);
    if (this.siren) { this.siren.t += dt; const on = Math.sin(this.siren.t * 14) > 0; this.siren.ml.visible = on; this.siren.mr.visible = !on; }
  }
}

// ---- Pedestrians --------------------------------------------------------------
const pedGeo = { body: new THREE.CylinderGeometry(0.22, 0.2, 1.1, 6).translate(0, 0.95, 0), head: new THREE.SphereGeometry(0.15, 8, 6).translate(0, 1.68, 0), legs: new THREE.CylinderGeometry(0.16, 0.12, 0.5, 5).translate(0, 0.25, 0) };
// Walks back and forth across a zebra (zb: {x,z,h,w}). mode 'loop' or 'trigger' (crosses when the player gets close).
export function pedestrian(world, zb, { mode = 'loop', side = 1, delay = 0, triggerDist = 35, getPlayer } = {}) {
  const grp = new THREE.Group(), shirt = new THREE.MeshLambertMaterial({ color: new THREE.Color().setHSL(Math.random(), 0.6, 0.45) });
  grp.add(new THREE.Mesh(pedGeo.body, shirt), new THREE.Mesh(pedGeo.head, new THREE.MeshLambertMaterial({ color: 0xc89a74 })), new THREE.Mesh(pedGeo.legs, new THREE.MeshLambertMaterial({ color: 0x2a2a3a })));
  world.root.add(grp);
  const r = right(zb.h), half = zb.w / 2 + 1.5;
  const p = { x: 0, z: 0, active: true, zebra: zb, onRoad: false, s: side * half, dir: -side, wait: delay, mesh: grp };
  const place = () => { p.x = zb.x + r.x * p.s; p.z = zb.z + r.z * p.s; grp.position.set(p.x, world.heightAt(p.x, p.z), p.z); grp.rotation.y = zb.h + (p.dir > 0 ? -Math.PI / 2 : Math.PI / 2); };
  place();
  world.pedestrians.push(p);
  world.updaters.push(dt => {
    if (p.wait > 0) { p.wait -= dt; return; }
    if (Math.abs(p.s) >= half && Math.sign(p.s) !== p.dir) {
      if (mode === 'trigger') { const pl = getPlayer?.(); if (!pl || Math.hypot(pl.x - zb.x, pl.z - zb.z) > triggerDist) return; }
    }
    p.s += p.dir * 1.3 * dt;
    if (Math.abs(p.s) >= half && Math.sign(p.s) === p.dir) { p.s = p.dir * half; p.dir *= -1; p.wait = mode === 'loop' ? 4 + Math.random() * 6 : 1e9; }
    p.onRoad = Math.abs(p.s) < zb.w / 2 + 0.5;
    grp.position.y = world.heightAt(p.x, p.z) + Math.abs(Math.sin(p.s * 5)) * 0.05;
    place();
  });
  return p;
}

// ---- Siren (WebAudio, no files) ------------------------------------------------
export function siren() {
  try {
    const ac = new AudioContext(), o = ac.createOscillator(), g = ac.createGain(), lfo = ac.createOscillator(), lg = ac.createGain();
    o.type = 'sawtooth'; o.frequency.value = 800; lfo.frequency.value = 0.8; lg.gain.value = 250; g.gain.value = 0.04;
    lfo.connect(lg).connect(o.frequency); o.connect(g).connect(ac.destination); o.start(); lfo.start();
    return { setVolume: v => (g.gain.value = 0.06 * v), stop: () => ac.close() };
  } catch { return { setVolume() {}, stop() {} }; }
}
