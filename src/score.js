// Point-deduction scorecard. Exam values come from the YallaDrive deduction sheet.
// Score = 20 - marks. Pass when score >= RULES.examPassScore and no eliminating fault.
import { RULES } from './config.js';

export const MARKS = {
  // global (any exam stage)
  touchLine: [6, 'Touching a boundary line'],
  touchCone: [6, 'Shaking / touching a cone'],
  wheelspin: [7, 'Speed during take-off (wheelspin, revving against the brake)'],
  speedTamper: [3, 'Tampering with speed (too fast for the circuit)'],
  wrongGear: [7, 'Driving in an inappropriate gear / shifting while moving'],
  // stage 1
  unsafeStop: [5, 'Vehicle not left safe (handbrake → P → engine off, in that order)'],
  noInspect: [1, 'Did not inspect the vehicle (body and tires)'],
  prepOrder: [4, 'Seat → mirrors → steering wheel → seatbelt → dashboard sequence not respected'],
  startOrder: [4, 'Start sequence not respected (brake, engine, D, release handbrake)'],
  showMe: [6, 'Wrong Show Me / Tell Me answer'],
  // stage 2
  bumperOverStop: [7, 'Front bumper crossed the stop line'],
  stopTooEarly: [3, 'Stopped more than 1 m before the stop line'],
  // stage 3
  angledNoHazard: [4, 'No hazard lights when entering angled parking'],
  angledTime: [3, 'Angled parking took more than 30 seconds'],
  angledNoSignal: [5, 'No turn signal when leaving angled parking'],
  angledNoBlind: [4, 'Blind spots not checked when leaving angled parking'],
  // stage 4
  uturnNoHazard: [4, 'No hazard lights during the U-turn'],
  uturnTime: [5, 'U-turn took more than 30 seconds'],
  uturnSameArc: [3, 'Moved forward and backward on the same steering direction in the U-turn'],
  // stage 5
  zigzag: [3, 'Stopped inside the zigzag or took more than 20 seconds'],
  // stage 6/7
  parallelSignalOrder: [4, 'Signal then hazards not used in the right order before parallel parking'],
  parallelTime: [3, 'Parallel parking took more than 30 seconds'],
  parallelNotSecured: [2, 'Engine not stopped / not in P after parking'],
  parallelNoSignal: [5, 'No turn signal when leaving the parallel spot'],
  parallelNoBlind: [4, 'Blind spots not checked when leaving the parallel spot'],
  // road scenarios (practice values)
  speeding: [3, 'Speeding above the posted limit'],
  speedingBad: [6, 'Speeding more than 20 km/h over the limit'],
  stopSign: [7, 'Did not come to a full stop at the STOP sign'],
  noYieldPed: [7, 'Did not give way to a pedestrian on the crossing'],
  noBelt: [5, 'Driving without a seatbelt'],
  noSignalTurn: [4, 'Turned without using the indicator'],
  wrongSide: [6, 'Driving on the wrong side of the road'],
  noLights: [4, 'Driving at night without headlights'],
  dazzle: [3, 'High beam dazzling oncoming traffic'],
  tailgating: [3, 'Following too closely (less than 2 seconds)'],
  rollback: [4, 'Rolled back on the hill start'],
  noYield: [6, 'Failed to give way (priority)'],
  harshBrake: [5, 'Harsh braking in an emergency (risk of losing control)'],
  noHazardEmergency: [3, 'Hazard lights not used when stopped in an emergency'],
  blockEmergency: [6, 'Did not make way for the emergency vehicle'],
  noMergeCheck: [4, 'Merged without indicator / mirror and blind-spot check'],
  slowMerge: [3, 'Merged too slowly onto the highway'],
  quizWrong: [2, 'Wrong answer to the instructor\'s question'],
  horn: [1, 'Unnecessary use of the horn'],
};

export class Score {
  constructor(onChange) { this.marks = []; this.failed = null; this.seen = new Set(); this.onChange = onChange; }
  add(key, tag = '', extra = '') {
    const id = key + '|' + tag;
    if (this.failed || this.seen.has(id)) return false;
    this.seen.add(id);
    const [pts, text] = MARKS[key];
    this.marks.push({ key, pts, text: text + (extra ? ` (${extra})` : '') });
    this.onChange?.({ type: 'mark', pts, text });
    return true;
  }
  fail(reason) { if (this.failed) return; this.failed = reason; this.onChange?.({ type: 'fail', text: reason }); }
  get lost() { return this.marks.reduce((s, m) => s + m.pts, 0); }
  get value() { return Math.max(0, 20 - this.lost); }
  get passed() { return !this.failed && this.value >= RULES.examPassScore; }
}
