// Exam stages as step lists. A step = { stage, say, hint, enter(s), check(s) -> true when done }.
// Stage logic follows the YallaDrive "Practical Exam Circuit and Procedure" page.
import { C } from './maps/circuit.js';
import { lineRel } from './rules.js';
import { SHOW_ME } from './data/questions.js';

const stopped = s => Math.abs(s.player.v) < 0.05;
const after = (car, a, t0) => car.log.find(e => e.a === a && e.t >= t0)?.t ?? null;
const inPoly = (p, poly) => { let c = false; for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) { const [xi, zi] = poly[i], [xj, zj] = poly[j]; if ((zi > p.z) !== (zj > p.z) && p.x < (xj - xi) * (p.z - zi) / (zj - zi) + xi) c = !c; } return c; };
const carIn = (car, poly) => car.corners().every(p => inPoly(p, poly));
const front = (s, line) => lineRel(s.player.frontBumper(), line).along;
const blindChecked = (car, side, within = 4) => car.did(side === 'L' ? 'blindL' : 'blindR', within) && car.did('mirrors', within + 2);
const wait = (stage, say, sec = 1.5) => ({ stage, say, hint: 'Keep the car still: hold S or use the handbrake',
  enter: s => (s.mem.w = 0),
  check: s => { if (Math.abs(s.player.v) > 0.4) { s.fail("Moved before the examiner's signal (non-compliance)"); return false; } return stopped(s) && (s.mem.w += s.dt) > sec; } });

// Watch for "moving off" and verify signal + checks at that moment.
function onMoveOff(stage, side, signalKey, blindKey) {
  return { stage, say: `Signal ${side === 'L' ? 'left' : 'right'}, check mirrors and blind spot, then move off`,
    hint: `${side === 'L' ? 'Q' : 'E'} indicator, M mirrors, ${side === 'L' ? 'Z' : 'X'} shoulder check`,
    check: s => {
      if (Math.abs(s.player.v) < 0.3) return false;
      const car = s.player;
      if (signalKey && car.ind !== side) s.score.add(signalKey, stage);
      if (blindKey && !blindChecked(car, side)) s.score.add(blindKey, stage);
      return true;
    } };
}

export const stage1 = () => [
  { stage: 'S1', say: 'Welcome to the exam. Bring the car to a stop and secure it: handbrake, then P, then engine off.', hint: 'Space handbrake · 1 = P · I engine',
    enter: s => (s.mem.t0 = s.player.t),
    check: s => {
      const c = s.player; if (!(c.handbrake && c.gear === 'P' && !c.engine)) return false;
      const a = after(c, 'handbrakeOn', s.mem.t0) ?? -1, b = after(c, 'gearP', s.mem.t0) ?? -1, e = after(c, 'engineOff', s.mem.t0);
      if (!(a <= b && b <= e)) s.score.add('unsafeStop');
      return true;
    } },
  { stage: 'S1', say: 'Examiner: a few Show Me / Tell Me questions (one mistake allowed).',
    enter: s => { s.mem.qd = false; s.quiz(pick(SHOW_ME, 3), { perQuestion: 25, title: 'Show Me / Tell Me' }).then(r => { const wrong = r.filter(x => !x.ok).length; for (let i = 1; i < wrong; i++) s.score.add('showMe', 'q' + i); s.mem.qd = true; }); },
    check: s => s.mem.qd },
  { stage: 'S1', say: 'Get ready to drive: inspect the car, then seat → mirrors → steering wheel → seatbelt → dashboard.', hint: 'Press Tab for the cockpit checklist',
    enter: s => { s.mem.t1 = s.player.t; s.ui.cockpit(true); },
    check: s => {
      const c = s.player, need = ['seat', 'mirrorsAdj', 'wheelAdj', 'belt', 'dash'];
      if (!need.every(a => after(c, a, s.mem.t1) !== null)) return false;
      const ts = need.map(a => after(c, a, s.mem.t1));
      if (ts.some((t, i) => i && t < ts[i - 1])) s.score.add('prepOrder');
      const ins = after(c, 'inspect', s.mem.t1); if (ins === null || ins > ts[0]) s.score.add('noInspect');
      s.ui.cockpit(false); return true;
    } },
  { stage: 'S1', say: 'Start: hold the brake and start the engine, shift to D, release the handbrake.', hint: 'Hold S + press I · 4 = D · Space',
    enter: s => (s.mem.t2 = s.player.t),
    check: s => {
      const c = s.player; if (!(c.engine && c.gear === 'D' && !c.handbrake)) return false;
      const on = c.log.find(e => e.a.startsWith('engineOn') && e.t >= s.mem.t2), d = after(c, 'gearD', s.mem.t2), hb = after(c, 'handbrakeOff', s.mem.t2);
      if (!on || on.a !== 'engineOnBrake' || !(on.t <= d && d <= hb)) s.score.add('startOrder');
      return true;
    } },
  onMoveOff('S1', 'R', null, null),
];

