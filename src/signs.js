import * as THREE from 'three';

// Road signs drawn on a canvas (no image files needed). Used in the 3D world and in quizzes.
// Add a sign: add an entry to SIGNS and a case in draw().
export const SIGNS = {
  stop: { name: 'Stop', meaning: 'Come to a complete stop at the line and give way before continuing' },
  yield: { name: 'Give way', meaning: 'Give way to traffic on the road you are entering' },
  noEntry: { name: 'No entry', meaning: 'Vehicles must not enter this road' },
  speed30: { name: 'Speed limit 30', meaning: 'Maximum speed 30 km/h' },
  speed50: { name: 'Speed limit 50', meaning: 'Maximum speed 50 km/h' },
  speed80: { name: 'Speed limit 80', meaning: 'Maximum speed 80 km/h' },
  speed100: { name: 'Speed limit 100', meaning: 'Maximum speed 100 km/h' },
  roundabout: { name: 'Roundabout', meaning: 'Mandatory roundabout: drive around it in the direction of the arrows' },
  pedestrian: { name: 'Pedestrian crossing', meaning: 'Pedestrian crossing: slow down and give way to pedestrians' },
  school: { name: 'School zone / children', meaning: 'Children likely to cross: slow down and be ready to stop' },
  noParking: { name: 'No parking', meaning: 'Parking is forbidden (stopping briefly is allowed)' },
  noStopping: { name: 'No stopping', meaning: 'Stopping and parking are both forbidden' },
  noOvertaking: { name: 'No overtaking', meaning: 'Overtaking other vehicles is forbidden' },
  noUturn: { name: 'No U-turn', meaning: 'U-turns are forbidden' },
  keepRight: { name: 'Keep right', meaning: 'Pass on the right side of the obstacle or island' },
  priority: { name: 'Priority road', meaning: 'You have priority at the coming junctions' },
  signals: { name: 'Traffic signals ahead', meaning: 'Traffic lights ahead: be ready to stop' },
  slippery: { name: 'Slippery road', meaning: 'Road may be slippery: reduce speed, avoid harsh braking' },
  steepHill: { name: 'Steep descent', meaning: 'Steep hill: use a low gear and control your speed' },
  hairpin: { name: 'Dangerous bends', meaning: 'Series of dangerous bends ahead' },
  noHorn: { name: 'No horn', meaning: 'Use of the horn is forbidden (e.g. near hospitals)' },
  oneWay: { name: 'One way', meaning: 'One-way road in the direction of the arrow' },
};

const cache = {};
export function signCanvas(type) {
  const c = document.createElement('canvas'); c.width = c.height = 128;
  draw(c.getContext('2d'), type); return c;
}
export function signTexture(type) {
  if (!cache[type]) { cache[type] = new THREE.CanvasTexture(signCanvas(type)); cache[type].colorSpace = THREE.SRGBColorSpace; }
  return cache[type];
}
export const signDataURL = type => signCanvas(type).toDataURL();

