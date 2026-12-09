// In-game dashboard (plain DOM). Only writes to the DOM when a value changes.
const el = document.getElementById('hud');
el.innerHTML = `
  <div class="instr"><div class="stage"></div><div class="say"></div><div class="hint"></div></div>
  <div class="score"><div class="val">20<small>/20</small></div><div class="marks"></div></div>
  <div class="timerbox hidden"></div>
  <div class="nav hidden"><div class="arrow">➤</div><div class="dist"></div></div>
  <div class="gap hidden"></div>
  <div class="dash">
    <div class="limit hidden"></div>
    <div class="speed"><b>0</b><small>km/h</small></div>
    <div class="gears">${'PRND'.split('').map(g => `<span data-g="${g}">${g}</span>`).join('')}</div>
    <div class="icons">
      <span data-i="indL">◀</span><span data-i="haz">⚠</span><span data-i="indR">▶</span>
      <span data-i="eng" title="Engine">⚙</span><span data-i="hb" title="Handbrake">(P)</span><span data-i="belt" title="Seatbelt">🔗</span><span data-i="lights" title="Lights">💡</span>
    </div>
  </div>
  <div class="toasts"></div>
  <div class="keys">W/S gas·brake · A/D steer · 1 P 2 R 3 N 4 D · Space handbrake · I engine · Q/E signals · H hazards · B belt · L lights · M mirrors · Z/X shoulder check · C camera · Tab cockpit · Esc pause</div>`;
const $ = s => el.querySelector(s);
const cache = {};
const set = (key, node, prop, val) => { if (cache[key] !== val) { cache[key] = val; node[prop] = val; } };
const tog = (key, node, cls, on) => { if (cache[key] !== on) { cache[key] = on; node.classList.toggle(cls, on); } };

export const hud = {
  show(on) { el.classList.toggle('hidden', !on); },
  instruct(say, hint, stage) {
    $('.say').textContent = say || ''; $('.hint').textContent = hint || '';
    $('.stage').textContent = stage ? 'Stage ' + stage.slice(1) : '';
    const b = $('.instr'); b.classList.remove('pop'); void b.offsetWidth; b.classList.add('pop');
  },
  timer(sec) {
    const t = $('.timerbox');
    tog('tm', t, 'hidden', sec === null);
    if (sec !== null) { set('tmv', t, 'textContent', Math.max(0, sec).toFixed(1) + ' s'); tog('tmr', t, 'late', sec < 0); }
  },
  toast(msg, cls = '') {
    const d = document.createElement('div'); d.className = 'toast ' + cls; d.textContent = msg;
    $('.toasts').prepend(d); setTimeout(() => d.remove(), 3500);
  },
  flash(e) {
    if (e.type === 'mark') this.toast(`−${e.pts}  ${e.text}`, 'bad');
    else this.toast('✖ ' + e.text, 'fail');
  },
  update(s) {
    const c = s.player, on = c.blink < 0.35;
    set('spd', $('.speed b'), 'textContent', Math.round(c.kmh));
    for (const g of 'PRND') tog('g' + g, $(`[data-g="${g}"]`), 'on', c.gear === g);
    tog('iL', $('[data-i="indL"]'), 'on', (c.ind === 'L' || c.hazards) && on);
    tog('iR', $('[data-i="indR"]'), 'on', (c.ind === 'R' || c.hazards) && on);
    tog('iH', $('[data-i="haz"]'), 'on', c.hazards);
    tog('iE', $('[data-i="eng"]'), 'on', c.engine);
    tog('iB', $('[data-i="hb"]'), 'warn', c.handbrake);
    tog('iS', $('[data-i="belt"]'), 'on', c.belt);
    tog('iS2', $('[data-i="belt"]'), 'warn', !c.belt);
    tog('iLi', $('[data-i="lights"]'), 'on', c.lights > 0);
    tog('iHi', $('[data-i="lights"]'), 'hi', c.lights === 2);
    const sc = s.score;
    set('sc', $('.score .val'), 'innerHTML', `${sc.value}<small>/20</small>`);
    tog('scb', $('.score'), 'low', sc.value < 10);
    set('mk', $('.marks'), 'innerHTML', sc.marks.slice(-4).map(m => `<div>−${m.pts} ${m.text}</div>`).join(''));
    const lim = s.layout.speedLimitAt?.(c.x, c.z);
    tog('lh', $('.limit'), 'hidden', !lim); if (lim) set('lv', $('.limit'), 'textContent', lim);
    tog('lo', $('.limit'), 'over', lim && c.kmh > lim + 3);
    // navigation arrow toward the current target
    const t = s.step?.target, nav = $('.nav');
    tog('nv', nav, 'hidden', !t);
    if (t) {
      let a = Math.atan2(t.x - c.x, t.z - c.z) - c.h; a = Math.atan2(Math.sin(a), Math.cos(a));
      $('.arrow').style.transform = `rotate(${(-a * 180 / Math.PI - 90).toFixed(0)}deg)`;
      set('nd', $('.dist'), 'textContent', Math.round(Math.hypot(t.x - c.x, t.z - c.z)) + ' m');
    }
    const g = s.hudExtra.gap;
    tog('gp', $('.gap'), 'hidden', g == null);
    if (g != null) { set('gv', $('.gap'), 'textContent', `Gap ${g.toFixed(1)} s`); tog('gb', $('.gap'), 'bad', g < 2); }
  },
};
