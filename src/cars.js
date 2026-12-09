import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { DRACOLoader } from 'three/addons/loaders/DRACOLoader.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';

// ---- Car catalog -------------------------------------------------------------
// Dimensions in metres. Add a car by copying an entry.
// Real 3D models: put a .glb file at assets/cars/<id>.glb (e.g. from Sketchfab, or exported from Spline).
// It is scaled to the car's length automatically. If it faces the wrong way, set modelRotY (degrees).
// No file = the built-in low-poly body is used.

// model: path to the .glb (made by tools/optimize_cars.py). paint: regex for the body-paint material, or false
// to keep the model's own colours (single-texture models). modelRotY: fix a model that faces the wrong way.
export const CARS = [
  { id: 'picanto', heavy: true, name: 'Kia Picanto GT-Line', type: '2024 city hatchback', profile: 'hatch', color: '#f4f4f2', model: 'assets/cars/game/picanto.glb', paint: /^P_CarPaint$/,
    L: 3.6, W: 1.6, H: 1.49, wheelbase: 2.4, wheelR: 0.3, accel: 2.6, vmax: 44, steerMax: 36 },
  { id: 'picanto_mk1', name: 'Kia Picanto (2008)', type: 'Older city hatchback', profile: 'hatch', color: '#b8c4cf', model: 'assets/cars/game/picanto_mk1.glb', paint: /^am5eunew1$/,
    matColors: { am5eunew1_chrome: ['#d0d0d0', 1, 0.15], am5eunew1_grey2: ['#7d8086', 0.8, 0.35], am5eunew1_badges: ['#c0c0c0', 1, 0.2], am5eunew1_mirror: ['#c0c4c8', 1, 0.05] },
    wheelTemplate: { match: /ezopicanto_(wheels|tires)/, pos: [[0.68, 0.36, 1.43], [-0.68, 0.36, 1.43], [0.68, 0.36, -0.94], [-0.68, 0.36, -0.94]] },
    L: 3.5, W: 1.6, H: 1.48, wheelbase: 2.37, wheelR: 0.29, accel: 2.3, vmax: 42, steerMax: 36 },
  { id: 'hatch', heavy: true, name: 'Toyota Vitz RS', type: 'Sport hatchback', profile: 'hatch', color: '#c8102e', model: 'assets/cars/game/hatch.glb', paint: /^Paint/, hide: /Sparco|Damd|Styling_Package|Modellista|Kosei|Garnish|Sports_Grill|Secret_Tray|TRD/,
    L: 3.81, W: 1.7, H: 1.52, wheelbase: 2.46, wheelR: 0.31, accel: 3.4, vmax: 55, steerMax: 35 },
  { id: 'sedan', name: 'Toyota Corolla', type: 'Family sedan', profile: 'sedan', color: '#2b3a55', model: 'assets/cars/game/sedan.glb', paint: /^main_paint/,
    L: 4.62, W: 1.78, H: 1.47, wheelbase: 2.7, wheelR: 0.32, accel: 3.0, vmax: 58, steerMax: 34 },
  { id: 'taxi', name: 'Mercedes W123 "Service"', type: 'Classic Lebanese taxi', profile: 'sedan', color: '#e9e4d4', model: 'assets/cars/game/taxi.glb', paint: false, modelRotY: 180, autoColor: { body: '#f1ede2', belt: 0.6 },
    L: 4.73, W: 1.79, H: 1.44, wheelbase: 2.8, wheelR: 0.33, accel: 2.2, vmax: 48, steerMax: 32 },
  { id: 'sclass', name: 'Mercedes S-Class', type: 'Wide luxury sedan', profile: 'sedan', color: '#1d1d1f', model: 'assets/cars/game/sclass.glb', paint: /^Paint$/, modelRotY: 180,
    L: 5.11, W: 1.89, H: 1.49, wheelbase: 3.05, wheelR: 0.34, accel: 3.4, vmax: 65, steerMax: 32 },
  { id: 'suv', heavy: true, name: 'Toyota Land Cruiser', type: 'SUV / 4x4', profile: 'suv', color: '#e8e8e6', model: 'assets/cars/game/suv.glb', paint: /^body$/,
    L: 4.95, W: 1.97, H: 1.91, wheelbase: 2.85, wheelR: 0.4, accel: 3.0, vmax: 52, steerMax: 31 },
  { id: 'pickup', name: 'Toyota Hilux (1983)', type: 'Pickup', profile: 'pickup', color: '#8a8d91', model: 'assets/cars/game/pickup.glb', paint: false, lift: 0.3,
    L: 4.69, W: 1.69, H: 1.57, wheelbase: 2.9, wheelR: 0.36, accel: 2.5, vmax: 46, steerMax: 31 },
  { id: 'van', name: 'Minivan', type: 'Van / MPV (built-in model)', profile: 'van', color: '#d9d9d6', model: null,
    L: 5.0, W: 1.95, H: 1.95, wheelbase: 3.0, wheelR: 0.35, accel: 2.4, vmax: 46, steerMax: 31 },
  { id: 'coupe', name: 'Wide Coupe', type: 'Sports car (built-in model)', profile: 'coupe', color: '#f2b705', model: null,
    L: 4.6, W: 2.0, H: 1.25, wheelbase: 2.7, wheelR: 0.34, accel: 4.5, vmax: 75, steerMax: 32 },
];
export const carById = id => CARS.find(c => c.id === id) || CARS[0];

