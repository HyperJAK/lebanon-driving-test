import { World } from './world.js';
import { Vehicle } from './vehicle.js';
import { Score } from './score.js';
import { RULESETS } from './rules.js';
import { carById } from './cars.js';
import * as circuit from './maps/circuit.js';
import * as town from './maps/town.js';
import * as highway from './maps/highway.js';

const MAPS = { circuit, town, highway };

// One run of a driving scenario: builds the map, spawns the car, runs rules and steps.
export class Session {
  constructor(app, scn, spec) {
    Object.assign(this, { app, scn, ui: app.ui, mem: {}, time: 0, dt: 0, hudExtra: {}, ended: false, paused: false, endHooks: [], stageTag: '' });
    this.carById = carById;
    const map = MAPS[scn.map];
    this.world = new World(app.scene, { ...(map.worldOptions || {}), night: scn.night });
    this.world.enableShadows(app.gfx.shadows);
    this.score = new Score(e => app.hud.flash(e));
    this.layout = map.build(this.world, { getPlayer: () => this.player });
    this.player = new Vehicle(spec, this.world);
    this.world.vehicles.push(this.player);
    const sp = scn.spawn;
    this.player.place(sp.x, sp.z, sp.h);
    if (sp.ready) Object.assign(this.player, { engine: true, gear: 'D', handbrake: false, belt: true, lights: sp.lights ?? (scn.night ? 1 : 0) });
    if (sp.state) Object.assign(this.player, sp.state);
    if (sp.v) this.player.v = sp.v;
    this.world.finalize();
    const ev = this.world.events;
    ev.on('collision', ({ car, hit }) => { if (car === this.player) this.fail(hit.kind === 'pedestrian' ? 'Hit a pedestrian' : 'Accident / collision'); });
    ev.on('cone', ({ car, cone, hit }) => { if (car !== this.player) return; if (hit) this.fail('Knocked over a cone'); else this.score.add('touchCone', this.world.cones.indexOf(cone)); });
    ev.on('penalty', k => this.score.add(k, this.stageTag + Math.floor(this.time / 5)));
    ev.on('toast', m => app.hud.toast(m));
    scn.setup?.(this);
    this.steps = scn.steps(this);
    this.si = -1; this.next();
  }
  next() {
    this.step?.exit?.(this);
    this.si++;
    this.step = this.steps[this.si];
    if (!this.step) return this.finish();
    this.stageTag = this.step.stage || '';
    if (this.step.pass) (this.mem.passed ||= {})[this.step.pass] = true; // examiner allows crossing this stop line
    this.say(this.step.say, this.step.hint);
    this.step.enter?.(this);
  }
  say(text, hint) { this.app.hud.instruct(text, hint, this.stageTag); }
  feedback(msg) { this.app.hud.toast(msg); }
  timer(sec) { this.app.hud.timer(sec); }
  shake(sec) { this.app.shake = sec; }
  onEnd(fn) { this.endHooks.push(fn); }
  async quiz(items, opts) { this.paused = true; const r = await this.ui.quiz(items, opts); this.paused = false; return r; }
  fail(reason) { if (this.ended) return; this.score.fail(reason); this.finish(); }
  finish() {
    if (this.ended) return;
    this.ended = true; this.timer(null);
    this.endHooks.forEach(f => f()); this.endHooks = [];
    setTimeout(() => this.ui.results(this), this.score.failed ? 900 : 300);
  }
  update(dt) {
    if (this.paused || this.ended) return;
    this.dt = dt; this.time += dt;
    this.world.update(dt);
    this.player.update(dt);
    this.world.followSun(this.player.x, this.player.z);
    for (const r of this.scn.rules || []) { RULESETS[r](this, dt); if (this.ended) return; }
    if (this.step?.check(this)) this.next();
  }
  dispose() {
    this.endHooks.forEach(f => f()); this.endHooks = [];
    this.world.vehicles.forEach(v => v.dispose());
    this.app.scene.remove(this.world.root);
    this.world.root.traverse(o => { o.geometry?.dispose?.(); });
  }
}
