// Rendering pipeline: renderer, post-processing, sky/HDRI environment and the shared PBR materials.
// Everything reads GRAPHICS (config.js), so the Graphics menu can switch features on and off.
import * as THREE from 'three';
import { RGBELoader } from 'three/addons/loaders/RGBELoader.js';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';
import { GTAOPass } from 'three/addons/postprocessing/GTAOPass.js';
import { SMAAPass } from 'three/addons/postprocessing/SMAAPass.js';
import { OutputPass } from 'three/addons/postprocessing/OutputPass.js';
import { GRAPHICS as G } from './config.js';

export const ASSETS = {
  hdriDay: 'assets/hdri/kloofendal_48d_partly_cloudy_puresky.hdr',
  hdriNight: 'assets/hdri/moonless_golf.hdr',
  tex: { asphalt: 'aerial_asphalt_01', grass: 'sparse_grass', paving: 'patterned_paving_02', concrete: 'concrete_floor_02', plaster: 'white_plaster_02' },
};

export function createPipeline(canvas, scene, camera) {
  const useComposer = G.bloom || G.ao || G.aa === 'smaa';
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: G.aa === 'msaa' && !useComposer, powerPreference: 'high-performance' });
  renderer.setPixelRatio(Math.min(devicePixelRatio * G.resolution, 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 0.95;
  renderer.shadowMap.enabled = G.shadows > 0;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  let composer = null, gtao = null;
  if (useComposer) {
    const rt = new THREE.WebGLRenderTarget(1, 1, { type: THREE.HalfFloatType, samples: G.aa === 'msaa' ? 4 : 0 });
    composer = new EffectComposer(renderer, rt);
    composer.addPass(new RenderPass(scene, camera));
    if (G.ao) { gtao = new GTAOPass(scene, camera, 1, 1); gtao.updateGtaoMaterial({ radius: 0.6, distanceFallOff: 1, thickness: 1 }); gtao.blendIntensity = 0.85; composer.addPass(gtao); }
    if (G.bloom) composer.addPass(new UnrealBloomPass(new THREE.Vector2(256, 256), 0.35, 0.4, 1.1));
    composer.addPass(new OutputPass());
    if (G.aa === 'smaa') composer.addPass(new SMAAPass(1, 1));
  }
  const resize = () => {
    renderer.setSize(innerWidth, innerHeight);
    composer?.setSize(innerWidth, innerHeight);
    camera.aspect = innerWidth / innerHeight; camera.updateProjectionMatrix();
  };
  addEventListener('resize', resize); resize();
  return { renderer, render: () => (composer ? composer.render() : renderer.render(scene, camera)) };
}

// ---- Environment (HDRI sky: lighting + reflections) ----------------------------
const envCache = {};
export async function applyEnvironment(renderer, scene, night) {
  const key = night ? 'night' : 'day';
  if (!G.hdri) { scene.environment = null; return; }
  envCache[key] ||= new Promise(res => new RGBELoader().load(night ? ASSETS.hdriNight : ASSETS.hdriDay, t => {
    t.mapping = THREE.EquirectangularReflectionMapping;
    const pm = new THREE.PMREMGenerator(renderer), env = pm.fromEquirectangular(t).texture; pm.dispose();
    res({ bg: t, env });
  }, undefined, () => res(null)));
  const e = await envCache[key];
  if (!e) return;
  scene.environment = e.env; scene.background = e.bg;
  scene.backgroundIntensity = night ? 0.3 : 1; scene.environmentIntensity = night ? 0.45 : 1;
}

// ---- Materials -------------------------------------------------------------------
const loader = new THREE.TextureLoader();
const texCache = {};
function tex(name, kind, repeat = 1) {
  const key = name + kind;
  if (!texCache[key]) {
    const t = loader.load(`assets/textures/${name}_${kind}.jpg`);
    t.wrapS = t.wrapT = THREE.RepeatWrapping;
    t.anisotropy = 8;
    if (kind === 'diff') t.colorSpace = THREE.SRGBColorSpace;
    texCache[key] = t;
  }
  return texCache[key];
}
// Physically based surface. Geometry UVs are in metres; `scale` = metres per texture tile.
function pbr(texName, scale, opts = {}) {
  const m = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 1, metalness: 0, ...opts });
  if (G.textures && texName) {
    const sc = t => { t.repeat.set(1 / scale, 1 / scale); return t; };
    m.map = sc(tex(texName, 'diff').clone()); m.normalMap = sc(tex(texName, 'nor').clone());
    const arm = sc(tex(texName, 'arm').clone());
    m.roughnessMap = arm; m.aoMap = arm; m.metalnessMap = arm;
    [m.map, m.normalMap, arm].forEach(t => (t.needsUpdate = true));
    m.normalScale.set(0.8, 0.8);
  }
  return m;
}
const MATS = {};
// Layers used by world.js batches. tint = vertex colour multiplier from the map builders.
export const LAYERS = {
  asphalt: { tex: 'asphalt', scale: 6 },
  paint: { tex: 'asphalt', scale: 6, opts: { roughness: 0.75 } },
  paving: { tex: 'paving', scale: 2.5 },
  concrete: { tex: 'concrete', scale: 4 },
  grass: { tex: 'grass', scale: 5 },
};
export function layerMaterial(layer) {
  if (!MATS[layer]) {
    const L = LAYERS[layer];
    MATS[layer] = pbr(ASSETS.tex[L.tex], 1, L.opts);
    if (layer === 'paint') { MATS[layer].polygonOffset = true; MATS[layer].polygonOffsetFactor = -2; }
  }
  return MATS[layer];
}
export const layerScale = layer => LAYERS[layer].scale;