// Side silhouettes: [x 0=rear..1=front, y 0..1 of height]. body + window outline.
const PROFILES = {
  hatch:  { body: [[0,.22],[0,.62],[.04,.95],[.47,1],[.63,.96],[.82,.62],[1,.55],[1,.22]],
            win:  [[.05,.64],[.08,.91],[.46,.95],[.61,.92],[.78,.64]] },
  sedan:  { body: [[0,.25],[0,.56],[.17,.6],[.3,.96],[.62,.98],[.78,.62],[1,.52],[1,.22]],
            win:  [[.2,.63],[.31,.92],[.61,.94],[.75,.63]] },
  suv:    { body: [[0,.22],[0,.9],[.03,.99],[.66,1],[.8,.66],[1,.6],[1,.22]],
            win:  [[.03,.67],[.05,.93],[.65,.95],[.77,.67]] },
  pickup: { body: [[0,.25],[0,.6],[.42,.6],[.44,.97],[.66,.98],[.78,.63],[1,.58],[1,.25]],
            win:  [[.46,.65],[.47,.92],[.65,.93],[.75,.65]] },
  van:    { body: [[0,.16],[0,.95],[.04,1],[.8,1],[.95,.62],[1,.5],[1,.16]],
            win:  [[.04,.63],[.05,.9],[.79,.93],[.9,.63]] },
  coupe:  { body: [[0,.3],[0,.64],[.25,.72],[.42,.98],[.62,.96],[.8,.6],[1,.45],[1,.25]],
            win:  [[.27,.72],[.43,.93],[.61,.91],[.76,.62]] },
};

const M = {}; // shared materials
// keep the part of a polygon above (above=true) or below a horizontal line y
function clipY(pts, y, above) {
  const inside = q => (above ? q[1] >= y : q[1] <= y), out = [];
  for (let i = 0; i < pts.length; i++) {
    const a = pts[i], b = pts[(i + 1) % pts.length];
    if (inside(a)) out.push(a);
    if (inside(a) !== inside(b)) { const t = (y - a[1]) / (b[1] - a[1]); out.push([a[0] + (b[0] - a[0]) * t, y]); }
  }
  return out;
}
const mat = (key, make) => (M[key] ||= make());

