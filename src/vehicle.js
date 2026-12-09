import * as THREE from 'three';
import { buildCarMesh, applyModel } from './cars.js';
import { GRAPHICS as GFX } from './config.js';
import { input } from './input.js';

const G = 9.81, D2R = Math.PI / 180;

// Player or AI car with simple bicycle-model physics and an automatic gearbox (P R N D).
// Heading 0 faces +z; forward = (sin h, cos h). Left (+steer) turns toward +x.
export class Vehicle {
  constructor(spec, world, { color, ai = false } = {}) {
    this.spec = spec; this.world = world; this.ai = ai;
    this.mesh = buildCarMesh(spec, color);
    world.scene.add(this.mesh.root);
    this.x = 0; this.z = 0; this.h = 0; this.v = 0; this.steer = 0; this.y = 0; this.pitch = 0;
    this.throttle = 0; this.brake = 0;
    this.gear = 'P'; this.engine = false; this.handbrake = true; this.belt = false;
    this.ind = null; this.hazards = false; this.lights = 0; // 0 off, 1 low, 2 high
    this.blink = 0; this.indTurn = 0;
    this.log = [];        // timestamped driver actions, used by exam rules: {t, a}
    this.t = 0;
    this.look = 0;        // camera head turn: -1 left shoulder, 1 right shoulder
    this.frozen = false;
    if (GFX.carModels === 'all' || (GFX.carModels === 'player' && !ai)) applyModel(this, spec, ai ? color : null);
    if (!ai && GFX.shadows > 0) { // real headlight beam for the player's car
      const sp = new THREE.SpotLight(0xfff2d8, 0, 90, 0.5, 0.45, 1.6);
      sp.position.set(0, 0.7, spec.L / 2); sp.target.position.set(0, 0, spec.L / 2 + 15);
      this.mesh.root.add(sp, sp.target); this.headBeam = sp;
    }
  }
  place(x, z, hDeg, gear = 'P', engine = false) {
    Object.assign(this, { x, z, h: hDeg * D2R, v: 0, steer: 0, gear, engine, handbrake: gear === 'P' });
    this.sync();
  }
  act(a) { this.log.push({ t: this.t, a }); this.world.events?.emit('action', a); }
  did(a, withinSec = 1e9) { return this.log.some(e => e.a === a && this.t - e.t <= withinSec); }
  get kmh() { return Math.abs(this.v) * 3.6; }
  get fwd() { return { x: Math.sin(this.h), z: Math.cos(this.h) }; }

  // Driver controls (player only)
  controls(dt) {
    const c = (a, fn) => input.hit(a) && fn();
    c('ignition', () => {
      if (this.engine) { this.engine = false; this.act('engineOff'); }
      else if (this.gear === 'P' || this.gear === 'N') { this.engine = true; this.act(input.down('brake') || this.brake > 0.2 ? 'engineOnBrake' : 'engineOnNoBrake'); }
      else this.world.events?.emit('toast', 'Shift to P before starting the engine');
    });
    for (const g of ['P', 'R', 'N', 'D']) c('gear' + g, () => this.shift(g));
    c('handbrake', () => { this.handbrake = !this.handbrake; this.act(this.handbrake ? 'handbrakeOn' : 'handbrakeOff'); });
    c('indLeft', () => { this.ind = this.ind === 'L' ? null : 'L'; this.indTurn = 0; this.act(this.ind ? 'indL' : 'indOff'); });
    c('indRight', () => { this.ind = this.ind === 'R' ? null : 'R'; this.indTurn = 0; this.act(this.ind ? 'indR' : 'indOff'); });
    c('hazards', () => { this.hazards = !this.hazards; this.act(this.hazards ? 'hazOn' : 'hazOff'); });
    c('lights', () => { this.lights = this.lights ? 0 : 1; this.act(this.lights ? 'lightsOn' : 'lightsOff'); });
    c('highBeam', () => { if (this.lights) { this.lights = this.lights === 2 ? 1 : 2; this.act(this.lights === 2 ? 'highBeam' : 'lowBeam'); } });
    c('seatbelt', () => { this.belt = !this.belt; this.act(this.belt ? 'belt' : 'unbelt'); });
    c('mirrors', () => this.act('mirrors'));
    c('blindLeft', () => this.act('blindL'));
    c('blindRight', () => this.act('blindR'));
    c('horn', () => this.act('horn'));
    this.look = input.down('blindLeft') ? -1 : input.down('blindRight') ? 1 : 0;
    const thr = input.down('throttle'), brk = input.down('brake');
    this.throttle = thr ? Math.min(1, this.throttle + dt * 1.1) : Math.max(0, this.throttle - dt * 4);
    this.brake = brk ? Math.min(1, this.brake + dt * 2.5) : Math.max(0, this.brake - dt * 5);
    const vs = Math.min(1, Math.abs(this.v) / 25); // less lock and slower steering at speed
    const target = ((input.down('left') ? 1 : 0) - (input.down('right') ? 1 : 0)) * this.spec.steerMax * D2R * (1 - vs * 0.75);
    const back = Math.sign(target) !== Math.sign(this.steer) || !target; // self-centre faster
    const rate = (back ? 1.6 : 0.9 - vs * 0.5) * dt;
    this.steer += THREE.MathUtils.clamp(target - this.steer, -rate, rate);
  }
  shift(g) {
    if (g === this.gear) return;
    const moving = Math.abs(this.v) > 0.4;
    if (moving && (g === 'P' || (g === 'R' && this.v > 0) || (g === 'D' && this.v < 0))) this.world.events?.emit('penalty', 'wrongGear');
    if (g === 'P' && moving) return;
    this.gear = g; this.act('gear' + g);
  }

