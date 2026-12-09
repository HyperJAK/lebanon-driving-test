import { KEYS } from './config.js';

// Tracks held keys and one-shot presses by action name (see KEYS in config.js).
const held = new Set();
const pressed = new Set();
const codeToAction = {};
for (const [action, codes] of Object.entries(KEYS)) codes.forEach(c => (codeToAction[c] = action));

addEventListener('keydown', e => {
  const a = codeToAction[e.code];
  if (!a) return;
  if (a === 'cockpit' || a === 'handbrake' || e.code.startsWith('Arrow')) e.preventDefault();
  if (!held.has(a)) pressed.add(a);
  held.add(a);
});
addEventListener('keyup', e => { const a = codeToAction[e.code]; if (a) held.delete(a); });
addEventListener('blur', () => held.clear());

export const input = {
  down: a => held.has(a),
  hit: a => pressed.has(a),          // true for the frame the key went down
  endFrame: () => pressed.clear(),
  label: a => (KEYS[a] || [])[0]?.replace(/^Key|^Digit/, '') || '?',
};