function extrudeProfile(pts, L, H, width, bevel) {
  const s = new THREE.Shape();
  pts.forEach(([fx, fy], i) => (i ? s.lineTo : s.moveTo).call(s, (fx - 0.5) * L, fy * H));
  const depth = Math.max(0.05, width - bevel * 2);
  const g = new THREE.ExtrudeGeometry(s, { depth, bevelEnabled: bevel > 0, bevelThickness: bevel, bevelSize: bevel * 0.8, bevelSegments: 2, curveSegments: 4 });
  g.translate(0, 0, -depth / 2);
  g.rotateY(-Math.PI / 2); // length along +z (forward)
  return g;
}

// Builds a lightweight car. Returns { root, wheels:[fl,fr,rl,rr], steerPivots:[fl,fr], lights, bodyGroup }
export function buildCarMesh(spec, colorOverride) {
  const root = new THREE.Group();
  const body = new THREE.Group();
  const fx = new THREE.Group(); root.add(body, fx);
  const p = PROFILES[spec.profile] || PROFILES.hatch;
  const paint = new THREE.MeshPhysicalMaterial({ color: colorOverride || spec.color, roughness: 0.35, metalness: 0.3, clearcoat: 1, clearcoatRoughness: 0.05 });
  // lower body at full width, cabin narrower above the belt line (tumblehome)
  const belt = Math.min(...p.win.map(q => q[1])) + 0.01;
  const bodyMesh = new THREE.Mesh(extrudeProfile(clipY(p.body, belt, false), spec.L, spec.H, spec.W, 0.12), paint);
  bodyMesh.castShadow = true;
  const cabin = new THREE.Mesh(extrudeProfile(clipY(p.body, belt - 0.02, true), spec.L, spec.H, spec.W * 0.84, 0.1), paint);
  body.add(bodyMesh, cabin);
  const glass = mat('glass', () => new THREE.MeshStandardMaterial({ color: 0x1a2430, roughness: 0.15, metalness: 0.5 }));
  body.add(new THREE.Mesh(extrudeProfile(p.win, spec.L, spec.H, spec.W * 0.84 + 0.04, 0.09), glass));
  // bumpers/trim
  const trim = mat('trim', () => new THREE.MeshStandardMaterial({ color: 0x151515, roughness: 0.8 }));
  const bump = new THREE.BoxGeometry(spec.W + 0.06, 0.18, 0.2);
  [[spec.L / 2, 0.32], [-spec.L / 2, 0.32]].forEach(([z, y]) => { const b = new THREE.Mesh(bump, trim); b.position.set(0, y * spec.H + 0.05, z); body.add(b); });
  if (spec.id === 'taxi') { // red "service" roof sign
    const t = new THREE.Mesh(new THREE.BoxGeometry(0.6, 0.18, 0.25), new THREE.MeshStandardMaterial({ color: 0xcc2222 }));
    t.position.set(0, spec.H + 0.1, -0.1 * spec.L); body.add(t);
  }
  // lights
  const mk = (color, emissive) => new THREE.MeshStandardMaterial({ color, emissive, emissiveIntensity: 0 });
  const lights = { head: mk(0xffffff, 0xfff4d0), tail: mk(0x660000, 0xff1010), indL: mk(0x664400, 0xffaa00), indR: mk(0x664400, 0xffaa00), rev: mk(0x888888, 0xffffff) };
  const lamp = (m, x, y, z, w = 0.32) => { const l = new THREE.Mesh(new THREE.BoxGeometry(w, 0.12, 0.06), m); l.position.set(x, y, z); fx.add(l); };
  const fy = p.body.at(-1)[1] * spec.H + 0.12, ry = p.body[1][1] * spec.H - 0.12, hx = spec.W / 2 - 0.25;
  lamp(lights.head, hx, fy, spec.L / 2 + 0.08); lamp(lights.head, -hx, fy, spec.L / 2 + 0.08);
  lamp(lights.tail, hx, ry, -spec.L / 2 - 0.08); lamp(lights.tail, -hx, ry, -spec.L / 2 - 0.08);
  lamp(lights.indL, hx + 0.12, fy - 0.12, spec.L / 2 + 0.08, 0.12); lamp(lights.indL, hx + 0.12, ry - 0.12, -spec.L / 2 - 0.08, 0.12);
  lamp(lights.indR, -hx - 0.12, fy - 0.12, spec.L / 2 + 0.08, 0.12); lamp(lights.indR, -hx - 0.12, ry - 0.12, -spec.L / 2 - 0.08, 0.12);
  lamp(lights.rev, 0, ry - 0.1, -spec.L / 2 - 0.08, 0.2);
  // wheels
  const tire = mat('tire', () => new THREE.MeshStandardMaterial({ color: 0x111111, roughness: 0.9 }));
  const rim = mat('rim', () => new THREE.MeshStandardMaterial({ color: 0xaaaaaa, metalness: 0.8, roughness: 0.3 }));
  const tg = new THREE.CylinderGeometry(spec.wheelR, spec.wheelR, 0.22, 16); tg.rotateZ(Math.PI / 2);
  const rg = new THREE.CylinderGeometry(spec.wheelR * 0.6, spec.wheelR * 0.6, 0.24, 8); rg.rotateZ(Math.PI / 2);
  const wheels = [], steerPivots = [];
  const tx = spec.W / 2 - 0.15, wz = spec.wheelbase / 2;
  for (const [x, z, front] of [[tx, wz, 1], [-tx, wz, 1], [tx, -wz, 0], [-tx, -wz, 0]]) {
    const pivot = new THREE.Group(); pivot.position.set(x, spec.wheelR, z);
    const w = new THREE.Group(); w.add(new THREE.Mesh(tg, tire), new THREE.Mesh(rg, rim));
    pivot.add(w); root.add(pivot); wheels.push(w); if (front) steerPivots.push(pivot);
  }
  // cockpit: dash + steering wheel (seen from the driver camera, left-hand drive)
  const dash = new THREE.Mesh(new THREE.BoxGeometry(spec.W - 0.2, 0.25, 0.4), trim);
  dash.position.set(0, spec.H * 0.6, spec.L * 0.12); fx.add(dash);
  const sw = new THREE.Mesh(new THREE.TorusGeometry(0.18, 0.025, 6, 16), trim);
  sw.position.set(0.37, spec.H * 0.62, spec.L * 0.04); sw.rotation.x = -0.4; fx.add(sw);
  return { root, body, bodyMesh, wheels, steerPivots, lights, steeringWheel: sw, fx, dash };
}

