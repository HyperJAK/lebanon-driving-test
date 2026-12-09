import { arc, COLORS } from '../world.js';

// Lebanese exam circuit (top view, metres). x = east, z = south, heading 180° = north.
// Route: start (bottom-left) → crossing 1 → angled parking → crossing 2 → U-turn box →
// zigzag → parallel parking → finish (bottom-right). Every number here is editable.
export const C = {
  laneW: 7,
  start: { x: 0, z: 6, h: 180 },
  stop1: { x: 0, z: -25, h: Math.PI, hw: 3.5 },            // stop line (heading north)
  angled: { open: [[25, -52], [29, -52]], depth: 6, dir: [-0.7071, 0.7071], carH: 135 },
  stop2: { x: 34, z: -55.5, h: Math.PI / 2, hw: 3.5 },     // stop line (heading east)
  uturn: { x0: 52, x1: 64, z0: -62, z1: -49 },
  uturnExit: { x: 48.5, z: -46, h: 0, hw: 3.5 },
  zigzag: { cones: [[48.5, -38], [48.5, -30], [48.5, -22]], startZ: -42, endZ: -17 },
  parallel: { x0: 42.2, x1: 45, z0: -11.6, z1: -3.9 },
  finishLine: { x: 48.5, z: 0, h: 0, hw: 3.5 },            // stop line before reversing
  exitZ: 12,
};

export function build(world) {
  const W = COLORS.white, A = C.angled, U = C.uturn, P = C.parallel;
  const bayFar = A.open.map(([x, z]) => [x + A.dir[0] * A.depth, z + A.dir[1] * A.depth]);
  // asphalt: whole yard is paved like the real circuit, painted lines mark the lanes
  world.area([[-12, 22], [-12, -70], [74, -70], [74, 22]], COLORS.asphaltLight, 0.005);
  world.road([[0, 14], [0, -45]], 7);
  world.road(arc(10.5, -45, 10.5, 180, 270, 10), 7);
  world.road([[10.5, -55.5], [52, -55.5]], 7);
  world.area([[U.x0, U.z0], [U.x1, U.z0], [U.x1, U.z1], [U.x0, U.z1]]);
  world.road([[48.5, -59], [48.5, 18]], 7);
  world.area([[A.open[0][0], -52], [A.open[1][0], -52], bayFar[1], bayFar[0]]);
  world.area([[P.x0, P.z0], [P.x1, P.z0], [P.x1, P.z1], [P.x0, P.z1]]);

  // boundary lines (touch = -6, cross = eliminated)
  world.boundary([[-3.5, 14], [-3.5, -45], ...arc(10.5, -45, 14, 180, 270, 14), [U.x0, -59], [U.x0, U.z0], [U.x1, U.z0], [U.x1, U.z1], [52, U.z1], [52, 18]], 'outer');
  world.boundary([[3.5, 14], [3.5, -45], ...arc(10.5, -45, 7, 180, 270, 10), [A.open[0][0], -52]], 'inner1');
  world.boundary([A.open[0], bayFar[0], bayFar[1], A.open[1]], 'angledBay');
  world.boundary([[A.open[1][0], -52], [45, -52], [45, P.z0]], 'inner2');
  world.boundary([[45, P.z0], [P.x0, P.z0], [P.x0, P.z1], [45, P.z1]], 'parallelBay');
  world.boundary([[45, P.z1], [45, 18]], 'inner3');
  world.boundary([[-3.5, 14], [3.5, 14]], 'startBack');

  // markings
  world.paint([[-1.6, 10], [-1.6, 2]], 0.15, W); world.paint([[1.6, 10], [1.6, 2]], 0.15, W);
  world.text(0, 11.5, 180, 'START', 4);
  world.rect(0, -25, 7, 0.4, 90, W); world.zebra(0, -28.5, 180, 7, 4); world.text(0, -22, 180, 'STOP', 4);
  world.paint([[-3.5, -24.2], [3.5, -24.2]], 0.08, W, [0.3, 0.3]);
  world.rect(34, -55.5, 7, 0.4, 0, W); world.zebra(37, -55.5, 90, 7, 4);
  world.rect(48.5, 0, 7, 0.4, 90, W);
  world.paint([[45, -46], [52, -46]], 0.08, W, [0.4, 0.4]);
  world.text(48.5, 14, 0, 'FINISH', 4);

  // cones
  A.open.forEach(([x, z]) => world.cone(x, z + 0.25));
  world.cone(45.4, -46.5); world.cone(51.6, -46.5);
  C.zigzag.cones.forEach(([x, z]) => world.cone(x, z));
  world.cone(45.35, P.z0); world.cone(45.35, P.z1); world.cone(P.x0 - 0.3, P.z0 - 0.3);

  // scenery: fence, trees, examiner booth
  for (let x = -20; x <= 80; x += 9) { world.tree(x, -80 - (x % 2) * 3, 1 + (x % 3) * 0.1); world.tree(x, 32, 1.1); }
  for (let z = -70; z <= 25; z += 10) { world.tree(-25, z); world.tree(85, z, 0.9); }
  world.building(20, -20, 8, 6, 3.2, '#e8e0cf');
  world.building(-18, 2, 6, 10, 4, '#d8d2c4');
  return { name: 'Exam circuit', C, spawn: C.start, speedLimitAt: () => 20, stopLines: { stop1: C.stop1, stop2: C.stop2, finish: C.finishLine } };
}
