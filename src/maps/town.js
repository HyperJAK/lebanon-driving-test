import { arc, COLORS } from '../world.js';
import { trafficLights, stopSign, AIDriver, densify, laneOf, pedestrian } from '../traffic.js';

// Town grid (metres). x = east, z = south. Roads are 10 m wide (one lane each way, drive on the right).
// Outer ring road with rounded corners at ±100, cross roads on x=0 / z=0, roundabout in the centre,
// traffic lights at (0,±100), STOP signs at (±100,0), the west side is up a hill.
export const T = { R: 100, W: 10, ra: 15 };
const heightAt = (x) => 4 * Math.min(1, Math.max(0, (-x - 40) / 54));
const ring = () => [
  ...arc(85, -85, 15, 270, 360, 6), ...arc(85, 85, 15, 0, 90, 6), ...arc(-85, 85, 15, 90, 180, 6), ...arc(-85, -85, 15, 180, 270, 6),
];

export const worldOptions = { heightAt: (x, z) => heightAt(x) };

export function build(world, { traffic = true, getPlayer } = {}) {
  const L = { name: 'Town', junctions: [], lanes: [], yieldZones: [], zebras: [] };
  const W = T.W, Y = COLORS.white;
  const ringPts = ring();
  world.road([...ringPts, ringPts[0]], W);
  const stems = [[[0, -95], [0, -19]], [[0, 19], [0, 95]], [[-95, 0], [-19, 0]], [[19, 0], [95, 0]]];
  stems.forEach(s => world.road(s, W));
  world.road(arc(0, 0, 15, 0, 360, 36), W);
  world.area(arc(0, 0, 9.6, 0, 360, 24).slice(0, -1), COLORS.grass, 0.06);
  world.colliders.push({ type: 'circle', x: 0, z: 0, r: 9.6, kind: 'island' });
  for (let i = 0; i < 5; i++) world.tree(Math.cos(i * 1.3) * 4, Math.sin(i * 1.3) * 4, 0.8);

  // markings: dashed centre lines + solid edge lines
  const straights = [[[-85, -100], [85, -100]], [[100, -85], [100, 85]], [[85, 100], [-85, 100]], [[-100, 85], [-100, -85]], ...stems];
  for (const [a, b] of straights) {
    world.paint([a, b], 0.15, Y, [3, 4]);
    L.lanes.push([a, b]);
  }
  for (const [cx, cz, a0] of [[85, -85, 270], [85, 85, 0], [-85, 85, 90], [-85, -85, 180]]) world.paint(arc(cx, cz, 15, a0, a0 + 90, 8), 0.15, Y, [3, 4]);

  // sidewalk blocks + buildings
  const rnd = mulberry(7);
  for (const [sx, sz] of [[1, -1], [1, 1], [-1, 1], [-1, -1]]) {
    const a0 = Math.atan2(sz * 19.4, sx * 5) * 180 / Math.PI, a1 = Math.atan2(sz * 5, sx * 19.4) * 180 / Math.PI;
    const cS = sx > 0 ? 0 : 180, cE = sz > 0 ? 90 : (sx > 0 ? -90 : 270);
    world.area([...arc(0, 0, 20, a0, a1, 6), [sx * 95, sz * 5], ...arc(sx * 85, sz * 85, 10, cS, cE, 6), [sx * 5, sz * 95]], COLORS.sidewalk, 0.02);
    // buildings along each block edge
    for (let t = 22; t < 70; t += 13 + rnd() * 6) {
      const h = 8 + rnd() * 22, col = ['#e9e1cf', '#d9cdb4', '#f1ece2', '#cbbfa6', '#e3d5bd'][Math.floor(rnd() * 5)];
      world.building(sx * t, sz * 86, 10, 10, h, col);     // along outer ring side
      world.building(sx * 86, sz * t, 10, 10, h * 0.8, col);
      if (t > 30) { world.building(sx * t, sz * 15, 9, 8, h * 0.7, col); world.building(sx * 15, sz * t, 8, 9, h * 0.6, col); }
    }
    for (let t = 25; t < 76; t += 16) { world.tree(sx * t, sz * 93, 0.7); world.tree(sx * 93, sz * t, 0.7); }
  }
  // countryside around the ring
  for (let i = 0; i < 70; i++) { const a = rnd() * Math.PI * 2, r = 125 + rnd() * 120; world.tree(Math.cos(a) * r, Math.sin(a) * r, 0.8 + rnd() * 0.8); }

  // junctions, traffic lights, stop signs
  L.junctions.push({ x: 0, z: -100, r: 9 }, { x: 0, z: 100, r: 9 }, { x: -100, z: 0, r: 9 }, { x: 100, z: 0, r: 9 }, { x: 0, z: 0, r: 22, ra: true });
  trafficLights(world, L, 0, -100, [{ h: 90, dist: 8, group: 'A' }, { h: 270, dist: 8, group: 'A' }, { h: 180, dist: 8, group: 'B' }]);
  trafficLights(world, L, 0, 100, [{ h: 90, dist: 8, group: 'A' }, { h: 270, dist: 8, group: 'A' }, { h: 0, dist: 8, group: 'B' }]);
  stopSign(world, L, 100, 0, 90, 8);
  stopSign(world, L, -100, 0, 270, 8);
  L.yieldZones.push({ x: 100, z: 0, r: 7, watch: 35 }, { x: -100, z: 0, r: 7, watch: 35 }, { x: 0, z: 0, r: 20.5, watch: 22, ring: true });
  // roundabout give-way lines + signs on each entry
  for (const h of [0, 90, 180, 270]) {
    const r = h * Math.PI / 180, f = [Math.sin(r), Math.cos(r)], rt = [-Math.cos(r), Math.sin(r)];
    const cx = -f[0] * 21 + rt[0] * 2.5, cz = -f[1] * 21 + rt[1] * 2.5;
    world.paint([[cx - rt[0] * 2.4, cz - rt[1] * 2.4], [cx + rt[0] * 2.4, cz + rt[1] * 2.4]], 0.3, Y, [0.5, 0.4]);
    world.sign(cx + rt[0] * 4, cz + rt[1] * 4, h, 'yield');
    world.sign(-f[0] * 45 + rt[0] * 6.5, -f[1] * 45 + rt[1] * 6.5, h, 'roundabout');
  }
  // zebra crossings
  const zebra = (x, z, hDeg) => { const zb = { x, z, h: hDeg * Math.PI / 180, w: W, depth: 4, hw: W / 2 }; world.zebra(x, z, hDeg, W, 4); L.zebras.push(zb); return zb; };
  const zNorth = zebra(-50, -100, 90), zSchool = zebra(-45, 100, 90), zStem = zebra(0, -60, 180);
  world.sign(-58, -106.5, 90, 'pedestrian'); world.sign(-42, -93.5, 270, 'pedestrian');
  world.sign(-80, 106.5, 90, 'school'); world.sign(-78, 106.5, 90, 'speed30'); world.sign(-12, 93.5, 270, 'speed30');
  world.sign(-12, 106.5, 90, 'speed50');
  world.building(-45, 125, 30, 14, 9, '#f0d9a8'); // school
  world.text(-60, 102.5, 90, 'SCHOOL', 4, '#f2c230');
  world.sign(6.5, -75, 180, 'signals'); world.sign(-6.5, 75, 0, 'signals');
  world.sign(-60, 6.5, 270, 'steepHill'); world.sign(106.5, 40, 0, 'priority'); world.sign(-106.5, -40, 180, 'priority');
  world.sign(106.5, -40, 0, 'speed50'); world.sign(-106.5, 40, 180, 'speed50');
  world.sign(56, 93.5, 270, 'noHorn'); world.building(55, 125, 26, 14, 12, '#ffffff'); world.text(55, 108, 270, 'HOSPITAL', 4, '#e33');
  world.sign(-6.5, 30, 0, 'noParking');

  // pedestrians
  pedestrian(world, zNorth, { mode: 'loop', side: 1, delay: 2 });
  pedestrian(world, zNorth, { mode: 'loop', side: -1, delay: 9 });
  pedestrian(world, zStem, { mode: 'loop', side: 1, delay: 5 });
  L.schoolPed = () => pedestrian(world, zSchool, { mode: 'trigger', side: -1, triggerDist: 30, getPlayer });

  // traffic
  const lane1 = densify(laneOf(ringPts, 2.5)), lane2 = densify(laneOf([...ringPts].reverse(), 2.5));
  L.ringLaneCW = lane1; L.ringLaneCCW = lane2;
  if (traffic) {
    for (let i = 0; i < 4; i++) new AIDriver(world, L, lane1, { speed: 11 + rnd() * 3, startIndex: Math.floor(i * lane1.length / 4 + 10) });
    for (let i = 0; i < 4; i++) new AIDriver(world, L, lane2, { speed: 11 + rnd() * 3, startIndex: Math.floor(i * lane2.length / 4 + 30) });
    const ra = densify(arc(0, 0, 15, 0, -360, 36).slice(0, -1), 2);
    for (let i = 0; i < 2; i++) new AIDriver(world, L, ra, { speed: 6, startIndex: i * Math.floor(ra.length / 2) });
  }
  L.speedLimitAt = (x, z) => (Math.abs(z - 100) < 8 && x > -78 && x < -12 ? 30 : 50);
  return L;
}

function mulberry(a) { return () => { a |= 0; a = (a + 0x6d2b79f5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
