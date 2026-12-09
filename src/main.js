import * as THREE from 'three';
import { GRAPHICS } from './config.js';
import { input } from './input.js';
import { hud } from './hud.js';
import { createUI } from './ui.js';
import { Session } from './session.js';
import { scenarioById } from './scenarios.js';
import { carById, buildCarMesh, applyModel } from './cars.js';
import { createPipeline, applyEnvironment, fpsMeter } from './gfx.js';

const gfx = GRAPHICS;
const canvas = document.getElementById('view');
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(65, 1, 0.1, gfx.drawDistance);
const mirrorCam = new THREE.PerspectiveCamera(50, 3, 0.5, 200);
const { renderer, render } = createPipeline(canvas, scene, camera);
const fps = fpsMeter();

const CAMS = ['chase', 'driver', 'top'];
const app = {
  scene, gfx, hud, session: null, camMode: 0, shake: 0,
  carId: localStorage.getItem('car') || 'picanto',
  setCar(id) { this.carId = id; localStorage.setItem('car', id); showroom.show(id); },
  start(id) {
    const scn = scenarioById(id);
    this.end();
    if (scn.quiz) { showroom.show(this.carId); return this.ui.quizMode(scn); }
    showroom.hide(); this.ui.clear(); hud.show(true);
    this.session = new Session(this, scn, carById(this.carId));
    applyEnvironment(renderer, scene, !!scn.night);
    snapCamera = true;
  },
  end() { this.session?.dispose(); this.session = null; hud.show(false); hud.timer(null); this.paused = false; },
  toMenu() { this.end(); this.ui.menu(); showroom.show(this.carId); },
  togglePause(on = !this.paused) { if (!this.session || this.session.ended) return; this.paused = on; this.ui.pause(on); },
};
app.ui = createUI(app);

// ---- Menu showroom: turntable with the selected car ------------------------------
const showroom = (() => {
  const g = new THREE.Group();
  const key = new THREE.DirectionalLight(0xffffff, 2.2); key.position.set(5, 8, 6); key.castShadow = gfx.shadows > 0; key.shadow.mapSize.set(1024, 1024);
  g.add(key, new THREE.HemisphereLight(0xffffff, 0x333333, 0.3));
  const floor = new THREE.Mesh(new THREE.CircleGeometry(6, 64), new THREE.MeshStandardMaterial({ color: 0x1d2026, roughness: 0.25, metalness: 0.4 }));
  floor.rotation.x = -Math.PI / 2; floor.receiveShadow = true; g.add(floor);
  let car = null;
  return {
    show(id) {
      if (!g.parent) scene.add(g);
      applyEnvironment(renderer, scene, false).then(() => { if (g.parent) { scene.background = new THREE.Color(0x15181d); scene.environmentIntensity = 0.8; } });
      scene.background = new THREE.Color(0x15181d); scene.fog = null;
      if (car) g.remove(car.root);
      const spec = carById(id); car = buildCarMesh(spec); car.root.rotation.y = 0.6; g.add(car.root);
      car.bodyMesh.castShadow = true;
      applyModel({ mesh: car }, spec);
      camera.position.set(-2.6, 2, 7.5); camera.lookAt(-2.6, 0.8, 0); // car sits to the right of the menu
    },
    hide() { scene.remove(g); },
    update(dt) { if (car && g.parent) car.root.rotation.y += dt * 0.3; },
  };
})();

// ---- Cameras ------------------------------------------------------------------
let snapCamera = true;
const camPos = new THREE.Vector3(), camLook = new THREE.Vector3();
function updateCamera(s, dt) {
  const c = s.player, f = c.fwd, mode = CAMS[app.camMode], y = c.mesh.root.position.y;
  const look = c.look * 1.75; // shoulder check yaw
  let pos, tgt;
  if (mode === 'chase') {
    const back = c.spec.L + 4.5, yaw = c.h + look * 0.6;
    const bx = Math.sin(yaw), bz = Math.cos(yaw);
    const dir = c.gear === 'R' && c.v < -0.5 ? -0.35 : 1; // look a bit behind when reversing
    pos = new THREE.Vector3(c.x - bx * back * dir, y + 2.6 + (dir < 0 ? 2 : 0), c.z - bz * back * dir);
    tgt = new THREE.Vector3(c.x + f.x * 3, y + 0.9, c.z + f.z * 3);
  } else if (mode === 'driver') {
    const lx = f.z, lz = -f.x; // car's left
    pos = new THREE.Vector3(c.x + lx * 0.37 - f.x * 0.25, y + c.spec.H * 0.82, c.z + lz * 0.37 - f.z * 0.25);
    const yaw = c.h + look;
    tgt = pos.clone().add(new THREE.Vector3(Math.sin(yaw) * 10, -1.2, Math.cos(yaw) * 10));
  } else {
    pos = new THREE.Vector3(c.x - f.x * 2, y + 26, c.z - f.z * 2 + 0.01);
    tgt = new THREE.Vector3(c.x, y, c.z);
  }
  const k = snapCamera ? 1 : mode === 'chase' ? 1 - Math.exp(-dt * 6) : 1;
  camPos.lerp(pos, k); camLook.lerp(tgt, k); snapCamera = false;
  camera.position.copy(camPos);
  if (app.shake > 0) { app.shake -= dt; camera.position.x += (Math.random() - 0.5) * 0.15; camera.position.y += (Math.random() - 0.5) * 0.15; }
  camera.lookAt(camLook);
  // rear-view mirror camera
  mirrorCam.position.set(c.x - f.x * 0.2, y + c.spec.H * 0.85, c.z - f.z * 0.2);
  mirrorCam.lookAt(c.x - f.x * 20, y + 0.6, c.z - f.z * 20);
}

// ---- Loop ---------------------------------------------------------------------
let last = performance.now();
function frame(now) {
  requestAnimationFrame(frame);
  tick(Math.min(0.05, (now - last) / 1000)); last = now;
}
function tick(dt) {
  const s = app.session;
  if (s) {
    if (input.hit('pause')) app.togglePause();
    if (input.hit('camera')) app.camMode = (app.camMode + 1) % CAMS.length;
    if (input.hit('cockpit')) app.ui.cockpit();
    if (!app.paused) s.update(dt);
    updateCamera(s, dt); hud.update(s);
  } else showroom.update(dt);
  input.endFrame();
  renderer.setScissorTest(false);
  render(); fps();
  // mirror inset while checking mirrors (M) or in driver view
  if (s && (CAMS[app.camMode] === 'driver' || s.player.did('mirrors', 1.5))) {
    const w = Math.min(420, innerWidth * 0.32), h = w / 3, x = (innerWidth - w) / 2, y = innerHeight - h - 12;
    renderer.setScissorTest(true); renderer.setScissor(x, y, w, h); renderer.setViewport(x, y, w, h);
    renderer.render(scene, mirrorCam);
    renderer.setScissorTest(false); renderer.setViewport(0, 0, innerWidth, innerHeight);
  }
}
app.ui.menu(); showroom.show(app.carId);
requestAnimationFrame(frame);
window.app = app; app.camera = camera; // handy for debugging in the console
app.debugFrame = (dt = 1 / 60) => tick(dt); // step one frame manually (tests / hidden tab)
