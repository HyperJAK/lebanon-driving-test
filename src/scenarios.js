// Every playable mode. To add one: copy an entry. Fields:
//  map: 'circuit' | 'town' | 'highway'   spawn: {x, z, h (deg), ready (engine on, D, belt)}   rules: rule sets from rules.js
//  steps(s): list of steps (see stages.js)   setup(s): optional extra objects   quiz: quiz-only mode
import * as St from './stages.js';
import { AIDriver, densify, siren } from './traffic.js';
import { H, ramp } from './maps/highway.js';
import { THEORY, SIGN_QUESTIONS } from './data/questions.js';

const go = (x, z, say, r = 9, hint) => ({ say, hint, target: { x, z }, check: s => Math.hypot(s.player.x - x, s.player.z - z) < r });
const popQuiz = (q) => ({ say: 'Instructor question!', enter: s => { s.mem.pq = false; s.quiz([q], { perQuestion: 12, title: 'Quick question', pop: true }).then(r => { if (!r[0].ok) s.score.add('quizWrong', q.q.slice(0, 20)); s.mem.pq = true; }); }, check: s => s.mem.pq });
const Q = (txt) => THEORY.find(q => q.q.startsWith(txt));
const signQ = type => SIGN_QUESTIONS.find(q => q.sign === type);