// ---- Real glTF car models ------------------------------------------------------
const gltf = new GLTFLoader()
  .setDRACOLoader(new DRACOLoader().setDecoderPath('https://cdn.jsdelivr.net/npm/three@0.170.0/examples/jsm/libs/draco/'))
  .setMeshoptDecoder(MeshoptDecoder);
const protos = {};
const RX = { glass: /glass|window|windshield|windscreen|vitre|cristal/i,
  wheel: /wheel|tire|tyre|rim|felge|roue|rueda|rotor|disk|disc|calip/i, notWheel: /steer|spare|lenkrad|interior|seat|arch|liner|well|house|fender/i,
  tail: /tail|brake.?glow|rear.?light|stop/i, head: /head.?light|front.?light|headlamp|frontlights/i };

function loadProto(spec) {
  if (spec.model === null) return Promise.resolve(null);
  const url = spec.model || `assets/cars/game/${spec.id}.glb`;
  return (protos[spec.id] ||= new Promise(res => gltf.load(url, g => {
    try { res(prepare(g.scene, spec)); } catch (e) { console.warn('car model failed', spec.id, e); res(null); }
  }, undefined, () => res(null))));
}

// Orient + scale the model, upgrade materials, pull the wheels out into 4 corner pivots and merge everything
// else by material (thousands of parts become a few dozen draw calls).
function prepare(src, spec) {
  const holder = new THREE.Group(); holder.add(src);
  holder.updateMatrixWorld(true);
  const pathOf = o => { let n = ''; for (let p = o; p && p !== src; p = p.parent) n += ' ' + p.name; return n; };
  // 1. per-car cleanup: hidden showcase parts, single wheel template copied to 4 corners
  src.traverse(o => { if (o.isMesh && spec.hide?.test(pathOf(o))) o.visible = false; });
  if (spec.wheelTemplate) {
    const t = [];
    src.traverse(o => { if (o.isMesh && o.visible && spec.wheelTemplate.match.test(pathOf(o))) t.push(o); });
    for (const o of t) {
      for (const [x, y, z] of spec.wheelTemplate.pos) { // template sits at the origin: move (and mirror the right side)
        const wm = new THREE.Matrix4().makeTranslation(x, y, z);
        if (x < 0) wm.multiply(new THREE.Matrix4().makeRotationY(Math.PI));
        wm.multiply(o.matrixWorld);
        const c = new THREE.Mesh(o.geometry, o.material); c.name = 'wheel_copy';
        wm.decompose(c.position, c.quaternion, c.scale); holder.add(c); src.attach(c);
      }
      o.visible = false;
    }
    holder.updateMatrixWorld(true);
  }
  // 2. automatic cleanup: flat ground/shadow planes, and parts far outside the car (showcase extras)
  const metas = [];
  src.traverse(o => { if (o.isMesh && visibleUp(o, src)) { const b = new THREE.Box3().setFromObject(o); metas.push({ o, b, c: b.getCenter(new THREE.Vector3()), s: b.getSize(new THREE.Vector3()) }); } });
  const big = Math.max(...metas.map(m => Math.max(m.s.x, m.s.z)));
  for (const m of metas) if (m.s.y < big * 0.01 && Math.max(m.s.x, m.s.z) > big * 0.5) m.o.visible = false;
  let live = metas.filter(m => m.o.visible);
  const longAxis = (() => { const b = unionBox(live), s = b.getSize(new THREE.Vector3()); return s.x > s.z ? 'x' : 'z'; })();
  const cs = live.map(m => m.c[longAxis]).sort((a, b) => a - b), q = f => cs[Math.floor(f * (cs.length - 1))];
  const lo = q(0.1), hi = q(0.9), margin = (hi - lo) * 0.45 + 1e-6;
  for (const m of live) if (m.c[longAxis] < lo - margin || m.c[longAxis] > hi + margin) m.o.visible = false;
  live = live.filter(m => m.o.visible);
  // 3. orient (longest axis = forward), scale to the real length, sit on the ground
  let box = unionBox(live), size = box.getSize(new THREE.Vector3());
  if (size.x > size.z * 1.15) src.rotation.y += Math.PI / 2;      // longest side becomes the length
  src.rotation.y += (spec.modelRotY || 0) * Math.PI / 180;          // then the per-car fix (e.g. 180 = facing backwards)
  holder.updateMatrixWorld(true); live.forEach(m => m.b.setFromObject(m.o)); box = unionBox(live); box.getSize(size);
  src.scale.multiplyScalar(spec.L / size.z); holder.updateMatrixWorld(true);
  live.forEach(m => m.b.setFromObject(m.o)); box = unionBox(live);
  const c = box.getCenter(new THREE.Vector3());
  src.position.sub(new THREE.Vector3(c.x, box.min.y, c.z)); holder.updateMatrixWorld(true);
  live.forEach(m => m.b.setFromObject(m.o)); box = unionBox(live); box.getSize(size);

  if (spec.autoColor) autoColor(src, holder, size, spec);
  const mats = new Map(), upgrade = m => {
    if (!mats.has(m)) {
      const n = m.name || '';
      let r = m;
      const fix = spec.matColors?.[n]; // per-model colour override: [colour, metalness, roughness]
      if (fix) { r = m.clone(); r.color.set(fix[0]); r.metalness = fix[1] ?? r.metalness; r.roughness = fix[2] ?? r.roughness; }
      else if (spec.paint && spec.paint.test(n)) {
        r = new THREE.MeshPhysicalMaterial({ color: m.color, map: m.map, normalMap: m.normalMap, roughness: 0.3, metalness: 0.45, clearcoat: 1, clearcoatRoughness: 0.03 });
        r.userData.kind = 'paint';
      } else if (RX.glass.test(n) || m.transmission > 0 || (m.transparent && m.opacity < 0.95)) {
        r = new THREE.MeshPhysicalMaterial({ color: 0x10151b, roughness: 0.02, metalness: 0.1, transparent: true, opacity: 0.55, envMapIntensity: 1.8, side: THREE.DoubleSide, depthWrite: false });
        r.userData.kind = 'glass';
      } else if (/tire|tyre|rubber/i.test(n) && !m.map && m.color && m.color.r + m.color.g + m.color.b > 0.6) { r = m.clone(); r.color.set(0x161616); r.roughness = 0.9; r.metalness = 0; } // untextured tyres
      else if (RX.tail.test(n)) { r = m.clone(); r.userData.kind = 'tail'; }
      else if (RX.head.test(n)) { r = m.clone(); r.userData.kind = 'head'; }
      mats.set(m, r);
    }
    return mats.get(m);
  };

  // gather every triangle-mesh in root space, split wheel parts into corners by triangle position
  const inv = new THREE.Matrix4().copy(holder.matrixWorld).invert();
  const groups = new Map();                 // material -> [geometries] (static body)
  const wheels = [0, 1, 2, 3].map(() => new Map()); // corner -> material -> [geometries]
  const wheelZone = { top: size.y * 0.5, x: size.x * 0.18, z: size.z * 0.15 }; // wheels are low and near the outer corners
  src.traverse(o => {
    if (!o.isMesh || !visibleUp(o, src)) return;
    const g = o.geometry.clone().applyMatrix4(new THREE.Matrix4().multiplyMatrices(inv, o.matrixWorld));
    const list = Array.isArray(o.material) ? o.material : [o.material];
    const parts = list.length > 1 && g.groups.length ? g.groups.map(gr => ({ g: subGeo(g, gr), m: list[gr.materialIndex] })) : [{ g, m: list[0] }];
    let names = ''; for (let p = o; p && p !== src; p = p.parent) names += ' ' + p.name;
    for (const { g: pg, m } of parts) {
      const mat = upgrade(m), isWheel = (RX.wheel.test(names) || RX.wheel.test(m.name || '')) && !RX.notWheel.test(names);
      if (isWheel) for (const [k, cg] of splitCorners(pg, wheelZone)) { const into = k === 4 ? groups : wheels[k]; (into.get(mat) || into.set(mat, []).get(mat)).push(cg); }
      else (groups.get(mat) || groups.set(mat, []).get(mat)).push(pg);
    }
  });
  const root = new THREE.Group();
  for (const [mat, list] of groups) root.add(mergedMesh(list, mat));
  const pivots = [];
  wheels.forEach((byMat, k) => {
    if (!byMat.size) return;
    const meshes = [...byMat].map(([mat, list]) => mergedMesh(list, mat));
    const wb = new THREE.Box3(); meshes.forEach(m => wb.expandByObject(m));
    const ctr = wb.getCenter(new THREE.Vector3()), ws = wb.getSize(new THREE.Vector3());
    if (ws.y < size.y * 0.15) { meshes.forEach(m => root.add(m)); return; } // too small to be a road wheel
    const steer = new THREE.Group(), spin = new THREE.Group();
    steer.position.copy(ctr); steer.name = '__wheel'; steer.userData.front = ctr.z > 0; steer.userData.r = ws.y / 2;
    meshes.forEach(m => { m.geometry.translate(-ctr.x, -ctr.y, -ctr.z); spin.add(m); });
    steer.add(spin); root.add(steer); pivots.push(steer);
  });
  if (spec.lift) root.children.forEach(ch => (ch.position.y += spec.lift)); // wheel-less models ride on the built-in wheels
  if (pivots.length >= 2) { // stand the car on its tyres (some models have parts hanging below them)
    const bottom = Math.min(...pivots.map(p => p.position.y - p.userData.r));
    root.children.forEach(ch => (ch.position.y -= bottom));
  }
  root.traverse(o => { if (o.isMesh) { o.castShadow = true; o.receiveShadow = true; } });
  const front = pivots.filter(p => p.userData.front), rear = pivots.filter(p => !p.userData.front);
  const info = { size: size.toArray().map(v => +v.toFixed(2)), wheels: pivots.length,
    wheelbase: front.length && rear.length ? +(front[0].position.z - rear[0].position.z).toFixed(2) : null,
    wheelR: pivots.length ? +pivots[0].userData.r.toFixed(2) : null, meshes: root.children.length };
  console.info('car model', spec.id, info);
  return { root, info };
}
// For untextured single-material models: paint the window band dark and the wheel circles black (vertex colours).
function autoColor(src, holder, size, spec) {
  const A = spec.autoColor, inv = new THREE.Matrix4().copy(holder.matrixWorld).invert(), v = new THREE.Vector3();
  const body = new THREE.Color(A.body || '#ffffff'), glass = new THREE.Color(A.glass || '#0d1117'), tyre = new THREE.Color(A.tyre || '#141414');
  // pass 1: measure tyre contact points (lowest outer vertices) and roof height over the cabin
  const meshes = [], low = [[], []], cabinY = [];
  src.traverse(o => { if (o.isMesh) meshes.push([o, new THREE.Matrix4().multiplyMatrices(inv, o.matrixWorld)]); });
  for (const [o, m] of meshes) { const p = o.geometry.attributes.position; for (let i = 0; i < p.count; i += 2) {
    v.fromBufferAttribute(p, i).applyMatrix4(m);
    if (v.y < size.y * 0.05 && Math.abs(v.x) > size.x * 0.25) low[v.z > 0 ? 0 : 1].push(v.z);
    if (Math.abs(v.z) < size.z * 0.12) cabinY.push(v.y);
  } }
  const mean = a => a.reduce((s, x) => s + x, 0) / Math.max(1, a.length);
  const wzF = mean(low[0]), wzR = mean(low[1]), wr = spec.wheelR * (size.z / spec.L);
  cabinY.sort((a, b) => a - b); const roof = cabinY[Math.floor(cabinY.length * 0.97)] || size.y, belt = roof * (A.belt ?? 0.62);
  // pass 2: colour
  for (const [o, m] of meshes) {
    const g = o.geometry, p = g.attributes.position, col = new Float32Array(p.count * 3);
    for (let i = 0; i < p.count; i++) {
      v.fromBufferAttribute(p, i).applyMatrix4(m);
      const inWheel = Math.abs(v.x) > size.x * 0.22 && [wzF, wzR].some(z => Math.hypot(v.z - z, v.y - wr) < wr * 1.12);
      const c = inWheel ? tyre : v.y > belt && v.y < roof * 0.96 && Math.abs(v.z) < size.z * 0.33 ? glass : body;
      col[i * 3] = c.r; col[i * 3 + 1] = c.g; col[i * 3 + 2] = c.b;
    }
    g.setAttribute('color', new THREE.BufferAttribute(col, 3));
    o.material = o.material.clone(); o.material.vertexColors = true; o.material.roughness = 0.35; o.material.metalness = 0.2;
  }
}
const unionBox = list => list.reduce((b, m) => b.union(m.b), new THREE.Box3());
const visibleUp = (o, top) => { for (let p = o; p && p !== top; p = p.parent) if (!p.visible) return false; return true; };
function subGeo(g, gr) {
  const idx = g.index ? g.index.array.slice(gr.start, gr.start + gr.count) : Array.from({ length: gr.count }, (_, i) => gr.start + i);
  const out = g.clone(); out.setIndex([...idx]); out.clearGroups(); return out;
}
// split a geometry's triangles into the 4 corners (FL, FR, RL, RR) by triangle centre; drops triangles above `top`
function splitCorners(g, zone) {
  const ng = g.index ? g.toNonIndexed() : g, pos = ng.attributes.position, buckets = [[], [], [], [], []]; // 4 = not a wheel
  for (let t = 0; t < pos.count; t += 3) {
    const cx = (pos.getX(t) + pos.getX(t + 1) + pos.getX(t + 2)) / 3, cy = (pos.getY(t) + pos.getY(t + 1) + pos.getY(t + 2)) / 3, cz = (pos.getZ(t) + pos.getZ(t + 1) + pos.getZ(t + 2)) / 3;
    if (cy > zone.top || Math.abs(cx) < zone.x || Math.abs(cz) < zone.z) { buckets[4].push(t); continue; }
    buckets[(cz > 0 ? 0 : 2) + (cx > 0 ? 0 : 1)].push(t);
  }
  return buckets.map((tris, k) => [k, tris]).filter(([, tris]) => tris.length).map(([k, tris]) => {
    const out = new THREE.BufferGeometry();
    for (const [name, attr] of Object.entries(ng.attributes)) {
      const n = attr.itemSize, arr = new attr.array.constructor(tris.length * 3 * n);
      tris.forEach((t, i) => { for (let v = 0; v < 3; v++) for (let c = 0; c < n; c++) arr[(i * 3 + v) * n + c] = attr.array[(t + v) * n + c]; });
      out.setAttribute(name, new THREE.BufferAttribute(arr, n, attr.normalized));
    }
    return [k, out];
  });
}
function mergedMesh(list, mat) {
  const norm = list.map(g => {
    const n = g.index ? g.toNonIndexed() : g;
    for (const k of Object.keys(n.attributes)) if (!['position', 'normal', 'uv', 'color'].includes(k)) n.deleteAttribute(k);
    if (!n.attributes.normal) n.computeVertexNormals();
    return n;
  });
  const keys = norm.map(g => Object.keys(g.attributes).sort().join());
  const common = keys.every(k => k === keys[0]) ? norm : norm.map(g => { for (const k of ['uv', 'color']) if (!keys.every(x => x.includes(k))) g.deleteAttribute(k); return g; });
  const merged = mergeGeometries(common, false) || common[0];
  return new THREE.Mesh(merged, mat);
}