  update(dt) {
    this.t += dt;
    if (!this.ai && !this.frozen) this.controls(dt);
    if (this.frozen) { this.throttle = 0; }
    const s = this.spec, dir = Math.sign(this.v);
    let a = 0;
    const drive = this.engine && !this.frozen;
    if (drive && this.gear === 'D') a += this.throttle * s.accel * (1 - Math.max(0, this.v) / s.vmax) + (this.v < 1.4 && this.brake < 0.05 ? 0.9 : 0);
    if (drive && this.gear === 'R') a -= this.v > -4 ? this.throttle * s.accel * 0.5 + (this.v > -1.2 && this.brake < 0.05 ? 0.8 : 0) : 0;
    // gravity along the slope
    const gr = this.world.gradient(this.x, this.z), f = this.fwd;
    a -= G * (gr.x * f.x + gr.z * f.z);
    // resistive decelerations act against motion and never reverse it
    let res = this.brake * 8 + 0.12 + 0.0004 * this.v * this.v + (this.extraDrag || 0);
    if (this.handbrake) res += 7;
    if (this.gear === 'P') res += 30;
    if (this.v === 0 && Math.abs(a) <= res) a = 0;
    else {
      const nv = this.v + a * dt, sgn = Math.sign(nv || this.v || a);
      const after = nv - sgn * res * dt;
      this.v = Math.sign(after) !== sgn ? 0 : after;
      a = 0;
    }
    this.strain = drive && this.throttle > 0.5 && (this.handbrake || this.gear === 'N' || this.gear === 'P');

    // move
    const px = this.x, pz = this.z, ph = this.h;
    this.h += (this.v / s.wheelbase) * Math.tan(this.steer + (this.pull || 0)) * dt;
    this.x += Math.sin(this.h) * this.v * dt;
    this.z += Math.cos(this.h) * this.v * dt;
    const hit = this.world.collide(this);
    if (hit) { this.x = px; this.z = pz; this.h = ph; this.lastHit = hit; this.v *= -0.15; this.world.events?.emit('collision', { car: this, hit }); }

    // indicator auto-cancel after a turn
    if (this.ind) { this.indTurn += (this.h - ph) * (this.ind === 'L' ? 1 : -1); if (this.indTurn > 1.1 && Math.abs(this.steer) < 0.05) { this.ind = null; this.act('indAutoOff'); } }
    this.blink = (this.blink + dt) % 0.7;
    this.sync(dt);
  }

  sync(dt = 0) {
    const m = this.mesh, s = this.spec;
    const y = this.world.heightAt(this.x, this.z), f = this.fwd;
    const yf = this.world.heightAt(this.x + f.x * s.wheelbase / 2, this.z + f.z * s.wheelbase / 2);
    const yr = this.world.heightAt(this.x - f.x * s.wheelbase / 2, this.z - f.z * s.wheelbase / 2);
    m.root.position.set(this.x, y, this.z);
    m.root.rotation.set(0, this.h, 0);
    m.root.rotateX(-Math.atan2(yf - yr, s.wheelbase));
    m.steerPivots.forEach(p => (p.rotation.y = this.steer));
    m.wheels.forEach(w => (w.rotation.x += (this.v * dt) / s.wheelR));
    if (m.steeringWheel) m.steeringWheel.rotation.z = -this.steer * 10;
    const on = this.blink < 0.35, L = m.lights;
    L.indL.emissiveIntensity = (this.hazards || this.ind === 'L') && on ? 2 : 0;
    L.indR.emissiveIntensity = (this.hazards || this.ind === 'R') && on ? 2 : 0;
    L.tail.emissiveIntensity = this.brake > 0.1 ? 2.5 : this.lights ? 0.8 : 0;
    L.head.emissiveIntensity = this.lights ? (this.lights === 2 ? 3 : 1.5) : 0.1;
    L.rev.emissiveIntensity = this.gear === 'R' ? 2 : 0;
    if (this.headBeam) this.headBeam.intensity = this.lights ? (this.lights === 2 ? 2600 : 1100) : 0;
    if (m.modelWheels) {
      for (const w of m.modelWheels) { w.rotation.y = w.userData.front ? this.steer : 0; w.children[0].rotation.x += (this.v * dt) / m.modelWheelR; }
      for (const t of m.modelLamps.tail) { t.emissive?.set(0xff1010); t.emissiveIntensity = this.brake > 0.1 ? 3 : this.lights ? 1 : 0; }
      for (const t of m.modelLamps.head) { t.emissive?.set(0xfff4d0); t.emissiveIntensity = this.lights ? 3 : 0; }
    }
  }

  // World-space points for rule checks
  corners(margin = 0) {
    const s = this.spec, f = this.fwd, r = { x: -f.z, z: f.x }; // r = car's left side
    const hl = s.L / 2 + margin, hw = s.W / 2 + margin;
    return [[1, 1], [1, -1], [-1, -1], [-1, 1]].map(([a, b]) => ({ x: this.x + f.x * hl * a + r.x * hw * b, z: this.z + f.z * hl * a + r.z * hw * b }));
  }
  wheelPoints() {
    const s = this.spec, f = this.fwd, r = { x: -f.z, z: f.x }, hw = s.W / 2 - 0.15, hb = s.wheelbase / 2;
    return [[1, 1], [1, -1], [-1, 1], [-1, -1]].map(([a, b]) => ({ x: this.x + f.x * hb * a + r.x * hw * b, z: this.z + f.z * hb * a + r.z * hw * b }));
  }
  frontBumper() { const f = this.fwd, d = this.spec.L / 2; return { x: this.x + f.x * d, z: this.z + f.z * d }; }
  dispose() { this.disposed = true; this.world.scene.remove(this.mesh.root); }
}