// Apartment buildings: plaster walls with a procedural grid of windows (world-space, works with instancing).
export function buildingMaterial(night) {
  const m = pbr(G.textures ? ASSETS.tex.plaster : null, 1, { vertexColors: false, roughness: 0.9 });
  m.normalMap = m.roughnessMap = m.aoMap = m.metalnessMap = null; // box UVs don't fit these; colour map is sampled in world space
  m.onBeforeCompile = sh => {
    sh.uniforms.uNight = { value: night ? 1 : 0 };
    sh.vertexShader = sh.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vWP; varying vec3 vWN;')
      .replace('#include <begin_vertex>', `#include <begin_vertex>
        mat4 bIM = modelMatrix;
        #ifdef USE_INSTANCING
          bIM = modelMatrix * instanceMatrix;
        #endif
        vWP = (bIM * vec4(position, 1.0)).xyz; vWN = normalize(mat3(bIM) * normal);`);
    sh.fragmentShader = sh.fragmentShader.replace('#include <common>', `#include <common>
      varying vec3 vWP; varying vec3 vWN; uniform float uNight; float winMask = 0.0; float winLit = 0.0;
      float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }`)
      .replace('#include <map_fragment>', `
        vec3 an = abs(vWN);
        vec2 wuv = an.y > 0.5 ? vWP.xz : (an.x > 0.5 ? vWP.zy : vWP.xy);
        #ifdef USE_MAP
          diffuseColor *= texture2D(map, wuv / 3.0);
        #endif
        if (an.y < 0.5) {
          float along = an.x > 0.5 ? vWP.z : vWP.x;
          vec2 cell = vec2(along / 3.4, vWP.y / 3.1);
          vec2 f = fract(cell);
          bool shop = vWP.y < 3.6;
          float wx = shop ? step(0.08, f.x) * step(f.x, 0.92) * step(0.05, vWP.y) * step(vWP.y, 2.9)
                          : step(0.22, f.x) * step(f.x, 0.78) * step(0.28, f.y) * step(f.y, 0.86);
          winMask = wx;
          float frame = (shop ? 0.0 : (step(0.18, f.x) * step(f.x, 0.82) * step(0.24, f.y) * step(f.y, 0.9))) - wx;
          diffuseColor.rgb = mix(diffuseColor.rgb, diffuseColor.rgb * 0.55, frame);
          vec3 glass = shop ? vec3(0.10, 0.12, 0.13) : vec3(0.07, 0.09, 0.12) + 0.05 * h21(floor(cell));
          diffuseColor.rgb = mix(diffuseColor.rgb, glass, wx);
          winLit = wx * step(0.55, h21(floor(cell) + 7.0)) * uNight;
        }`)
      .replace('#include <roughnessmap_fragment>', '#include <roughnessmap_fragment>\nroughnessFactor = mix(roughnessFactor, 0.06, winMask);')
      .replace('#include <metalnessmap_fragment>', '#include <metalnessmap_fragment>\nmetalnessFactor = mix(metalnessFactor, 0.4, winMask);')
      .replace('#include <emissivemap_fragment>', '#include <emissivemap_fragment>\ntotalEmissiveRadiance += winLit * vec3(1.0, 0.75, 0.45);');
  };
  return m;
}

// ---- FPS counter -------------------------------------------------------------------
export function fpsMeter() {
  if (!G.fps) return () => {};
  const el = document.createElement('div'); el.className = 'fps'; document.body.append(el);
  let n = 0, t = performance.now();
  return () => { n++; const now = performance.now(); if (now - t > 500) { el.textContent = Math.round(n * 1000 / (now - t)) + ' fps'; n = 0; t = now; } };
}
