import { COLORS } from '../world.js';
import { AIDriver, densify } from '../traffic.js';

// Divided highway along z (x = east). Our carriageway heads south (+z, heading 0):
// fast lane x=-3.25, slow lane x=-6.75, hard shoulder x<-8.5. On-ramp joins from the west.
export const H = { fast: -3.25, slow: -6.75, shoulder: -10, edge: -8.5, len: 900, rampEnd: -160 };
export const worldOptions = { size: 2000, ground: '#8c8a5c' };
export const ramp = [[-70, -640], [-52, -520], [-30, -420], [-14, -350], [-10.25, -300]];

export function build(world, { traffic = true } = {}) {
  const L = { name: 'Highway', lanes: [], junctions: [] }, Wh = COLORS.white;
  const len = H.len;
  world.road([[-5.75, -len], [-5.75, len]], 11.5);   // our side (incl. shoulder)
  world.road([[5.75, -len], [5.75, len]], 11.5);     // opposite side
  world.road([[0, -len], [0, len]], 1.2, '#6b6b60');
  world.road(ramp, 5);
  world.road([[-10.25, -300], [-10.25, H.rampEnd]], 3.5);
  // markings
  for (const s of [-1, 1]) {
    world.paint([[s * 1.5, -len], [s * 1.5, len]], 0.15, Wh);                 // inner edge
    world.paint([[s * 5, -len], [s * 5, len]], 0.15, Wh, [6, 9]);             // lane divider
  }
  world.paint([[-8.5, -len], [-8.5, -320]], 0.2, Wh); world.paint([[-8.5, -320], [-8.5, H.rampEnd]], 0.2, Wh, [3, 3]); world.paint([[-8.5, H.rampEnd], [-8.5, len]], 0.2, Wh);
  world.paint([[8.5, -len], [8.5, len]], 0.2, Wh);
  world.paint([[-12, H.rampEnd + 30], [-12, len]], 0.15, Wh);
  // barriers (collide)
  world.wall([[0, -len], [0, len]], 0.8, '#b9b9b0');
  world.wall([[-12.2, H.rampEnd + 35], [-12.2, len]], 0.7, '#a8a8a0');
  world.wall([[12.2, -len], [12.2, len]], 0.7, '#a8a8a0');
  // signs and scenery
  for (let z = -250; z < len; z += 300) { world.sign(-13, z, 0, 'speed100'); world.sign(13, -z, 180, 'speed100'); }
  world.sign(-13, 250, 0, 'noOvertaking'); world.sign(-13, 500, 0, 'slippery');
  for (let i = 0; i < 160; i++) { const s = i % 2 ? 1 : -1, z = -len + (i * 37) % (2 * len), x = s * (25 + ((i * 53) % 90)); world.tree(x, z, 1 + (i % 4) * 0.25); }
  for (let i = 0; i < 12; i++) world.building((i % 2 ? 1 : -1) * (60 + (i * 31) % 80), -800 + i * 140, 18, 14, 10 + (i * 7) % 25, '#ddd2bd');
  L.lanes = [];
  L.speedLimitAt = () => 100;
  if (traffic) {
    const mk = (x, dir) => densify(dir > 0 ? [[x, -len], [x, len]] : [[x, len], [x, -len]], 20, false);
    for (let i = 0; i < 6; i++) new AIDriver(world, L, mk(i % 2 ? H.fast : H.slow, 1), { speed: (i % 2 ? 25.5 : 22) + i * 0.15, closed: false, wrap: true, startIndex: 5 + i * 14 });
    for (let i = 0; i < 6; i++) new AIDriver(world, L, mk(i % 2 ? 3.25 : 6.75, -1), { speed: 24 + i * 0.5, closed: false, wrap: true, startIndex: 3 + i * 14 });
  }
  return L;
}
