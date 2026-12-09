import * as THREE from 'three';
import { signTexture } from './signs.js';
import { GRAPHICS as G } from './config.js';
import { layerMaterial, layerScale, buildingMaterial } from './gfx.js';

// World building kit shared by every map. Maps call these helpers with plain
// 2D coordinates (x, z in metres); heights follow world.heightAt automatically.
export const COLORS = { asphalt: '#3d4146', asphaltLight: '#5a5f66', white: '#f2f2f2', yellow: '#f2c230',
  grass: '#6e8a4e', dirt: '#a8916b', sidewalk: '#9a978f', curb: '#d8d4cc' };

export const arc = (cx, cz, r, a0, a1, n = 12) =>
  Array.from({ length: n + 1 }, (_, i) => { const a = (a0 + (a1 - a0) * i / n) * Math.PI / 180; return [cx + r * Math.cos(a), cz + r * Math.sin(a)]; });

class Events {
  constructor() { this.l = {}; }
  on(e, f) { (this.l[e] ||= []).push(f); }
  emit(e, d) { (this.l[e] || []).forEach(f => f(d)); }
}

export class World {
  constructor(scene, opts = {}) {
    this.scene = scene;
    this.root = new THREE.Group(); scene.add(this.root);
    this.events = new Events();
    this.heightAt = opts.heightAt || (() => 0);
    this.colliders = [];   // {type:'circle'|'box', x,z,r | hw,hd,h, kind}
    this.cones = [];
    this.boundaries = [];  // exam lines: {a,b,id}
    this.vehicles = [];    // all moving vehicles (player + AI) for collisions
    this.pedestrians = [];
    this.updaters = [];    // functions(dt) run every frame (traffic lights, AI...)
    this.batches = {};   // ground layers (asphalt, paint, paving...) each merged into one mesh
    this.bld = []; this.trees = [];
    this.night = !!opts.night;
    this.setupEnvironment(opts);
  }

  setupEnvironment({ size = 600, ground = COLORS.grass, night }) {
    const sky = night ? 0x0b1020 : 0xc8d7e6;
    this.scene.background = new THREE.Color(sky);
    this.scene.fog = new THREE.Fog(sky, Math.min(150, G.drawDistance * 0.4), G.drawDistance);
    const hdri = G.hdri;
    this.hemi = new THREE.HemisphereLight(night ? 0x334466 : 0xeaf4ff, night ? 0x111111 : 0x6b6450, (night ? 0.8 : 1.1) * (hdri ? 0.25 : 1));
    this.sun = new THREE.DirectionalLight(night ? 0x8899cc : 0xfff0d8, night ? 0.15 : hdri ? 2.6 : 1.8);
    this.sun.position.set(60, 120, 40);
    this.root.add(this.hemi, this.sun, this.sun.target);
    const g = new THREE.PlaneGeometry(size, size, 60, 60); g.rotateX(-Math.PI / 2);
    const p = g.attributes.position, uv = g.attributes.uv, sc = layerScale('grass'), col = [];
    const tint = new THREE.Color(G.textures ? (ground === COLORS.grass ? '#c6d0a8' : ground) : ground);
    for (let i = 0; i < p.count; i++) { p.setY(i, this.heightAt(p.getX(i), p.getZ(i)) - 0.03); uv.setXY(i, p.getX(i) / sc, p.getZ(i) / sc); col.push(tint.r, tint.g, tint.b); }
    g.setAttribute('color', new THREE.Float32BufferAttribute(col, 3));
    g.computeVertexNormals();
    const gm = new THREE.Mesh(g, layerMaterial('grass'));
    gm.receiveShadow = true; this.root.add(gm);
  }
  enableShadows(size) {
    this.sun.castShadow = size > 0;
    if (!size) return;
    const c = this.sun.shadow.camera, ext = size >= 4096 ? 60 : size >= 2048 ? 45 : 30;
    c.left = c.bottom = -ext; c.right = c.top = ext; c.near = 10; c.far = 300;
    this.sun.shadow.mapSize.set(size, size); this.sun.shadow.bias = -0.0004; this.sun.shadow.normalBias = 0.03;
  }
  followSun(x, z) { this.sun.position.set(x + 60, 120, z + 40); this.sun.target.position.set(x, 0, z); }

