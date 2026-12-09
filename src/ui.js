// Menus, quiz modal, cockpit checklist, pause and results screens (plain DOM).
import { CARS } from './cars.js';
import { SCENARIOS } from './scenarios.js';
import { GRAPHICS, RULES, PRESETS, saveGraphics } from './config.js';
import { SHOW_ME, SIGN_QUESTIONS, options, theoryExam } from './data/questions.js';
import { signDataURL } from './signs.js';

const root = document.getElementById('ui');
const h = (html) => { const d = document.createElement('div'); d.innerHTML = html.trim(); return d.firstChild; };
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const bankFor = it => (it.pool === 'signs' ? SIGN_QUESTIONS : SHOW_ME);

export function createUI(app) {
  let cockpitEl = null;
  const best = JSON.parse(localStorage.getItem('best') || '{}');
  const saveBest = (id, v) => { if (!(best[id] >= v)) { best[id] = v; localStorage.setItem('best', JSON.stringify(best)); } };

  const ui = {
    clear() { root.innerHTML = ''; cockpitEl = null; },

    menu() {
      ui.clear();
      const groups = [...new Set(SCENARIOS.map(s => s.group))];
      const el = h(`<div class="menu">
        <header><h1>Lebanon <span>Driving Test</span> Simulator</h1><p>Practise the Lebanese driving licence test: exam circuit, road rules and timed theory.</p></header>
        <section class="cars"><h2>Choose your car</h2><div class="carlist">${CARS.map(c => `<button class="car ${c.id === app.carId ? 'sel' : ''}" data-car="${c.id}"><b>${esc(c.name)}</b><small>${esc(c.type)} · ${c.L.toFixed(1)} m</small></button>`).join('')}</div></section>
        ${groups.map(g => `<section><h2>${g}</h2><div class="grid">${SCENARIOS.filter(s => s.group === g).map(s => `
          <button class="scn" data-scn="${s.id}"><i>${s.icon}</i><b>${esc(s.title)}</b><small>${esc(s.desc)}</small>${best[s.id] != null ? `<em>Best: ${best[s.id]}${s.quiz === 'signs' ? ' signs' : s.quiz === 'theory' ? '/30' : '/20'}</em>` : ''}</button>`).join('')}</div></section>`).join('')}
        <footer><button data-q>⚙ Graphics: ${GRAPHICS.preset === 'custom' ? 'Custom' : GRAPHICS.preset[0].toUpperCase() + GRAPHICS.preset.slice(1)}</button><button data-help>Controls</button>
        <span>Exam procedure and deduction marks based on the yalladriveapp.com guides. Practice tool only: always check the official rules.</span></footer></div>`);
      el.querySelectorAll('[data-car]').forEach(b => b.onclick = () => { app.setCar(b.dataset.car); el.querySelectorAll('.car').forEach(x => x.classList.toggle('sel', x === b)); });
      el.querySelectorAll('[data-scn]').forEach(b => b.onclick = () => app.start(b.dataset.scn));
      el.querySelector('[data-q]').onclick = () => ui.graphics();
      el.querySelector('[data-help]').onclick = () => ui.help();
      root.append(el);
    },

    // Graphics settings: pick a preset, then fine-tune. Applying reloads the page.
    graphics() {
      const g = { ...GRAPHICS };
      const rows = [
        ['resolution', 'Render resolution', [[0.6, '60%'], [0.8, '80%'], [1, '100%'], [1.25, '125%'], [1.5, '150%']]],
        ['aa', 'Anti-aliasing', [['none', 'Off'], ['msaa', 'MSAA'], ['smaa', 'SMAA']]],
        ['shadows', 'Shadows', [[0, 'Off'], [1024, 'Low'], [2048, 'High'], [4096, 'Ultra']]],
        ['ao', 'Ambient occlusion', [[false, 'Off'], [true, 'On']]],
        ['bloom', 'Light bloom', [[false, 'Off'], [true, 'On']]],
        ['textures', 'Textures', [[false, 'Off'], [true, 'On']]],
        ['hdri', 'Sky lighting & reflections', [[false, 'Off'], [true, 'On']]],
        ['carModels', 'Real car models', [['none', 'Off'], ['player', 'My car'], ['all', 'All cars']]],
        ['detail', 'Street details', [[false, 'Off'], [true, 'On']]],
        ['drawDistance', 'Draw distance', [[300, '300 m'], [450, '450 m'], [650, '650 m'], [900, '900 m']]],
        ['fps', 'FPS counter', [[false, 'Off'], [true, 'On']]],
      ];
      const el = h(`<div class="modal"><div class="box gfx"><h2>Graphics</h2>
        <div class="presets">${Object.keys(PRESETS).map(p => `<button data-p="${p}">${p[0].toUpperCase() + p.slice(1)}</button>`).join('')}</div>
        <p class="note">Low suits integrated graphics (Intel). High/Ultra are for gaming GPUs like an RTX 3050.</p>
        <table>${rows.map(([k, label, opts]) => `<tr><td>${label}</td><td>${opts.map(([v, t]) => `<button data-k="${k}" data-v='${JSON.stringify(v)}'>${t}</button>`).join('')}</td></tr>`).join('')}</table>
        <div class="row"><button class="primary" data-apply>Apply (reloads)</button><button data-close>Cancel</button></div></div></div>`);
      const paint = () => {
        el.querySelectorAll('[data-k]').forEach(b => b.classList.toggle('sel', JSON.stringify(g[b.dataset.k]) === b.dataset.v));
        el.querySelectorAll('[data-p]').forEach(b => b.classList.toggle('sel', g.preset === b.dataset.p));
      };
      el.querySelectorAll('[data-p]').forEach(b => b.onclick = () => { Object.assign(g, PRESETS[b.dataset.p], { preset: b.dataset.p }); paint(); });
      el.querySelectorAll('[data-k]').forEach(b => b.onclick = () => { g[b.dataset.k] = JSON.parse(b.dataset.v); if (b.dataset.k !== 'fps') g.preset = 'custom'; paint(); });
      el.querySelector('[data-apply]').onclick = () => { saveGraphics(g); location.reload(); };
      el.querySelector('[data-close]').onclick = () => el.remove();
      paint(); root.append(el);
    },

    help() {
      const el = h(`<div class="modal"><div class="box help"><h2>Controls</h2><table>
        ${[['W / ↑', 'Accelerate (gentle: the car also creeps in D/R)'], ['S / ↓', 'Brake'], ['A D / ← →', 'Steer'], ['1 2 3 4', 'Gear P R N D'], ['Space', 'Handbrake on/off'], ['I', 'Engine start/stop (hold brake, gear in P)'],
          ['Q / E', 'Left / right indicator'], ['H', 'Hazard lights'], ['B', 'Seatbelt'], ['L / K', 'Headlights / high beam'], ['M', 'Check mirrors (shows the rear view)'], ['Z / X (hold)', 'Left / right shoulder (blind spot) check'],
          ['C', 'Camera: chase / driver / top-down'], ['Tab', 'Cockpit checklist (seat, mirrors, wheel...)'], ['J', 'Horn'], ['Esc', 'Pause']].map(([k, v]) => `<tr><td><kbd>${k}</kbd></td><td>${v}</td></tr>`).join('')}
        </table><button class="primary">OK</button></div></div>`);
      el.querySelector('button').onclick = () => el.remove(); root.append(el);
    },

    // Timed multiple choice. items: question objects. opts: {perQuestion, total, title, pop, sprint}
    quiz(items, { perQuestion = 0, total = 0, title = 'Quiz', pop = false, sprint = false } = {}) {
      return new Promise(resolve => {
        const res = []; let i = 0, tLeft = total, qLeft = perQuestion, last = performance.now(), locked = false;
        const el = h(`<div class="modal quiz ${pop ? 'pop' : ''}"><div class="box"><div class="qhead"><span class="qt">${esc(title)}</span><span class="qn"></span><span class="qtime"></span></div>
          <div class="bar"><i></i></div><div class="qbody"></div></div></div>`);
        root.append(el);
        const body = el.querySelector('.qbody');
        const show = () => {
          if (i >= items.length) return done();
          const it = items[i], opts = options(it, bankFor(it)); locked = false; qLeft = perQuestion;
          el.querySelector('.qn').textContent = sprint ? `Score ${res.filter(r => r.ok).length}` : `${i + 1} / ${items.length}`;
          body.innerHTML = `${it.sign ? `<img class="signimg" src="${signDataURL(it.sign)}">` : ''}<p>${esc(it.q)}</p>
            <div class="opts">${opts.map((o, k) => `<button data-k="${k}"><kbd>${k + 1}</kbd>${esc(o)}</button>`).join('')}</div>`;
          body.querySelectorAll('[data-k]').forEach(b => b.onclick = () => answer(opts[b.dataset.k], b));
        };
        const answer = (o, btn) => {
          if (locked) return; locked = true;
          const it = items[i], ok = o === it.a;
          res.push({ q: it.q, sign: it.sign, ok, a: it.a, given: o });
          body.querySelectorAll('[data-k]').forEach(b => { const v = b.textContent.slice(1); if (v === it.a) b.classList.add('right'); });
          if (btn && !ok) btn.classList.add('wrong');
          if (sprint && !ok) tLeft -= 3;
          setTimeout(() => { i++; show(); }, sprint ? 350 : ok ? 600 : 1500);
        };
        const key = e => { const k = +e.key; if (k >= 1 && k <= 4) { const b = body.querySelector(`[data-k="${k - 1}"]`); b?.click(); } };
        addEventListener('keydown', key);
        let raf;
        const tick = () => {
          const now = performance.now(), dt = (now - last) / 1000; last = now;
          if (!locked) { if (total) tLeft -= dt; if (perQuestion) qLeft -= dt; }
          const frac = total ? tLeft / total : perQuestion ? qLeft / perQuestion : 1;
          el.querySelector('.bar i').style.width = Math.max(0, frac * 100) + '%';
          el.querySelector('.qtime').textContent = total ? fmt(tLeft) : perQuestion ? Math.ceil(Math.max(0, qLeft)) + ' s' : '';
          if (total && tLeft <= 0) return done();
          if (perQuestion && qLeft <= 0 && !locked) answer('(no answer)');
          raf = requestAnimationFrame(tick);
        };
        const done = () => { cancelAnimationFrame(raf); removeEventListener('keydown', key); el.remove(); resolve(res); };
        show(); tick();
      });
    },

    async quizMode(scn) {
      ui.clear();
      let items, opts;
      if (scn.quiz === 'theory') { items = theoryExam(RULES.theoryQuestions); opts = { total: RULES.theoryMinutes * 60, title: 'Theory exam' }; }
      if (scn.quiz === 'showme') { items = [...SHOW_ME].sort(() => Math.random() - 0.5).slice(0, 10); opts = { perQuestion: 20, title: 'Show Me / Tell Me' }; }
      if (scn.quiz === 'signs') { items = Array.from({ length: 6 }, () => [...SIGN_QUESTIONS].sort(() => Math.random() - 0.5)).flat(); opts = { total: 60, title: 'Sign sprint', sprint: true }; }
      const r = await ui.quiz(items, opts);
      const right = r.filter(x => x.ok).length;
      let verdict;
      if (scn.quiz === 'theory') verdict = right >= RULES.theoryPass ? `PASS: ${right}/30` : `FAIL: ${right}/30 (need ${RULES.theoryPass})`;
      else if (scn.quiz === 'signs') verdict = `${right} signs in 60 s`;
      else verdict = `${right}/${r.length} correct`;
      saveBest(scn.id, right);
      const el = h(`<div class="modal"><div class="box results ${scn.quiz === 'theory' && right < RULES.theoryPass ? 'failed' : ''}"><h2>${esc(scn.title)}</h2><div class="big">${verdict}</div>
        <div class="review">${r.filter(x => !x.ok).map(x => `<div>${x.sign ? `<img src="${signDataURL(x.sign)}">` : ''}<b>${esc(x.q)}</b><span>✔ ${esc(x.a)}</span></div>`).join('') || '<p>Perfect, no mistakes!</p>'}</div>
        <div class="row"><button class="primary" data-a>Try again</button><button data-m>Menu</button></div></div></div>`);
      el.querySelector('[data-a]').onclick = () => ui.quizMode(scn);
      el.querySelector('[data-m]').onclick = () => app.toMenu();
      root.append(el);
    },

    // Cockpit checklist (Tab). Buttons log actions the exam checks for order.
    cockpit(show) {
      if (show === undefined) show = !cockpitEl;
      if (!show) { cockpitEl?.remove(); cockpitEl = null; return; }
      if (cockpitEl) return;
      const acts = [['inspect', '🔍 Walk around: inspect body & tyres'], ['seat', '💺 Adjust seat & headrest'], ['mirrorsAdj', '🪞 Adjust mirrors'], ['wheelAdj', '🎯 Adjust steering wheel'], ['belt', '🔗 Fasten seatbelt'], ['dash', '📟 Check dashboard lights']];
      cockpitEl = h(`<div class="cockpit"><h3>Cockpit checklist <small>Tab to close</small></h3>${acts.map(([a, t]) => `<button data-a="${a}">${t}</button>`).join('')}</div>`);
      cockpitEl.querySelectorAll('[data-a]').forEach(b => b.onclick = () => {
        const car = app.session?.player; if (!car) return;
        if (b.dataset.a === 'belt') car.belt = true;
        car.act(b.dataset.a); b.classList.add('done'); b.blur();
      });
      root.append(cockpitEl);
    },

    pause(on) {
      root.querySelector('.pause')?.remove();
      if (!on) return;
      const el = h(`<div class="modal pause"><div class="box"><h2>Paused</h2><div class="col"><button class="primary" data-r>Resume</button><button data-s>Restart</button><button data-h>Controls</button><button data-g>Graphics</button><button data-m>Main menu</button></div></div></div>`);
      el.querySelector('[data-r]').onclick = () => app.togglePause(false);
      el.querySelector('[data-s]').onclick = () => app.start(app.session.scn.id);
      el.querySelector('[data-h]').onclick = () => ui.help();
      el.querySelector('[data-g]').onclick = () => ui.graphics();
      el.querySelector('[data-m]').onclick = () => app.toMenu();
      root.append(el);
    },

    results(s) {
      const sc = s.score, pass = sc.passed;
      if (!sc.failed) saveBest(s.scn.id, sc.value);
      const el = h(`<div class="modal"><div class="box results ${pass ? 'passed' : 'failed'}"><h2>${esc(s.scn.title)}</h2>
        <div class="big">${pass ? 'PASSED' : 'FAILED'} <span>${sc.value}/20</span></div>
        ${sc.failed ? `<p class="elim">Eliminated: ${esc(sc.failed)}</p>` : ''}
        <div class="review">${sc.marks.map(m => `<div><b>−${m.pts}</b> ${esc(m.text)}</div>`).join('') || '<p>No deductions. Clean drive!</p>'}</div>
        <div class="row"><button class="primary" data-a>Try again</button><button data-m>Menu</button></div></div></div>`);
      el.querySelector('[data-a]').onclick = () => app.start(s.scn.id);
      el.querySelector('[data-m]').onclick = () => app.toMenu();
      root.append(el);
    },
  };
  return ui;
}
const fmt = t => { t = Math.max(0, t); return `${Math.floor(t / 60)}:${String(Math.floor(t % 60)).padStart(2, '0')}`; };