// Swap the built-in body of `car` (anything with .mesh from buildCarMesh) for the real model.
export async function applyModel(car, spec, color) {
  const proto = await loadProto(spec);
  if (!proto || car.disposed) return false;
  const m = proto.root.clone(true), tint = color && new THREE.Color(color), mats = new Map();
  const recolor = x => {
    if (x.userData.kind === 'paint' && tint) { if (!mats.has(x)) { const y = x.clone(); y.color.copy(tint); mats.set(x, y); } return mats.get(x); }
    if (x.userData.kind === 'tail' || x.userData.kind === 'head') { if (!mats.has(x)) mats.set(x, x.clone()); return mats.get(x); }
    return x;
  };
  m.traverse(o => { if (o.isMesh) o.material = recolor(o.material); });
  const M = car.mesh;
  M.body.visible = false;
  const hasWheels = proto.info.wheels > 0;
  M.wheels.forEach(w => (w.visible = !hasWheels)); // model without wheels: keep the built-in ones
  M.fx.children.forEach(ch => { if (ch !== M.steeringWheel && ch !== M.dash) ch.visible = false; });
  M.root.add(m);
  M.model = m;
  M.modelWheels = []; m.traverse(o => o.name === '__wheel' && M.modelWheels.push(o));
  M.modelLamps = { tail: [...mats.values()].filter(x => x.userData.kind === 'tail'), head: [...mats.values()].filter(x => x.userData.kind === 'head') };
  M.modelWheelR = proto.info.wheelR || spec.wheelR;
  return true;
}