  gradient(x, z) { const e = 0.5; return { x: (this.heightAt(x + e, z) - this.heightAt(x - e, z)) / (2 * e), z: (this.heightAt(x, z + e) - this.heightAt(x, z - e)) / (2 * e) }; }

  // ---- ground paint (all batched into one mesh) ------------------------------
  // which textured layer a map colour belongs to, and the tint to multiply it with
  layerOf(color) {
    const known = { [COLORS.white]: 'paint', [COLORS.yellow]: 'paint', [COLORS.sidewalk]: 'paving', [COLORS.curb]: 'paving', [COLORS.asphaltLight]: 'concrete', [COLORS.grass]: 'grass', [COLORS.asphalt]: 'asphalt' };
    const layer = known[color] || 'asphalt';
    const TINT = { asphalt: '#7d7f84', concrete: '#b5b3ad', paving: '#9b9890', grass: '#c6d0a8' }; // darken/cool the photo textures
    const tint = !G.textures || layer === 'paint' ? color : known[color] ? TINT[layer] : color;
    return { layer, c: new THREE.Color(tint) };
  }
  vert(L, x, z, lift) {
    const b = (this.batches[L.layer] ||= { pos: [], col: [], uv: [] }), sc = layerScale(L.layer);
    b.pos.push(x, this.heightAt(x, z) + lift, z); b.col.push(L.c.r, L.c.g, L.c.b); b.uv.push(x / sc, z / sc);
  }
  ribbon(pts, width, color, lift = 0.02) {
    const L = this.layerOf(color), out = [];
    // subdivide long segments so the strip follows the terrain
    for (let i = 0; i < pts.length - 1; i++) {
      const [ax, az] = pts[i], [bx, bz] = pts[i + 1], n = Math.max(1, Math.ceil(Math.hypot(bx - ax, bz - az) / 4));
      for (let k = 0; k < n; k++) out.push([ax + (bx - ax) * k / n, az + (bz - az) * k / n]);
    }
    out.push(pts.at(-1));
    const hw = width / 2;
    const side = i => {
      const a = out[Math.max(0, i - 1)], b = out[Math.min(out.length - 1, i + 1)];
      const dx = b[0] - a[0], dz = b[1] - a[1], l = Math.hypot(dx, dz) || 1;
      return [-dz / l * hw, dx / l * hw];
    };
    for (let i = 0; i < out.length - 1; i++) {
      const [ax, az] = out[i], [bx, bz] = out[i + 1], [sax, saz] = side(i), [sbx, sbz] = side(i + 1);
      const v = (x, z) => this.vert(L, x, z, lift);
      v(ax + sax, az + saz); v(bx + sbx, bz + sbz); v(ax - sax, az - saz);
      v(bx + sbx, bz + sbz); v(bx - sbx, bz - sbz); v(ax - sax, az - saz);
    }
  }
  road(pts, width, color = COLORS.asphalt) { this.ribbon(pts, width, color, 0.01); }
  paint(pts, width = 0.15, color = COLORS.white, dash = null) {
    if (!dash) return this.ribbon(pts, width, color, 0.03);
    let on = true, left = dash[0];
    for (let i = 0; i < pts.length - 1; i++) {
      let [ax, az] = pts[i]; const [bx, bz] = pts[i + 1];
      let segLen = Math.hypot(bx - ax, bz - az);
      while (segLen > 1e-6) {
        const step = Math.min(left, segLen), t = step / segLen, nx = ax + (bx - ax) * t, nz = az + (bz - az) * t;
        if (on) this.ribbon([[ax, az], [nx, nz]], width, color, 0.03);
        ax = nx; az = nz; segLen -= step; left -= step;
        if (left <= 1e-6) { on = !on; left = on ? dash[0] : dash[1]; }
      }
    }
  }
  // rectangle centred at x,z, w across, l along heading hDeg
  rect(x, z, w, l, hDeg, color, lift = 0.03) {
    const h = hDeg * Math.PI / 180, fx = Math.sin(h) * l / 2, fz = Math.cos(h) * l / 2;
    this.ribbon([[x - fx, z - fz], [x + fx, z + fz]], w, color, lift);
  }
  area(poly, color = COLORS.asphalt, lift = 0.01) {
    const L = this.layerOf(color), v2 = poly.map(([x, z]) => new THREE.Vector2(x, z));
    for (const [a, b, d] of THREE.ShapeUtils.triangulateShape(v2, [])) for (const i of [a, d, b]) this.vert(L, poly[i][0], poly[i][1], lift);
  }
  // Exam boundary line: painted and registered for touch/cross checks
  boundary(pts, id = 'line', width = 0.15) {
    this.paint(pts, width);
    for (let i = 0; i < pts.length - 1; i++) this.boundaries.push({ a: { x: pts[i][0], z: pts[i][1] }, b: { x: pts[i + 1][0], z: pts[i + 1][1] }, id });
  }
  zebra(x, z, hDeg, roadWidth, depth = 4) { // stripes run across the road
    const h = hDeg * Math.PI / 180, rx = Math.cos(h), rz = -Math.sin(h);
    for (let o = -roadWidth / 2 + 0.5; o <= roadWidth / 2 - 0.4; o += 1) this.rect(x + rx * o, z + rz * o, 0.5, depth, hDeg, COLORS.white);
  }
  text(x, z, hDeg, str, size = 3, color = '#f2f2f2') {
    const cv = document.createElement('canvas'); cv.width = 256; cv.height = 64;
    const g = cv.getContext('2d'); g.fillStyle = color; g.font = 'bold 54px Arial'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(str, 128, 34);
    const m = new THREE.Mesh(new THREE.PlaneGeometry(size, size / 4), new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(cv), transparent: true, depthWrite: false }));
    m.rotation.set(-Math.PI / 2, hDeg * Math.PI / 180 + Math.PI, 0, 'YXZ');
    m.position.set(x, this.heightAt(x, z) + 0.05, z); this.root.add(m);
  }

  // ---- props ---------------------------------------------------------------
  cone(x, z) {
    if (!World.coneGeo) {
      const g = new THREE.ConeGeometry(0.17, 0.7, 10); g.translate(0, 0.38, 0);
      World.coneGeo = g; World.coneMat = new THREE.MeshStandardMaterial({ color: 0xff4a1c, roughness: 0.55 });
      World.baseGeo = new THREE.BoxGeometry(0.4, 0.05, 0.4); World.baseMat = new THREE.MeshStandardMaterial({ color: 0x222222, roughness: 0.9 });
      World.bandGeo = new THREE.CylinderGeometry(0.095, 0.12, 0.12, 10); World.bandMat = new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.4 });
    }
    const grp = new THREE.Group();
    const band = new THREE.Mesh(World.bandGeo, World.bandMat); band.position.y = 0.42;
    grp.add(new THREE.Mesh(World.coneGeo, World.coneMat), new THREE.Mesh(World.baseGeo, World.baseMat), band);
    grp.position.set(x, this.heightAt(x, z), z); this.root.add(grp);
    const c = { x, z, r: 0.2, mesh: grp, hit: false, touched: false };
    this.cones.push(c); return c;
  }
  knockCone(c, dir) { c.hit = true; c.mesh.rotation.set(Math.PI / 2 * 0.9, Math.atan2(dir.x, dir.z), 0, 'YXZ'); }
  shakeCone(c) { c.touched = true; c.shake = 0.6; }

  sign(x, z, hDeg, type, h = 2.2) {
    const tex = signTexture(type), grp = new THREE.Group();
    World.poleGeo ||= new THREE.CylinderGeometry(0.04, 0.04, h, 6);
    const pole = new THREE.Mesh(World.poleGeo, World.poleMat ||= new THREE.MeshStandardMaterial({ color: 0x8a8d90, roughness: 0.4, metalness: 0.7 }));
    pole.position.y = h / 2;
    const face = new THREE.Mesh(new THREE.PlaneGeometry(0.8, 0.8), new THREE.MeshBasicMaterial({ map: tex, transparent: true, alphaTest: 0.5 }));
    face.position.set(0, h + 0.2, 0.05);
    const back = new THREE.Mesh(new THREE.CircleGeometry(0.38, 8), World.poleMat); back.position.set(0, h + 0.2, 0.04); back.rotation.y = Math.PI;
    grp.add(pole, face, back);
    grp.position.set(x, this.heightAt(x, z), z); grp.rotation.y = (hDeg + 180) * Math.PI / 180; // hDeg = heading of the traffic that reads it
    this.root.add(grp);
    this.colliders.push({ type: 'circle', x, z, r: 0.1, kind: 'pole' });
    return grp;
  }
  building(x, z, w, d, h, color) { this.bld.push({ x, z, w, d, h, color }); this.colliders.push({ type: 'box', x, z, hw: w / 2, hd: d / 2, h: 0, kind: 'building' }); }
  tree(x, z, s = 1) { this.trees.push({ x, z, s }); this.colliders.push({ type: 'circle', x, z, r: 0.35 * s, kind: 'tree' }); }
  wall(pts, h = 0.4, color = COLORS.curb) { // low barrier (collides)
    for (let i = 0; i < pts.length - 1; i++) {
      const [ax, az] = pts[i], [bx, bz] = pts[i + 1], l = Math.hypot(bx - ax, bz - az), cx = (ax + bx) / 2, cz = (az + bz) / 2, hd = Math.atan2(bx - ax, bz - az);
      const m = new THREE.Mesh(new THREE.BoxGeometry(0.3, h, l), World.wallMat ||= new THREE.MeshStandardMaterial({ color, roughness: 0.8 }));
      m.position.set(cx, this.heightAt(cx, cz) + h / 2, cz); m.rotation.y = hd; this.root.add(m);
      this.colliders.push({ type: 'box', x: cx, z: cz, hw: 0.15, hd: l / 2, h: hd, kind: 'wall' });
    }
  }

  finalize() {
    for (const [layer, b] of Object.entries(this.batches)) {
      const g = new THREE.BufferGeometry();
      g.setAttribute('position', new THREE.Float32BufferAttribute(b.pos, 3));
      g.setAttribute('color', new THREE.Float32BufferAttribute(b.col, 3));
      g.setAttribute('uv', new THREE.Float32BufferAttribute(b.uv, 2));
      g.computeVertexNormals();
      const m = new THREE.Mesh(g, layerMaterial(layer));
      m.receiveShadow = true; this.root.add(m);
    }
    if (this.bld.length) this.buildBuildings();
    if (this.trees.length) this.buildTrees();
  }

  // Apartment blocks: one instanced box per building + (detail) balconies, parapets, water tanks, AC units
  buildBuildings() {
    const o = new THREE.Object3D(), c = new THREE.Color(), B = this.bld;
    const im = new THREE.InstancedMesh(new THREE.BoxGeometry(1, 1, 1).translate(0, 0.5, 0), buildingMaterial(this.night), B.length);
    B.forEach((b, i) => { o.position.set(b.x, this.heightAt(b.x, b.z) - 0.5, b.z); o.scale.set(b.w, b.h + 0.5, b.d); o.updateMatrix(); im.setMatrixAt(i, o.matrix); im.setColorAt(i, c.set(b.color)); });
    im.castShadow = im.receiveShadow = true; this.root.add(im);
    if (!G.detail) return;
    const slabs = [], tanks = [], acs = [];
    let seed = 1; const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
    for (const b of B) {
      const y0 = this.heightAt(b.x, b.z), floors = Math.floor(b.h / 3.1);
      // balconies on the two long faces, every other window column
      for (const [nx, nz, len] of [[0, 1, b.w], [0, -1, b.w], [1, 0, b.d], [-1, 0, b.d]]) {
        if (len < 7 || rnd() < 0.3) continue;
        for (let f = 1; f < floors; f++) for (let k = -len / 2 + 2.2; k < len / 2 - 1.5; k += 6.8) {
          const along = k + 1.7;
          const px = b.x + (nx ? nx * (b.w / 2 + 0.6) : along), pz = b.z + (nz ? nz * (b.d / 2 + 0.6) : along);
          slabs.push({ x: px, y: y0 + f * 3.1, z: pz, w: nx ? 1.2 : 3.2, d: nx ? 3.2 : 1.2 });
          if (rnd() < 0.35) acs.push({ x: px + nx * 0.2, y: y0 + f * 3.1 + 0.5, z: pz + nz * 0.2 });
        }
      }
      for (let t = 0; t < 1 + rnd() * 3; t++) tanks.push({ x: b.x + (rnd() - 0.5) * b.w * 0.6, y: y0 + b.h, z: b.z + (rnd() - 0.5) * b.d * 0.6, dark: rnd() < 0.6 });
    }
    const conc = new THREE.MeshStandardMaterial({ color: 0xd9d2c3, roughness: 0.9 });
    const slab = new THREE.InstancedMesh(new THREE.BoxGeometry(1, 0.18, 1), conc, slabs.length);
    const wall = new THREE.InstancedMesh(new THREE.BoxGeometry(1, 0.95, 1), conc, slabs.length);
    slabs.forEach((s, i) => {
      o.position.set(s.x, s.y, s.z); o.scale.set(s.w, 1, s.d); o.updateMatrix(); slab.setMatrixAt(i, o.matrix);
      o.position.y = s.y + 0.55; o.updateMatrix(); wall.setMatrixAt(i, o.matrix);
    });
    wall.material = new THREE.MeshStandardMaterial({ color: 0xe8e2d6, roughness: 0.85 }); // balcony parapet
    slab.castShadow = wall.castShadow = true;
    const tank = new THREE.InstancedMesh(new THREE.CylinderGeometry(0.7, 0.7, 1.3, 12).translate(0, 0.65, 0), new THREE.MeshStandardMaterial({ roughness: 0.6 }), tanks.length);
    tanks.forEach((t, i) => { o.position.set(t.x, t.y, t.z); o.scale.set(1, 1, 1); o.updateMatrix(); tank.setMatrixAt(i, o.matrix); tank.setColorAt(i, c.set(t.dark ? 0x1c1c1c : 0xe8e8e8)); });
    const ac = new THREE.InstancedMesh(new THREE.BoxGeometry(0.8, 0.55, 0.8), new THREE.MeshStandardMaterial({ color: 0xdedede, roughness: 0.5 }), acs.length);
    acs.forEach((a, i) => { o.position.set(a.x, a.y, a.z); o.updateMatrix(); ac.setMatrixAt(i, o.matrix); });
    tank.castShadow = true;
    this.root.add(slab, wall, tank, ac);
  }

  // Trees: Mediterranean pines (stacked cones) and round broadleaf trees, all instanced
  buildTrees() {
    const T = this.trees, o = new THREE.Object3D(), c = new THREE.Color();
    const leaf = new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.95, flatShading: true });
    const pineGeo = (() => { const parts = [[2.2, 3, 3.2], [1.7, 2.6, 4.9], [1.1, 2.2, 6.4]].map(([r, h, y]) => new THREE.ConeGeometry(r, h, 8).translate(0, y, 0)); return mergeGeos(parts); })();
    const blobGeo = (() => { const g = new THREE.IcosahedronGeometry(2.1, 1); const p = g.attributes.position; for (let i = 0; i < p.count; i++) { const k = 0.85 + 0.3 * Math.abs(Math.sin(p.getX(i) * 3.1 + p.getZ(i) * 2.3)); p.setXYZ(i, p.getX(i) * k, p.getY(i) * k * 0.85 + 3.8, p.getZ(i) * k); } g.computeVertexNormals(); return g; })();
    const pines = T.filter((t, i) => i % 3 !== 0), blobs = T.filter((t, i) => i % 3 === 0);
    const mk = (geo, list, hue) => {
      const m = new THREE.InstancedMesh(geo, leaf, list.length);
      list.forEach((t, i) => { o.position.set(t.x, this.heightAt(t.x, t.z), t.z); o.rotation.y = i * 2.4; o.scale.setScalar(t.s * (0.85 + (i % 5) * 0.07)); o.updateMatrix(); m.setMatrixAt(i, o.matrix); m.setColorAt(i, c.setHSL(hue + (i % 7) * 0.008, 0.5, 0.11 + (i % 4) * 0.02)); });
      m.castShadow = true; return m;
    };
    const trunk = new THREE.InstancedMesh(new THREE.CylinderGeometry(0.16, 0.26, 3, 6).translate(0, 1.5, 0), new THREE.MeshStandardMaterial({ color: 0x4a3626, roughness: 1 }), T.length);
    T.forEach((t, i) => { o.position.set(t.x, this.heightAt(t.x, t.z), t.z); o.rotation.y = 0; o.scale.setScalar(t.s); o.updateMatrix(); trunk.setMatrixAt(i, o.matrix); });
    trunk.castShadow = true;
    this.root.add(mk(pineGeo, pines, 0.3), mk(blobGeo, blobs, 0.24), trunk);
  }

  update(dt) {
    this.updaters.forEach(f => f(dt));
    for (const c of this.cones) if (c.shake > 0) { c.shake -= dt; c.mesh.rotation.z = Math.sin(c.shake * 40) * 0.08 * c.shake; }
  }

  // ---- collisions ------------------------------------------------------------
  collide(car) {
    const A = obb(car.x, car.z, car.spec.W / 2, car.spec.L / 2, car.h);
    for (const c of this.cones) {
      if (c.hit) continue;
      const d = pointObbDist(c, A);
      if (d < c.r) { this.knockCone(c, car.fwd); this.events.emit('cone', { car, cone: c, hit: true }); }
      else if (d < c.r + 0.12 && !c.touched) { this.shakeCone(c); this.events.emit('cone', { car, cone: c, hit: false }); }
    }
    for (const k of this.colliders) {
      if (k.type === 'circle' ? pointObbDist(k, A) < k.r : satHit(A, obb(k.x, k.z, k.hw, k.hd, k.h))) return k;
    }
    for (const v of this.vehicles) if (v !== car && satHit(A, obb(v.x, v.z, v.spec.W / 2, v.spec.L / 2, v.h))) return { kind: 'vehicle', ref: v };
    for (const p of this.pedestrians) if (p.active && pointObbDist(p, A) < 0.35) return { kind: 'pedestrian', ref: p };
    return null;
  }
}