function draw(g, type) {
  const R = '#d22', B = '#1d5bbf', W = '#fff', K = '#111';
  const circle = (fill, ring, rw = 12) => { g.beginPath(); g.arc(64, 64, 60, 0, 7); g.fillStyle = ring; g.fill(); g.beginPath(); g.arc(64, 64, 60 - rw, 0, 7); g.fillStyle = fill; g.fill(); };
  const tri = (inv = false) => { g.beginPath(); const p = inv ? [[4, 10], [124, 10], [64, 118]] : [[64, 6], [124, 116], [4, 116]];
    p.forEach(([x, y], i) => (i ? g.lineTo(x, y) : g.moveTo(x, y))); g.closePath(); g.fillStyle = R; g.fill();
    g.beginPath(); const q = inv ? [[24, 22], [104, 22], [64, 94]] : [[64, 30], [104, 104], [24, 104]]; q.forEach(([x, y], i) => (i ? g.lineTo(x, y) : g.moveTo(x, y))); g.closePath(); g.fillStyle = W; g.fill(); };
  const txt = (s, size, col = K, y = 66) => { g.fillStyle = col; g.font = `bold ${size}px Arial`; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(s, 64, y); };
  const slash = () => { g.strokeStyle = R; g.lineWidth = 12; g.beginPath(); g.moveTo(22, 22); g.lineTo(106, 106); g.stroke(); };
  const arrow = (rot, col = W) => { g.save(); g.translate(64, 64); g.rotate(rot); g.fillStyle = col; g.beginPath(); g.moveTo(0, -36); g.lineTo(22, -8); g.lineTo(8, -8); g.lineTo(8, 34); g.lineTo(-8, 34); g.lineTo(-8, -8); g.lineTo(-22, -8); g.closePath(); g.fill(); g.restore(); };
  const person = (x, y, s = 1, col = K) => { g.fillStyle = col; g.beginPath(); g.arc(x, y - 22 * s, 7 * s, 0, 7); g.fill(); g.fillRect(x - 5 * s, y - 14 * s, 10 * s, 22 * s); g.fillRect(x - 9 * s, y + 6 * s, 6 * s, 18 * s); g.fillRect(x + 3 * s, y + 6 * s, 6 * s, 18 * s); };
  switch (type) {
    case 'stop': g.beginPath(); for (let i = 0; i < 8; i++) { const a = Math.PI / 8 + i * Math.PI / 4; g.lineTo(64 + 62 * Math.cos(a), 64 + 62 * Math.sin(a)); } g.closePath(); g.fillStyle = R; g.fill(); g.strokeStyle = W; g.lineWidth = 4; g.stroke(); txt('STOP', 34, W, 52); txt('قف', 30, W, 88); break;
    case 'yield': tri(true); break;
    case 'noEntry': circle(R, R); g.fillStyle = W; g.fillRect(22, 54, 84, 20); break;
    case 'speed30': case 'speed50': case 'speed80': case 'speed100': circle(W, R, 14); txt(type.slice(5), type === 'speed100' ? 44 : 54); break;
    case 'roundabout': circle(B, B); for (let i = 0; i < 3; i++) { g.save(); g.translate(64, 64); g.rotate(i * 2.094); g.fillStyle = W; g.beginPath(); g.arc(0, 0, 34, -0.3, 1.2); g.arc(0, 0, 22, 1.2, -0.3, true); g.fill(); g.beginPath(); g.moveTo(40, -18); g.lineTo(16, -18); g.lineTo(28, -40); g.fill(); g.restore(); } break;
    case 'pedestrian': g.fillStyle = B; g.fillRect(4, 4, 120, 120); g.beginPath(); g.moveTo(64, 14); g.lineTo(116, 108); g.lineTo(12, 108); g.closePath(); g.fillStyle = W; g.fill(); person(64, 80, 1.1); g.fillStyle = K; g.fillRect(30, 104, 68, 4); break;
    case 'school': tri(); person(52, 78, 0.8); person(78, 82, 0.65); break;
    case 'noParking': circle(B, R); slash(); break;
    case 'noStopping': circle(B, R); slash(); g.beginPath(); g.moveTo(106, 22); g.lineTo(22, 106); g.stroke(); break;
    case 'noOvertaking': circle(W, R); g.fillStyle = R; g.fillRect(70, 48, 26, 36); g.fillStyle = K; g.fillRect(32, 48, 26, 36); break;
    case 'noUturn': circle(W, R); g.strokeStyle = K; g.lineWidth = 10; g.beginPath(); g.moveTo(48, 100); g.lineTo(48, 56); g.arc(64, 56, 16, Math.PI, 0); g.lineTo(80, 80); g.stroke(); slash(); break;
    case 'keepRight': circle(B, B); arrow(Math.PI * 0.75); break;
    case 'priority': g.save(); g.translate(64, 64); g.rotate(Math.PI / 4); g.fillStyle = W; g.fillRect(-44, -44, 88, 88); g.fillStyle = '#f2c230'; g.fillRect(-32, -32, 64, 64); g.restore(); break;
    case 'signals': tri(); g.fillStyle = K; g.fillRect(54, 46, 20, 50); ['#d22', '#f2c230', '#2a2'].forEach((c, i) => { g.fillStyle = c; g.beginPath(); g.arc(64, 55 + i * 16, 6, 0, 7); g.fill(); }); break;
    case 'slippery': tri(); g.fillStyle = K; g.fillRect(48, 60, 32, 16); g.strokeStyle = K; g.lineWidth = 4; g.beginPath(); g.moveTo(44, 98); g.bezierCurveTo(56, 84, 64, 104, 84, 86); g.stroke(); break;
    case 'steepHill': tri(); g.fillStyle = K; g.beginPath(); g.moveTo(30, 100); g.lineTo(98, 100); g.lineTo(98, 60); g.closePath(); g.fill(); txt('10%', 18, W, 90); break;
    case 'hairpin': tri(); g.strokeStyle = K; g.lineWidth = 7; g.beginPath(); g.moveTo(56, 102); g.bezierCurveTo(40, 80, 88, 76, 70, 56); g.lineTo(66, 46); g.stroke(); break;
    case 'noHorn': circle(W, R); g.fillStyle = K; g.beginPath(); g.moveTo(36, 54); g.lineTo(60, 54); g.lineTo(90, 36); g.lineTo(90, 92); g.lineTo(60, 74); g.lineTo(36, 74); g.fill(); slash(); break;
    case 'oneWay': g.fillStyle = B; g.fillRect(4, 24, 120, 80); arrow(Math.PI / 2); break;
    default: circle(W, R); txt('?', 50);
  }
}
