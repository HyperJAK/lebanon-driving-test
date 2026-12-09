// Continuous rule checks. Each rule set is a function (session, dt) run every frame.
// Scenarios list which sets they want, e.g. rules: ['circuit'] or ['road', 'night'].
import { segCross, segDist } from './world.js';
import { RULES as CFG } from './config.js';

const ahead = (car, x, z) => { const f = car.fwd, dx = x - car.x, dz = z - car.z; return { along: dx * f.x + dz * f.z, lat: dx * f.z - dz * f.x }; };
// signed position of the car's front bumper relative to a line facing heading h (radians)
const lineRel = (p, line) => { const fx = Math.sin(line.h), fz = Math.cos(line.h), dx = p.x - line.x, dz = p.z - line.z; return { along: dx * fx + dz * fz, lat: dx * fz - dz * fx }; };
const aligned = (car, h) => Math.sin(car.h) * Math.sin(h) + Math.cos(car.h) * Math.cos(h);

export const RULESETS = {
  // Exam circuit: boundary lines, cones, speed, wheelspin
  circuit(s) {
    const car = s.player, m = s.mem, tag = s.stageTag || '';
    const wheels = car.wheelPoints();
    if (m.prevWheels) for (let i = 0; i < 4; i++) for (const b of s.world.boundaries) {
      if (segCross(m.prevWheels[i], wheels[i], b.a, b.b)) return s.fail('Tires crossed a boundary line');
      if (segDist(wheels[i], b.a, b.b) < 0.17) s.score.add('touchLine', tag);
    }
    // tyres over a pedestrian stop line = eliminated, until the examiner has said to proceed
    const fw = wheels.slice(0, 2);
    for (const [name, line] of Object.entries(s.layout.stopLines || {})) {
      if (m.passed?.[name]) continue;
      const r = fw.map(w => lineRel(w, line)), key = 'sl' + name;
      if (m[key] && r.some((q, i) => m[key][i].along < 0 && q.along >= 0 && Math.abs(q.lat) < line.hw)) return s.fail('Tyres crossed the stop line');
      m[key] = r;
    }
    m.prevWheels = wheels;
    if (car.kmh > CFG.circuitSpeedLimitKmh) s.score.add('speedTamper', tag);
    if (car.strain) { m.strain = (m.strain || 0) + s.dt; if (m.strain > 0.6) s.score.add('wheelspin', tag); } else m.strain = 0;
  },

  // Town / highway driving rules
  road(s) {
    const car = s.player, m = s.mem, L = s.layout, t = s.time, dt = s.dt;
    const fb = car.frontBumper();
    // seatbelt
    if (!car.belt && car.kmh > 5) s.score.add('noBelt');
    // speed limits
    const lim = L.speedLimitAt?.(car.x, car.z);
    if (lim) {
      m.over = car.kmh > lim + 5 ? (m.over || 0) + dt : 0;
      if (m.over > 2) s.score.add('speeding', 'z' + lim + ':' + Math.floor(t / 30), `${Math.round(car.kmh)} in a ${lim} zone`);
      if (car.kmh > lim + 20) s.score.add('speedingBad', 'z' + lim);
    }
    // stop lines: traffic lights, stop signs, zebras
    m.lines ||= {};
    const checkLine = (id, line, onCross, onApproach) => {
      if (aligned(car, line.h) < 0.5) return;
      const r = lineRel(fb, line);
      if (Math.abs(r.lat) > line.hw) { m.lines[id] = undefined; return; }
      onApproach?.(r);
      const prev = m.lines[id]; m.lines[id] = r.along;
      if (prev !== undefined && prev < 0 && r.along >= 0) onCross();
    };
    (L.lights || []).forEach((lt, i) => checkLine('L' + i, lt, () => { if (lt.state === 'R') s.fail('Ran a red traffic light'); }));
    (L.stopSigns || []).forEach((st, i) => checkLine('S' + i, st,
      () => { if ((m['minS' + i] ?? 99) > 0.3) s.score.add('stopSign', 'S' + i + ':' + Math.floor(t / 20)); m['minS' + i] = 99; },
      r => { if (r.along > -7 && r.along < 0.5) m['minS' + i] = Math.min(m['minS' + i] ?? 99, Math.abs(car.v)); }));
    (L.zebras || []).forEach((zb, i) => {
      for (const dir of [0, Math.PI]) checkLine('Z' + i + dir, { ...zb, h: zb.h + dir, x: zb.x - Math.sin(zb.h + dir) * zb.depth / 2, z: zb.z - Math.cos(zb.h + dir) * zb.depth / 2 },
        () => { if (s.world.pedestrians.some(p => p.active && p.zebra === zb && p.onRoad)) s.score.add('noYieldPed', 'Z' + i + ':' + Math.floor(t / 15)); });
    });
    // wrong side of a two-way road
    let wrong = false;
    const inJunction = (L.junctions || []).some(j => Math.hypot(car.x - j.x, car.z - j.z) < j.r);
    if (!inJunction) for (const ln of L.lanes || []) {
      const a = { x: ln[0][0], z: ln[0][1] }, b = { x: ln[1][0], z: ln[1][1] };
      if (segDist(car, a, b) > 5.5) continue;
      const vx = b.x - a.x, vz = b.z - a.z, l2 = vx * vx + vz * vz, tt = Math.max(0, Math.min(1, ((car.x - a.x) * vx + (car.z - a.z) * vz) / l2));
      const ox = car.x - (a.x + vx * tt), oz = car.z - (a.z + vz * tt), f = car.fwd;
      if (ox * f.z - oz * f.x > 0.6 && Math.abs(car.v) > 1) wrong = true; // left of the centre line
    }
    m.wrong = wrong ? (m.wrong || 0) + dt : 0;
    if (m.wrong > 1) s.score.add('wrongSide', Math.floor(t / 15));
    // indicator when turning at junctions
    for (const [i, j] of (L.junctions || []).entries()) {
      if (j.ra) continue;
      const inside = Math.hypot(car.x - j.x, car.z - j.z) < j.r, key = 'J' + i;
      if (inside && !m[key]) m[key] = { h: car.h, ind: car.ind || (car.did('indL', 3) ? 'L' : car.did('indR', 3) ? 'R' : null) };
      if (!inside && m[key]) {
        let dh = car.h - m[key].h; dh = Math.atan2(Math.sin(dh), Math.cos(dh));
        if (Math.abs(dh) > 0.8 && m[key].ind !== (dh > 0 ? 'L' : 'R')) s.score.add('noSignalTurn', key + ':' + Math.floor(t));
        m[key] = null;
      }
    }
    // give way when entering a STOP junction or the roundabout
    for (const [i, yz] of (L.yieldZones || []).entries()) {
      const inside = Math.hypot(car.x - yz.x, car.z - yz.z) < yz.r, key = 'Y' + i;
      if (inside && !m[key] && car.v > 0.5) for (const v of s.world.vehicles) {
        if (v === car || v.v < 2) continue;
        const dx = car.x - v.x, dz = car.z - v.z, d = Math.hypot(dx, dz), closing = (dx * v.fwd.x + dz * v.fwd.z) / d * v.v;
        if (d < yz.watch && closing > 1.5 && (dx * v.fwd.x + dz * v.fwd.z) > 0) { s.score.add('noYield', key + ':' + Math.floor(t / 10)); break; }
      }
      m[key] = inside;
    }
    if (car.did('horn', 0.01) && !s.scn.allowHorn) s.score.add('horn', Math.floor(t / 10));
  },

  night(s) {
    const car = s.player;
    if (car.kmh > 5 && !car.lights) s.score.add('noLights', Math.floor(s.time / 20));
    if (car.lights === 2) for (const v of s.world.vehicles) {
      if (v === car) continue;
      const r = ahead(car, v.x, v.z);
      if (r.along > 0 && r.along < 150 && Math.abs(r.lat) < 15 && aligned(car, v.h + Math.PI) > 0.7) { s.score.add('dazzle', Math.floor(s.time / 10)); break; }
    }
  },

  following(s) {
    const car = s.player, m = s.mem;
    let gap = Infinity;
    for (const v of s.world.vehicles) {
      if (v === car || aligned(car, v.h) < 0.8) continue;
      const r = ahead(car, v.x, v.z);
      if (r.along > 0 && Math.abs(r.lat) < 1.6) gap = Math.min(gap, r.along - (car.spec.L + v.spec.L) / 2);
    }
    s.hudExtra.gap = car.v > 3 && gap < 150 ? gap / car.v : null;
    m.tail = car.v > 8 && gap / car.v < 2 ? (m.tail || 0) + s.dt : 0;
    if (m.tail > 3) s.score.add('tailgating', Math.floor(s.time / 20));
  },
};

export { ahead, lineRel, aligned };