// oriented box: centre, half width (local x), half length (local z), heading
export const obb = (x, z, hw, hl, h) => ({ x, z, hw, hl, f: { x: Math.sin(h), z: Math.cos(h) }, r: { x: Math.cos(h), z: -Math.sin(h) } });
export function pointObbDist(p, B) {
  const dx = p.x - B.x, dz = p.z - B.z;
  const lz = dx * B.f.x + dz * B.f.z, lx = dx * B.r.x + dz * B.r.z;
  const qx = Math.max(Math.abs(lx) - B.hw, 0), qz = Math.max(Math.abs(lz) - B.hl, 0);
  return Math.hypot(qx, qz);
}
function satHit(A, B) {
  const dx = B.x - A.x, dz = B.z - A.z;
  for (const ax of [A.f, A.r, B.f, B.r]) {
    const proj = O => O.hw * Math.abs(O.r.x * ax.x + O.r.z * ax.z) + O.hl * Math.abs(O.f.x * ax.x + O.f.z * ax.z);
    if (Math.abs(dx * ax.x + dz * ax.z) > proj(A) + proj(B)) return false;
  }
  return true;
}
// distance from point to segment, and segment intersection (used by exam rules)
export function segDist(p, a, b) {
  const vx = b.x - a.x, vz = b.z - a.z, t = Math.max(0, Math.min(1, ((p.x - a.x) * vx + (p.z - a.z) * vz) / (vx * vx + vz * vz || 1)));
  return Math.hypot(p.x - a.x - vx * t, p.z - a.z - vz * t);
}
export function segCross(p1, p2, a, b) {
  const d = (p2.x - p1.x) * (b.z - a.z) - (p2.z - p1.z) * (b.x - a.x);
  if (Math.abs(d) < 1e-9) return false;
  const t = ((a.x - p1.x) * (b.z - a.z) - (a.z - p1.z) * (b.x - a.x)) / d, u = ((a.x - p1.x) * (p2.z - p1.z) - (a.z - p1.z) * (p2.x - p1.x)) / d;
  return t >= 0 && t <= 1 && u >= 0 && u <= 1;
}

function mergeGeos(list) { // tiny non-indexed merge (avoids pulling in BufferGeometryUtils)
  const pos = [], nor = [];
  for (const g of list) { const n = g.toNonIndexed(); pos.push(...n.attributes.position.array); nor.push(...n.attributes.normal.array); }
  const out = new THREE.BufferGeometry();
  out.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); out.setAttribute('normal', new THREE.Float32BufferAttribute(nor, 3));
  return out;
}
