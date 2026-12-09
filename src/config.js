// Global tunables. Edit freely: everything else reads from here.

// Graphics presets. Every field can also be changed one by one in the in-game Graphics menu.
//  resolution: render scale (1 = native)  aa: 'none' | 'msaa' | 'smaa'  shadows: map size, 0 = off
//  ao: ambient occlusion  bloom: glow on lights  textures: PBR ground/road/wall textures
//  hdri: photo sky + reflections  carModels: 'player' | 'all' | 'none' (real glTF cars)  detail: street props
//  drawDistance: metres  fps: show frame counter
export const PRESETS = {
  low:    { resolution: 0.8,  aa: 'none', shadows: 0,    ao: false, bloom: false, textures: true, hdri: true, carModels: 'player', detail: false, drawDistance: 300 },
  medium: { resolution: 1,    aa: 'msaa', shadows: 1024, ao: false, bloom: false, textures: true, hdri: true, carModels: 'player', detail: true,  drawDistance: 450 },
  high:   { resolution: 1,    aa: 'smaa', shadows: 2048, ao: false, bloom: true,  textures: true, hdri: true, carModels: 'all',    detail: true,  drawDistance: 650 },
  ultra:  { resolution: 1.25, aa: 'smaa', shadows: 4096, ao: true,  bloom: true,  textures: true, hdri: true, carModels: 'all',    detail: true,  drawDistance: 900 },
};
const saved = JSON.parse(localStorage.getItem('gfx') || 'null');
export const GRAPHICS = { preset: 'high', fps: false, ...PRESETS.high, ...saved };
export const saveGraphics = g => localStorage.setItem('gfx', JSON.stringify(g));

// Keyboard bindings (KeyboardEvent.code). Change keys here.
export const KEYS = {
  throttle: ['KeyW', 'ArrowUp'],
  brake: ['KeyS', 'ArrowDown'],
  left: ['KeyA', 'ArrowLeft'],
  right: ['KeyD', 'ArrowRight'],
  gearP: ['Digit1'], gearR: ['Digit2'], gearN: ['Digit3'], gearD: ['Digit4'],
  handbrake: ['Space'],
  ignition: ['KeyI'],
  indLeft: ['KeyQ'], indRight: ['KeyE'], hazards: ['KeyH'],
  lights: ['KeyL'], highBeam: ['KeyK'],
  seatbelt: ['KeyB'],
  mirrors: ['KeyM'],          // glance at mirrors
  blindLeft: ['KeyZ'], blindRight: ['KeyX'], // shoulder checks
  camera: ['KeyC'],
  cockpit: ['Tab'],           // pre-drive checklist panel
  pause: ['Escape', 'KeyP'],
  horn: ['KeyJ'],
};

export const RULES = {
  examPassScore: 10,          // out of 20 (YallaDrive: minimum 10/20)
  theoryQuestions: 30, theoryMinutes: 15, theoryPass: 24,
  circuitSpeedLimitKmh: 20,
  checkWindowSec: 4,          // a mirror/blind-spot check counts if done this many seconds before moving off
};