export const stage2 = () => [
  { stage: 'S2', say: 'Drive to the pedestrian crossing and stop 20–60 cm before the stop line.', hint: 'Creep forward: the car moves by itself in D',
    check: s => {
      const d = front(s, C.stop1);
      if (d > 0.05 && !s.mem.over) { s.mem.over = 1; s.score.add('bumperOverStop'); }
            if (stopped(s) && d > -6 && (s.player.brake > 0.2 || s.player.handbrake)) { if (d < -1) s.score.add('stopTooEarly'); s.feedback(`Stopped ${Math.max(0, -d * 100).toFixed(0)} cm before the line`); return true; }
      return false;
    } },
  wait('S2', 'Wait for the instructor…'),
  { stage: 'S2', pass: 'stop1', say: 'Proceed. Follow the lane around to the angled parking.', check: s => s.player.x > 14 },
];

const bayPoly = () => { const A = C.angled, far = ([x, z]) => [x + A.dir[0] * A.depth, z + A.dir[1] * A.depth]; return [A.open[0], far(A.open[0]), far(A.open[1]), A.open[1]]; };
export const stage3 = () => [
  { stage: 'S3', say: 'Angled parking: pass the bay, switch on the hazards and reverse into it (30 s).', hint: 'H hazards · 2 = R · reverse with full right lock',
    enter: s => (s.mem.tR = null),
    check: s => {
      const c = s.player;
      if (c.gear === 'R' && s.mem.tR === null) { s.mem.tR = s.time; if (!c.hazards) s.score.add('angledNoHazard'); }
      if (s.mem.tR !== null) s.timer(30 - (s.time - s.mem.tR));
      if (s.mem.tR !== null && s.time - s.mem.tR > 30) s.score.add('angledTime');
      if (carIn(c, bayPoly()) && stopped(s)) { s.timer(null); return true; }
      return false;
    } },
  { stage: 'S3', say: 'Secure the car: handbrake, P, hazards off.', hint: 'Space · 1 · H',
    check: s => s.player.handbrake && s.player.gear === 'P' && !s.player.hazards },
  wait('S3', 'Wait for the instructor…', 1.5),
  { stage: 'S3', say: 'Leave the spot: D, release handbrake, left signal, check mirrors and blind spots.', check: s => s.player.gear === 'D' && !s.player.handbrake },
  onMoveOff('S3', 'L', 'angledNoSignal', 'angledNoBlind'),
  { stage: 'S3', say: 'Continue and stop before the second pedestrian crossing.',
    check: s => { const d = front(s, C.stop2); if (d > 1.2) { s.fail('Crossed the pedestrian stop line'); return false; } if (d > 0.05) s.score.add('bumperOverStop', 'p2'); return stopped(s) && d > -6 && d < 0.5; } },
  wait('S3', 'Wait for the instructor…'),
  { stage: 'S3', pass: 'stop2', say: 'Right signal, check blind spots, and continue to the U-turn area.', check: s => s.player.x > C.uturn.x0 - 4 },
];

export const stage4 = () => [
  { stage: 'S4', say: 'U-turn: hazards on as you enter, three-point turn, 30 seconds.', hint: 'Forward full left → reverse full right → forward',
    enter: s => { s.mem.tU = s.time; s.mem.moves = []; },
    check: s => {
      const c = s.player, m = s.mem;
      if (s.time - m.tU > 2.5 && !c.hazards) s.score.add('uturnNoHazard');
      s.timer(30 - (s.time - m.tU));
      if (s.time - m.tU > 30) s.score.add('uturnTime');
      // track steering direction for each forward/backward move
      const dir = Math.sign(c.v);
      if (Math.abs(c.v) > 0.3 && Math.abs(c.steer) > 0.15) {
        const last = m.moves.at(-1), st = Math.sign(c.steer);
        if (!last || last.dir !== dir) { if (last && last.st === st) s.score.add('uturnSameArc'); m.moves.push({ dir, st }); }
      }
      if (Math.sin(c.h) < -0.85 && stopped(s)) { s.timer(null); return true; } // turned around, facing west
      return false;
    } },
  { stage: 'S4', say: 'Stop before the cones at the exit, hazards off, left signal.',
    check: s => stopped(s) && !s.player.hazards && s.player.ind === 'L' },
  wait('S4', 'Wait for the instructor…'),
  { stage: 'S4', say: 'Check your blind spots and go to the zigzag.', check: s => s.player.z > C.uturnExit.z + 1 },
];