export const SCENARIOS = [
  // ---- Final exam -----------------------------------------------------------
  { id: 'final', group: 'Final exam', title: 'Official Practical Exam', icon: '🏁', map: 'circuit', rules: ['circuit'],
    desc: 'The full Lebanese circuit: Show Me/Tell Me, crossing, angled parking, U-turn, zigzag, parallel parking. Score /20, pass at 10.',
    spawn: { x: 0, z: 6, h: 180, state: { engine: true, gear: 'D', handbrake: false, belt: true } },
    steps: () => [...St.stage1(), ...St.stage2(), ...St.stage3(), ...St.stage4(), ...St.stage5(), ...St.stage6(), ...St.stage7()] },

  // ---- Exam stages one by one -----------------------------------------------
  { id: 's1', group: 'Exam stages', title: '1 · Start & vehicle prep', icon: '🔑', map: 'circuit', rules: ['circuit'],
    desc: 'Secure the car, answer Show Me/Tell Me, cockpit drill, correct start sequence.',
    spawn: { x: 0, z: 6, h: 180, state: { engine: true, gear: 'D', handbrake: false, belt: true } }, steps: () => [...St.stage1()] },
  { id: 's2', group: 'Exam stages', title: '2 · Pedestrian crossing stop', icon: '🚸', map: 'circuit', rules: ['circuit'],
    desc: 'Stop 20–60 cm before the stop line. Over the line = eliminated.', spawn: { x: 0, z: -2, h: 180, ready: true }, steps: () => St.stage2() },
  { id: 's3', group: 'Exam stages', title: '3 · Angled reverse parking', icon: '↙️', map: 'circuit', rules: ['circuit'],
    desc: 'Hazards on, reverse into the angled bay in 30 s, leave with signal and blind-spot check.', spawn: { x: 13, z: -55.5, h: 90, ready: true }, steps: () => St.stage3() },
  { id: 's4', group: 'Exam stages', title: '4 · U-turn (three-point)', icon: '↩️', map: 'circuit', rules: ['circuit'],
    desc: 'Turn around in the box in 30 s, alternating the steering direction.', spawn: { x: 40, z: -55.5, h: 90, ready: true }, steps: () => [St.stage3().at(-1), ...St.stage4()] },
  { id: 's5', group: 'Exam stages', title: '5 · Zigzag', icon: '〰️', map: 'circuit', rules: ['circuit'],
    desc: 'Weave through three cones in under 20 s without stopping.', spawn: { x: 48.5, z: -50, h: 0, ready: true }, steps: () => St.stage5() },
  { id: 's6', group: 'Exam stages', title: '6 · Parallel parking & exit', icon: '🅿️', map: 'circuit', rules: ['circuit'],
    desc: 'Signal, stop at the line, hazards, reverse into the space in 30 s, secure, then exit safely.', spawn: { x: 48.5, z: -18, h: 0, ready: true }, steps: () => [...St.stage6(), ...St.stage7()] },

  // ---- Road scenarios (town) ------------------------------------------------
  { id: 'lights', group: 'Road scenarios', title: 'Traffic lights & turning', icon: '🚦', map: 'town', rules: ['road'],
    desc: 'Obey the lights, signal your turns, give way at the zebra crossing, stay on the right.',
    spawn: { x: 2.5, z: -35, h: 180, ready: true },
    steps: () => [popQuiz(Q('The traffic light turns amber')), go(2.5, -88, 'Traffic lights ahead. Turn LEFT at the junction.', 6, 'Q = left indicator'),
      go(-30, -102.5, 'Turn left and follow the road west.'), go(-102.5, -40, 'Watch for pedestrians, then follow the bend left.', 9), go(-102.5, -10, 'Continue straight: you are on the priority road.')] },
  { id: 'hill', group: 'Road scenarios', title: 'STOP sign hill start', icon: '⛰️', map: 'town', rules: ['road'],
    desc: 'Climb the hill, stop completely at the STOP line, give way, pull away without rolling back, turn right.',
    spawn: { x: -30, z: -2.5, h: 270, ready: true },
    steps: () => [
      go(-80, -2.5, 'Drive up the hill to the STOP sign.', 8),
      { say: 'Stop completely at the STOP line. Hold the car with the handbrake.', hint: 'Space = handbrake', check: s => Math.abs(s.player.v) < 0.05 && s.player.x < -86 },
      { say: 'Give way to traffic, signal right, then pull away without rolling back.', hint: 'Release the handbrake while pressing W',
        enter: s => { s.mem.hx = s.player.x; s.mem.hz = s.player.z; },
        check: s => { const c = s.player, back = (c.x - s.mem.hx) * c.fwd.x + (c.z - s.mem.hz) * c.fwd.z; if (back < -0.5) s.score.add('rollback'); return c.x < -96; } },
      go(-97.5, -50, 'Turn right and continue north.', 8)] },
  { id: 'roundabout', group: 'Road scenarios', title: 'Roundabout priority', icon: '🔄', map: 'town', rules: ['road'],
    desc: 'Give way to cars already in the roundabout, go around anticlockwise, take the 3rd exit with a right signal.',
    spawn: { x: 70, z: -2.5, h: 270, ready: true },
    steps: () => [popQuiz(Q('A roundabout entry')), go(26, -2.5, 'Approach the roundabout and give way to traffic already on it.', 6),
      { say: 'Go around and take the 3rd exit (south). Signal right before you exit.', hint: 'E = right indicator before leaving',
        check: s => { const c = s.player; if (c.z > 21 && Math.abs(c.x) < 6) { if (!c.did('indR', 6) && c.ind !== 'R') s.score.add('noSignalTurn', 'ra'); return true; } return false; } },
      go(-2.5, 60, 'Continue south on the right-hand lane.', 8)] },
  { id: 'school', group: 'Road scenarios', title: 'School zone & zebra', icon: '🏫', map: 'town', rules: ['road'],
    desc: '30 km/h school zone, children crossing at the zebra, then a traffic light.',
    spawn: { x: -102.5, z: 20, h: 0, ready: true },
    setup: s => s.layout.schoolPed(),
    steps: () => [popQuiz({ ...signQ('school') }), go(-90, 102.5, 'Follow the bend: school zone ahead, 30 km/h.', 10),
      go(-30, 102.5, 'Children may cross. Give way at the zebra.', 8), go(30, 102.5, 'Continue through the traffic light.', 8)] },
  { id: 'ambulance', group: 'Road scenarios', title: 'Ambulance behind you', icon: '🚑', map: 'town', rules: ['road'], allowHorn: false,
    desc: 'An ambulance approaches with its siren on. Pull over to the right and let it pass.',
    spawn: { x: -80, z: -97.5, h: 90, ready: true },
    setup: s => {
      s.mem.amb = null;
      s.spawnAmbulance = () => {
        const path = densify([[Math.max(-95, s.player.x - 55), -99.2], [90, -99.2]], 4, false);
        const a = new AIDriver(s.world, s.layout, path, { speed: 17, ambulance: true, ignoreLights: true, closed: false, color: '#ffffff', spec: s.carById('van') });
        a.onDone = () => { a.car.dispose(); s.world.vehicles.splice(s.world.vehicles.indexOf(a.car), 1); };
        s.mem.amb = a; s.mem.siren = siren(); s.onEnd(() => s.mem.siren?.stop());
      };
    },
    steps: () => [go(-55, -97.5, 'Drive east on the right lane at normal speed.', 8),
      { say: 'Siren behind you! Move to the right edge and slow down or stop to let it pass.', hint: 'Steer right towards the kerb',
        enter: s => { s.spawnAmbulance(); s.mem.block = 0; },
        check: s => {
          const a = s.mem.amb.car, p = s.player, d = Math.hypot(a.x - p.x, a.z - p.z);
          s.mem.siren.setVolume(Math.max(0.1, 1 - d / 120));
          if (a.v < 2 && a.x < p.x && d < 15) s.mem.block += s.dt;
          if (s.mem.block > 6) s.score.add('blockEmergency');
          return a.x > p.x + 8;
        } },
      go(40, -97.5, 'Well done. Move back into the lane and continue (watch the lights).', 8)] },
  { id: 'night', group: 'Road scenarios', title: 'Night drive', icon: '🌙', map: 'town', night: true, rules: ['road', 'night'],
    desc: 'Headlights on, dip to low beam for oncoming cars, follow the priority road.',
    spawn: { x: -40, z: -97.5, h: 90, ready: true, lights: 0 },
    steps: () => [popQuiz(Q('When must you dip')), go(60, -97.5, 'Turn your headlights on and drive east.', 8, 'L = headlights, K = high beam'),
      go(97.5, -40, 'Follow the bend right, heading south.', 8), go(97.5, 40, 'Continue south past the junction (you have priority).', 8),
      go(40, 97.5, 'Follow the bend and finish heading west.', 8)] },

  // ---- Highway --------------------------------------------------------------
  { id: 'merge', group: 'Highway', title: 'Highway merge & 2-second rule', icon: '🛣️', map: 'highway', rules: ['road', 'following'],
    desc: 'Accelerate on the slip road, signal, check your blind spot and merge. Then keep 2 seconds from the car ahead.',
    spawn: { x: ramp[0][0], z: ramp[0][1], h: 9, ready: true },
    setup: s => {
      const lead = new AIDriver(s.world, s.layout, densify([[H.slow, -120], [H.slow, 900]], 20, false), { speed: 21, closed: false, color: '#b03030' });
      s.world.updaters.push(dt => { lead.cruise = 18 + Math.sin(s.time * 0.25) * 5; });
    },
    steps: () => [go(-10.25, -300, 'Follow the slip road and build up speed.', 7),
      { say: 'Signal left, check mirror + left blind spot, merge into the right lane at 70+ km/h.', hint: 'Q · M · Z',
        check: s => { const c = s.player; if (c.x <= -8.6) { if (c.z > H.rampEnd + 10) s.fail('Ran out of acceleration lane'); return false; }
          if (!(c.ind === 'L' || c.did('indL', 4)) || !c.did('blindL', 6) || !c.did('mirrors', 8)) s.score.add('noMergeCheck'); if (c.kmh < 65) s.score.add('slowMerge'); return true; } },
      go(H.slow, 300, 'Stay in the right lane. Keep at least a 2-second gap (shown in the HUD).', 10),
      go(H.slow, 650, 'Keep your distance as traffic slows down and speeds up.', 10)] },
  { id: 'burst', group: 'Highway', title: 'Tyre burst at speed', icon: '💥', map: 'highway', rules: ['road'],
    desc: 'A front tyre bursts at highway speed. Hold the wheel, no harsh braking, hazards, stop on the hard shoulder.',
    spawn: { x: H.slow, z: -400, h: 0, ready: true, v: 22 },
    steps: () => [go(H.slow, -150, 'Cruise in the right lane at 80–100 km/h.', 12),
      { say: 'BANG! Tyre burst. Hold it straight, ease off, hazards on, move onto the hard shoulder and stop.', hint: 'Don\'t slam the brakes · H hazards',
        enter: s => { s.player.pull = -0.06; s.player.extraDrag = 0.8; s.mem.tb = s.time; s.shake(1.2); },
        check: s => {
          const c = s.player;
          c.pull = -0.06 + Math.sin(s.time * 9) * 0.015;
          if (s.time - s.mem.tb < 3 && c.brake > 0.8 && c.kmh > 50) s.score.add('harshBrake');
          if (Math.abs(c.v) < 0.05 && c.kmh < 1) { if (c.x > -8.6) s.score.add('noHazardEmergency', 'lane', 'stopped in a live lane'); if (!c.hazards) s.score.add('noHazardEmergency'); return true; }
          return false;
        }, exit: s => (s.player.pull = 0) },
      { say: 'Secure the car: handbrake and P. Then call for help.', check: s => s.player.handbrake && s.player.gear === 'P' }] },

  // ---- Quizzes --------------------------------------------------------------
  { id: 'theory', group: 'Timed tests', title: 'Theory exam (30 Q / 15 min)', icon: '📝', quiz: 'theory', desc: 'Rules and road signs. Pass with 24/30, like the real theory test.' },
  { id: 'showme', group: 'Timed tests', title: 'Show Me / Tell Me drill', icon: '🔧', quiz: 'showme', desc: 'Ten vehicle-check questions, 20 seconds each.' },
  { id: 'signs', group: 'Timed tests', title: 'Sign sprint (60 s)', icon: '⚡', quiz: 'signs', desc: 'Name as many signs as you can in 60 seconds. Wrong answers cost 3 seconds.' },
];

export const scenarioById = id => SCENARIOS.find(s => s.id === id);