export const stage5 = () => [
  { stage: 'S5', say: 'Zigzag: weave through the three cones without stopping (20 s).', hint: 'Left of the 1st, right of the 2nd, left of the 3rd',
    enter: s => { s.mem.tZ = null; s.mem.side = []; },
    check: s => {
      const c = s.player, Z = C.zigzag, fz = c.frontBumper().z, m = s.mem;
      if (fz > Z.startZ && m.tZ === null) m.tZ = s.time;
      if (m.tZ === null) return false;
      s.timer(20 - (s.time - m.tZ));
      if (stopped(s) && fz < Z.endZ) s.score.add('zigzag');
      if (s.time - m.tZ > 20) s.score.add('zigzag');
      Z.cones.forEach(([x, z], i) => { if (m.side[i] === undefined && c.z > z) m.side[i] = Math.sign(c.x - x); });
      if (fz > Z.endZ) { s.timer(null); if (!(m.side[0] > 0 && m.side[1] < 0 && m.side[2] > 0) && !(m.side[0] < 0 && m.side[1] > 0 && m.side[2] < 0)) s.score.add('zigzag', 'weave'); return true; }
      return false;
    } },
];

const parPoly = () => { const P = C.parallel; return [[P.x0, P.z0], [P.x1, P.z0], [P.x1, P.z1], [P.x0, P.z1]]; };
export const stage6 = () => [
  { stage: 'S6', say: 'Parallel parking: right signal, stop 20–60 cm before the finish line.', hint: 'E right signal',
    check: s => { const d = front(s, C.finishLine); if (d > 1.2) { s.fail('Crossed the finish stop line'); return false; } if (d > 0.05) s.score.add('bumperOverStop', 'fin'); return stopped(s) && d > -3 && d < 0.5; } },
  { stage: 'S6', say: 'Signal off, hazards on, then reverse into the space (30 s).', hint: 'Reverse full right → when the last cone shows in the left mirror, full left',
    enter: s => (s.mem.tP = null),
    check: s => {
      const c = s.player, m = s.mem;
      if (c.gear === 'R' && m.tP === null) {
        m.tP = s.time;
        const ind = c.log.findLast(e => e.a === 'indR')?.t ?? -1, haz = c.log.findLast(e => e.a === 'hazOn')?.t ?? -1;
        if (!(ind >= 0 && haz > ind && c.hazards)) s.score.add('parallelSignalOrder');
      }
      if (m.tP !== null) { s.timer(30 - (s.time - m.tP)); if (s.time - m.tP > 30) s.score.add('parallelTime'); }
      if (carIn(c, parPoly()) && stopped(s)) { s.timer(null); return true; }
      return false;
    } },
  { stage: 'S6', say: 'Hazards off, handbrake, P, engine off.', hint: 'H · Space · 1 · I',
    enter: s => (s.mem.w6 = 0),
    check: s => { const c = s.player; if (!c.hazards && c.handbrake && c.gear === 'P' && !c.engine) return true; if ((s.mem.w6 += s.dt) > 25) { s.score.add('parallelNotSecured'); return true; } return false; } },
  wait('S6', 'Wait for the instructor…', 1.5),
];

export const stage7 = () => [
  { stage: 'S7', pass: 'finish', say: 'Exit: start the engine, R, release handbrake, hazards on, reverse a little with full right lock.', hint: 'I · 2 · Space · H',
    check: s => s.player.engine && s.player.v < -0.2 },
  { stage: 'S7', say: 'Hazards off, left signal, D, check mirrors and blind spots, leave the circuit.', check: s => s.player.gear === 'D' },
  onMoveOff('S7', 'L', 'parallelNoSignal', 'parallelNoBlind'),
  { stage: 'S7', say: 'Drive out past the FINISH marking.', check: s => s.player.z > C.exitZ },
];

export function pick(arr, n) { return [...arr].sort(() => Math.random() - 0.5).slice(0, n); }
