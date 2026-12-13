/// The animated pet scene, shared by the popover and the desktop pet (WKWebView + canvas).
/// Ported from the DigiTokenTest prototype. No artwork lives here: the app sends each sprite as a
/// data URI after downloading it from Wikimon (`DigimonSceneHub`). Bugs, attacks, coins and
/// particles are simple shapes drawn in code.
///
/// Messages to the app (`window.webkit.messageHandlers.app`):
///   {cmd: 'ready'} · {cmd: 'bugDefeated', count, golden} · {cmd: 'battleDone'} · {cmd: 'petRect', x, y, w, h} (desk only)
/// Calls from the app: app.sprite(key, uri) · app.apply({key, line, stage, sleeping, lang}) · app.cmd({type, ...})
/// Desk only: app.cmd({type: 'scale', value}) sets the pet's size (scene units -> points), app.cmd({type: 'pat', text})
/// is a stroke (hearts, a little hop, maybe a bubble). Touches (pat, clicks, drags) reset the boredom clock.
/// app.cmd({type: 'evolve', key, golden}) plays an evolution; `golden` (an armor evolution with a golden
/// Digimental) adds gold twinkles.
enum DigimonSceneHTML {
    static let page = #"""
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<style>
:root{--scene-top:#e8f0fb;--scene-bot:#f8f4ea;--ground:#ebe3cf}
@media (prefers-color-scheme: dark){:root{--scene-top:#1f2735;--scene-bot:#26272c;--ground:#2f3035}}
*{box-sizing:border-box}
html,body{margin:0;height:100%;overflow:hidden;background:transparent;-webkit-user-select:none;user-select:none;cursor:default}
body.popover{background:linear-gradient(to bottom,var(--scene-top),var(--scene-bot) 80%,var(--ground) 80%,var(--ground))}
body.popover[data-bg=sunset]{--scene-top:#ff9f6e;--scene-bot:#ffd9a8;--ground:#d9b48a}
body.popover[data-bg=beach]{--scene-top:#8fd0ff;--scene-bot:#e4f5ff;--ground:#efdcab}
body.popover[data-bg=night]{--scene-top:#0b1230;--scene-bot:#1f2b57;--ground:#262b3d}
body.popover[data-bg=digital]{--scene-top:#03130b;--scene-bot:#0a2a1a;--ground:#0d2317}
@media (prefers-color-scheme: dark){
body.popover[data-bg=sunset]{--scene-top:#2e2346;--scene-bot:#7a4360;--ground:#3a2c35}
body.popover[data-bg=beach]{--scene-top:#101c36;--scene-bot:#1f3a5a;--ground:#3b3527}
}
canvas{position:fixed;inset:0;display:block}
</style>
</head>
<body>
<canvas id="cv"></canvas>
<script>
const VIEW = window.SCENE_MODE === 'desk' ? 'desk' : 'popover';
document.body.classList.add(VIEW);
const DPR = Math.max(1, Math.round(window.devicePixelRatio || 1));
const rand = (a, b) => a + Math.random() * (b - a);
const easeIO = p => -(Math.cos(Math.PI * p) - 1) / 2;
const TAU = Math.PI * 2;
// The point of the segment (x0,y0)-(x1,y1) closest to the circle's centre, if it is inside radius r; otherwise null.
function segmentHit(x0, y0, x1, y1, cx, cy, r) {
  const dx = x1 - x0, dy = y1 - y0, len2 = dx * dx + dy * dy;
  const t = len2 ? Math.max(0, Math.min(1, ((cx - x0) * dx + (cy - y0) * dy) / len2)) : 0;
  const qx = x0 + t * dx, qy = y0 + t * dy;
  return Math.hypot(cx - qx, cy - qy) < r ? {x: qx, y: qy} : null;
}
const mq = window.matchMedia('(prefers-color-scheme: dark)');
// Night and Digital World backdrops (step 19) are dark in either appearance; the desk pet has no backdrop.
const DARK_BACKDROPS = ['night', 'digital'];
const isDark = () => mq.matches || (VIEW === 'popover' && DARK_BACKDROPS.includes(S.backdrop));
const assets = {};
const waiting = {};
let battleSeq = 0;   // the latest battle command (see 'battle' below)
let COIN = null;
let S = {key: null, line: 'agumon', stage: 0, sleeping: false, lang: 'ko', mood: null};
// Mood from the app: 'sleepy' in the small hours, 'sick' while a usage limit is full.
const moodSlow = () => S.mood === 'sick' ? .45 : S.mood === 'sleepy' ? .55 : 1;

// Move names: Korean from the official Korean Digimon reference (digimon.net/reference_ko; Agumon
// keeps 꼬마 불꽃 from its reference text and the Korean dub), English from the Japanese originals
// (digimon.net/reference_en, or Wikimon where reference_en uses a dub name). Checked 2026-11-10.
// The kind picks one of the drawn attack shapes; an optional form a finer variant of it (FORMS), an optional
// tint the move's own colors. Species without an entry use a plain attack.
const MOVES = {
\#(DigimonMovesData.js)
};
const moveOf = key => {
  const m = MOVES[key];
  if (m) return {name: S.lang === 'ko' ? m.ko : m.en, kind: m.kind, tint: m.tint, form: m.form, sig: m.sig, vary: m.vary};
  return {name: S.lang === 'ko' ? '공격' : 'Attack', kind: 'fire'};
};
// Colors per attack shape (center -> outside)
const PAL = {
  fire_agumon: ['#fff6c2', '#ffb53b', '#e8461e'], fire_gabumon: ['#eaffff', '#79d6ff', '#2a6fe0'],
  fire_piyomon: ['#fff1f6', '#ff8fb8', '#e0457a'], fire_tentomon: ['#ffffe0', '#f4f05a', '#7cc23a'],
  fire_vmon: ['#f2efff', '#a597ff', '#5b45d6'], fire_guilmon: ['#fff2d6', '#ff7a3d', '#c92a1a'],
  missile: ['#fff3c4', '#ffb53b', '#e0452c'],
  gaia: ['#fff3c4', '#ff8a2a', '#c92a1a'],
  claw: ['#ffffff', '#c9f1ff', '#6fb7ff'],
  ice: ['#ffffff', '#c7f3ff', '#59b4ff'],
  bind: ['#f6e9ff', '#b685e8', '#5e3a8f'],
  melee: ['#ffffff', '#ffe28a', '#f2a03a'],
  beam: ['#ffffff', '#a8ecff', '#3a9ee8'],
  electric: ['#ffffff', '#fff27a', '#f0b400'],
  gas: ['#f3e6ff', '#b58ad8', '#6c4a8f'],
  wave: ['#ffffff', '#c9f0ff', '#5fb8e6'],
  wind: ['#ffffff', '#bfe9dc', '#4f9c84'],
  water: ['#ffffff', '#9fdcff', '#2f86d6'],
  light: ['#ffffff', '#fff3b0', '#f2c94c'],
  swarm: ['#9a8fb0', '#4d4560', '#1f1a2b'],
  heart: ['#ffffff', '#ff9fc8', '#e0457a'],
  poop: ['#d8a86a', '#8a5a2b', '#5a3a1a'],
  quake: ['#f4e2c0', '#b08a5a', '#6b4f30'],
  // Tints: a move's own colors for a shape (smoke is gray, pollen yellow, fox spirits gold ...).
  tint_smoke: ['#ffffff', '#d6d9de', '#8a8f98'],
  tint_dark: ['#9a8fb0', '#4d4560', '#1f1a2b'],
  tint_pollen: ['#fffbe0', '#f6e27a', '#d9a93a'],
  tint_heat: ['#fff3e0', '#ffbd80', '#e0743a'],
  tint_psychic: ['#ffffff', '#f0c9ff', '#a45fd6'],
  tint_petal: ['#fff0f6', '#ffc0d8', '#e07aa6'],
  tint_dust: ['#fff8ec', '#e6d3b3', '#b39a73'],
  tint_spirit: ['#ffffff', '#fff1c9', '#e6c36f'],
  tint_metal: ['#ffffff', '#c8ccd4', '#6e7480'],
  tint_leaf: ['#eaffd8', '#9fd36b', '#4e8f3a'],
  tint_holy: ['#ffffff', '#fffbe8', '#ffd86b'],
  tint_blue: ['#eaffff', '#79d6ff', '#2a6fe0'],
  tint_crimson: ['#ffe0e0', '#ff5a5a', '#b3121f'],
  tint_hell: ['#ffb08a', '#a8231a', '#2a0a0a'],
  tint_poison: ['#f2ffd9', '#a6e35a', '#5e8f2a'],
  tint_violet: ['#ffffff', '#d4b8ff', '#7a4ae0'],
  tint_gold: ['#fffbe0', '#ffd84a', '#c98f12'],
  tint_frost: ['#ffffff', '#e8f8ff', '#9fd2f0'],
  tint_green: ['#f0fff2', '#7cf29a', '#1f9e5a'],
  tint_aqua: ['#f0ffff', '#7ee8f0', '#1aa0b8'],
  tint_lava: ['#fff0b0', '#ff7a1a', '#7a1a0a'],
  tint_prism: ['#ffffff', '#ff9fe0', '#6ad0ff'],
  tint_black: ['#8a8a8a', '#3a3a3a', '#0f0f0f'],
  // Untinted arrows and spinning blades: a steel head, gold fletching, a wooden shaft; plain steel.
  arrow: ['#c3cad6', '#d9a441', '#7a5230'],
  spinner: ['#ffffff', '#c8ccd4', '#6e7480'],
};
// Fire colors for a line: its own (PAL.fire_<line>), else made from its egg color: a light core, the
// egg color, a darker rim. A dark egg (Gabumon (Black)) is lightened so the fire still glows; a gray or
// dull dark egg (Agumon (Black)'s brown-gray) keeps the usual fire, which would look like smoke.
const firePals = {};
function linePal(line) {
  if (PAL['fire_' + line]) return PAL['fire_' + line];
  if (!line || line !== S.line || !/^[0-9a-fA-F]{6}$/.test(S.lineColor || '')) return null;
  if (firePals[S.lineColor]) return firePals[S.lineColor];
  const rgb = [0, 2, 4].map(i => parseInt(S.lineColor.slice(i, i + 2), 16));
  const lum = (.299 * rgb[0] + .587 * rgb[1] + .114 * rgb[2]) / 255;
  const sat = (Math.max(...rgb) - Math.min(...rgb)) / Math.max(1, Math.max(...rgb));
  if (sat < .2 || (sat < .3 && lum < .4)) return null;   // gray or dull-dark; a bright pastel keeps its color
  const mix = (c, to, k) => c.map(v => Math.round(v + (to - v) * k));
  const mid = lum < .3 ? mix(rgb, 255, .35) : rgb;
  const hex = c => '#' + c.map(v => v.toString(16).padStart(2, '0')).join('');
  return (firePals[S.lineColor] = [hex(mix(mid, 255, .78)), hex(mid), hex(mix(mid, 0, .38))]);
}
// Decorations from the surprise shop (step 19), drawn in code like the activity props.
// Backdrops: extras over the CSS sky of the popover (the horizon is the CSS ground line, 80%).
const hash01 = i => { const x = Math.sin(i * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); };
function pixelDisc(c, cx, cy, r, color, keep) {
  c.fillStyle = color;
  for (let dy = -r; dy <= r; dy++) for (let dx = -r; dx <= r; dx++) {
    if (dx * dx + dy * dy <= r * r + r * .6 && (!keep || keep(cx + dx, cy + dy, dx, dy))) c.fillRect(cx + dx, cy + dy, 1, 1);
  }
}
function drawCloud(c, x, y, color) {
  c.fillStyle = color;
  c.fillRect(x + 3, y, 6, 1); c.fillRect(x + 1, y + 1, 11, 1); c.fillRect(x, y + 2, 15, 2); c.fillRect(x + 2, y + 4, 10, 1);
}
function drawBackdrop(c, bg, W, H, dark, now) {
  const hz = Math.round(H * .8);
  if (bg === 'night' || ((bg === 'sunset' || bg === 'beach') && dark)) {
    // Stars that twinkle each on its own beat (more of them on a real night).
    const n = bg === 'night' ? 30 : 12;
    for (let i = 0; i < n; i++) {
      const x = Math.floor(hash01(i) * W), y = Math.floor(hash01(i + 50) * (hz - 10)) + 1;
      const on = Math.sin(now / 650 + i * 1.7) > .55;
      c.fillStyle = on ? '#fffbe0' : 'rgba(255,251,224,.45)'; c.fillRect(x, y, 1, 1);
      if (on && i % 5 === 0) { c.fillStyle = 'rgba(255,251,224,.45)'; c.fillRect(x - 1, y, 1, 1); c.fillRect(x + 1, y, 1, 1); c.fillRect(x, y - 1, 1, 1); c.fillRect(x, y + 1, 1, 1); }
    }
  }
  if (bg === 'night') {
    // A crescent moon: a disc with a second one taken out of it.
    const mx = Math.round(W * .82), my = 11;
    pixelDisc(c, mx, my, 6, '#f4efc8', (x, y, dx, dy) => (dx + 3) * (dx + 3) + (dy - 1) * (dy - 1) > 26);
  }
  if (bg === 'sunset') {
    // The sun half under the horizon, its lower rows in stripes, and two slow clouds.
    const sx = Math.round(W * .3), r = 10, sy = hz + (dark ? 4 : 1);   // left of the pet's home, which hid it
    pixelDisc(c, sx, sy, r, dark ? '#ff7a5a' : '#ffd36b', (x, y, dx, dy) => y < hz && !(dy > -4 && (y % 2 === 0)));
    pixelDisc(c, sx, sy, r - 4, dark ? '#ffb08a' : '#fff0b0', (x, y) => y < hz - 3);
    const drift = (now / 900) % (W + 40);
    drawCloud(c, Math.round(W - drift), 12, dark ? 'rgba(255,190,200,.35)' : 'rgba(255,244,232,.85)');
    drawCloud(c, Math.round((W * .45 + W - drift * .6) % (W + 40) - 20), 24, dark ? 'rgba(255,190,200,.25)' : 'rgba(255,236,220,.7)');
  }
  if (bg === 'beach') {
    // The sea just over the sand with waves running in, a sun (or moon) and a cloud.
    c.fillStyle = dark ? '#1d4a72' : '#4aa8e0'; c.fillRect(0, hz - 6, W, 6);
    c.fillStyle = dark ? '#2c6390' : '#7cc4ee'; c.fillRect(0, hz - 6, W, 1);
    c.fillStyle = dark ? 'rgba(220,236,255,.55)' : '#ffffff';
    const off = Math.floor(now / 220);
    for (let x = 0; x < W; x++) { if ((x + off) % 14 < 3) c.fillRect(x, hz - 1, 1, 1); if ((x - off + 7) % 19 < 2) c.fillRect(x, hz - 4, 1, 1); }
    pixelDisc(c, Math.round(W * .86), 11, 5, dark ? '#f4efc8' : '#fff3a8');
    drawCloud(c, Math.round(W - (now / 1100) % (W + 40)), 16, dark ? 'rgba(200,215,240,.25)' : 'rgba(255,255,255,.9)');
  }
  if (bg === 'digital') {
    // A grid in the sky, bits rising, and the floor's lines running toward the middle of the horizon.
    c.fillStyle = 'rgba(60,255,140,.09)';
    for (let x = 4; x < W; x += 12) c.fillRect(x, 0, 1, hz);
    for (let y = 6; y < hz; y += 10) c.fillRect(0, y, W, 1);
    for (let i = 0; i < 14; i++) {
      const x = Math.floor(hash01(i + 9) * W), y = hz - 2 - ((now / 60 + i * 23) % (hz - 2));
      c.fillStyle = i % 3 ? 'rgba(124,255,176,.55)' : 'rgba(124,220,255,.55)'; c.fillRect(x, Math.round(y), 1, i % 4 ? 1 : 2);
    }
    c.fillStyle = 'rgba(60,255,140,.28)'; c.fillRect(0, hz, W, 1);
    c.strokeStyle = 'rgba(60,255,140,.18)'; c.lineWidth = .6;
    for (let k = -8; k <= 8; k++) { c.beginPath(); c.moveTo(W / 2 + k * 6, hz); c.lineTo(W / 2 + k * 26, H); c.stroke(); }
    c.fillStyle = 'rgba(60,255,140,.15)';
    for (let y = hz + 3, step = 2; y < H; y += step, step++) c.fillRect(0, y, W, 1);
  }
}
// Step 33: the ground grows with the dex (grass, flowers, pebbles, a bush, butterflies) and a flower in its
// egg color per completed line; in the winter festival snow lies on it and a little tree stands. Popover only.
const TREE = ['....y....', '....g....', '...gGg...', '..gGgGg..', '...gGg...', '..gGgGg..', '.gGgGgGg.', '..gGgGg..',
              '.gGgGgGg.', 'gGgGgGgGg', '....t....', '...ttt...'];
const TREE_C = {y: '#ffd84a', g: '#2f7d3b', G: '#4ea85a', t: '#7a4a2a'};
function drawGarden(c, W, H, dark, now) {
  const hz = Math.round(H * .8), band = H - hz, lvl = S.garden || 0, snow = !!S.winter;
  const spot = (i, k) => ({x: Math.floor(hash01(i * 7 + k) * W), y: hz + 2 + Math.floor(hash01(i * 13 + k + 5) * Math.max(1, band - 4))});
  if (lvl >= 1) {   // grass tufts
    c.fillStyle = snow ? (dark ? '#4b5a52' : '#9fb8a4') : (dark ? '#3f6e3a' : '#6cae55');
    for (let i = 0; i < 8 + 4 * lvl; i++) { const p = spot(i, 101); c.fillRect(p.x, p.y, 1, 2); c.fillRect(p.x - 1, p.y + 1, 1, 1); c.fillRect(p.x + 1, p.y + 1, 1, 1); }
  }
  if (lvl >= 2) {   // little flowers
    for (let i = 0; i < 3 * lvl; i++) {
      const p = spot(i, 211); c.fillStyle = dark ? '#3f6e3a' : '#5a9a48'; c.fillRect(p.x, p.y + 1, 1, 2);
      c.fillStyle = snow ? '#ffffff' : (i % 2 ? '#ffe066' : '#ffffff'); c.fillRect(p.x, p.y, 1, 1);
    }
  }
  if (lvl >= 3) {   // pebbles
    c.fillStyle = dark ? '#5a5c66' : '#b9ad95';
    for (let i = 0; i < 6; i++) { const p = spot(i, 307); c.fillRect(p.x, p.y + 1, 2, 1); }
  }
  if (lvl >= 4 && !snow) {   // a bush at the right
    pixelDisc(c, Math.round(W * .93), hz + 1, 5, dark ? '#2f5a33' : '#4f9a48', (x, y) => y <= hz + 1);
    pixelDisc(c, Math.round(W * .93) - 2, hz - 1, 2, dark ? '#3f7a40' : '#6cc45a', (x, y) => y <= hz);
  }
  // A flower in its egg color for every completed line, along the horizon.
  (S.flowers || []).forEach((hex, i) => {
    const x0 = snow ? W * .16 : W * .05;   // right of the tree in winter
    const x = Math.round(x0 + i * Math.min(9, W * .45 / Math.max(1, S.flowers.length))), y = hz - 3;
    c.fillStyle = dark ? '#3f6e3a' : '#4f8a40'; c.fillRect(x, y + 1, 1, 3);
    c.fillStyle = '#' + hex; c.fillRect(x - 1, y, 3, 1); c.fillRect(x, y - 1, 1, 3);
    c.fillStyle = '#fff6c0'; c.fillRect(x, y, 1, 1);
  });
  if (lvl >= 5 && !snow) {   // two butterflies
    for (let i = 0; i < 2; i++) {
      const t = now / 1000 + i * 3.1, x = Math.round(W * (.25 + .5 * hash01(i + 40)) + Math.sin(t * .7) * 18), y = Math.round(hz - 10 + Math.sin(t * 1.9) * 4);
      const open = Math.floor(now / 180 + i) % 2 === 0;
      c.fillStyle = i ? '#ff9ec7' : '#ffd84a';
      if (open) { c.fillRect(x - 2, y, 2, 2); c.fillRect(x + 1, y, 2, 2); } else { c.fillRect(x - 1, y, 1, 2); c.fillRect(x + 1, y, 1, 2); }
      c.fillStyle = '#3b3f4a'; c.fillRect(x, y, 1, 2);
    }
  }
  if (snow) {
    // Snow lying on the ground, a little uneven, and a tree with blinking lights at the left.
    c.fillStyle = dark ? 'rgba(225,232,245,.75)' : '#ffffff';
    c.fillRect(0, hz, W, 2);
    for (let x = 0; x < W; x++) if (hash01(x + 900) > .6) c.fillRect(x, hz - 1, 1, 1);
    const tx = Math.round(W * .07), ty = hz - TREE.length + 1;
    TREE.forEach((row, r) => [...row].forEach((v, k) => { if (TREE_C[v]) { c.fillStyle = TREE_C[v]; c.fillRect(tx + k, ty + r, 1, 1); } }));
    const lights = ['#ff5a5a', '#ffd84a', '#5ab4ff', '#ffffff'];
    [[4, 3], [3, 5], [5, 6], [2, 8], [6, 8], [4, 9]].forEach(([k, r], i) => {
      if (Math.floor(now / 500 + i) % 3 === 0) return;
      c.fillStyle = lights[i % lights.length]; c.fillRect(tx + k, ty + r, 1, 1);
    });
  }
}
// Falling snow, in front of the pet (step 33).
function drawSnowfall(c, W, H, dark, now) {
  for (let i = 0; i < 34; i++) {
    const speed = 9 + hash01(i + 70) * 10, y = ((now / 1000) * speed + hash01(i + 80) * H) % (H * .85);
    const x = (hash01(i + 90) * W + Math.sin(now / 900 + i) * 3 + W) % W;
    c.fillStyle = dark ? 'rgba(235,240,255,.75)' : (i % 3 ? 'rgba(255,255,255,.95)' : 'rgba(205,220,240,.95)');
    c.fillRect(Math.round(x), Math.round(y), i % 5 ? 1 : 2, i % 5 ? 1 : 2);
  }
}
// Props stand on the ground, behind the pet. Rows of letters, like the activity props.
const PLANT = ['..l...l..', '.lLl.lLl.', '.lLLlLLl.', '..lLLLl..', '...lLl...', '....s....', '....s....',
               '.ppppppp.', '.pPPPPPp.', '..pPPPp..', '..pPPPp..', '...ppp...'];
const PLANT_C = {l: '#3f8f3a', L: '#6cc45a', s: '#4f7a32', p: '#8a4a2a', P: '#c56b3c'};
const LANTERN = ['.kkk.', 'kgGgk', 'kGwGk', 'kgGgk', '.kkk.'];
const LANTERN_C = {k: '#3b3f4a', g: '#e0a52a', G: '#ffd76a', w: '#fff6d0'};
const LANTERN_OFF = {k: '#3b3f4a', g: '#a89a78', G: '#cfc39e', w: '#e8dfc4'};
const TENT = (() => {
  // A triangle with an outline and a dark door, worked out rather than typed.
  const h = 11, w = h * 2 - 1, mid = h - 1, rows = [];
  for (let r = 0; r < h; r++) {
    let row = '';
    for (let k = 0; k < w; k++) {
      const d = Math.abs(k - mid);
      row += d > r ? '.' : d === r || r === h - 1 ? 't' : (r >= 4 && d <= (r - 4) * .7) ? 'd' : (k < mid ? 'T' : 'U');
    }
    rows.push(row);
  }
  return rows;
})();
const TENT_C = {t: '#8a3a26', T: '#e8743e', U: '#cf5f30', d: '#3a2018'};
const PROPS = {plant: PLANT, flag: true, lantern: LANTERN, tent: TENT};
// Props are drawn at twice the scene's pixel: at one they looked like toys beside an Adult.
const PROP_P = 2;
function drawProp(c, kind, x0, gy0, dark, desk, now) {
  c.save(); c.translate(x0, gy0); c.scale(PROP_P, PROP_P);
  const x = 0, gy = 0;
  const bits = (rows, col, x0, y0) => rows.forEach((row, r) => [...row].forEach((v, k) => {
    if (v !== '.' && col[v]) { c.fillStyle = col[v]; c.fillRect(x0 + k, y0 + r, 1, 1); }
  }));
  const shadow = (cx, w) => {
    c.fillStyle = desk ? 'rgba(0,0,0,.2)' : (dark ? 'rgba(0,0,0,.3)' : 'rgba(60,50,30,.12)');
    c.beginPath(); c.ellipse(cx, gy + .5, w / 2, desk ? 1.6 : 2, 0, 0, TAU); c.fill();
  };
  if (kind === 'plant') { shadow(x + 4.5, 9); bits(PLANT, PLANT_C, x, gy - PLANT.length); }
  if (kind === 'tent') { shadow(x + 10.5, 22); bits(TENT, TENT_C, x, gy - TENT.length); }
  if (kind === 'flag') {
    // The line's egg color, waving.
    const hex = /^[0-9a-fA-F]{6}$/.test(S.lineColor || '') ? '#' + S.lineColor : '#e0533a';
    shadow(x + 1, 5);
    c.fillStyle = '#8a8f99'; c.fillRect(x - 1, gy - 1, 4, 1);
    c.fillStyle = '#5b4a3a'; c.fillRect(x, gy - 17, 1, 16);
    c.fillStyle = '#ffd84a'; c.fillRect(x, gy - 18, 1, 1);
    for (let k = 0; k < 8; k++) {
      const off = Math.sin(now / 260 - k * .9) > .3 ? 1 : 0;
      for (let r = 0; r < 5; r++) {
        // A darker edge, so a pale egg color still reads as a flag.
        const px = x + 1 + k, py = gy - 17 + r + off;
        c.fillStyle = hex; c.fillRect(px, py, 1, 1);
        if (r === 0 || r === 4 || k === 7) { c.fillStyle = 'rgba(0,0,0,.22)'; c.fillRect(px, py, 1, 1); }
      }
    }
  }
  if (kind === 'lantern') {
    // Lit on a dark popover scene; on the desktop (no sky of its own) from 6 pm to 6 am, whatever the appearance.
    const hour = new Date().getHours(), lit = desk ? (hour >= 18 || hour < 6) : dark;
    shadow(x + 1, 6);
    c.fillStyle = '#4a4036'; c.fillRect(x, gy - 15, 1, 15); c.fillRect(x, gy - 15, 4, 1); c.fillRect(x + 3, gy - 14, 1, 1);
    if (lit) {
      const flick = .32 + Math.sin(now / 170) * .04 + Math.sin(now / 53) * .02;
      const g = c.createRadialGradient(x + 3.5, gy - 10.5, 0, x + 3.5, gy - 10.5, 14);
      g.addColorStop(0, `rgba(255,214,110,${flick})`); g.addColorStop(1, 'rgba(255,214,110,0)');
      c.fillStyle = g; c.fillRect(x - 11, gy - 25, 29, 29);
    }
    bits(LANTERN, lit ? LANTERN_C : LANTERN_OFF, x + 1, gy - 13);
  }
  c.restore();
}
const HEART = ['.##.##.', '#######', '#######', '.#####.', '..###..', '...#...'];
// Desktop pet left without a touch (stroke, click, drag) this long gets bored now and then.
const BORED_AFTER = 20 * 60 * 1000;
// A three-tier pile with its tip curled over (Poop Throw).
const POOP = ['....#..', '..###..', '.#####.', '..###..', '.#####.', '#######'];
// Shapes without muzzle sparks or a generic trail (they draw their own).
const SOFT = ['bind', 'melee', 'gas', 'wave', 'wind', 'water', 'light', 'swarm', 'heart', 'quake', 'poop'];
// Attacks grow with the stage of whoever makes them: Child (and babies) 1x, Adult 1.3x, Perfect 1.7x,
// Ultimate 2.1x. Gaia Force, already the biggest, grows half as much. Each shape scales its own
// lengths and thicknesses (whole pixels), so it stays crisp instead of a blurred zoom.
const sizeOf = stage => stage <= 3 ? 1 : stage === 4 ? 1.3 : stage === 5 ? 1.7 : 2.1;
const gaiaSize = z => 1 + (z - 1) * .5;
const wpx = (n, z) => Math.max(1, Math.round(n * z));   // n whole pixels at size z
// Heavy hits from a Perfect or an Ultimate shake the scene a little.
const HEAVY = ['fire', 'gaia', 'claw', 'ice', 'melee', 'beam', 'electric'];
// Timing per attack shape: [charge, release, recover] (ms)
const TIMING = {fire: [240, 100, 360], missile: [260, 100, 380], gaia: [560, 120, 420], claw: [200, 120, 380], ice: [260, 160, 380], bind: [240, 140, 420],
                melee: [200, 170, 360], beam: [380, 260, 380], electric: [260, 160, 380],
                gas: [260, 140, 380], wave: [240, 140, 380], wind: [260, 160, 380], water: [260, 180, 380],
                light: [300, 140, 380], swarm: [280, 140, 380], heart: [220, 140, 380], quake: [300, 160, 420],
                poop: [260, 120, 380]};
// Finer forms of the four crowded shapes (`form` in the move data). A form keeps its shape's timing and
// rules (a missed melee form is gone, a claw form flies on) and draws its own projectile, impact and pose.
// Step 35: an Ultimate's sword or claw move takes a grander form of its own shape: a slash flies as a huge
// crescent wave, a thrust becomes a giant sword falling from the sky, a plain claw a storm of rapid cuts.
const ULT_CLAW = {slash: 'crescent', stab: 'skyblade', claw: 'storm'};
const upForm = (kind, form, stage, sig) => (!sig && kind === 'claw' && stage >= 6) ? ULT_CLAW[form || 'claw'] || form : form;
// Step 35: the layers a Perfect (1) or an Ultimate (2) adds to any move: a charge-up before it (ms), afterimages
// on the way, and a shockwave (rings, a flash, a shake, debris) on the hit.
const fxTier = z => z >= 2.1 ? 2 : z >= 1.7 ? 1 : 0;
const k0 = d => d.kind;
const POWER_UP = [0, 260, 520];
const FORMS = {melee: ['punch', 'kick', 'tackle', 'bite', 'spin'], claw: ['slash', 'stab', 'crescent', 'skyblade', 'storm'], fire: ['breath', 'tornado', 'meteor'],
               missile: ['bullets', 'bomb', 'cannon', 'arrow', 'spinner'], electric: ['strike', 'orb', 'chain'],
               ice: ['shard', 'blizzard', 'pillar'], beam: ['laser', 'cannon', 'multi'], wave: ['sound', 'psychic', 'roar'],
               gaia: ['orbs', 'nova']};
// Forms that fire several shots in turn: [shots, ms apart] (step 23).
const FORM_VOLLEY = {shard: [3, 70], orbs: [3, 90]};
// Variations (`vary`, step 23): a combo strikes three times in turn (a claw's cuts tilted one way, then the other);
// a cross cuts twice at once, tilted into an X.
const VARY = {combo: {shots: 3, gap: 90, tilt: .3}, cross: {shots: 2, gap: 0, tilt: .55}};
// Shots that keep their own height instead of aiming at the target: along the ground, or a cloud in the sky.
// A missile's cannon shell (a beam has a cannon form too).
const isShell = s => s.form === 'cannon' && s.kind === 'missile';
const noAim = s => s.kind === 'wind' || s.kind === 'quake' || s.form === 'tornado' || (s.kind === 'ice' && s.form === 'pillar') || s.form === 'strike';
// Musical note (eighth note), drawn in code.
const NOTE = ['..##.', '..#.#', '..#..', '..#..', '###..', '###..'];
// Signature moves (`sig` in the move data, step 21): a famous Ultimate's move drawn as its own effect on
// top of its shape's rules. pal: colors (center -> outside); time: [charge, release, recover] ms when the
// charge needs longer; charge: what gathers before the release (mouth, arm, above, halo, circle);
// from: where shots start (above the head, a ring over it); volley: [shots, ms apart]; spread: px between
// them; shot and boom: how each flies and lands; r: radius; linger: stays where it struck like a beam;
// flash, shake: on landing.
const SIGS = {
  cocytus: {pal: ['#ffffff', '#c7f3ff', '#59b4ff'], charge: 'mouth', time: [480, 200, 420], shot: 'stream', frost: true, boom: 'iceblock', linger: true},
  garurucannon: {pal: ['#ffffff', '#9fe4ff', '#2a6fe0'], charge: 'arm', time: [560, 140, 420], shot: 'orb', r: 6, rings: true, boom: 'bigburst', flash: .4, shake: 200},
  royalsaber: {pal: ['#ffffff', '#fff3c0', '#f2c94c'], shot: 'lance', boom: 'cross', linger: true, flash: .3},
  sevenheavens: {pal: ['#ffffff', '#fff3c0', '#e6b84a'], charge: 'halo', time: [620, 140, 420], from: 'halo', volley: [7, 70], shot: 'orb', r: 2.6, boom: 'holy'},
  starlight: {pal: ['#ffffff', '#fff1b0', '#ff9a3a'], time: [420, 140, 420], shot: 'star', boom: 'starburst', flash: .35},
  gigablaster: {pal: ['#ffffff', '#bff3ff', '#3ac8ff'], charge: 'arm', time: [500, 160, 420], volley: [2, 110], spread: 5, shot: 'orb', r: 4.5, zap: true, boom: 'shock', flash: .25},
  thornwhip: {pal: ['#ffd0e0', '#e0457a', '#2f7a3a'], shot: 'vine', boom: 'petals'},
  positron: {pal: ['#ffffff', '#ffe0a0', '#ff6a2a'], charge: 'arm', time: [640, 260, 420], shot: 'widebeam', boom: 'bigburst', linger: true, flash: .45, shake: 240},
  trumpsword: {pal: ['#ffffff', '#d5dae2', '#6e7480'], volley: [4, 70], spread: 5, shot: 'sword', boom: 'stuck'},
  infinitycannon: {pal: ['#fff3c4', '#ffb53b', '#e0452c'], from: 'above', volley: [2, 130], spread: 6, shot: 'shell', r: 5, boom: 'bigburst', flash: .3, shake: 280},
  ultimatestream: {pal: ['#ffffff', '#a8f0ff', '#2a8fd6'], charge: 'mouth', time: [520, 240, 420], shot: 'helixbeam', boom: 'shock', linger: true, flash: .2},
  izuna: {pal: ['#fffbe8', '#ffd27a', '#c98a1a'], volley: [4, 90], spread: 5, shot: 'fox', boom: 'spiritfire'},
  gloriousburst: {pal: ['#ffffff', '#ffe27a', '#ff9a2a'], charge: 'above', time: [620, 140, 420], from: 'above', shot: 'sun', r: 8, boom: 'sunflare', flash: .45, shake: 200},
  hellhowling: {pal: ['#ffb08a', '#c8231a', '#2a0a0a'], time: [380, 220, 420], shot: 'roar', boom: 'shock', shake: 320},
  holyflame: {pal: ['#ffffff', '#fffbe0', '#ffd86b'], charge: 'mouth', time: [440, 200, 420], shot: 'stream', glitter: true, boom: 'holy', linger: true, flash: .2},
  plasmashot: {pal: ['#ffffff', '#fff27a', '#f0b400'], volley: [3, 70], spread: 4, shot: 'orb', r: 3, zap: true, boom: 'shock'},
  graydalpha: {pal: ['#ffffff', '#d8ffd0', '#3fae5a'], charge: 'circle', time: [560, 160, 420], shot: 'greatsword', boom: 'cross', flash: .3},
  solblaster: {pal: ['#ffffff', '#ffe27a', '#ff7a1a'], charge: 'above', time: [600, 140, 420], from: 'above', shot: 'sun', r: 7, boom: 'sunflare', flash: .4, shake: 180},
  darknessclaw: {pal: ['#e6d6ff', '#7a4ab0', '#1f1a2b'], shot: 'darkclaw', boom: 'claw5'},
  nightmareraid: {pal: ['#ff5a6a', '#4d4560', '#1f1a2b'], volley: [3, 60], spread: 7, shot: 'bat', boom: 'scatter'},
  // Step 23: famous Adults' and Perfects' moves, seen far more often while raising.
  megaflame: {pal: ['#fff6c2', '#ffb53b', '#e8461e'], charge: 'mouth', time: [460, 140, 420], shot: 'orb', r: 6, boom: 'bigburst', flash: .2},
  foxfire: {pal: ['#eaffff', '#79d6ff', '#2a6fe0'], charge: 'mouth', time: [420, 200, 420], shot: 'stream', head: true, boom: 'bigburst', linger: true},
  meteorwing: {pal: ['#fff6c2', '#ffb53b', '#e8461e'], from: 'above', volley: [4, 80], spread: 6, shot: 'orb', r: 3.4, boom: 'bigburst'},
  electroshocker: {pal: ['#ffffff', '#fff27a', '#3ac8ff'], charge: 'arm', time: [460, 160, 420], shot: 'orb', r: 4.5, zap: true, boom: 'shock', flash: .2},
  needlespray: {pal: ['#ffffff', '#b7e35a', '#3f7a2a'], volley: [6, 40], spread: 3, shot: 'needle', boom: 'stuck'},
  harpoontorpedo: {pal: ['#ffffff', '#d5dae2', '#6e7480'], shot: 'torpedo', boom: 'bigburst', shake: 160},
  heavensknuckle: {pal: ['#fffbe0', '#ffd84a', '#c98f12'], charge: 'arm', time: [420, 170, 420], shot: 'fist', boom: 'holy', flash: .25},
  catpunch: {pal: ['#ffffff', '#ffb3cf', '#c95b86'], volley: [3, 70], spread: 4, shot: 'paw', boom: 'pawprint'},
  onibidama: {pal: ['#eaffff', '#79d6ff', '#2a6fe0'], volley: [3, 90], spread: 5, shot: 'wisp', boom: 'spiritfire'},
  beastking: {pal: ['#fff3c4', '#ff9a2a', '#c9541a'], charge: 'arm', time: [420, 160, 420], shot: 'lion', boom: 'bigburst', flash: .2},
  gigadestroyer: {pal: ['#fff3c4', '#ffb53b', '#e0452c'], volley: [2, 120], spread: 4, shot: 'shell', r: 4.5, boom: 'bigburst', shake: 220},
  kaisernail: {pal: ['#e6f6ff', '#79c6ff', '#1f4f9a'], shot: 'darkclaw', boom: 'claw5'},
  shadowwing: {pal: ['#fff6c2', '#ff8a2a', '#c92a1a'], shot: 'bird', boom: 'bigburst', flash: .2},
  flowercannon: {pal: ['#ffffff', '#9ff0a8', '#2f9e5a'], charge: 'arm', time: [460, 200, 420], shot: 'widebeam', boom: 'petals', linger: true},
  hammerspark: {pal: ['#ffffff', '#c8ccd4', '#6e7480'], shot: 'hammer', boom: 'shock', shake: 240},
  celestialarrow: {pal: ['#ffffff', '#fff3c0', '#e6b84a'], charge: 'arm', time: [440, 140, 420], shot: 'lightarrow', boom: 'holy', flash: .25},
  heavensgate: {pal: ['#ffffff', '#fff3c0', '#e6b84a'], charge: 'circle', time: [560, 160, 420], shot: 'glint', boom: 'gate', flash: .3},
  oblivionbird: {pal: ['#ffb08a', '#5a3a6a', '#1f1a2b'], shot: 'bird', boom: 'bigburst', shake: 220},
  nightraid: {pal: ['#ff5a6a', '#6a3a5a', '#2a1a2b'], volley: [6, 45], spread: 4, shot: 'bat', scale: 1, boom: 'scatter'},
  loveserenade: {pal: ['#ffffff', '#ff9fc8', '#e0457a'], shot: 'serenade', boom: 'hearts'},
  // Step 36: moves the user picked. Gaia Force: a great sun crackling over the head, thrown to burst in a dome.
  gaiaforce: {pal: ['#fff6c2', '#ffb53b', '#e0452c'], charge: 'above', time: [720, 140, 440], from: 'above', shot: 'sun', r: 9, zap: true, boom: 'dome', flash: .5, shake: 320},
  darkgaiaforce: {pal: ['#ffb08a', '#c8231a', '#2a0a0a'], charge: 'above', time: [720, 140, 440], from: 'above', shot: 'sun', r: 9, zap: true, boom: 'dome', flash: .35, shake: 320},
  // Taomon's brush: charms written in a magic circle fly spinning and burst into ink with a red seal.
  brushbrandish: {pal: ['#fffbe8', '#c8231a', '#1f1a2b'], charge: 'circle', time: [520, 160, 420], volley: [3, 90], spread: 6, shot: 'talisman', boom: 'ink'},
  // A full barrage of shells; a thousand fists in a blur.
  burstshot: {pal: ['#fff3c4', '#ffb53b', '#5b616c'], volley: [8, 45], spread: 3, shot: 'shell', r: 3.5, boom: 'bigburst', flash: .2, shake: 260},
  thousandfist: {pal: ['#ffffff', '#c8e6ff', '#5a7ab0'], volley: [10, 30], spread: 4, shot: 'fist', boom: 'shock', shake: 160},
  // An ice-bright great sword; spikes of ice burst up where it cuts.
  fenrirsword: {pal: ['#ffffff', '#c7f3ff', '#3a8ad6'], charge: 'arm', time: [480, 160, 420], shot: 'greatsword', boom: 'icespikes', flash: .3},
  // Two thick beams from the back cannons.
  hyperinfinity: {pal: ['#fff3c4', '#ff7a2a', '#c8231a'], charge: 'arm', time: [620, 260, 420], volley: [2, 60], spread: 7, shot: 'widebeam', boom: 'bigburst', linger: true, flash: .45, shake: 300},
  // Living missiles in a long stream (Megadramon and Gigadramon), and a great claw that tears through.
  genocide: {pal: ['#f4ffd0', '#b0e05a', '#5a2a6a'], volley: [6, 60], spread: 5, shot: 'shell', r: 3.5, boom: 'bigburst', shake: 200},
  eraseclaw: {pal: ['#e6ffe0', '#5ad67a', '#1a3a2a'], shot: 'darkclaw', boom: 'claw5', shake: 200},
  // Step 37: five more. Ice orbs raining from the sky that shut the target in ice; a tornado wrapped in fire running
  // along the ground; a dark roar of rings; a spiral atomic beam; five burning fists.
  arcticblizzard: {pal: ['#ffffff', '#c7f3ff', '#59b4ff'], from: 'above', volley: [6, 50], spread: 5, shot: 'orb', r: 3, boom: 'iceblock', flash: .2},
  gaiatornado: {pal: ['#fff6c2', '#ff9a2a', '#c8231a'], time: [460, 200, 420], shot: 'firetornado', r: 8, boom: 'bigburst', flash: .3, shake: 260},
  darkroar: {pal: ['#c9a6ff', '#5a2a8a', '#1a0a2a'], time: [400, 220, 420], shot: 'roar', boom: 'shock', shake: 340},
  atomicray: {pal: ['#ffffff', '#bff3ff', '#2a9ad6'], charge: 'arm', time: [520, 240, 420], shot: 'helixbeam', boom: 'shock', linger: true, flash: .3},
  coronasanctions: {pal: ['#fff6c2', '#ffb53b', '#e0452c'], volley: [5, 45], spread: 4, shot: 'fist', boom: 'bigburst', flash: .2, shake: 200},
};
const sigOf = s => (s && s.sig && SIGS[s.sig]) || null;
// How a hit target reacts (step 23), from the move's element: burn (soot, smoke and embers), freeze (iced over,
// crystals), shock (white flicker, sparks), poison (bubbles), gloom (dark mist), shine (sparkles), wet (drops).
const SIG_REACT = {cocytus: 'freeze', garurucannon: 'freeze', royalsaber: 'shine', sevenheavens: 'shine', starlight: 'burn',
                   gigablaster: 'shock', thornwhip: 'poison', positron: 'burn', infinitycannon: 'burn', ultimatestream: 'wet',
                   izuna: 'shine', gloriousburst: 'burn', hellhowling: 'gloom', holyflame: 'shine', plasmashot: 'shock',
                   graydalpha: 'shine', solblaster: 'burn', darknessclaw: 'gloom', nightmareraid: 'gloom',
                   megaflame: 'burn', foxfire: 'burn', meteorwing: 'burn', electroshocker: 'shock', harpoontorpedo: 'wet',
                   heavensknuckle: 'shine', onibidama: 'burn', beastking: 'burn', gigadestroyer: 'burn', shadowwing: 'burn',
                   hammerspark: 'shock', celestialarrow: 'shine', heavensgate: 'shine', oblivionbird: 'gloom', nightraid: 'gloom',
                   gaiaforce: 'burn', darkgaiaforce: 'gloom', brushbrandish: 'gloom', burstshot: 'burn', thousandfist: 'shock',
                   fenrirsword: 'freeze', hyperinfinity: 'burn', genocide: 'burn', eraseclaw: 'gloom',
                   arcticblizzard: 'freeze', gaiatornado: 'burn', darkroar: 'gloom', atomicray: 'shock', coronasanctions: 'burn'};
const BALL_TICK = 4;   // ms: the ball game's ball moves in these steps (see ballStep)
// The leaning's motes (step 30): vaccine blue, data green, virus purple, free grey. Its word at most every 10 min.
const AURA = {vaccine: '#4f95ff', data: '#36c26f', virus: '#a35cff', free: '#a8a8a8'};
const AURA_SAY_GAP = 600000;
// An evolution (step 30): the build-up before the change, and how long its title shows after it (ms).
const EVOLVE_BUILD = 2400, EVOLVE_REVEAL = 2000;
// A graduation (step 31): the goodbye, each past form's moment, and the rise with its title (ms).
const GRAD_BYE = 1400, GRAD_FORM = 450, GRAD_RISE = 2200;
const REACT_LIFE = 950;
function elementOf(s) {
  if (s.sig) return SIG_REACT[s.sig] || null;
  const t = s.tint, k = s.kind;
  if (['heat', 'lava', 'crimson', 'hell'].includes(t)) return 'burn';
  if (t === 'frost' || (k === 'ice' && !t)) return 'freeze';
  if (t === 'violet' || (k === 'electric' && !t)) return 'shock';
  if (t === 'poison') return 'poison';
  if (t === 'dark' || t === 'black') return 'gloom';
  if (t === 'holy' || (k === 'light' && !t)) return 'shine';
  if (t === 'aqua' || (k === 'water' && !t)) return 'wet';
  if (k === 'fire' && !t) return 'burn';
  return null;
}
// A flame breath is drawn whole from the mouth to its tip, and lingers a moment on a hit like a beam
// (a signature says for itself).
const lingers = s => sigOf(s) ? !!sigOf(s).linger : s.kind === 'beam' || s.kind === 'electric' || s.kind === 'water' || s.form === 'breath';
// Rapid fire: shots after the first leave this far apart (ms).
const BULLETS = 5, BULLET_GAP = 55;
// A fist, drawn in code: knuckles forward (the rows' right end), a thumb along the bottom.
// o outline, f fist, k knuckle crease, h highlight.
const FIST = ['.oooooo.', 'ohhfkfko', 'offfkfko', 'offfkfko', 'ofoooooo', '.offffo.', '..oooo..'];
// Bug enemy drawn in code (11x8, two leg frames)
const BUG = [[
  "...k...k...",
  "....k.k....",
  "..kkkkkkk..",
  ".kwkpppkwk.",
  ".kppprpppk.",
  ".kpprpprpk.",
  "..kpppppk..",
  ".k.k...k.k."], [
  "...k...k...",
  "....k.k....",
  "..kkkkkkk..",
  ".kwkpppkwk.",
  ".kppprpppk.",
  ".kpprpprpk.",
  "..kpppppk..",
  "k..k...k..k"]];
const BUG_C = {k: '#2a2233', w: '#ffffff', p: '#8e5bd6', r: '#ff5a6a'};
// A golden bug (it drops a Digimental fragment; how often comes from the app as S.golden).
const BUG_GOLD = {k: '#6b4a00', w: '#fffbe6', p: '#ffc93a', r: '#ff9a2a'};
// Sparkle colors: the usual white and yellow, and gold only for an armor evolution with a golden
// Digimental (Miracles, Fate; step 16).
const SPARK = ['#ffffff', '#ffd84a'];
const GOLD_SPARK = ['#ffc93a', '#ffe27a', '#fff3b0'];
// Idle activities (issue #5): now and then, from an idle pick (`next()`, about every 3.5 s of idle life),
// one small activity with props drawn in code. The chance per pick and the quiet time after one give on
// average one every ~3 minutes on the desktop (60 s quiet + 1/.03 picks x ~3.5 s) and one every ~70 s in
// the popover, which is open only briefly. Everything runs in the frame loop; nothing ticks without one.
const ACT_CHANCE = {desk: .03, popover: .07};
const ACT_GAP = {desk: 60000, popover: 20000};
// Props, our own pixel art (one character = one prop pixel, scaled with the stage like attacks).
const BOWL = ['.cccccccccc.', 'cwwwwwwwwwwc', 'cWWWWWWWWWWc', '.cWWWWWWWWc.', '..cccccccc..'];
const BOWL_C = {c: '#7d8798', w: '#d6f2ff', W: '#6cc2f0'};
const POT = ['.dddddddddd.', 'dssssssssssd', 'hdggggggggdh', '.dggggggggd.', '.dGggggggGd.', '..dddddddd..'];
const POT_C = {d: '#3b3f4a', s: '#e0903a', g: '#5b616c', G: '#7a808c', h: '#3b3f4a'};
const MEAT = ['..mmmmmmm..', 'BBmMMMMMmBB', 'BbmMMhMMmbB', '..mmmmmmm..'];
const MEAT_C = {m: '#8a4a22', M: '#c96a2e', h: '#e8955a', B: '#fbf6e8', b: '#d9d0bc'};
const LAPTOP = ['.kkkkkkkkk.', '.ksssssssk.', '.ksssssssk.', '.ksssssssk.', '.ksssssssk.', '.kkkkkkkkk.', 'kpppppppppk', '.kkkkkkkkk.'];
const LAPTOP_C = {k: '#3a3f4a', s: '#1e2533', p: '#a7adb8'};
const CODE_C = ['#7cff9a', '#7cc8ff', '#ffd84a', '#ff9fc8'];
const HOLDS = ['#ff5a6a', '#ffc93a', '#59b4ff', '#7cd66b'];

function makeCoin() {
  const c = document.createElement('canvas'); c.width = c.height = 12;
  const x = c.getContext('2d'), im = x.createImageData(12, 12);
  for (let py = 0; py < 12; py++) for (let px = 0; px < 12; px++) {
    const d = Math.hypot(px - 5.5, py - 5.5); if (d > 5.9) continue;
    let col = d > 4.9 ? [107, 67, 0] : d > 3.9 ? [215, 149, 31] : [245, 185, 58];
    if (d <= 3.9 && px + py < 8 && d > 1.5) col = [255, 240, 176];
    if (d <= 3.9 && (px === 5 || px === 6) && py >= 3 && py <= 8) col = [215, 149, 31];
    const i = (py * 12 + px) * 4; im.data[i] = col[0]; im.data[i + 1] = col[1]; im.data[i + 2] = col[2]; im.data[i + 3] = 255;
  }
  x.putImageData(im, 0, 0); return c;
}
function silhouette(src, color) {
  const c = document.createElement('canvas'); c.width = c.height = 64;
  const x = c.getContext('2d'); x.drawImage(src, 0, 0); x.globalCompositeOperation = 'source-in'; x.fillStyle = color; x.fillRect(0, 0, 64, 64); return c;
}
function bboxOf(cv) {
  const d = cv.getContext('2d').getImageData(0, 0, 64, 64).data; let l = 64, t = 64, r = 0, b = 0;
  for (let y = 0; y < 64; y++) for (let x = 0; x < 64; x++) if (d[(y * 64 + x) * 4 + 3] > 0) { l = Math.min(l, x); t = Math.min(t, y); r = Math.max(r, x + 1); b = Math.max(b, y + 1); }
  if (r <= l) return {l: 24, t: 40, r: 40, b: 64};
  return {l, t, r, b};
}
function whenAsset(key, fn) { if (assets[key]) fn(); else (waiting[key] = waiting[key] || []).push(fn); }
// Where a hat sits (step 33): across the middle of the top three rows, then down to the head there (between
// two horns, say, it sits on the head rather than on their tips).
function headOf(img, bb) {
  const d = img.getContext('2d').getImageData(0, 0, 64, 64).data, on = (x, y) => d[(y * 64 + x) * 4 + 3] > 0;
  let lo = 64, hi = -1;
  for (let y = bb.t; y < Math.min(bb.b, bb.t + 3); y++) for (let x = 0; x < 64; x++) {
    if (on(x, y)) { lo = Math.min(lo, x); hi = Math.max(hi, x); }
  }
  const x = hi < 0 ? (bb.l + bb.r) / 2 : (lo + hi + 1) / 2, cx = Math.floor(x);
  let y = bb.t;
  while (y < bb.b - 1 && ![cx - 1, cx, cx + 1].some(k => k >= 0 && k < 64 && on(k, y))) y++;
  return {x, y};
}
async function addSprite(key, src) {
  if (assets[key]) return;
  const im = await new Promise(res => { const i = new Image(); i.onload = () => res(i); i.onerror = () => res(null); i.src = src; });
  if (!im || assets[key]) return;
  const img = document.createElement('canvas'); img.width = img.height = 64;
  const x = img.getContext('2d'); x.imageSmoothingEnabled = false; x.drawImage(im, 0, 0, 64, 64);
  const bb = bboxOf(img);
  assets[key] = {img, sil: [silhouette(img, '#262a36'), silhouette(img, '#f1f3fa'), silhouette(img, '#5b7fd6')], bb, head: headOf(img, bb)};
  const fns = waiting[key] || []; delete waiting[key];
  fns.forEach(f => f());
}

class Pet {
  constructor(cv, o) {
    this.cv = cv; this.ctx = cv.getContext('2d'); Object.assign(this, o);
    this.y = 0; this.facing = -1; this.flipX = 1;
    this.sx = 1; this.sy = 1; this.lean = 0; this.breath = 0; this.sway = 0; this.rot = 0;
    this.parts = []; this.zs = []; this.chip = null; this.flash = 0; this.dim = 0; this.excl = 0;
    this.rings = []; this.banner = null;   // an evolution's ring of light and its title (step 30)
    this.shots = []; this.booms = []; this.bug = null; this.bugIn = rand(8000, 20000);
    this.note = null; this.working = false;   // coding agent: lasting bubble, "busy" dots
    this.later = [];   // what waits for a battle or a Jogress to end (`afterFight`)
    this.joining = null;   // a Jogress from the merge to the end of its evolution (`merge`, `endJoin`)
    this.guest = null; this.guests = [];   // visitors: the one walking through, the ones waiting
    this.stars = []; this.starIn = rand(1500, 4000);   // shooting stars on a meteor shower
    this.loves = []; this.clock = 0; this.touched = 0;  // hearts from a stroke; scene time and the last touch (ms)
    this.motes = []; this.moteIn = 0; this.auraSaid = -1e9;   // the way it leans (step 30): rising motes, its word
    this.act = null; this.actAt = -1e9;   // an idle activity (state 'act') and when the last one ended
    this.resize(); this.x = this.center(); this.enter('idle', {dur: 900});
  }
  canAct() { return ['idle', 'walk', 'turn', 'stretch', 'alert'].includes(this.state); }
  attack() {
    if (this.isEgg()) { if (this.canAct() || this.state === 'wobble') this.enter('wobble', {dur: 700}); return; }
    if (!this.canAct() && this.state !== 'hop' && this.state !== 'eat' && this.state !== 'act') return;
    this.chip = null;
    if (this.bug && !this.bug.dead) this.facing = (this.bug.x + 5) < (this.x + 32) ? -1 : 1;
    const atk = moveOf(this.key);
    this.callout = {text: atk.name + '!', t: 0, life: 1500};
    this.enter('attack', {kind: atk.kind, name: atk.name, form: upForm(atk.kind, atk.form, S.stage, SIGS[atk.sig] ? atk.sig : null), sig: SIGS[atk.sig] ? atk.sig : null, vary: atk.vary});
  }
  // One move's projectile from a Digimon at x (box b, facing f, lifted by lift). Bug attacks and
  // battles both use it, so a move looks the same everywhere.
  shotFrom(kind, x, b, f, line, n = 0, lift = 0, lean = 0, tint = null, stage = S.stage, form = null, sig = null, vary = null) {
    // The size follows the stage of whoever fires (a battle foe passes its own).
    const gy = this.ground() - lift, h = b.b - b.t, st = Math.max(1, stage - 2), z = sizeOf(stage);
    let mx = (f < 0 ? x + b.l : x + b.r) + lean, my = gy - h * .66;
    let speed = 110 + st * 12, r = 3.6 * z, pal = linePal(line) || PAL.fire_agumon;
    // A missile starts slow and speeds up.
    if (kind === 'missile') { my = gy - h * (.5 - n * .12); speed = 110; r = 3 * z; pal = PAL.missile; }
    // Gaia Force forms over the head, kept inside the scene for a tall Digimon.
    if (kind === 'gaia') { r = 9 * gaiaSize(z); mx = x + (b.l + b.r) / 2 + f * 4; my = Math.max(r + 1, gy - h - r); speed = 95; pal = PAL.gaia; }
    if (kind === 'claw') { my = gy - h * .5; speed = 170; r = 6 * z; pal = PAL.claw; }
    if (kind === 'ice') { speed = 135; r = 5 * z; pal = PAL.ice; }
    if (kind === 'bind') { my = gy - h * .55; speed = 210; r = 2.5 * z; pal = PAL.bind; }
    // A punch or charge: a fast shock ahead of the lunge, an impact star where it lands.
    if (kind === 'melee') { my = gy - h * .5; speed = 300; r = 5 * z; pal = PAL.melee; }
    // A beam and a bolt: a line from where they start to their tip, which stays a moment on a hit.
    if (kind === 'beam') { my = gy - h * .62; speed = 460; r = 3 * z; pal = linePal(line) || PAL.beam; }
    if (kind === 'electric') { my = gy - h * .6; speed = 520; r = 3 * z; pal = PAL.electric; }
    // A drifting cloud, rings of a sound or a mind, a small tornado on the ground, a water jet,
    // a twinkling light, a flock, a heart, a crack running along the ground.
    if (kind === 'gas') { my = gy - h * .55; speed = 95; r = 4 * z; pal = PAL.gas; }
    if (kind === 'wave') { my = gy - h * .6; speed = 170; r = 5 * z; pal = PAL.wave; }
    if (kind === 'wind') { mx = x + (b.l + b.r) / 2 + f * (b.r - b.l) * .45; my = gy - 11 + lift; speed = 125; r = 7 * z; pal = PAL.wind; }
    if (kind === 'water') { my = gy - h * .6; speed = 330; r = 3 * z; pal = PAL.water; }
    if (kind === 'light') { my = gy - h * .7; speed = 160; r = 4 * z; pal = PAL.light; }
    if (kind === 'swarm') { my = gy - h * .6; speed = 140; r = 6 * z; pal = PAL.swarm; }
    if (kind === 'heart') { my = gy - h * .6; speed = 130; r = 4 * z; pal = PAL.heart; }
    // Thrown, not fired: it falls under gravity in an arc onto its target (see lob).
    if (kind === 'poop') { my = gy - h * .6; speed = 120; r = 4 * z; pal = PAL.poop; }
    if (kind === 'quake') { mx = x + (b.l + b.r) / 2 + f * (b.r - b.l) * .45; my = gy - 2 + lift; speed = 170; r = 5 * z; pal = PAL.quake; }
    // A form starts, flies and measures its own way (only a form of this shape counts).
    form = upForm(kind, form, stage, sig && SIGS[sig] ? sig : null);
    if (!(form && FORMS[kind] && FORMS[kind].includes(form))) form = null;
    if (form === 'bullets') { my = gy - h * (.52 - (n % 3) * .04); speed = 330; r = 1.5 * z; }
    else if (form === 'bomb') { my = gy - h * .7; speed = 120; r = 3.5 * z; }
    else if (form === 'cannon' && kind === 'missile') { my = gy - h * .55; speed = 230; r = 4 * z; }
    else if (form === 'arrow') { my = gy - h * .6; speed = 380; r = 2 * z; pal = PAL.arrow; }
    else if (form === 'spinner') { my = gy - h * .55; speed = 210; r = 4 * z; pal = PAL.spinner; }
    else if (form === 'breath') { my = gy - h * .62; speed = 300; r = 4 * z; }
    else if (form === 'kick') my = gy - h * .3;
    else if (form === 'tackle') { my = gy - h * .45; speed = 260; r = 7 * z; }
    else if (form === 'bite') { my = gy - h * .6; speed = 340; }
    else if (form === 'spin') { my = gy - h * .5; speed = 240; r = 6 * z; }
    else if (form === 'slash') { my = gy - h * .5; speed = 230; r = 7 * z; }
    else if (form === 'stab') { my = gy - h * .55; speed = 380; r = 3 * z; }
    else if (form === 'crescent') { my = gy - h * .5; speed = 250; r = 10 * z; }
    else if (form === 'storm') { my = gy - h * .5; speed = 320; r = 6 * z; }
    else if (form === 'skyblade') { my = 4 * z; speed = 240; r = 5 * z; }
    // Step 23: electric, ice, beam, wave, gaia and more fire forms.
    else if (form === 'strike') { my = 6 * z; speed = 300; r = 3 * z; }
    else if (form === 'orb') { speed = 180; r = 4 * z; }
    else if (form === 'chain') { r = 3 * z; }
    else if (form === 'shard') { my = gy - h * (.6 - ((n % 3) - 1) * .08); speed = 300; r = 2.5 * z; }
    else if (form === 'blizzard') { speed = 120; r = 6 * z; }
    else if (form === 'pillar') { my = gy - 3 * z + lift; speed = 220; r = 3 * z; }
    else if (form === 'laser') { speed = 600; r = 1.5 * z; }
    else if (form === 'cannon' && kind === 'beam') { speed = 420; r = 5 * z; }
    else if (form === 'multi') { r = 3 * z; }
    else if (form === 'sound') { speed = 150; r = 5 * z; }
    else if (form === 'psychic') { speed = 140; r = 5 * z; }
    else if (form === 'roar') { speed = 190; r = 7 * z; }
    else if (form === 'orbs') { my = gy - h * (.65 - ((n % 3) - 1) * .1); speed = 200; r = 4 * z; }
    else if (form === 'nova') { speed = 420; r = 2 * z; }
    else if (form === 'tornado') { mx = x + (b.l + b.r) / 2 + f * (b.r - b.l) * .45; my = gy - 11 + lift; speed = 130; r = 7 * z; }
    else if (form === 'meteor') { my = 4 * z; speed = 210; r = 4.5 * z; }
    // A combo's later fists come a little higher or lower.
    if (vary === 'combo' && kind === 'melee') my += ((n % 3) - 1) * 3 * z;
    const tinted = !!(tint && PAL['tint_' + tint]);
    if (tinted) pal = PAL['tint_' + tint];
    const G = sig && SIGS[sig];
    if (G) {
      // A signature: its own colors, size and speed; a volley spreads up and down (or round a halo).
      pal = G.pal;
      if (G.r) r = G.r * z;
      speed = {stream: 300, orb: 210, lance: 420, star: 170, vine: 230, widebeam: 480, sword: 320, shell: 230, helixbeam: 440,
               fox: 170, sun: 100, roar: 180, greatsword: 270, darkclaw: 210, bat: 150, needle: 340, torpedo: 200, fist: 260,
               paw: 280, wisp: 150, lion: 220, bird: 200, hammer: 220, lightarrow: 420, glint: 420, serenade: 140, talisman: 190, firetornado: 140}[G.shot] || speed;
      const cnt = G.volley ? G.volley[0] : 1, k = n - (cnt - 1) / 2;
      if (G.from === 'above') { mx = x + (b.l + b.r) / 2 + f * 4; my = Math.max(r + 1, gy - h - r - 2 * z) + k * (G.spread || 0) * z; }
      else if (G.from === 'halo') {
        const a = -Math.PI / 2 + (n / cnt) * TAU;
        mx = x + (b.l + b.r) / 2 + Math.cos(a) * 9 * z; my = Math.max(3 * z, gy - h - 7 * z + Math.sin(a) * 4 * z);
      } else if (G.spread) my += k * G.spread * z;
    }
    const V = !G && vary && VARY[vary] ? vary : null;
    // A claw combo's cuts tilt one way, then the other; a cross's two cuts tilt apart into an X.
    const tilt = V && kind === 'claw' ? (n % 2 ? -1 : 1) * VARY[V].tilt : 0;
    return {kind, form, sig: G ? sig : null, vary: V, tilt, n, tinted, tint: tinted ? tint : null, x: mx, y: my, ox: mx, oy: my, vx: f * speed, vy: 0, r, pal, t: 0, size: z};
  }
  fire(kind, n = 0) {
    const mv = moveOf(this.key), form = mv.kind === kind ? mv.form : null, sig = mv.kind === kind && SIGS[mv.sig] ? mv.sig : null, f = this.facing;
    const g = this.bug, F = this.fight;
    const make = i => {
      const s = this.shotFrom(kind, this.x, this.bb(), f, S.line, i, this.y, this.lean, mv.tint, S.stage, form, sig, mv.kind === kind ? mv.vary : null);
      if (F && F.pending) {
        // A battle: the shot flies at the foe and lands as the app decided.
        const fb = assets[F.foe].bb;
        Object.assign(s, {duel: true, mine: true, hit: F.pending.hit, tx: F.fx + (fb.l + fb.r) / 2, body: fb});
        this.aimAtBody(s);
      } else if (g && !g.dead && Math.sign(g.x + 5 - s.x) === f && !noAim(s)) {
        s.vy = (this.ground() - 4 - s.y) / (Math.abs(g.x + 5 - s.x) / Math.abs(s.vx));
      }
      if ((kind === 'poop' || s.form === 'bomb') && !s.duel) {
        // At a bug in front it comes down on the bug; with nothing to hit it lands 70 px ahead.
        const aim = g && !g.dead && Math.sign(g.x + 5 - s.x) === f;
        this.lob(s, aim ? g.x + 5 - s.x : f * 70, (aim ? this.ground() - 4 : this.ground() - 1) - s.y);
      }
      return s;
    };
    const s = make(n);
    this.shots.push(s);
    // Rapid fire: the rest of the burst waits its turn at the muzzle.
    if (s.form === 'bullets' && n === 0 && !s.sig) for (let i = 1; i < BULLETS; i++) { const b = make(i); b.wait = i * BULLET_GAP; this.shots.push(b); }
    const G = sigOf(s);
    if (G && G.volley && n === 0) for (let i = 1; i < G.volley[0]; i++) { const b = make(i); b.wait = i * G.volley[1]; this.shots.push(b); }
    const FV = !G && FORM_VOLLEY[s.form], V = s.vary && VARY[s.vary];
    if (FV && n === 0) for (let i = 1; i < FV[0]; i++) { const b = make(i); b.wait = i * FV[1]; this.shots.push(b); }
    if (V && n === 0) for (let i = 1; i < V.shots; i++) { const b = make(i); if (V.gap) b.wait = i * V.gap; this.shots.push(b); }
    if (kind === 'missile' && !s.form && !s.sig) this.booms.push({x: s.x, y: s.y, t: 0, r: 2.6 * s.size, pal: PAL.missile, life: 170});   // launch flash
    if (isShell(s)) this.booms.push({x: s.x, y: s.y, t: 0, r: 3.6 * s.size, pal: PAL.tint_smoke, life: 300});   // muzzle smoke
    if (!SOFT.includes(kind)) for (let i = 0; i < Math.round(6 * s.size); i++) this.parts.push({x: s.x, y: s.y, vx: f * rand(10, 40) * s.size, vy: rand(-25, 10), t: 0, life: rand(250, 450), c: s.pal[1], s: wpx(.8, s.size)});
  }
  // In a battle a shot flies at the middle of the other Digimon's body, the way it aims at a bug.
  // Flying level from where it starts, a tall Digimon's shot passed over a short foe's head and
  // Gaia Force (formed over the head) burst in the air. A tornado and a quake run along the ground.
  aimAtBody(s) {
    if (!s.body) return;
    if (s.form === 'strike') { s.ty = this.ground() - (s.body.b - s.body.t) * .5; return; }   // the bolt falls there from its cloud
    if (noAim(s)) return;
    s.ty = this.ground() - (s.body.b - s.body.t) * .5;
    s.vy = (s.ty - s.y) / Math.max(.05, Math.abs(s.tx - s.x) / Math.abs(s.vx));
    if (s.kind === 'poop' || s.form === 'bomb') this.lob(s, s.tx - s.x, s.ty - s.y);
  }
  // A thrown shot: gravity `g` and a start speed that take it `dx` ahead and `dy` lower, rising up to
  // 14 px (times its size) over the straight line on the way, less on a short throw so it never sails
  // over a bug right in front. It keeps falling past the point, so a miss lands on the ground.
  lob(s, dx, dy) {
    const T = Math.max(.05, Math.abs(dx) / Math.abs(s.vx)), H = Math.min(14 * (s.size || 1), Math.abs(dx) * .35);
    s.g = 8 * H / (T * T);
    s.vy = dy / T - 4 * H / T;
  }
  boom(x, y, s) {
    this.impactLayers(x, y, s);
    if (s.kind === 'gaia') this.flash = Math.max(this.flash, .45);
    if (s.kind === 'electric' || s.kind === 'light') this.flash = Math.max(this.flash, .22);
    if (s.kind === 'quake') this.shake = 260;
    if ((s.size || 1) >= 1.7 && HEAVY.includes(s.kind)) this.shake = Math.max(this.shake || 0, 140);
    if (s.form === 'tackle' && (s.size || 1) >= 1.3) this.shake = Math.max(this.shake || 0, 180);
    if (s.form === 'strike') { if (s.duel && s.ty !== undefined) y = s.ty; this.flash = Math.max(this.flash, .3); }
    if (s.form === 'nova') { this.flash = Math.max(this.flash, .3); if ((s.size || 1) >= 1.7) this.shake = Math.max(this.shake || 0, 200); }
    if (s.form === 'roar') this.shake = Math.max(this.shake || 0, 160);
    const G = sigOf(s);
    if (G && G.flash) this.flash = Math.max(this.flash, G.flash);
    if (G && G.shake) this.shake = Math.max(this.shake || 0, G.shake);
    if (s.kind === 'missile' && !G && s.form !== 'bullets' && s.form !== 'arrow' && s.form !== 'spinner') {
      const k = (s.size || 1) * (s.form ? 1.25 : 1);   // a bomb or a cannon shell bursts bigger than a rocket
      this.flash = Math.max(this.flash, .08 * k);
      if (k >= 1.7) this.shake = Math.max(this.shake || 0, 200);   // a Perfect's or Ultimate's missile shakes the scene
      for (let i = 0; i < 8 * k; i++) { const a = rand(0, TAU), sp = rand(25, 70) * k; this.parts.push({x, y, vx: Math.cos(a) * sp, vy: Math.sin(a) * sp - 20, t: 0, life: rand(300, 650), c: Math.random() < .5 ? '#5b616c' : '#ffb53b', s: Math.random() < .5 ? 2 : 1}); }
    }
    // A binding move coils around the target instead of bursting, sized to the target's body.
    const body = s.body, coil = s.kind === 'bind' && body
      ? {y: this.ground() - (body.b - body.t) * .48, rx: (body.r - body.l) * .42, gap: (body.b - body.t) * .17} : {};
    const big = s.form === 'bomb' || isShell(s);
    const formLife = G ? {iceblock: 950, bigburst: 700, cross: 460, holy: 520, starburst: 620, shock: 400, petals: 850, stuck: 440,
                          spiritfire: 620, sunflare: 720, claw5: 540, scatter: 620, pawprint: 520, gate: 900, hearts: 700,
                          dome: 800, ink: 850, icespikes: 900}[G.boom]
      : {bullets: 220, arrow: 360, spinner: 340, bite: 400, kick: 320, tackle: 440, spin: 440, slash: 380, stab: 320,
         crescent: 560, storm: 720, skyblade: 820,
         strike: 380, blizzard: 560, pillar: 900, sound: 620, psychic: 620, nova: 700}[s.form];
    this.booms.push(Object.assign({x, y, t: 0, r: s.r * (s.kind === 'gaia' ? 1.3 : 1), pal: s.pal, kind: s.kind, form: s.form, sig: s.sig, n: s.n, tilt: s.tilt || 0,
                                   dir: Math.sign(s.vx) || 1,
                                   life: formLife || ({bind: 650, melee: 300, gas: 760, wind: 460, quake: 480, light: 440, swarm: 460, heart: 520, missile: 600, poop: 900}[s.kind]) || 320,
                                   size: (s.size || 1) * (big ? 1.25 : 1)}, coil));
    const z = s.size || 1, n = Math.round((s.form === 'bullets' ? 4 : 12) * z);
    if (!['gas', 'wave', 'wind', 'heart', 'swarm'].includes(s.kind)) for (let i = 0; i < n; i++) { const a = TAU * i / n, sp = rand(20, 55) * z; this.parts.push({x, y, vx: Math.cos(a) * sp, vy: Math.sin(a) * sp - 8, t: 0, life: rand(300, 600), c: s.pal[i % 3], s: Math.random() < .4 ? wpx(2, z) : wpx(1, z)}); }
  }
  // Step 35: a Perfect's hit sends out a shockwave ring; an Ultimate's two, with a flash, a shake and debris
  // thrown up. Once per move (the first of a volley or a burst; never per bullet).
  impactLayers(x, y, s) {
    const tier = fxTier(s.size || 1);
    if (!tier || (s.n || 0) > 0 || s.form === 'bullets' || s.form === 'shard') return;
    const c = s.pal[1], c0 = s.pal[0];
    this.rings.push({x, y, t: 0, life: 380, c, R: 16, w: 1.5});
    if (tier < 2) return;
    this.rings.push({x, y, t: -110, life: 520, c: c0, R: 34, w: 2});
    this.flash = Math.max(this.flash, .32);
    this.shake = Math.max(this.shake || 0, 220);
    for (let i = 0; i < 16; i++) {
      const a = rand(Math.PI * 1.05, Math.PI * 1.95), sp = rand(40, 95);
      this.parts.push({x, y, vx: Math.cos(a) * sp, vy: Math.sin(a) * sp, t: 0, life: rand(420, 720), c: i % 3 ? c : '#ffffff', s: i % 4 ? 1 : 2});
    }
  }
  // Step 35: a Perfect or an Ultimate gathers itself before a move (`POWER_UP` ms): specks in the move's colors
  // drawn in, the ground lit under it (`drawPowerUp`), a small crouch.
  powerUp(p, d) {
    this.sy = 1 - .07 * p; this.sx = 1 + .035 * p;
    const tier = d.tier, gap = tier > 1 ? 24 : 50;
    d.pacc = (d.pacc || 0) + 16;
    if (d.pacc < gap) return;
    d.pacc = 0;
    const b = this.bb(), cx = this.x + (b.l + b.r) / 2, cy = this.ground() - (b.b - b.t) * .55, a = rand(0, TAU), r = rand(22, 34) * (tier > 1 ? 1.2 : 1);
    this.parts.push({x: cx + Math.cos(a) * r, y: cy + Math.sin(a) * r * .8, vx: -Math.cos(a) * r * 1.7, vy: -Math.sin(a) * r * 1.4 - 16,
                     t: 0, life: 520, c: d.puPal[Math.random() < .5 ? 1 : 2], s: tier > 1 ? 2 : (Math.random() < .3 ? 2 : 1)});
    if (tier > 1 && Math.random() < .5) {
      // Light rising from the ground around it.
      this.parts.push({x: cx + rand(-16, 16), y: this.ground() - 1, vx: 0, vy: -rand(40, 70), t: 0, life: rand(300, 480), c: d.puPal[0], s: 1});
    }
  }
  // Behind the pet: a pulsing glow round its body and a lit patch of ground; in front of it, near the end, a
  // star of light where the move will leave.
  drawPowerUp(c, cx, gy) {
    const d = this.d, p = Math.min(1, this.t / d.pu), big = d.tier > 1, pulse = .8 + .2 * Math.sin(this.t / 35);
    const b = this.bb(), h = b.b - b.t, cy = gy - this.y - h * .5, RB = (big ? .95 : .75) * Math.max(h, b.r - b.l) * (.7 + .3 * p);
    const halo = c.createRadialGradient(cx, cy, RB * .3, cx, cy, RB);
    halo.addColorStop(0, d.puPal[2]); halo.addColorStop(.6, d.puPal[2]); halo.addColorStop(1, 'rgba(255,255,255,0)');
    c.globalAlpha = (big ? .5 : .3) * p * pulse; c.fillStyle = halo;
    c.beginPath(); c.arc(cx, cy, RB, 0, TAU); c.fill();
    const R = (big ? 30 : 18) * (.6 + .4 * p), g = c.createRadialGradient(cx, gy, 0, cx, gy, R);
    g.addColorStop(0, d.puPal[0]); g.addColorStop(1, 'rgba(255,255,255,0)');
    c.globalAlpha = (big ? .8 : .5) * p * pulse; c.fillStyle = g;
    c.beginPath(); c.ellipse(cx, gy, R, R * .3, 0, 0, TAU); c.fill();
    if (p > .6) {
      const q = (p - .6) / .4, fx = Math.round(this.facing < 0 ? this.x + b.l : this.x + b.r), fy = Math.round(gy - this.y - h * .6), L = Math.round((big ? 9 : 6) * q);
      c.globalAlpha = q;
      c.fillStyle = d.puPal[1]; c.fillRect(fx - L, fy, 2 * L + 1, 1); c.fillRect(fx, fy - L, 1, 2 * L + 1);
      c.fillStyle = '#ffffff'; c.fillRect(fx - 1, fy - 1, 3, 3);
    }
    c.globalAlpha = 1;
  }
  // Now and then a big bug: twice the size, slower, takes three hits and counts as three.
  spawnBug() {
    const fromLeft = Math.random() < .5, big = Math.random() < 1 / 6, sc = big ? 2 : 1;
    const golden = !big && Math.random() < (S.golden || 0);
    this.bug = {x: fromLeft ? -11 * sc - 1 : this.worldW + 1, dir: fromLeft ? 1 : -1, t: 0, dead: false, noticed: false,
                big, sc, hp: big ? 3 : 1, hit: 0, golden};
  }
  // One flier of a flock: two flapping wings and a body, `z` times as big.
  drawFlier(c, x, y, up, pal, z = 1) {
    const W = wpx(3, z), w = wpx(2, z), T = wpx(1, z), u = up * T;
    c.fillStyle = pal[2];
    c.fillRect(x - W - w + T, y - T - u, W, T); c.fillRect(x - w, y - u, w, T);
    c.fillRect(x + w, y - T - u, W, T); c.fillRect(x + T, y - u, w, T);
    c.fillStyle = pal[1]; c.fillRect(x - T, y - T, 2 * T, 2 * T);
  }
  drawHeart(c, x, y, pal, k = 1) {
    const hx = Math.round(x - 3.5 * k), hy = Math.round(y - 3 * k);
    HEART.forEach((row, r) => [...row].forEach((v, col) => {
      if (v === '#') { c.fillStyle = r === 1 && col === 1 ? pal[0] : (r > 2 ? pal[2] : pal[1]); c.fillRect(hx + col * k, hy + r * k, k, k); }
    }));
  }
  drawPoop(c, x, y, pal, k = 1) {
    const px = Math.round(x - 3.5 * k), py = Math.round(y - 3 * k);
    POOP.forEach((row, r) => [...row].forEach((v, col) => {
      if (v === '#') { c.fillStyle = col === row.indexOf('#') ? pal[0] : (r === POOP.length - 1 ? pal[2] : pal[1]); c.fillRect(px + col * k, py + r * k, k, k); }
    }));
  }
  pixLine(c, x0, y0, x1, y1, w, col) {
    const n = Math.max(1, Math.ceil(Math.max(Math.abs(x1 - x0), Math.abs(y1 - y0)))), o = Math.floor(w / 2);
    c.fillStyle = col;
    for (let i = 0; i <= n; i++) c.fillRect(Math.round(x0 + (x1 - x0) * i / n) - o, Math.round(y0 + (y1 - y0) * i / n) - o, w, w);
  }
  pixBall(c, x, y, r, col) {
    c.fillStyle = col; const R = Math.ceil(r), cx = Math.round(x), cy = Math.round(y);
    for (let dy = -R; dy <= R; dy++) { if (Math.abs(dy) > r) continue; const w = Math.floor(Math.sqrt(r * r - dy * dy)); c.fillRect(cx - w, cy + dy, w * 2 + 1, 1); }
  }
  isEgg(k = this.key) { return k.startsWith('egg_'); }
  bb() { return assets[this.key].bb; }
  center() { const b = this.bb(); return this.worldW / 2 - (b.l + b.r) / 2; }
  ground() { return this.worldH - (this.desk ? 4 : 9); }
  resize() {
    // The desktop pet's size (Settings) is its scale: the scene keeps 220 x 90 units at every size.
    this.scale = (this.desk && S.scale) || 2;
    this.cssW = window.innerWidth || 320; this.cssH = window.innerHeight || 168;
    this.worldW = this.cssW / this.scale; this.worldH = this.cssH / this.scale;
    this.cv.style.width = this.cssW + 'px'; this.cv.style.height = this.cssH + 'px';
    this.cv.width = Math.round(this.cssW * DPR); this.cv.height = Math.round(this.cssH * DPR);
    if (this.x !== undefined) this.clampX();
    if (this.act) this.enter('idle');
  }
  clampX() { const b = this.bb(); this.x = Math.max(-b.l + 2, Math.min(this.worldW - b.r - 2, this.x)); }
  // Leaving 'act' for any state (a bug, a battle, a visitor, a grab, sleep, food ...) ends the activity and
  // drops its props with it: they live only in `this.act`, so nothing can be left standing.
  enter(s, d = {}) {
    if (this.act && s !== 'act') { this.act = null; this.actAt = this.clock; }
    this.state = s; this.t = 0; this.d = d; if (s === 'idle' && !d.dur) d.dur = rand(1400, 3400);
  }
  next() {
    const r = Math.random();
    if (this.isEgg()) { r < .45 ? this.enter('wobble', {dur: 900}) : this.enter('idle'); return; }
    // Cared for this stage (step 31): now and then a little happy hop with a heart.
    if (S.cared && Math.random() < .08) {
      const b = this.bb(), cx = this.x + (b.l + b.r) / 2, top = this.ground() - (b.b - b.t);
      this.loves.push({x: cx + rand(-4, 4), y: top + 2, vx: rand(-3, 3), t: 0, life: 1100});
      this.enter('hop', {h: this.hopH * .5, dur: 380}); return;
    }
    // Now and then a word about the habit behind the way it leans (step 30), at most once in AURA_SAY_GAP.
    if (S.auraSay && this.clock - this.auraSaid > AURA_SAY_GAP && Math.random() < .25) {
      this.auraSaid = this.clock; this.callout = {text: S.auraSay, t: 0, life: 2400};
      this.enter('idle', {dur: 2600}); return;
    }
    if (S.mood && Math.random() < .2) {
      const sleepy = S.mood === 'sleepy', ko = S.lang === 'ko';
      this.callout = {text: sleepy ? (ko ? '하암…' : 'Yawn…') : (ko ? '으으…' : 'Ugh…'), t: 0, life: 1400};
      this.enter(sleepy ? 'stretch' : 'idle', {dur: sleepy ? 1400 : 1800});
      return;
    }
    // Left alone a long time on the desktop, it now and then yawns, rarely saying so.
    if (this.bored() && Math.random() < .12) {
      if (Math.random() < .25) this.callout = {text: S.lang === 'ko' ? '심심해…' : 'So bored…', t: 0, life: 1700};
      this.enter('stretch', {dur: 1500});
      return;
    }
    // Staying in place (Settings): no walks; once a battle or a Jogress moved it, it walks back home (where it
    // was last dropped, the middle at first).
    const home = this.home === undefined ? this.center() : this.home;
    if (S.still && Math.abs(this.x - home) > 3) { this.startWalk(home); return; }
    if (this.tryActivity()) return;
    const walk = S.still ? 0 : (this.desk ? .58 : .5) * (S.mood ? .45 : 1);
    if (r < walk) this.startWalk();
    else if (r < walk + .17) { this.facing = -this.facing; this.enter('idle', {dur: rand(900, 1800)}); }
    else if (r < walk + .29) this.enter('stretch', {dur: 1100});
    else if (r < walk + .38) this.enter('hop', {h: this.hopH});
    else this.enter('idle');
  }
  startWalk(to) {
    const b = this.bb(), minX = -b.l + 2, maxX = this.worldW - b.r - 2;
    if (maxX - minX < 8) { this.enter('idle'); return; }
    let tx = this.x;
    if (to !== undefined) tx = Math.max(minX, Math.min(maxX, to));
    else for (let i = 0; i < 10; i++) { tx = rand(minX, maxX); if (Math.abs(tx - this.x) >= Math.min(30, (maxX - minX) / 2)) break; }
    const dir = Math.sign(tx - this.x) || 1;
    if (dir !== this.facing) { this.facing = dir; this.enter('turn', {tx, dir}); }
    else this.enter('walk', {x0: this.x, tx, dir});
  }
  sparkle(cx, cy, n, colors) {
    const cs = colors || SPARK;
    for (let i = 0; i < n; i++) {
      const a = TAU * i / n + rand(-.3, .3), sp = rand(22, 50);
      this.parts.push({x: cx, y: cy, vx: Math.cos(a) * sp, vy: Math.sin(a) * sp - 10, t: 0, life: rand(600, 1000), c: cs[Math.floor(rand(0, cs.length)) % cs.length], s: Math.random() < .5 ? 2 : 1});
    }
  }
  // ---- commands ----
  // A battle plays a result the app already decided (and recorded). Anything that would take the pet's state
  // over while it plays (food, a coding agent's cheer or call, a jump, sleep, an evolution, a graduation) waits
  // for its end and then runs in order: it used to cut the battle off before the result, and a cheer or a happy
  // hop right after a hit looked like a win while the record said a loss (issue #7). A Jogress is held the same
  // way from the merge to the end of its evolution (`joining`); only that evolution is not queued here, it plays
  // right after the merge (see `evolve`).
  afterFight(fn) {
    if (!(this.fight && !this.fight.merge) && !this.joining) return false;
    this.later.push(fn);
    return true;
  }
  // The Jogress is over (its evolution ended, or never came): what waited runs now, after a sleep the app asked for.
  endJoin() {
    if (!this.joining) return;
    this.joining = null;
    if (S.sleeping) this.sleep();
    this.runLater();
  }
  runLater() { const later = this.later; this.later = []; later.forEach(fn => fn()); }
  feed(meat = null) {
    if (this.afterFight(() => this.feed(meat))) return;
    if (this.state === 'evolve' || this.state === 'held' || this.chip) return;
    const b = this.bb(); let side = this.facing;
    const front = s => s < 0 ? this.x + b.l - 14 : this.x + b.r + 2;
    let fx = front(side);
    if (fx < 2 || fx > this.worldW - 14) { side = -side; fx = front(side); }
    fx = Math.max(2, Math.min(this.worldW - 14, fx));
    this.facing = side;
    this.chip = {x: fx, y: -14, vy: 0, landed: false, bites: 0, fromRight: side < 0, shrink: 0};
    if (meat) Object.assign(this.chip, {meat: true, say: meat.say || null, surprise: meat.surprise || null});   // hand-fed (step 25)
    this.enter('eat', {});
  }
  // ---- Hand care (step 25): food and a ball from the user. Nothing is earned; it is only for fun. ----
  // Hearts from its head and a word: what a pat does, for a treat eaten or a ball played with.
  beHappy(text) {
    const b = this.bb(), cx = this.x + (b.l + b.r) / 2, top = this.ground() - (b.b - b.t) - this.y;
    for (let i = 0; i < 4; i++) this.loves.push({x: cx + rand(-9, 9), y: top + rand(0, 6), vx: rand(-5, 5), t: -i * 140, life: 1100});
    if (text) this.callout = {text, t: 0, life: 1500};
  }
  // Surprised by a touch (step 28): "!" over its head, a startled hop and its word (with the point it gave).
  startle(text) {
    this.touch();
    if (this.state === 'sleep') this.wake();
    this.excl = 900;
    if (this.canAct()) this.enter('hop', {h: this.hopH * .9, dur: 420});
    if (text) this.callout = {text, t: 0, life: 1700};
  }
  // Too much in a short while (the app counts): it says so instead.
  refuse(text) {
    if (text) this.callout = {text, t: 0, life: 1500};
    if (this.canAct()) this.enter('wobble', {dur: 600});
  }
  treat(c) {
    this.touch();
    if (c.full) { this.refuse(c.text); return; }
    if (this.isEgg()) { if (this.canAct()) this.enter('wobble', {dur: 700}); return; }
    // Woken up, it eats once it has hopped awake; otherwise right away.
    const meat = {say: c.text, surprise: c.surprise || null};
    if (this.state === 'sleep') { this.wake(); setTimeout(() => this.feed(meat), 500); }
    else this.feed(meat);
  }
  // A ball thrown in from the far side: it runs after it and kicks it about, then is happy.
  toss(c) {
    this.touch();
    if (c.tired) { this.refuse(c.text); return; }
    if (this.afterFight(() => this.toss(c))) return;
    if (this.isEgg() || ['evolve', 'held', 'merge', 'eat'].includes(this.state)) return;
    const P = this.actP(), gy = this.ground(), r = 2 * P + 1, W = this.worldW, b = this.bb();
    const fromRight = this.x + (b.l + b.r) / 2 < W / 2;
    const B = {x: fromRight ? W - r - 2 : r + 2, y: gy - 26 * P, vx: (fromRight ? -1 : 1) * rand(70, 95), vy: -50, r, rot: 0};
    this.chip = null;
    this.act = {kind: 'ball', P, fade: 0, ball: B, kicks: 0, phase: 'chase', pt: 0, kicked: false, thrown: true, say: c.text || null,
                surprise: c.surprise || null};
    this.actAt = this.clock;
    this.enter('act', {});
  }
  // Mid-battle or mid-Jogress it does not lie down: their end puts it to sleep if the app still says so.
  sleep() { if (this.state === 'evolve' || this.state === 'sleep' || this.fight || this.joining) return; this.chip = null; this.enter('sleep', {zacc: 700}); }
  wake() { if (this.state !== 'sleep') return; this.excl = 750; this.enter('hop', {h: this.hopH * .7, dur: 480}); }
  jump() { if (this.afterFight(() => this.jump())) return; if (this.state === 'evolve' || this.state === 'sleep') return; this.chip = null; this.enter('hop', {h: this.hopH}); }
  touch() { this.touched = this.clock; }
  bored() { return this.desk && !S.mood && !S.sleeping && this.clock - this.touched > BORED_AFTER; }
  // Stroked on the desktop: hearts rise from its head; awake and free, it hops a little and may say so.
  pat(text) {
    this.touch();
    const b = this.bb(), cx = this.x + (b.l + b.r) / 2, top = this.ground() - (b.b - b.t) - this.y;
    for (let i = 0; i < 3; i++) this.loves.push({x: cx + rand(-9, 9), y: top + rand(0, 6), vx: rand(-5, 5), t: -i * 140, life: 1100});
    if (this.state === 'sleep' || this.isEgg() || !this.canAct()) return;
    this.enter('hop', {h: this.hopH * .45, dur: 360});
    if (text) this.callout = {text, t: 0, life: 1500};
  }
  notice() { if (this.afterFight(() => this.notice())) return; if (this.state === 'evolve' || this.state === 'held') return; if (this.state === 'sleep') { this.wake(); return; } this.excl = 700; this.jump(); }
  // A coding agent finished: a double hop with sparkles (an egg wobbles instead).
  cheer() {
    if (this.afterFight(() => this.cheer())) return;
    if (this.state === 'evolve' || this.state === 'held') return;
    this.chip = null;
    const b = this.bb();
    this.sparkle(this.x + (b.l + b.r) / 2, this.ground() - 64 + b.t + 4, 12);
    if (this.isEgg()) { this.enter('wobble', {dur: 900}); return; }
    this.enter('hop', {h: this.hopH * 1.2, dur: 560, then: () => this.enter('hop', {h: this.hopH * .6, dur: 420})});
  }
  // Graduation: a big hop, a burst of sparkles and a send-off before it becomes an egg again.
  // A graduation (step 31): a goodbye, the forms it grew through flashing by, then its title and it rises.
  graduate(c = {}) {
    if (this.afterFight(() => this.graduate(c))) return;
    if (this.state === 'evolve') return;
    this.chip = null; this.bug = null; this.note = null;
    if (this.state === 'sleep') this.dim = 0;
    const ko = S.lang === 'ko', path = (c.path || []).filter(k => assets[k]);
    this.callout = {text: c.say || (ko ? '고마웠어! 또 만나!' : 'Thank you! See you again!'), t: 0, life: GRAD_BYE + 200};
    this.beHappy(null);
    this.enter('graduate', {path, title: c.title || (ko ? '졸업 축하해요!' : 'Graduated!'), home: this.key, shown: -1, done: false});
  }
  setAgent(a) {
    this.working = !!a.working; this.note = a.bubble || null;
    if (a.react === 'done') this.cheer();
    else if (a.react === 'waiting') this.notice();
  }
  // Not while evolving, battling or merging (`fight` covers both): 'held' would take over the state that
  // plays them, and a battle grabbed mid-round stopped for good (issue #3). The window still follows the mouse.
  grab() { if (this.state === 'evolve' || this.fight || this.joining) return; this.chip = null; this.excl = 600; this.enter('held', {s: 0, v: 0}); }
  dragMove(dx) { if (this.state === 'held') this.d.v += dx * .004; }
  // `shift` (scene units): how far the app pulled the window back inside the screen. The Digimon keeps
  // its spot on the screen, so it can be dropped at the very edge though the window cannot go past it.
  // Where it lands is its home for "stay in place", and the app keeps it for the next launch.
  drop(shift = 0) {
    if (this.state === 'held') this.enter('hop', {h: 3, dur: 420});
    // Mid-fight both Digimon (and the shots between them) stay where they are in the window; moving only
    // ours would pull it away from the foe. After the fight it walks back home as usual.
    if (this.fight) return;
    this.shiftBy(shift);
  }
  // Moves the Digimon `u` scene units inside the window (the window moved the other way) and keeps the
  // spot as its home; the app saves it for the next launch.
  shiftBy(u) {
    if (u && this.act) this.enter('idle');   // its props stand where they were put
    if (u) { this.x += u; this.clampX(); }
    this.home = this.x;
    post({cmd: 'petHome', offset: this.x - this.center()});
  }
  place(offset) { this.x = this.center() + offset; this.clampX(); this.home = this.x; }
  // `golden`: an armor evolution with a golden Digimental. The same evolution, with a few gold twinkles
  // while it flickers and a gold burst at the change.
  evolve(to, golden, title) {
    // A Jogress's own evolution (the app sends it about 2.2 s after the merge): it plays right after the merge,
    // ahead of anything that waited. A second one before it starts only changes the target, as it would mid-evolution.
    const j = this.joining;
    if (j && j.phase !== 'evolve') {
      j.to = to; j.golden = j.golden || !!golden;
      if (j.phase === 'wait') this.startJoinEvolution();
      return;
    }
    if (j && this.state === 'evolve') { this.d.to = to; this.d.golden = this.d.golden || !!golden; if (title) this.d.title = title; return; }
    if (this.afterFight(() => this.evolve(to, golden, title))) return;
    if (this.state === 'evolve') { this.d.to = to; this.d.golden = this.d.golden || !!golden; if (title) this.d.title = title; return; }
    if (this.key === to) return;
    this.chip = null; this.zs = []; this.callout = null;
    if (this.isEgg(to)) this.bug = null;
    this.enter('evolve', {from: this.key, to, show: false, acc: 0, swapped: false, golden: !!golden, gacc: 0, title: title || null, pacc: 0});
  }
  setNow(key) { if (!assets[key] || this.key === key) return; this.key = key; this.clampX(); }
  // ---- battle (decided by the app; this only plays it) ----
  duel(c) {
    // A battle waits for a Jogress or an evolution to finish: it used to cut them short (a practice battle pressed
    // right as the Digimon evolved), and they would not show the look the battle is fought with.
    if (this.joining || this.state === 'evolve') { this.later.push(() => this.duel(c)); return; }
    if (this.isEgg() || !assets[c.foe]) return;
    this.bug = null; this.chip = null; this.callout = null; this.note = null; this.guest = null;
    const W = this.worldW, onLeft = this.x + 32 < W / 2;
    this.x = onLeft ? W * .25 - 32 : W * .75 - 32; this.clampX();
    this.facing = onLeft ? 1 : -1;
    this.fight = {foe: c.foe, stage: c.foeStage || S.stage, rounds: c.rounds || [], won: !!c.won, i: 0, t: -650, fx: onLeft ? W * .75 - 32 : W * .25 - 32,
                  dir: onLeft ? -1 : 1, alpha: 0, hurt: 0, foeHurt: 0, lunge: 0, done: 0, pending: null};
    this.enter('duel', {});
  }
  updateDuel(dt) {
    const F = this.fight;
    F.t += dt; F.alpha = F.done > 1900 ? Math.max(0, F.alpha - dt / 450) : Math.min(1, F.alpha + dt / 350);
    F.hurt = Math.max(0, F.hurt - dt); F.foeHurt = Math.max(0, F.foeHurt - dt); F.lunge = Math.max(0, (F.lunge || 0) - dt);
    if (F.done) {
      F.done += dt;
      if (F.won && F.done < 900) this.y = Math.abs(Math.sin(F.done / 900 * Math.PI * 2)) * 8;
      if (F.done > 2500) { this.fight = null; if (S.sleeping) this.sleep(); else this.enter('idle', {dur: 900}); this.runLater(); }
      return;
    }
    if (F.t < 0) return;
    if (F.i < F.rounds.length) {
      const r = F.rounds[F.i++];
      F.t = -850;
      if (r.a === 'me') {
        // The pet's own attack (wind-up, the move's shape); `fire` aims it at the foe.
        const atk = moveOf(this.key);
        F.pending = {hit: !!r.hit};
        this.callout = {text: atk.name + '!', t: 0, life: 800};
        this.enter('attack', {kind: atk.kind, name: atk.name, form: upForm(atk.kind, atk.form, S.stage, SIGS[atk.sig] ? atk.sig : null), sig: SIGS[atk.sig] ? atk.sig : null, vary: atk.vary});
      } else {
        const fb = assets[F.foe].bb, mb = this.bb();
        const fm = moveOf(F.foe);
        const make = i => {
          const sh = this.shotFrom(fm.kind, F.fx, fb, F.dir, '', i, 0, 0, fm.tint, F.stage, fm.form, SIGS[fm.sig] ? fm.sig : null, fm.vary);
          Object.assign(sh, {duel: true, mine: false, hit: !!r.hit, tx: this.x + (mb.l + mb.r) / 2, body: mb});
          this.aimAtBody(sh);
          return sh;
        };
        const s = make(0);
        this.shots.push(s);
        if (s.form === 'bullets' && !s.sig) for (let i = 1; i < BULLETS; i++) { const b = make(i); b.wait = i * BULLET_GAP; this.shots.push(b); }
        const G = sigOf(s);
        if (G && G.volley) for (let i = 1; i < G.volley[0]; i++) { const b = make(i); b.wait = i * G.volley[1]; this.shots.push(b); }
        const FV = !G && FORM_VOLLEY[s.form], V = s.vary && VARY[s.vary];
        if (FV) for (let i = 1; i < FV[0]; i++) { const b = make(i); b.wait = i * FV[1]; this.shots.push(b); }
        if (V) for (let i = 1; i < V.shots; i++) { const b = make(i); if (V.gap) b.wait = i * V.gap; this.shots.push(b); }
        if (isShell(s) && !s.sig) this.booms.push({x: s.x, y: s.y, t: 0, r: 3.6 * s.size, pal: PAL.tint_smoke, life: 300});
        if (fm.kind === 'missile' && !s.form && !s.sig) {
          const s2 = this.shotFrom('missile', F.fx, fb, F.dir, '', 1, 0, 0, fm.tint, F.stage);
          Object.assign(s2, {duel: true, mine: false, hit: !!r.hit, tx: s.tx, body: mb, x: s2.x - F.dir * 14 * s2.size});
          this.aimAtBody(s2);
          this.shots.push(s2);
          this.booms.push({x: s.x, y: s.y, t: 0, r: 2.6 * s.size, pal: PAL.missile, life: 170});
        }
        F.lunge = 260;
      }
    } else if (!this.shots.some(s => s.duel)) {
      const ko = S.lang === 'ko';
      F.done = 1;
      post({cmd: 'battleDone'});   // the app shows the result only now (it was told before the battle played)
      this.callout = {text: F.won ? (ko ? '이겼다!' : 'Won!') : (ko ? '졌다…' : 'Lost…'), t: 0, life: 2300};
    }
  }
  // ---- Jogress (merged with a friend's Digimon; the app sends the evolution right after) ----
  merge(c) {
    // A Jogress arriving mid-battle waits for the battle's result; its evolution, sent later, queues behind it.
    if (this.fight && !this.fight.merge) { this.later.push(() => this.merge(c)); return; }
    if (this.isEgg() || !assets[c.partner]) return;
    this.joining = {phase: 'merge', to: null, golden: false, waited: 0};
    this.bug = null; this.chip = null; this.note = null; this.shots = []; this.guest = null;
    const W = this.worldW, onLeft = this.x + 32 < W / 2;
    this.x = onLeft ? W * .25 - 32 : W * .75 - 32; this.clampX();
    this.facing = onLeft ? 1 : -1;
    this.fight = {foe: c.partner, merge: true, fx: onLeft ? W * .75 - 32 : W * .25 - 32, dir: onLeft ? -1 : 1,
                  alpha: 0, hurt: 0, foeHurt: 0, lunge: 0, done: 0, won: false, rounds: [], white: false};
    this.callout = {text: S.lang === 'ko' ? '합체 진화!' : 'Jogress!', t: 0, life: 1900};
    this.enter('merge', {x0: this.x, fx0: this.fight.fx});
  }
  updateMerge(dt) {
    const F = this.fight, d = this.d, t = this.t;
    // The flash empties `fight`; the merge still stands for a moment after it (`t > 2300` below). Before, the next
    // frame ended it here, so that ending never ran and a Jogress ended at its flash.
    if (!F && !d.flashed) { this.enter('idle', {dur: 600}); return; }
    if (F) this.mergeTogether(F, d, t);
    if (t > 2300) {
      // The evolution comes from the app; if it is already here it plays now, otherwise it is awaited (`updateJoin`).
      if (this.joining && this.joining.to) this.startJoinEvolution();
      else { this.enter('idle', {dur: 4000}); if (this.joining) this.joining.phase = 'wait'; }
    }
  }
  mergeTogether(F, d, t) {
    // The friend's Digimon fades in, both walk to the middle, glow white faster and faster, then one flash.
    F.alpha = Math.min(1, t / 400);
    const mid = this.worldW / 2 - 32, k = Math.min(1, Math.max(0, (t - 450) / 900)), e = k * k * (3 - 2 * k);
    this.x = d.x0 + (mid - this.facing * 9 - d.x0) * e;
    F.fx = d.fx0 + (mid + this.facing * 9 - d.fx0) * e;
    if (k > 0 && k < 1) this.y = Math.abs(Math.sin(t / 85)) * 2;
    if (t > 1350) {
      const iv = Math.max(35, 190 - (t - 1350) / 4);
      F.white = d.white = Math.floor((t - 1350) / iv) % 2 === 0;
    }
    if (t > 2000 && !d.flashed) {
      d.flashed = true; this.flash = 1; this.fight = null; d.white = false;
      const b = this.bb(); this.sparkle(this.x + (b.l + b.r) / 2, this.ground() - 64 + (b.t + b.b) / 2, 24);
    }
  }
  startJoinEvolution() {
    const j = this.joining;
    j.phase = 'evolve';
    if (this.key === j.to || !assets[j.to]) { this.endJoin(); return; }
    this.chip = null; this.zs = [];
    this.enter('evolve', {from: this.key, to: j.to, show: false, acc: 0, swapped: false, golden: j.golden, gacc: 0});
  }
  // Ends the Jogress when its evolution has played, when it never comes (the app sends none if the sprite failed),
  // or when something still took the merge over: what waited must run rather than never.
  updateJoin(dt) {
    const j = this.joining;
    if (!j) return;
    if (j.phase === 'wait') { j.waited += dt; if (j.waited > 3000) this.endJoin(); }
    else if (j.phase === 'evolve' && this.state !== 'evolve') this.endJoin();
    else if (j.phase === 'merge' && this.state !== 'merge') this.endJoin();
  }
  // ---- visitors (the app decides who comes and when; this walks them in, says hello, walks them out) ----
  // A visitor moves on its own, so it also comes by while the pet sleeps (it just looks and leaves).
  visit(c) { if (assets[c.visitor]) this.guests.push(c); }
  updateGuest(dt) {
    if (!this.guest) {
      if (!this.guests.length || this.fight || this.joining || this.state === 'evolve' || this.state === 'held') return;
      const c = this.guests.shift(), A = assets[c.visitor];
      if (!A) return;
      const W = this.worldW, b = this.bb(), gb = A.bb, fromRight = this.x + (b.l + b.r) / 2 < W / 2;
      // A huge or a tiny visitor (step 37) keeps its distance by its drawn width.
      const sc = c.scale || 1, extra = (gb.r - gb.l) * (sc - 1) / 2;
      const x0 = fromRight ? W + 2 - gb.l + extra : -gb.r - 2 - extra;
      const stop = fromRight ? Math.min(W - gb.r - 4 - extra, this.x + b.r + 12 - gb.l + extra) : Math.max(4 - gb.l + extra, this.x + b.l - 12 - gb.r - extra);
      // A rare visitor or one never seen before arrives in a sparkle.
      this.guest = {key: c.visitor, greet: c.greet || '', rare: (!!c.tier && c.tier !== 'common') || !!c.fresh, x: x0, x0, to: stop,
                    dir: fromRight ? -1 : 1, t: 0, phase: 'in', alpha: 0, y: 0, gift: !!c.gift, giftText: c.giftText || '',
                    sc, crown: c.size || null};
      if (c.size) this.guest.rare = true;   // a crowned one arrives in a sparkle too
      return;
    }
    const G = this.guest, speed = 30;
    G.t += dt; G.y = 0;
    if (G.phase === 'greet') {
      if (!G.greeted) { G.greeted = true; this.greet(G); }
      if (G.t > 500 && G.t < 1000) G.y = 6 * Math.sin(Math.PI * (G.t - 500) / 500);   // a hop hello
      if (G.gift && !G.gave && G.t > 1900) { G.gave = true; this.leaveGift(G); }
      if (G.t > 3200) {
        const gb = assets[G.key].bb;
        G.dir = -G.dir; G.x0 = G.x; G.to = G.dir === 1 ? this.worldW + 2 - gb.l : -gb.r - 2; G.phase = 'out'; G.t = 0;
      }
      return;
    }
    const dur = Math.max(1, Math.abs(G.to - G.x0) / speed * 1000), p = Math.min(1, G.t / dur);
    G.x = G.x0 + (G.to - G.x0) * p;
    G.y = 1.4 * Math.abs(Math.sin(G.t / 150));
    if (G.phase === 'in') {
      G.alpha = Math.min(1, G.t / 500);
      if (p >= 1) { G.phase = 'greet'; G.t = 0; }
    } else {
      if (p > .7) G.alpha = Math.max(0, 1 - (p - .7) / .3);
      if (p >= 1) this.guest = null;
    }
  }
  // A visitor leaves a Digimental fragment: a golden twinkle at its feet, and the pet notices.
  leaveGift(G) {
    const gb = assets[G.key].bb, x = G.x + (gb.l + gb.r) / 2, y = this.ground() - 3;
    this.sparkle(x, y, 14);
    for (let i = 0; i < 6; i++) this.parts.push({x, y, vx: rand(-14, 14), vy: rand(-36, -18), t: 0, life: rand(500, 800), c: Math.random() < .5 ? '#ffc93a' : '#fff3b0', s: 2});
    if (G.giftText && this.state !== 'sleep' && !this.isEgg()) this.callout = {text: G.giftText, t: 0, life: 1500};
  }
  greet(G) {
    const gb = assets[G.key].bb;
    if (G.rare) this.sparkle(G.x + (gb.l + gb.r) / 2, this.ground() - 64 + (gb.t + gb.b) / 2, 18);
    if (this.state === 'sleep' || this.isEgg() || !(this.canAct() || this.state === 'hop' || this.state === 'act')) return;
    const b = this.bb();
    this.facing = (G.x + (gb.l + gb.r) / 2) < (this.x + (b.l + b.r) / 2) ? -1 : 1;
    if (G.greet) this.callout = {text: G.greet, t: 0, life: 1800};
    this.enter('hop', {h: this.hopH});
  }
  drawGuest(c, gy, dark) {
    const G = this.guest, A = G && assets[G.key];
    if (!A) return;
    const bb = A.bb, cx = G.x + (bb.l + bb.r) / 2;
    c.globalAlpha = G.alpha;
    c.fillStyle = this.desk ? 'rgba(0,0,0,.22)' : (dark ? 'rgba(0,0,0,.35)' : 'rgba(60,50,30,.13)');
    const sc = G.sc || 1;
    c.beginPath(); c.ellipse(cx, gy + .5, (bb.r - bb.l) * .39 * sc, (this.desk ? 2 : 2.4) * Math.min(1.3, sc), 0, 0, TAU); c.fill();
    c.save(); c.translate(cx, gy - G.y); c.scale((G.dir === 1 ? -1 : 1) * sc, sc);
    c.drawImage(A.img, -(bb.l + bb.r) / 2, -bb.b, 64, 64);
    c.restore();
    if (G.crown) {
      // A gold crown over a huge one, a silver one over a tiny one (step 37).
      const top = Math.round(gy - G.y - (bb.b - bb.t) * sc - 6), x = Math.round(cx) - 3;
      const rows = ['#..#..#', '#######', '#.###.#', '#######'], col = G.crown === 'giant' ? ['#ffd84a', '#c9971a'] : ['#e6eaf0', '#8a94a3'];
      rows.forEach((row, r) => [...row].forEach((v, k) => { if (v === '#') { c.fillStyle = r === 0 || r === 3 ? col[1] : col[0]; c.fillRect(x + k, top + r, 1, 1); } }));
    }
    c.globalAlpha = 1;
  }
  // Shooting stars on a meteor shower (the popover's sky only; the desk pet stays plain).
  updateStars(dt) {
    this.stars = this.stars.filter(st => { st.t += dt; st.x += st.vx * dt / 1000; st.y += st.vy * dt / 1000; return st.t < st.life; });
    if (S.fortune !== 'meteor' || this.desk) return;
    this.starIn -= dt;
    if (this.starIn <= 0) {
      this.starIn = rand(2500, 6500);
      this.stars.push({x: rand(this.worldW * .3, this.worldW + 10), y: rand(2, this.worldH * .3), vx: -rand(110, 160), vy: rand(35, 55), t: 0, life: rand(500, 800)});
    }
  }
  // ---- Move forms (finer variants of melee, claw, fire and missile) ----
  // The pose of a form's wind-up ('charge', p 0..1) or strike ('release'); false: the shape's usual pose.
  formPose(fm, phase, p, f) {
    if (phase === 'charge') {
      if (fm === 'tackle') { this.sy = 1 - .14 * p; this.sx = 1 + .08 * p; this.lean = -f * 4.5 * p; return true; }
      if (fm === 'kick') { this.sy = 1 - .12 * p; this.lean = -f * 1.5 * p; return true; }
      if (fm === 'stab') { this.lean = -f * 2.5 * p; this.sx = 1 + .04 * p; return true; }
      if (fm === 'bite') { this.lean = -f * 1.5 * p; this.sy = 1 + .05 * p; return true; }
      if (fm === 'crescent') { this.lean = -f * 3.5 * p; this.sy = 1 - .08 * p; this.sx = 1 + .06 * p; return true; }
      if (fm === 'skyblade') { this.sy = 1 + .09 * p; this.sx = 1 - .04 * p; this.y = 2.5 * p; return true; }
      if (fm === 'storm') { this.lean = -f * 2 * p; this.sx = 1 + .05 * p; return true; }
      return false;
    }
    if (fm === 'tackle') {
      // The whole body throws itself forward, kicking up dust.
      this.lean = f * (-4.5 + 28 * Math.sin(Math.PI / 2 * p)); this.sx = 1.12; this.sy = .92;
      if (Math.random() < .5) { const b = this.bb(); this.parts.push({x: this.x + (b.l + b.r) / 2 - f * 8, y: this.ground() - 1, vx: -f * rand(10, 30), vy: rand(-18, -6), t: 0, life: rand(250, 420), c: '#c8b48a', s: 1}); }
      return true;
    }
    if (fm === 'kick') { this.lean = f * 7 * p; this.y = 4 * Math.sin(Math.PI * p); this.sx = 1.06; return true; }
    if (fm === 'spin') { this.sx = Math.cos(TAU * p); this.lean = f * 4 * p; return true; }   // a quick turn on the spot
    if (fm === 'bite') { this.lean = f * (-1.5 + 10 * p); this.sy = 1.05 - .1 * p; return true; }
    if (fm === 'stab') { this.lean = f * (-2.5 + 11 * Math.sin(Math.PI / 2 * p)); this.sx = 1.06; return true; }
    if (fm === 'slash') { this.lean = f * (-1.2 + 8 * p); this.sx = 1.1; this.sy = .95; return true; }
    if (fm === 'crescent') { this.lean = f * (-3.5 + 14 * p); this.sx = 1.12; this.sy = .93; return true; }
    if (fm === 'skyblade') { this.y = 2.5 * (1 - p); this.sy = 1.09 - .14 * p; this.lean = f * 3 * p; return true; }
    if (fm === 'storm') { this.lean = f * (3 + 5 * Math.sin(Math.PI * 4 * p)); this.sx = 1.08; this.sy = .96; return true; }
    return false;
  }
  // Each form's own trail while it flies.
  formTrail(s, back) {
    const z = s.size || 1;
    if (s.form === 'bomb' && Math.random() < .7) this.parts.push({x: s.x + rand(-1, 1), y: s.y - s.r - 1, vx: rand(-8, 8), vy: rand(-18, -6), t: 0, life: rand(150, 260), c: Math.random() < .5 ? '#ffd84a' : '#ff7a2a', s: 1});
    if (isShell(s) && Math.random() < .6) this.parts.push({x: s.x + back * s.r, y: s.y + rand(-1, 1) * z, vx: back * rand(3, 9), vy: rand(-6, -1), t: 0, life: rand(300, 520), c: Math.random() < .5 ? '#d5d9df' : '#9aa0aa', s: wpx(1.5, z)});
    if (s.form === 'breath') for (let i = 0; i < Math.ceil(z); i++) if (Math.random() < .7) this.parts.push({x: s.x + rand(-2, 2) * z, y: s.y + rand(-s.r, s.r) * .6, vx: s.vx * .06, vy: rand(-22, -8), t: 0, life: rand(180, 320), c: s.pal[Math.random() < .5 ? 0 : 1], s: wpx(1, z)});
    if (s.form === 'crescent') for (let i = 0; i < 2; i++) this.parts.push({x: s.x + back * s.r * .4, y: s.y + rand(-s.r, s.r) * .9, vx: back * rand(8, 20), vy: rand(-8, 8), t: 0, life: rand(200, 340), c: s.pal[i ? 1 : 0], s: wpx(1, z)});
    if (s.form === 'skyblade' && Math.random() < .8) this.parts.push({x: s.x - Math.sign(s.vx) * rand(2, 8) * z, y: s.y - rand(2, 10) * z, vx: 0, vy: -rand(4, 14), t: 0, life: rand(200, 360), c: Math.random() < .5 ? '#ffffff' : s.pal[0], s: 1});
    if (s.form === 'spin' || s.form === 'slash' || s.form === 'storm') if (Math.random() < .4) this.parts.push({x: s.x + back * s.r * .6, y: s.y + rand(-s.r, s.r) * .6, vx: back * rand(4, 12), vy: rand(-6, 6), t: 0, life: rand(160, 280), c: s.pal[0], s: wpx(1, z)});
  }
  // A flame (or frost, or holy fire) stream from the mouth, widening and flickering toward its tip.
  drawStream(c, s, z) {
    const dx = s.x - s.ox, dy = s.y - s.oy, len = Math.hypot(dx, dy) || 1, step = Math.max(1.5, 2 * z);
    c.globalAlpha = s.hold !== undefined ? Math.max(0, s.hold / 220) : 1;
    for (const layer of [[1, 2], [.68, 1], [.34, 0]]) {
      for (let i = 0; i <= len; i += step) {
        const k = i / len, rr = (1 + (s.r - 1) * k) * (.85 + .15 * Math.sin(i * .7 - s.t / 30)) * layer[0];
        const wob = Math.sin(i / (5 * z) - s.t / 45) * 1.2 * z * k;
        this.pixBall(c, s.ox + dx * k, s.oy + dy * k + wob, Math.max(.6, rr), s.pal[layer[1]]);
      }
    }
    c.globalAlpha = 1;
  }
  // A form's projectile. True when drawn.
  drawFormShot(c, s, z, back) {
    const dir = -back || 1, T = wpx(1, z), x = Math.round(s.x), y = Math.round(s.y);
    const fade = s.hold !== undefined ? Math.max(0, s.hold / 220) : 1, pal = s.pal;
    // Step 23 forms.
    switch (s.form) {
      case 'strike': {
        // A dark thundercloud riding along the top of the scene, sparking underneath.
        this.pixBall(c, x - 3 * z, y, 3 * z, '#5b616c'); this.pixBall(c, x + 3 * z, y, 3.4 * z, '#5b616c'); this.pixBall(c, x, y - 1.5 * z, 3.6 * z, '#3b3f4a');
        if (Math.floor(s.t / 70) % 2) { c.fillStyle = pal[1]; c.fillRect(x - T, y + 3 * z, T, 2 * T); c.fillRect(x + 2 * z, y + 3 * z, T, T); }
        return true;
      }
      case 'orb': {
        c.globalAlpha = .35; this.pixBall(c, x, y, s.r * 1.5, pal[2]); c.globalAlpha = 1;
        this.pixBall(c, x, y, s.r, pal[2]); this.pixBall(c, x, y, s.r * .65, pal[1]); this.pixBall(c, x, y, s.r * .3, pal[0]);
        for (let k = 0; k < 4; k++) {
          const a = k * TAU / 4 + s.t / 60, j = Math.sin(s.t / 20 + k) * 1.5 * z;
          this.pixLine(c, x + Math.cos(a) * s.r, y + Math.sin(a) * s.r, x + Math.cos(a + .4) * (s.r + 4 * z) + j, y + Math.sin(a + .4) * (s.r + 4 * z), T, pal[1]);
        }
        return true;
      }
      case 'chain': {
        // Three jagged bolts at once, fanning toward the tip.
        c.globalAlpha = fade;
        for (let b = -1; b <= 1; b++) {
          const tx = s.x, ty = s.y + b * 5 * z, oy = s.oy + b * 2 * z, dx = tx - s.ox, dy = ty - oy, len = Math.hypot(dx, dy) || 1, nx = -dy / len, ny = dx / len;
          let px = s.ox, py = oy;
          for (let i = 6; i <= len; i += 6) {
            const j = i >= len - 3 ? 0 : rand(-3, 3) * z, qx = s.ox + dx * i / len + nx * j, qy = oy + dy * i / len + ny * j;
            this.pixLine(c, px, py, qx, qy, wpx(b ? 1 : 2, z), b ? pal[1] : pal[2]); px = qx; py = qy;
          }
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'shard': {
        // An icicle, point first.
        const L = Math.round(9 * z), H = Math.max(2, Math.round(2.6 * z));
        c.save(); c.translate(x, y); c.rotate(Math.atan2(s.vy, s.vx));
        for (let i = 0; i < L; i++) {
          const w = Math.max(1, Math.round(H * (1 - i / L) * 1.4));
          c.fillStyle = pal[2]; c.fillRect(-L / 2 + i, -w / 2 - .5, 1, w + 1);
          c.fillStyle = i % 3 ? pal[1] : pal[0]; c.fillRect(-L / 2 + i, -w / 2, 1, w);
        }
        c.restore();
        return true;
      }
      case 'blizzard': {
        c.globalAlpha = .55; this.pixBall(c, x, y, s.r, pal[1]); this.pixBall(c, x - dir * 3 * z, y + z, s.r * .7, pal[2]); c.globalAlpha = 1;
        for (let k = 0; k < 12; k++) {
          const a = k * 2.1 + s.t / 120, rr = (2 + (k % 4) * 2) * z;
          c.fillStyle = k % 3 ? '#ffffff' : pal[0]; c.fillRect(Math.round(x + Math.cos(a) * rr * 1.3), Math.round(y + Math.sin(a) * rr), T, T);
        }
        return true;
      }
      case 'pillar': {
        // Frost creeping along the ground toward the target.
        if (s.kind !== 'ice') return false;
        const len = Math.abs(s.x - s.ox);
        for (let i = 0; i < len; i += 3) { c.fillStyle = (i / 3) % 2 ? pal[1] : '#ffffff'; c.fillRect(Math.round(s.ox + dir * i), y + (((i / 3) % 3) ? 0 : -T), T, T); }
        this.pixBall(c, x, y - z, 1.8 * z, pal[1]); this.pixBall(c, x, y - z, z, '#ffffff');
        return true;
      }
      case 'laser': case 'multi': case 'cannon': {
        if (s.kind !== 'beam') break;
        c.globalAlpha = fade;
        if (s.form === 'laser') {
          this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(1.5, z), pal[1]); this.pixLine(c, s.ox, s.oy, s.x, s.y, 1, pal[0]);
          c.fillStyle = pal[0]; c.fillRect(x - T, y, 3 * T, T); c.fillRect(x, y - T, T, 3 * T);
        } else if (s.form === 'multi') {
          for (let b = -1; b <= 1; b++) {
            this.pixLine(c, s.ox, s.oy + b * 4 * z, s.x, s.y + b * 2 * z, wpx(3, z), pal[2]);
            this.pixLine(c, s.ox, s.oy + b * 4 * z, s.x, s.y + b * 2 * z, wpx(1, z), pal[0]);
          }
        } else {
          this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(9, z), pal[2]); this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(5, z), pal[1]);
          this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(2, z), pal[0]);
          this.pixBall(c, s.ox, s.oy, 5 * z, pal[1]); this.pixBall(c, s.ox, s.oy, 3 * z, pal[0]);
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'sound': {
        // Three notes bobbing along.
        const P = wpx(1.4, z);
        for (let k = 0; k < 3; k++) {
          const nx = x - dir * k * 6 * z, ny = y + Math.sin(s.t / 90 + k * 1.7) * 3 * z - 2 * z;
          NOTE.forEach((row, r) => [...row].forEach((v, q) => { if (v === '#') { c.fillStyle = k % 2 ? pal[2] : pal[1]; c.fillRect(Math.round(nx + q * P), Math.round(ny + r * P), P, P); } }));
        }
        return true;
      }
      case 'psychic': {
        // Rings pulsing round a bright eye.
        for (let i = 0; i < 3; i++) {
          const R = (3 + i * 3 + Math.sin(s.t / 70 - i) * z) * z;
          for (let a = 0; a < TAU; a += .5 / Math.max(1, R)) { c.fillStyle = i % 2 ? pal[1] : pal[2]; c.fillRect(Math.round(x + Math.cos(a) * R * .7), Math.round(y + Math.sin(a) * R), T, T); }
        }
        this.pixBall(c, x, y, 1.6 * z, pal[0]);
        return true;
      }
      case 'roar': {
        const D = wpx(2, z);
        for (let i = 0; i < 4; i++) {
          const R = (5 + i * 4 + Math.min(6, s.t / 90)) * z, cx0 = s.x - dir * i * 4 * z;
          c.fillStyle = i % 2 ? pal[1] : pal[2];
          for (let a = -1.15; a <= 1.15; a += .07 / z) c.fillRect(Math.round(cx0 + dir * Math.cos(a) * R * .5), Math.round(s.y + Math.sin(a) * R), D, D);
        }
        return true;
      }
      case 'orbs': {
        this.pixBall(c, x, y, s.r, pal[2]); this.pixBall(c, x, y, s.r * .7, pal[1]); this.pixBall(c, x, y, s.r * .35, pal[0]);
        return true;
      }
      case 'nova': {
        // Hardly anything flies: a glint, then the blast at the target.
        c.fillStyle = pal[0]; c.fillRect(x - T, y, 3 * T, T); c.fillRect(x, y - T, T, 3 * T);
        return true;
      }
      case 'tornado': {
        // A whirl of fire, wide at the top: each band dark at its edges, bright where it turns toward us.
        const B = wpx(2, z);
        for (let k = 0; k < 12; k++) {
          const w = (3 + k * 1.3) * z, yy = s.y + 9 - k * 2 * z, sway = Math.sin(s.t / 90 + k * .5) * z;
          const front = ((s.t / 40 + k * 3) % w) - w / 2;
          c.fillStyle = pal[2]; c.fillRect(Math.round(s.x - w / 2 + sway), Math.round(yy), Math.round(w), B);
          c.fillStyle = pal[1]; c.fillRect(Math.round(s.x - w * .3 + sway), Math.round(yy), Math.round(w * .6), B);
          c.fillStyle = pal[0]; c.fillRect(Math.round(s.x + front * .5 + sway), Math.round(yy), Math.max(1, Math.round(w * .2)), B);
        }
        return true;
      }
      case 'meteor': {
        // A fireball falling from the sky with a streak behind it.
        const vl = Math.hypot(s.vx, s.vy) || 1, ux = -s.vx / vl, uy = -s.vy / vl;
        for (let k = 6; k >= 1; k--) this.pixBall(c, x + ux * k * 2.2 * z, y + uy * k * 2.2 * z, s.r * (1 - k / 8), k % 2 ? pal[1] : pal[2]);
        this.pixBall(c, x, y, s.r, pal[2]); this.pixBall(c, x, y, s.r * .65, pal[1]); this.pixBall(c, x, y, s.r * .3, pal[0]);
        return true;
      }
    }
    if (s.form === 'bullets') {
      // A short tracer pointing where it flies.
      const L = Math.round(5 * z);
      c.save(); c.translate(x, y); c.rotate(Math.atan2(s.vy, s.vx));
      c.fillStyle = s.pal[2]; c.fillRect(-L, -T, L, T * 2);
      c.fillStyle = s.pal[1]; c.fillRect(-L + T, -Math.ceil(T / 2), L, T);
      c.fillStyle = s.pal[0]; c.fillRect(0, -Math.ceil(T / 2), T * 2, T);
      c.restore();
      return true;
    }
    if (s.form === 'bomb') {
      // A round black bomb with a shine and a sparkling fuse (the tint colors the spark).
      this.pixBall(c, x, y, s.r, '#2b2f38'); this.pixBall(c, x - s.r * .3, y - s.r * .3, s.r * .32, '#7a808c');
      c.fillStyle = '#8a7a5a'; c.fillRect(x, y - Math.round(s.r) - T * 2, T, T * 2);
      c.fillStyle = Math.floor(s.t / 60) % 2 ? s.pal[0] : s.pal[1]; c.fillRect(x - T, y - Math.round(s.r) - T * 3, T * 2, T * 2);
      return true;
    }
    if (isShell(s)) {
      // A heavy shell with a short streak behind it.
      c.fillStyle = 'rgba(160,166,176,.55)';
      for (let k = -1; k <= 1; k++) c.fillRect(Math.round(x + back * (s.r + 2 * z) - (back < 0 ? 6 * z : 0)), y + k * Math.round(s.r * .5), Math.round(6 * z), T);
      this.pixBall(c, x, y, s.r, s.tinted ? s.pal[2] : '#3b3f4a'); this.pixBall(c, x, y, s.r * .72, s.tinted ? s.pal[1] : '#5b616c');
      this.pixBall(c, x - s.r * .3, y - s.r * .3, s.r * .28, s.tinted ? s.pal[0] : '#9aa0aa');
      return true;
    }
    if (s.form === 'arrow') {
      // Point first: a head, a shaft and fletching, turned along its flight.
      const L = Math.round(11 * z);
      c.save(); c.translate(x, y); c.rotate(Math.atan2(s.vy, s.vx));
      c.fillStyle = s.pal[2]; c.fillRect(-L, -Math.floor(T / 2), L, T);
      c.fillStyle = s.pal[1]; c.fillRect(-L, -T * 2, T * 3, T); c.fillRect(-L, T, T * 3, T);
      c.fillStyle = s.pal[0];
      for (let i = 0; i < 3; i++) c.fillRect(i * T, -Math.floor(T / 2) - (2 - i) * T, T, T * (1 + 2 * (2 - i)));   // a head that narrows to its point
      c.restore();
      return true;
    }
    if (s.form === 'spinner') {
      // A four-bladed spinning star.
      const a0 = s.t / 35, R = s.r + z;
      for (let k = 0; k < 4; k++) {
        const a = a0 + k * TAU / 4;
        for (let i = 1; i <= R; i += .5) {
          c.fillStyle = i > R * .7 ? s.pal[1] : s.pal[2];
          c.fillRect(Math.round(x + Math.cos(a) * i - Math.sin(a) * i * .25), Math.round(y + Math.sin(a) * i + Math.cos(a) * i * .25), T, T);
        }
      }
      this.pixBall(c, x, y, s.r * .38, s.pal[2]);
      return true;
    }
    if (s.form === 'breath') { this.drawStream(c, s, z); return true; }
    if (s.form === 'punch') {
      // A fist flying knuckles first, with speed lines behind.
      const P = Math.max(1, Math.round(1.1 * z)), w = FIST[0].length * P, h = FIST.length * P, L = Math.round(6 * z);
      const col = {o: s.pal[2], f: s.pal[1], k: s.pal[2], h: s.pal[0]};
      c.fillStyle = s.pal[1];
      for (let k = -1; k <= 1; k++) c.fillRect(Math.round(x + back * (w / 2 + 2 * z + Math.abs(k) * 2 * z) - (back < 0 ? L : 0)), y + k * Math.round(2 * z), L, T);
      FIST.forEach((row, r) => [...row].forEach((v, k) => {
        if (v === '.') return;
        c.fillStyle = col[v];
        c.fillRect(Math.round(x - w / 2 + (dir > 0 ? k : row.length - 1 - k) * P), Math.round(y - h / 2 + r * P), P, P);
      }));
      return true;
    }
    if (s.form === 'kick' || s.form === 'tackle') {
      // A crescent swoosh: low and small for a kick, tall with speed lines for a charge.
      const R = (s.form === 'kick' ? 7 : 10) * z, TT = wpx(2, z);
      for (let a = -1.15; a <= 1.15; a += .07 / z) {
        const w = Math.max(1, Math.round(TT * (1 - Math.abs(a) / 1.3)));
        c.fillStyle = Math.abs(a) < .5 ? s.pal[0] : s.pal[1];
        c.fillRect(Math.round(x + dir * Math.cos(a) * R * .55) - (dir < 0 ? w - 1 : 0), Math.round(y + Math.sin(a) * R), w, T);
      }
      if (s.form === 'tackle') {
        c.fillStyle = s.pal[2];
        for (let k = -2; k <= 2; k++) c.fillRect(Math.round(x + back * (4 + Math.abs(k) * 2) * z - (back < 0 ? 7 * z : 0)), Math.round(y + k * 3 * z), Math.round(7 * z), T);
      }
      return true;
    }
    if (s.form === 'bite') {
      // Two fangs snapping as they lunge: white, outlined so they show on any sky.
      const open = (1 + Math.sin(s.t / 30)) * 1.5 * z + z, F = Math.max(3, Math.round(4 * z));
      for (const sg of [-1, 1]) for (let r = 0; r < F; r++) {
        const w = Math.max(1, Math.round((F - r) * .8)), yy = Math.round(y + sg * (open + F - r)) - (sg < 0 ? 1 : 0);
        c.fillStyle = '#8a8f99'; c.fillRect(Math.round(x - w / 2) - 1, yy, w + 2, 1);
        c.fillStyle = '#ffffff'; c.fillRect(Math.round(x - w / 2), yy, w, 1);
      }
      return true;
    }
    if (s.form === 'spin') {
      // A whirling disc of three solid spiral arms around a bright core.
      for (let k = 0; k < 3; k++) for (let i = 0; i < 24; i++) {
        const a = s.t / 45 + k * TAU / 3 + i * .19, rr = i * .3 * z;
        c.fillStyle = i < 8 ? s.pal[0] : i < 16 ? s.pal[1] : s.pal[2];
        c.fillRect(Math.round(x + Math.cos(a) * rr), Math.round(y + Math.sin(a) * rr * .8), T, T);
      }
      return true;
    }
    if (s.form === 'slash') {
      // One big crescent blade, thickest in the middle.
      const R = s.r + 2 * z, TT = wpx(3, z);
      for (let a = -1.2; a <= 1.2; a += .06 / z) {
        const w = Math.max(1, Math.round(TT * (1 - Math.abs(a) / 1.25)));
        const px = Math.round(x + dir * Math.cos(a) * R * .5), py = Math.round(y + Math.sin(a) * R);
        c.fillStyle = s.pal[2]; c.fillRect(px - (dir < 0 ? w : 0) - dir * T, py, w + T, T);
        c.fillStyle = s.pal[0]; c.fillRect(px - (dir < 0 ? w - 1 : 0), py, w, T);
      }
      return true;
    }
    if (s.form === 'crescent' || s.form === 'storm') {
      // A huge crescent wave with two fading afterimages behind it (step 35); a storm's is smaller, doubled.
      const R = s.r + 2 * z, TT = wpx(s.form === 'crescent' ? 4 : 3, z), copies = s.form === 'crescent' ? [[0, 1], [7, .4], [14, .18]] : [[0, 1], [5, .5]];
      for (const [off, al] of copies.reverse()) {
        c.globalAlpha = al;
        for (const tilt of s.form === 'storm' ? [-.35, .35] : [0]) for (let a = -1.25; a <= 1.25; a += .05 / z) {
          const w = Math.max(1, Math.round(TT * (1 - Math.abs(a) / 1.3)));
          const px = Math.round(x - dir * off * z + dir * Math.cos(a + tilt) * R * .5), py = Math.round(y + Math.sin(a + tilt) * R);
          c.fillStyle = s.pal[2]; c.fillRect(px - (dir < 0 ? w : 0) - dir * T, py, w + T, T);
          c.fillStyle = off ? s.pal[1] : s.pal[0]; c.fillRect(px - (dir < 0 ? w - 1 : 0), py, w, T);
        }
      }
      c.globalAlpha = 1;
      return true;
    }
    if (s.form === 'skyblade') {
      // A giant sword falling point first along its path, a crossguard and a hilt (step 35).
      const sp = Math.hypot(s.vx, s.vy) || 1, ux = s.vx / sp, uy = s.vy / sp, nx = -uy, ny = ux, L = Math.round(22 * z);
      for (let i = 0; i < L; i++) {
        const k = i / L, w = Math.max(1, Math.round(2.2 * z * Math.min(1, k * 4))), px = x - ux * i, py = y - uy * i;
        for (let j = -w; j <= w; j++) {
          c.fillStyle = Math.abs(j) === w ? s.pal[2] : j === 0 ? '#ffffff' : s.pal[0];
          c.fillRect(Math.round(px + nx * j * .5), Math.round(py + ny * j * .5), T, T);
        }
      }
      const gx = x - ux * L, gyy = y - uy * L, G = Math.round(6 * z);
      for (let j = -G; j <= G; j++) { c.fillStyle = '#c9a227'; c.fillRect(Math.round(gx + nx * j * .5), Math.round(gyy + ny * j * .5), T, T); }
      for (let i = 1; i < Math.round(6 * z); i++) { c.fillStyle = i % 2 ? '#6b4a2a' : '#8a6238'; c.fillRect(Math.round(gx - ux * i), Math.round(gyy - uy * i), T, T); }
      return true;
    }
    if (s.form === 'stab') {
      // A thin thrust streak with a sharp tip.
      const L = Math.round(14 * z);
      for (let i = 0; i < L; i++) {
        const k = i / L, px = Math.round(x + back * i);
        c.fillStyle = s.pal[1]; c.fillRect(px, y - Math.ceil(T * (1 - k)), 1, Math.max(1, Math.ceil(T * 2 * (1 - k))));
        c.fillStyle = s.pal[0]; c.fillRect(px, y, 1, 1);
      }
      c.fillStyle = s.pal[0]; c.fillRect(x + dir * T, y, T, T);
      return true;
    }
    return false;
  }
  // A form's impact. True when drawn; false leaves the shape's own impact (a bomb's or a shell's burst,
  // a flame breath's fireball).
  drawFormBoom(c, b, bp, z) {
    const T = wpx(1, z), x = Math.round(b.x), y = Math.round(b.y), dir = b.dir || 1;
    const fade = 1 - bp * bp, pal = b.pal;
    switch (b.form) {
      case 'strike': {
        // The bolt falling from the cloud onto the target, branching, then a burst where it lands.
        c.globalAlpha = fade;
        let px = x, py = 2 * z;
        while (py < y) {
          const ny = Math.min(y, py + 5 * z), nx = ny >= y ? x : x + Math.sin(py * 1.7 + b.t / 30) * 3 * z;
          this.pixLine(c, px, py, nx, ny, wpx(2.5, z), pal[2]); this.pixLine(c, px, py, nx, ny, T, pal[0]);
          if (Math.floor(py / (5 * z)) % 3 === 1) this.pixLine(c, nx, ny, nx + dir * 4 * z, ny + 3 * z, T, pal[1]);
          px = nx; py = ny;
        }
        this.pixBall(c, x, y, (2 + 4 * Math.min(1, bp * 3)) * z, pal[1]); this.pixBall(c, x, y, 1.5 * z, pal[0]);
        c.globalAlpha = 1;
        return true;
      }
      case 'blizzard': {
        c.globalAlpha = fade;
        for (let k = 0; k < 14; k++) {
          const a = k * TAU / 14 + .3, d = (2 + bp * 14) * z * (1 + (k % 3) * .2);
          c.fillStyle = k % 3 ? '#ffffff' : pal[1]; c.fillRect(Math.round(x + Math.cos(a) * d), Math.round(y + Math.sin(a) * d * .7 + bp * 4 * z), T, T);
        }
        c.globalAlpha = .4 * fade; this.pixBall(c, x, y, (3 + 6 * bp) * z, pal[1]);
        c.globalAlpha = 1;
        return true;
      }
      case 'pillar': {
        if (b.kind !== 'ice') return false;
        // Ice spikes shooting up from the ground at the target, then shattering.
        const gy0 = this.ground(), grow = Math.min(1, bp / .25);
        c.globalAlpha = bp < .7 ? 1 : (1 - bp) / .3;
        for (const [ox, hh] of [[-5, 9], [0, 14], [5, 8]]) {
          const H = hh * z * grow, W = 3.5 * z;
          for (let i = 0; i < H; i++) {
            const w = Math.max(1, Math.round(W * (1 - i / Math.max(1, H)))), bx = Math.round(x + ox * z - w / 2), by = Math.round(gy0 - i);
            c.fillStyle = pal[2]; c.fillRect(bx, by, w, 1); c.fillStyle = pal[1]; c.fillRect(bx + 1, by, Math.max(1, w - 2), 1);
            if (i % 4 === 0) { c.fillStyle = '#ffffff'; c.fillRect(bx + 1, by, 1, 1); }
          }
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'sound': {
        c.globalAlpha = fade;
        for (let k = 0; k < 5; k++) {
          const a = k * TAU / 5 + .4, d = (2 + bp * 12) * z, nx = x + Math.cos(a) * d, ny = y + Math.sin(a) * d - bp * 4 * z;
          NOTE.forEach((row, r) => [...row].forEach((v, q) => { if (v === '#') { const P = wpx(1.4, z); c.fillStyle = k % 2 ? pal[2] : pal[1]; c.fillRect(Math.round(nx + q * P), Math.round(ny + r * P), P, P); } }));
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'psychic': {
        c.globalAlpha = fade;
        for (let i = 0; i < 3; i++) {
          const R = (2 + (bp * 3 + i * .5) % 1.5 * 10) * z;
          for (let a = 0; a < TAU; a += .6 / Math.max(1, R)) { c.fillStyle = i % 2 ? pal[1] : pal[2]; c.fillRect(Math.round(x + Math.cos(a) * R), Math.round(y + Math.sin(a) * R * .7), T, T); }
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'nova': {
        const R = (4 + 12 * Math.min(1, bp * 2.2)) * z;
        c.globalAlpha = Math.max(0, 1 - bp);
        this.pixBall(c, x, y, R, pal[2]); this.pixBall(c, x, y, R * .72, pal[1]); this.pixBall(c, x, y, R * .4, pal[0]);
        for (let a = 0; a < TAU; a += .9 / R) { c.fillStyle = pal[1]; c.fillRect(Math.round(x + Math.cos(a) * R * 1.25), Math.round(y + Math.sin(a) * R * 1.25 * .8), T, T); }
        c.globalAlpha = 1;
        return true;
      }
    }
    if (b.form === 'bullets') {
      c.globalAlpha = 1 - bp;
      this.pixBall(c, x, y, (1 + 2.2 * Math.min(1, bp * 3)) * z, b.pal[1]); this.pixBall(c, x, y, (.6 + z * .8) * (1 - bp), b.pal[0]);
      c.globalAlpha = 1;
      return true;
    }
    if (b.form === 'arrow' || b.form === 'stab') {
      // Stuck in (an arrow) or run through (a thrust): a line through the target and a spark.
      const L = Math.round((b.form === 'arrow' ? 7 : 16) * z), grow = Math.min(1, bp * 4);
      c.globalAlpha = fade;
      for (let i = 0; i < L * grow; i++) {
        c.fillStyle = b.form === 'arrow' ? b.pal[2] : (i % 3 ? b.pal[1] : b.pal[0]);
        c.fillRect(x - dir * Math.round(b.form === 'arrow' ? i : i - L * .35), y, 1, T);
      }
      for (let a = 0; a < 6; a++) {
        const ang = a * TAU / 6 + .5, R = (2 + 5 * Math.min(1, bp * 2.5)) * z;
        c.fillStyle = b.pal[1]; c.fillRect(Math.round(x + Math.cos(ang) * R), Math.round(y + Math.sin(ang) * R), T, T);
      }
      c.globalAlpha = 1;
      return true;
    }
    if (b.form === 'spinner') {
      // Sparks flung round as the blade bites.
      c.globalAlpha = fade;
      for (let a = 0; a < 8; a++) {
        const ang = a * TAU / 8 + bp * 4, R0 = 2 * z, R = (3 + 8 * Math.min(1, bp * 2)) * z;
        for (let i = R0; i < R; i++) { c.fillStyle = i < R * .6 ? b.pal[1] : b.pal[2]; c.fillRect(Math.round(x + Math.cos(ang) * i), Math.round(y + Math.sin(ang) * i * .7), T, T); }
      }
      c.globalAlpha = 1;
      return true;
    }
    if (b.form === 'bite') {
      // Jaws: an upper and a lower row of teeth closing on the target, then a little star.
      const gap = (1 - Math.min(1, bp * 2.6)) * 9 * z + z, W = Math.round(14 * z), tw = Math.max(2, Math.round(3 * z));
      c.globalAlpha = fade;
      for (const sg of [-1, 1]) {
        for (let i = 0; i < W; i += tw) for (let r = 0; r < tw; r++) {
          const w = Math.max(1, tw - r * 2 + 1);
          c.fillStyle = r === 0 ? '#c8ccd4' : '#ffffff';
          c.fillRect(Math.round(x - W / 2 + i + (tw - w) / 2), Math.round(y + sg * (gap + tw - r)) - (sg < 0 ? 1 : 0), w, 1);
        }
      }
      if (bp > .4) { const R = (2 + 6 * (bp - .4)) * z; c.fillStyle = b.pal[1]; for (let a = 0; a < 8; a++) c.fillRect(Math.round(x + Math.cos(a * TAU / 8) * R), Math.round(y + Math.sin(a * TAU / 8) * R), T, T); }
      c.globalAlpha = 1;
      return true;
    }
    if (b.form === 'kick' || b.form === 'tackle' || b.form === 'punch') {
      // The impact star, with a swoosh (kick), a ring rolling out (charge) or bigger spikes (punch).
      const big = b.form === 'tackle' ? 1.35 : b.form === 'punch' ? 1.15 : .85;
      const R = (4 + 10 * Math.min(1, bp * 2.4)) * z * big, C = wpx(3, z);
      c.globalAlpha = fade;
      for (let a = 0; a < 8; a++) {
        const ang = a * TAU / 8 + .2, len = a % 2 ? R * .55 : R;
        for (let i = 2; i < len; i++) { c.fillStyle = i < len * .5 ? b.pal[0] : b.pal[1]; c.fillRect(Math.round(x + Math.cos(ang) * i), Math.round(y + Math.sin(ang) * i), T, T); }
      }
      c.fillStyle = b.pal[0]; c.fillRect(x - Math.floor(C / 2), y - Math.floor(C / 2), C, C);
      if (b.form === 'tackle') {
        const RR = (6 + 14 * bp) * z;
        for (let a = 0; a < TAU; a += .9 / RR) { c.fillStyle = b.pal[2]; c.fillRect(Math.round(x + Math.cos(a) * RR), Math.round(y + Math.sin(a) * RR * .75), T, T); }
      }
      if (b.form === 'kick') {
        const RR = 9 * z;
        for (let a = -1; a <= 1; a += .08 / z) { c.fillStyle = b.pal[1]; c.fillRect(Math.round(x - dir * 3 * z + dir * Math.cos(a) * RR * .5), Math.round(y + Math.sin(a) * RR), T, T); }
      }
      c.globalAlpha = 1;
      return true;
    }
    if (b.form === 'spin') {
      // A swirl unwinding outward.
      c.globalAlpha = fade;
      for (let k = 0; k < 3; k++) for (let i = 0; i < 26; i++) {
        const a = bp * 6 + k * TAU / 3 + i * .2, rr = (i * .32 + bp * 8) * z;
        c.fillStyle = i < 9 ? b.pal[1] : b.pal[2];
        c.fillRect(Math.round(x + Math.cos(a) * rr), Math.round(y + Math.sin(a) * rr * .8), T, T);
      }
      c.globalAlpha = 1;
      return true;
    }
    if (b.form === 'crescent') {
      // Two long cuts crossing in an X over the target, opening fast (step 35).
      const L = 17 * z * Math.min(1, bp * 3.5), TT = wpx(3, z);
      c.globalAlpha = fade;
      for (const sg of [1, -1]) for (let i = -L; i <= L; i += .5) {
        const px = Math.round(x + dir * i), py = Math.round(y - sg * i), w = Math.max(1, Math.round(TT * (1 - Math.abs(i) / (L + 1))));
        c.fillStyle = b.pal[2]; c.fillRect(px - 2, py, w + 4, 1);
        c.fillStyle = b.pal[1]; c.fillRect(px - 1, py, w + 2, 1);
        c.fillStyle = sg > 0 ? '#ffffff' : b.pal[0]; c.fillRect(px, py, w, 1);
      }
      c.globalAlpha = 1;
      return true;
    }
    if (b.form === 'storm') {
      // Five quick cuts at different angles, one after another (step 35).
      const angles = [.9, -.7, .2, -1.2, .55], TT = wpx(3, z);
      angles.forEach((ang, i) => {
        const start = i * .12, q = (bp - start) / .45;
        if (q <= 0 || q >= 1) return;
        const L = 13 * z * Math.min(1, q * 4), ox = ((i % 3) - 1) * 3 * z, oy = ((i % 2) * 2 - 1) * 2 * z;
        c.globalAlpha = 1 - q * q;
        for (let k = -L; k <= L; k += .5) {
          const px = Math.round(x + ox + Math.cos(ang) * k * dir), py = Math.round(y + oy + Math.sin(ang) * k), w = Math.max(1, Math.round(TT * (1 - Math.abs(k) / (L + 1))));
          c.fillStyle = b.pal[2]; c.fillRect(px - 2, py, w + 4, 1);
          c.fillStyle = b.pal[1]; c.fillRect(px - 1, py, w + 2, 1);
          c.fillStyle = '#ffffff'; c.fillRect(px, py, w, 1);
        }
      });
      c.globalAlpha = 1;
      return true;
    }
    if (b.form === 'skyblade') {
      // The sword stands in the ground where it fell, in a column of light, then fades (step 35).
      const gy = this.ground(), L = Math.round(20 * z), sink = Math.round(4 * z), top = gy + sink - L;
      c.globalAlpha = (1 - bp) * .45;
      c.fillStyle = b.pal[0]; c.fillRect(x - Math.round(3 * z), 0, Math.round(6 * z), gy);
      c.globalAlpha = bp > .7 ? (1 - bp) / .3 : 1;
      for (let yy = top; yy < gy; yy++) {
        const w = Math.max(1, Math.round(2.2 * z * Math.min(1, (yy - top) / (L * .25) + .2)));
        c.fillStyle = b.pal[2]; c.fillRect(x - w, yy, 2 * w + 1, 1);
        c.fillStyle = b.pal[0]; c.fillRect(x - w + 1, yy, Math.max(1, 2 * w - 1), 1);
        c.fillStyle = '#ffffff'; c.fillRect(x, yy, 1, 1);
      }
      c.fillStyle = '#c9a227'; c.fillRect(x - Math.round(6 * z), top, Math.round(12 * z) + 1, wpx(1, z));
      c.fillStyle = '#6b4a2a'; c.fillRect(x - wpx(1, z), top - Math.round(5 * z), wpx(2, z), Math.round(5 * z));
      c.globalAlpha = 1;
      return true;
    }
    if (b.form === 'slash') {
      // One long diagonal cut across the target, drawn fast and fading, with sparks along it.
      const L = 11 * z * Math.min(1, bp * 4), TT = wpx(2, z);
      c.globalAlpha = fade;
      for (let i = -L; i <= L; i += .5) {
        const px = Math.round(x + dir * i), py = Math.round(y - i), w = Math.max(1, Math.round(TT * (1 - Math.abs(i) / (L + 1))));
        c.fillStyle = b.pal[1]; c.fillRect(px - 1, py, w + 2, 1);
        c.fillStyle = b.pal[0]; c.fillRect(px, py, w, 1);
      }
      c.globalAlpha = 1;
      return true;
    }
    return false;
  }
  // ---- Signature moves (step 21) ----
  // What gathers before a signature is released: light at the mouth or arm, a sphere over the head,
  // the halo of orbs, or a magic circle in front.
  drawSigCharge(c, bb, gy, hgt, cx) {
    const G = SIGS[this.d.sig], tm = G.time || TIMING[this.d.kind] || TIMING.fire, p = Math.min(1, this.t / tm[0]);
    const z = sizeOf(S.stage), f = this.facing, pal = G.pal, front = f < 0 ? this.x + bb.l + this.lean : this.x + bb.r + this.lean;
    if (G.charge === 'mouth' || G.charge === 'arm') {
      const bx = front, by = gy - this.y - hgt * (G.charge === 'mouth' ? .62 : .5);
      const r = (1 + (G.charge === 'arm' ? 5 : 4) * p + Math.sin(this.t / 25) * .5 * p) * z;
      for (let i = 0; i < 6; i++) {   // motes drawn in from around it
        const a = i * TAU / 6 + this.t / 90, d = (1 - p) * 14 * z + r;
        c.fillStyle = pal[i % 2 ? 1 : 0]; c.fillRect(Math.round(bx + Math.cos(a) * d), Math.round(by + Math.sin(a) * d), wpx(1, z), wpx(1, z));
      }
      this.pixBall(c, bx, by, r, pal[2]); this.pixBall(c, bx, by, r * .6, pal[1]); this.pixBall(c, bx, by, r * .3, pal[0]);
    } else if (G.charge === 'above') {
      const r = (G.r || 8) * z * easeIO(p), bx = cx + f * 4, by = Math.max(r + 1, gy - this.y - hgt - r - 2 * z);
      if (r > .8) { this.pixBall(c, bx, by, r, pal[2]); this.pixBall(c, bx, by, r * .72, pal[1]); this.pixBall(c, bx, by, r * .4, pal[0]); }
    } else if (G.charge === 'halo') {
      const cnt = G.volley ? G.volley[0] : 1, shown = Math.ceil(p * cnt), r = (G.r || 3) * z;
      for (let n = 0; n < shown; n++) {
        const a = -Math.PI / 2 + (n / cnt) * TAU, ox = cx + Math.cos(a) * 9 * z, oy = Math.max(3 * z, gy - this.y - hgt - 7 * z + Math.sin(a) * 4 * z);
        this.pixBall(c, ox, oy, r, pal[2]); this.pixBall(c, ox, oy, r * .55, pal[0]);
      }
    } else if (G.charge === 'circle') {
      // A magic circle standing in front, turning as it opens.
      const R = 10 * z * easeIO(p), mx = front + f * 6 * z, my = gy - this.y - hgt * .5, T = wpx(1, z);
      for (let a = 0; a < TAU; a += .5 / Math.max(1, R)) {
        c.fillStyle = pal[2]; c.fillRect(Math.round(mx + Math.cos(a) * R * .35), Math.round(my + Math.sin(a) * R), T, T);
        c.fillStyle = pal[1]; c.fillRect(Math.round(mx + Math.cos(a) * R * .22), Math.round(my + Math.sin(a) * R * .62), T, T);
      }
      for (let k = 0; k < 6; k++) {
        const a = k * TAU / 6 + this.t / 160;
        c.fillStyle = pal[0]; c.fillRect(Math.round(mx + Math.cos(a) * R * .35), Math.round(my + Math.sin(a) * R), wpx(2, z), wpx(2, z));
      }
    }
  }
  sigTrail(s, back) {
    const G = SIGS[s.sig], z = s.size || 1, P = (c, life) => ({t: 0, life, c, s: wpx(1, z)});
    if (G.shot === 'stream') {
      for (let i = 0; i < Math.ceil(z); i++) if (Math.random() < .7) this.parts.push(Object.assign(P(s.pal[Math.random() < .5 ? 0 : 1], rand(180, 320)), {x: s.x + rand(-2, 2) * z, y: s.y + rand(-s.r, s.r) * .6, vx: s.vx * .06, vy: G.frost ? rand(-6, 6) : rand(-22, -8)}));
      if ((G.frost || G.glitter) && Math.random() < .5) this.parts.push(Object.assign(P('#ffffff', rand(300, 520)), {x: s.ox + (s.x - s.ox) * Math.random(), y: s.oy + (s.y - s.oy) * Math.random() + rand(-3, 3) * z, vx: 0, vy: G.frost ? rand(4, 12) : rand(-10, -3)}));
    } else if (G.shot === 'star' || G.shot === 'sun' || G.shot === 'orb' || G.shot === 'fox') {
      if (Math.random() < .8) this.parts.push(Object.assign(P(s.pal[Math.floor(rand(0, 3))], rand(260, 480)), {x: s.x + back * rand(1, 6) * z, y: s.y + rand(-3, 3) * z, vx: back * rand(4, 14), vy: rand(-8, 8)}));
    } else if (G.shot === 'firetornado') {
      // Embers thrown off the spinning fire (step 37).
      for (let i = 0; i < 2; i++) if (Math.random() < .7) this.parts.push(Object.assign(P(s.pal[Math.floor(rand(0, 3))], rand(260, 460)), {x: s.x + rand(-s.r, s.r), y: this.ground() - rand(2, 22) * z, vx: rand(-20, 20), vy: -rand(10, 30)}));
    } else if (G.shot === 'talisman') {
      if (Math.random() < .5) this.parts.push(Object.assign(P(s.pal[Math.random() < .6 ? 2 : 1], rand(220, 400)), {x: s.x + back * rand(1, 5) * z, y: s.y + rand(-3, 3) * z, vx: back * rand(2, 8), vy: rand(4, 12)}));
    } else if (G.shot === 'shell') {
      if (Math.random() < .7) this.parts.push(Object.assign(P(Math.random() < .5 ? '#d5d9df' : '#9aa0aa', rand(300, 560)), {x: s.x + back * s.r, y: s.y + rand(-1, 1) * z, vx: back * rand(3, 9), vy: rand(-6, -1), s: wpx(1.5, z)}));
    }
  }
  // A signature's projectile. True when drawn.
  drawSigShot(c, s, z, back) {
    const G = SIGS[s.sig], dir = -back || 1, T = wpx(1, z), x = Math.round(s.x), y = Math.round(s.y), pal = s.pal;
    const fade = s.hold !== undefined ? Math.max(0, s.hold / 220) : 1;
    switch (G.shot) {
      case 'stream': {
        this.drawStream(c, s, z);
        if (G.head) {
          // A blazing head on the flame (Fox Fire's blue blast).
          const r = s.r * (1.5 + Math.sin(s.t / 35) * .12);
          c.globalAlpha = fade; this.pixBall(c, s.x, s.y, r, pal[2]); this.pixBall(c, s.x, s.y, r * .68, pal[1]); this.pixBall(c, s.x, s.y, r * .32, pal[0]);
          for (let k = 0; k < 5; k++) { const a = k * TAU / 5 + s.t / 50; c.fillStyle = pal[1]; c.fillRect(Math.round(s.x + Math.cos(a) * r * 1.2), Math.round(s.y + Math.sin(a) * r * 1.2), T, T); }
          c.globalAlpha = 1;
        }
        const dx = s.x - s.ox, dy = s.y - s.oy, len = Math.hypot(dx, dy) || 1;
        c.globalAlpha = fade;
        for (let i = 6 * z; i < len; i += 7 * z) {
          const k = i / len, px = Math.round(s.ox + dx * k), py = Math.round(s.oy + dy * k + Math.sin(i + s.t / 50) * 2 * z);
          if (G.frost) { c.fillStyle = '#ffffff'; c.fillRect(px - T, py, 3 * T, T); c.fillRect(px, py - T, T, 3 * T); }
          if (G.glitter && Math.floor(s.t / 70 + i) % 2) { c.fillStyle = pal[0]; c.fillRect(px - T, py - T * 3, 3 * T, T); c.fillRect(px, py - T * 4, T, 3 * T); }
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'orb': {
        const r = s.r + Math.sin(s.t / 40) * .5 * z;
        if (G.rings) for (let k = 1; k <= 2; k++) {
          const rx = x - dir * k * 5 * z, ry = r * (1 + k * .2);
          for (let a = 0; a < TAU; a += .25 / z) { c.fillStyle = pal[1]; c.fillRect(Math.round(rx + Math.cos(a) * ry * .35), Math.round(y + Math.sin(a) * ry), T, T); }
        }
        c.globalAlpha = .35; this.pixBall(c, x, y, r * 1.5, pal[2]); c.globalAlpha = 1;
        this.pixBall(c, x, y, r, pal[2]); this.pixBall(c, x, y, r * .7, pal[1]); this.pixBall(c, x, y, r * .35, pal[0]);
        if (G.zap) for (let k = 0; k < 4; k++) {
          const a = k * TAU / 4 + s.t / 60, j = Math.sin(s.t / 20 + k) * 1.5 * z;
          this.pixLine(c, x + Math.cos(a) * r, y + Math.sin(a) * r, x + Math.cos(a + .4) * (r + 4 * z) + j, y + Math.sin(a + .4) * (r + 4 * z), T, pal[0]);
        }
        return true;
      }
      case 'lance': case 'widebeam': case 'helixbeam': {
        c.globalAlpha = fade;
        const wide = G.shot === 'widebeam', flick = wide ? Math.floor(s.t / 40) % 2 : 0;
        if (wide) { c.globalAlpha = fade * .55; this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(11, z) + flick, pal[2]); c.globalAlpha = fade; }
        this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(wide ? 7 : G.shot === 'lance' ? 4 : 5, z), wide ? pal[1] : pal[2]);
        this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(wide ? 3 : 2, z), wide ? pal[0] : pal[1]);
        this.pixLine(c, s.ox, s.oy, s.x, s.y, 1, pal[0]);
        const dx = s.x - s.ox, dy = s.y - s.oy, len = Math.hypot(dx, dy) || 1;
        if (G.shot === 'helixbeam') for (let i = 0; i < len; i++) {
          const k = i / len, w = Math.sin(i / (3 * z) - s.t / 40) * 4 * z;
          c.fillStyle = pal[0]; c.fillRect(Math.round(s.ox + dx * k), Math.round(s.oy + dy * k + w), T, T);
          c.fillStyle = pal[1]; c.fillRect(Math.round(s.ox + dx * k), Math.round(s.oy + dy * k - w), T, T);
        }
        if (G.shot === 'lance') {
          // A pointed tip and sparks along the shaft of light.
          for (let i = 0; i < 4 * z; i++) { c.fillStyle = pal[0]; c.fillRect(Math.round(s.x + dir * i), Math.round(s.y - (4 * z - i) / 2), 1, Math.max(1, Math.round(4 * z - i))); }
          for (let i = 4 * z; i < len; i += 6 * z) if (Math.floor(s.t / 60 + i) % 2) { c.fillStyle = pal[0]; c.fillRect(Math.round(s.ox + dx * i / len), Math.round(s.oy + dy * i / len) - 3 * T, T, T); }
        }
        this.pixBall(c, s.ox, s.oy, (wide ? 5.5 : 3.2) * z, pal[1]); this.pixBall(c, s.ox, s.oy, (wide ? 3 : 1.6) * z, pal[0]);
        c.globalAlpha = 1;
        return true;
      }
      case 'star': {
        for (let k = 0; k < 8; k++) {
          const a = s.t / 120 + k * TAU / 8, L = (k % 2 ? 5 : 9) * z;
          for (let i = 0; i < L; i += .7) { c.fillStyle = i < L * .5 ? pal[0] : pal[1]; c.fillRect(Math.round(x + Math.cos(a) * i), Math.round(y + Math.sin(a) * i), T, T); }
        }
        this.pixBall(c, x, y, 2.6 * z, pal[1]); this.pixBall(c, x, y, 1.6 * z, pal[0]);
        return true;
      }
      case 'vine': {
        // A thorny vine whipping out, a rose at its tip.
        const len = Math.abs(s.x - s.ox), wave = i => Math.sin(i / (5 * z) - s.t / 60) * 3 * z * Math.min(1, i / 8);
        for (let i = 0; i <= len; i++) {
          const tx = Math.round(s.ox + dir * i), ty = Math.round(s.oy + (s.y - s.oy) * i / (len || 1) + wave(i));
          c.fillStyle = pal[2]; c.fillRect(tx, ty - T, 1, 2 * T + 1);
          if (i % Math.round(5 * z) === 0 && i > 3) { c.fillStyle = '#1f4f28'; c.fillRect(tx, ty + ((i / Math.round(5 * z)) % 2 ? -2 * T - 1 : 2 * T), 1, T + 1); }
        }
        const ry = Math.round(s.y + wave(len));
        this.pixBall(c, x, ry, 3.2 * z, pal[1]); this.pixBall(c, x, ry, 2 * z, '#ff8fb8'); this.pixBall(c, x, ry, .9 * z, pal[0]);
        return true;
      }
      case 'sword': {
        // One of four swords flying point first: steel blade, a red or black guard (the card suits).
        const L = Math.round(10 * z);
        c.save(); c.translate(x, y); c.rotate(Math.atan2(s.vy, s.vx));
        c.fillStyle = pal[1]; c.fillRect(-L, -T, L, T * 2);
        c.fillStyle = pal[0]; c.fillRect(-L, -Math.floor(T / 2), L + T, T);
        c.fillStyle = (s.n || 0) % 2 ? '#2b2f38' : '#e0452c'; c.fillRect(-L - T, -T * 3, T * 2, T * 6);
        c.fillStyle = pal[2]; c.fillRect(-L - T * 4, -Math.floor(T / 2), T * 3, T);
        c.restore();
        return true;
      }
      case 'shell': {
        this.pixBall(c, x + back * s.r, y, s.r * .65, pal[1]); this.pixBall(c, x + back * s.r * 1.4, y, s.r * .4, pal[2]);
        this.pixBall(c, x, y, s.r, '#3b3f4a'); this.pixBall(c, x, y, s.r * .72, '#5b616c'); this.pixBall(c, x - s.r * .3, y - s.r * .3, s.r * .28, '#9aa0aa');
        return true;
      }
      case 'fox': {
        // A fox spirit weaving through the air, its tail streaming behind.
        const oy = Math.sin(s.t / 70 + (s.n || 0)) * 3 * z, by = y + oy;
        for (let i = 0; i < 12; i++) {
          const px = x - dir * (2 * z + i * .9 * z), py = by + Math.sin(i * .6 - s.t / 60) * 2 * z * (i / 12);
          c.fillStyle = i < 4 ? pal[1] : i < 9 ? pal[2] : pal[0]; c.fillRect(Math.round(px), Math.round(py), T, T);
        }
        this.pixBall(c, x, by, 2.2 * z, pal[1]); this.pixBall(c, x + dir * 2.5 * z, by - z, 1.6 * z, pal[0]);
        c.fillStyle = pal[2]; c.fillRect(Math.round(x + dir * 2 * z), Math.round(by - 3.4 * z), T, T); c.fillRect(Math.round(x + dir * 3.4 * z), Math.round(by - 3.4 * z), T, T);
        return true;
      }
      case 'sun': {
        const r = s.r + Math.sin(s.t / 50) * .6 * z;
        for (let k = 0; k < 12; k++) {
          const a = s.t / 300 + k * TAU / 12, L = r * (k % 2 ? 1.3 : 1.55);
          for (let i = r * .9; i < L; i += .6) { c.fillStyle = pal[1]; c.fillRect(Math.round(x + Math.cos(a) * i), Math.round(y + Math.sin(a) * i), T, T); }
        }
        c.globalAlpha = .3; this.pixBall(c, x, y, r * 1.35, pal[2]); c.globalAlpha = 1;
        this.pixBall(c, x, y, r, pal[2]); this.pixBall(c, x, y, r * .75, pal[1]); this.pixBall(c, x, y, r * .45, pal[0]);
        // Gaia Force crackles (step 36): bolts jumping off it.
        if (G.zap) for (let k = 0; k < 6; k++) {
          const a = k * TAU / 6 + s.t / 70, j = Math.sin(s.t / 18 + k * 2) * 2 * z;
          this.pixLine(c, x + Math.cos(a) * r, y + Math.sin(a) * r, x + Math.cos(a + .35) * (r + 6 * z) + j, y + Math.sin(a + .35) * (r + 6 * z) - j, T, k % 2 ? pal[0] : '#fff27a');
        }
        return true;
      }
      case 'firetornado': {
        // A funnel of fire from the ground up, wider toward the top, its rings turning (step 37).
        const gy = this.ground(), Hh = Math.round(24 * z), cx0 = s.x;
        for (let i = 0; i < Hh; i++) {
          const k = i / Hh, w = (2 + 8 * k) * z, yy = gy - i, a = s.t / 45 + i * .55;
          for (let j = 0; j < 3; j++) {
            const px = Math.round(cx0 + Math.cos(a + j * TAU / 3) * w), front = Math.sin(a + j * TAU / 3) > 0;
            c.fillStyle = pal[front ? (k > .6 ? 0 : 1) : 2]; c.fillRect(px, yy, T, T);
          }
        }
        c.globalAlpha = .35; c.fillStyle = pal[1]; c.fillRect(Math.round(cx0 - 3 * z), gy - Hh, Math.round(6 * z), Hh); c.globalAlpha = 1;
        return true;
      }
      case 'talisman': {
        // A paper charm with a red mark, turning as it flies (step 36).
        const turn = Math.cos(s.t / 70), Wd = Math.max(1, Math.round(4 * z * Math.abs(turn))), Hd = Math.round(7 * z);
        c.fillStyle = pal[2]; c.fillRect(x - Wd - T, y - Hd - T, 2 * Wd + 2 * T, 2 * Hd + 2 * T);
        c.fillStyle = pal[0]; c.fillRect(x - Wd, y - Hd, 2 * Wd, 2 * Hd);
        if (Wd > T) {
          c.fillStyle = pal[1];
          c.fillRect(x - T, y - Hd + 2 * T, T, 2 * Hd - 4 * T);
          for (let k = 0; k < 3; k++) c.fillRect(x - Wd + T, y - Hd + (3 + k * 3) * T, 2 * Wd - 2 * T, T);
        }
        return true;
      }
      case 'roar': {
        // A roar: five thick rings of a dark red shock opening as they fly.
        const D = wpx(2, z);
        for (let i = 0; i < 5; i++) {
          const R = (5 + i * 4 + Math.min(6, s.t / 90)) * z, cx0 = s.x - dir * i * 4 * z;
          c.fillStyle = i % 2 ? pal[1] : pal[2];
          for (let a = -1.15; a <= 1.15; a += .07 / z) c.fillRect(Math.round(cx0 + dir * Math.cos(a) * R * .5), Math.round(s.y + Math.sin(a) * R), D, D);
        }
        return true;
      }
      case 'greatsword': {
        // A giant sword of light, point first, in a green-gold aura.
        const L = Math.round(18 * z), W = Math.max(2, Math.round(3 * z));
        c.save(); c.translate(x, y); c.rotate(Math.atan2(s.vy, s.vx));
        c.globalAlpha = .35; c.fillStyle = pal[2]; c.fillRect(-L, -W, L + 3 * T, W * 2); c.globalAlpha = 1;
        c.fillStyle = pal[1]; c.fillRect(-L + 4 * T, -Math.floor(W / 2), L - 4 * T, W);
        c.fillStyle = pal[0]; c.fillRect(-L + 4 * T, 0, L, T);
        for (let i = 0; i < W; i++) { c.fillStyle = pal[0]; c.fillRect(i, -Math.floor((W - i) / 2), 1, Math.max(1, W - i)); }
        c.fillStyle = '#f2c94c'; c.fillRect(-L + 3 * T, -Math.round(3.5 * z), T * 2, Math.round(7 * z));
        c.fillStyle = '#8a6a2a'; c.fillRect(-L, -Math.floor(T / 2), 3 * T, T);
        c.restore();
        return true;
      }
      case 'darkclaw': {
        // Five long dark claw marks wrapped in a dark mist.
        c.globalAlpha = .35;
        for (let k = 0; k < 3; k++) this.pixBall(c, x + back * k * 3 * z, y + (k - 1) * 3 * z, 3.2 * z, pal[1]);
        c.globalAlpha = 1;
        const n = Math.round(13 * z);
        for (let i = -2; i <= 2; i++) for (let k = 0; k < n; k++) {
          const cx0 = Math.round(x + i * 2.4 * z * dir + back * (k - n / 2) * .4 + Math.sin(k / (n - 1) * Math.PI) * -back * 1.4 * z), cy0 = Math.round(y - 9 * z + k * 1.4);
          c.fillStyle = pal[2]; c.fillRect(cx0 + back * T, cy0, T, T);
          c.fillStyle = pal[0]; c.fillRect(cx0, cy0, T, T);
        }
        return true;
      }
      case 'bat': {
        this.drawFlier(c, x, y + Math.sin(s.t / 60 + (s.n || 0)) * 2 * z, Math.floor(s.t / 80) % 2, pal, z * (G.scale || 1.6));
        c.fillStyle = pal[0]; c.fillRect(Math.round(x + dir * z), Math.round(y - z), T, T);
        return true;
      }
      case 'needle': case 'lightarrow': {
        // A needle, or an arrow of light with a glow, point first.
        const L = Math.round((G.shot === 'needle' ? 7 : 12) * z);
        c.save(); c.translate(x, y); c.rotate(Math.atan2(s.vy, s.vx));
        if (G.shot === 'lightarrow') { c.globalAlpha = .45; c.fillStyle = pal[1]; c.fillRect(-L, -2 * T, L + 2 * T, 4 * T); c.globalAlpha = 1; }
        // The deep color for the shaft: a pale one vanishes on a light sky.
        c.fillStyle = pal[2]; c.fillRect(-L, -Math.floor(T / 2), L, T);
        c.fillStyle = G.shot === 'needle' ? pal[1] : pal[0]; c.fillRect(0, -T, 2 * T, 2 * T);
        if (G.shot === 'lightarrow') { c.fillStyle = pal[1]; c.fillRect(-L, -2 * T, 2 * T, T); c.fillRect(-L, T, 2 * T, T); }
        c.restore();
        return true;
      }
      case 'torpedo': {
        // A horn-tipped torpedo, bubbles left behind.
        const L = Math.round(10 * z), H = Math.max(2, Math.round(3 * z));
        c.save(); c.translate(x, y); c.rotate(Math.atan2(s.vy, s.vx));
        c.fillStyle = pal[2]; c.fillRect(-L / 2, -H / 2 - T, L, H + 2 * T);
        c.fillStyle = pal[1]; c.fillRect(-L / 2, -H / 2, L, H);
        c.fillStyle = pal[0]; for (let i = 0; i < 4 * z; i++) c.fillRect(L / 2 + i, -Math.max(1, (4 * z - i) / 3), 1, Math.max(1, (4 * z - i) / 1.5));
        c.fillStyle = pal[2]; c.fillRect(-L / 2 - 2 * T, -H, 2 * T, 2 * H);
        c.restore();
        for (let k = 1; k <= 3; k++) { c.fillStyle = '#c9f0ff'; c.fillRect(Math.round(x + back * (k * 4 + 4) * z), Math.round(y + Math.sin(s.t / 50 + k) * 2 * z), T, T); }
        return true;
      }
      case 'fist': {
        // A big fist of golden light.
        const P = wpx(1.8, z), w = FIST[0].length * P, h = FIST.length * P, col = {o: pal[2], f: pal[1], k: pal[2], h: pal[0]};
        c.globalAlpha = .35; this.pixBall(c, x, y, w * .8, pal[1]); c.globalAlpha = 1;
        FIST.forEach((row, r) => [...row].forEach((v, k) => { if (v !== '.') { c.fillStyle = col[v]; c.fillRect(Math.round(x - w / 2 + (dir > 0 ? k : row.length - 1 - k) * P), Math.round(y - h / 2 + r * P), P, P); } }));
        return true;
      }
      case 'paw': {
        // A cat's paw: a pad and four toes.
        this.pixBall(c, x, y + z, 2.4 * z, pal[1]); this.pixBall(c, x, y + z, 1.4 * z, pal[0]);
        for (let k = 0; k < 4; k++) { const a = -2.4 + k * .55; this.pixBall(c, x + Math.cos(a) * 3.6 * z, y + z + Math.sin(a) * 3.6 * z, z, pal[2]); }
        return true;
      }
      case 'wisp': {
        // A will-o'-wisp: a teardrop flame with its tip flickering upward.
        const fl = Math.sin(s.t / 40 + (s.n || 0)) * z;
        this.pixBall(c, x, y, 2.8 * z, pal[2]); this.pixBall(c, x + fl * .5, y - 2.5 * z, 1.9 * z, pal[2]); this.pixBall(c, x + fl, y - 4.4 * z, z, pal[1]);
        this.pixBall(c, x, y, 1.8 * z, pal[1]); this.pixBall(c, x, y + .3 * z, .9 * z, pal[0]);
        return true;
      }
      case 'lion': {
        // A lion's head of fighting spirit: a mane of spikes round a glowing face.
        const R = 5 * z;
        for (let k = 0; k < 12; k++) { const a = k * TAU / 12 + Math.sin(s.t / 80) * .1; this.pixLine(c, x + Math.cos(a) * R * .8, y + Math.sin(a) * R * .8, x + Math.cos(a) * R * 1.45, y + Math.sin(a) * R * 1.45, wpx(1.5, z), pal[2]); }
        this.pixBall(c, x, y, R, pal[1]); this.pixBall(c, x + dir * z, y + z, R * .5, pal[0]);
        c.fillStyle = '#3a2018'; c.fillRect(Math.round(x + dir * 2 * z), Math.round(y - 1.5 * z), T, T); c.fillRect(Math.round(x + dir * 2 * z - 2.4 * z), Math.round(y - 1.5 * z), T, T);
        return true;
      }
      case 'bird': {
        // A bird of flame (or of darkness) beating its wings, a streak of tail behind.
        z *= 1.35;   // a bird reads as a bird only a little bigger than other shots
        const flap = Math.sin(s.t / 55) * 4 * z;
        for (let k = 1; k <= 5; k++) this.pixBall(c, x + back * k * 2 * z, y + Math.sin(k + s.t / 70) * z, (2.2 - k * .3) * z, k % 2 ? pal[1] : pal[2]);
        this.pixLine(c, x, y, x + back * 2 * z, y - 6 * z - flap, wpx(2, z), pal[2]); this.pixLine(c, x, y, x + back * 2 * z, y + 6 * z + flap * .3, wpx(2, z), pal[2]);
        this.pixLine(c, x, y, x + back * z, y - 5 * z - flap * .8, T, pal[1]);
        this.pixBall(c, x, y, 2 * z, pal[1]); this.pixBall(c, x + dir * 2 * z, y - z, 1.2 * z, pal[0]);
        return true;
      }
      case 'hammer': {
        // A great hammer tumbling end over end.
        c.save(); c.translate(x, y); c.rotate(s.t / 45 * dir);
        c.fillStyle = '#8a5a2b'; c.fillRect(-T, -6 * z, 2 * T, 9 * z);
        c.fillStyle = pal[2]; c.fillRect(-3.5 * z, -8 * z, 7 * z, 4 * z);
        c.fillStyle = pal[1]; c.fillRect(-3 * z, -7.5 * z, 6 * z, 3 * z);
        c.fillStyle = pal[0]; c.fillRect(-3 * z, -7.5 * z, 6 * z, T);
        c.restore();
        return true;
      }
      case 'glint': {
        c.fillStyle = pal[0]; c.fillRect(x - 2 * T, y, 5 * T, T); c.fillRect(x, y - 2 * T, T, 5 * T);
        return true;
      }
      case 'serenade': {
        // Notes and hearts drifting together.
        const P = wpx(1.4, z);
        for (let k = 0; k < 4; k++) {
          const nx = x - dir * k * 5 * z, ny = y + Math.sin(s.t / 90 + k * 1.7) * 3 * z - 2 * z;
          if (k % 2) this.drawHeart(c, nx, ny, pal, wpx(1, z));
          else NOTE.forEach((row, r) => [...row].forEach((v, q) => { if (v === '#') { c.fillStyle = pal[2]; c.fillRect(Math.round(nx + q * P), Math.round(ny + r * P), P, P); } }));
        }
        return true;
      }
    }
    return false;
  }
  // A signature's landing. True when drawn.
  drawSigBoom(c, b, bp, z) {
    const G = SIGS[b.sig], T = wpx(1, z), x = Math.round(b.x), y = Math.round(b.y), pal = b.pal, dir = b.dir || 1;
    const fade = 1 - bp * bp;
    switch (G.boom) {
      case 'iceblock': {
        // The target is shut in a block of ice, which then shatters.
        const g = Math.min(1, bp / .22), W = 12 * z * g, H = 17 * z * g;
        if (bp < .72) {
          c.globalAlpha = .8;
          for (let dy = -H / 2; dy <= H / 2; dy++) {
            const w = W / 2 * (1 - Math.abs(dy) / (H / 2 + 1) * .35);
            c.fillStyle = pal[1]; c.fillRect(Math.round(x - w), Math.round(y + dy), Math.round(w * 2), 1);
            c.fillStyle = pal[2]; c.fillRect(Math.round(x - w), Math.round(y + dy), T, 1); c.fillRect(Math.round(x + w) - T, Math.round(y + dy), T, 1);
          }
          c.globalAlpha = 1;
          for (let i = 0; i < H * .6; i++) { c.fillStyle = pal[0]; c.fillRect(Math.round(x - W * .25 + i * .3), Math.round(y - H * .3 + i), T, 1); }
        } else {
          const q = (bp - .72) / .28;
          c.globalAlpha = 1 - q;
          for (let k = 0; k < 10; k++) {
            const a = k * TAU / 10 + .3, d = q * 15 * z;
            c.fillStyle = k % 2 ? pal[0] : pal[1]; c.fillRect(Math.round(x + Math.cos(a) * d), Math.round(y + Math.sin(a) * d + q * q * 6 * z), wpx(2, z), wpx(2, z));
          }
          c.globalAlpha = 1;
        }
        return true;
      }
      case 'dome': {
        // Gaia Force lands (step 36): a dome of fire swells on the ground, cracks run out, then it fades.
        const gy = this.ground(), R = (6 + 20 * Math.min(1, bp * 2.2)) * z;
        c.globalAlpha = Math.max(0, 1 - bp * bp);
        for (let dy = -R; dy <= 0; dy++) {
          const w = Math.sqrt(Math.max(0, R * R - dy * dy)), yy = Math.round(gy + dy);
          c.fillStyle = pal[2]; c.fillRect(Math.round(x - w), yy, Math.round(2 * w), 1);
          if (w > R * .22) { c.fillStyle = pal[1]; c.fillRect(Math.round(x - w * .78), yy, Math.round(w * 1.56), 1); }
          if (w > R * .5 && -dy < R * .62) { c.fillStyle = pal[0]; c.fillRect(Math.round(x - w * .45), yy, Math.round(w * .9), 1); }
        }
        c.fillStyle = pal[2];
        for (const sgn of [-1, 1]) for (let i = 0; i < R * 1.6; i += 1) c.fillRect(Math.round(x + sgn * (R + i)), gy + (Math.floor(i / 3) % 2), T, T);
        c.globalAlpha = 1;
        return true;
      }
      case 'ink': {
        // A blot of ink spreads with flung drops, and a red seal is stamped in its middle (step 36).
        const g = Math.min(1, bp * 3), R = 9 * z * g;
        c.globalAlpha = Math.max(0, 1 - bp * bp);
        this.pixBall(c, x, y, R, pal[2]);
        for (let k = 0; k < 8; k++) {
          const a = k * TAU / 8 + .4, d = R * (1.1 + .5 * (k % 3) / 2) * Math.min(1, bp * 2.5);
          this.pixBall(c, x + Math.cos(a) * d, y + Math.sin(a) * d * .8, (1 + (k % 2)) * z, pal[2]);
        }
        if (bp > .2) { const q = Math.min(1, (bp - .2) * 4), S0 = Math.round(4 * z * q); c.fillStyle = pal[1]; c.fillRect(x - S0, y - S0, 2 * S0, 2 * S0); c.fillStyle = pal[0]; if (S0 > 2 * T) { c.fillRect(x - T, y - S0 + T, T, 2 * S0 - 2 * T); c.fillRect(x - S0 + T, y - T, 2 * S0 - 2 * T, T); } }
        c.globalAlpha = 1;
        return true;
      }
      case 'icespikes': {
        // Spikes of ice burst up from the ground in a fan where the sword cut, then shatter (step 36).
        const gy = this.ground(), up = Math.min(1, bp * 3.5);
        c.globalAlpha = bp > .75 ? (1 - bp) / .25 : 1;
        [[-12, 9], [-6, 15], [0, 20], [6, 14], [12, 8]].forEach(([dx, h]) => {
          const H = Math.round(h * z * up), bx = Math.round(x + dx * z), half = Math.max(1, Math.round(2.4 * z));
          for (let i = 0; i < H; i++) {
            const w = Math.max(0, Math.round(half * (1 - i / Math.max(1, H)))), yy = gy - i;
            c.fillStyle = pal[2]; c.fillRect(bx - w - T, yy, 2 * w + 2 * T, 1);
            c.fillStyle = pal[1]; c.fillRect(bx - w, yy, 2 * w, 1);
            c.fillStyle = pal[0]; c.fillRect(bx - Math.round(w * .3), yy, T, 1);
          }
        });
        c.globalAlpha = 1;
        return true;
      }
      case 'bigburst': case 'sunflare': {
        const R = ((G.boom === 'sunflare' ? 4 : 3) + 10 * Math.min(1, bp * 2.4)) * z;   // big, but the scene stays readable
        c.globalAlpha = Math.max(0, 1 - bp);
        this.pixBall(c, x, y, R, pal[2]); this.pixBall(c, x, y, R * .72, pal[1]); this.pixBall(c, x, y, R * .4, pal[0]);
        const rays = G.boom === 'sunflare' ? 16 : 10;
        for (let k = 0; k < rays; k++) {
          const a = k * TAU / rays + bp, L = R * (G.boom === 'sunflare' ? 1.45 : 1.25);
          for (let i = R; i < L; i += .7) { c.fillStyle = pal[1]; c.fillRect(Math.round(x + Math.cos(a) * i), Math.round(y + Math.sin(a) * i), T, T); }
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'cross': {
        // A great cross of light, then a ring.
        const L = 17 * z * Math.min(1, bp * 4), W = wpx(2, z);
        c.globalAlpha = fade;
        c.fillStyle = pal[1]; c.fillRect(x - W, Math.round(y - L), W * 2, Math.round(L * 2)); c.fillRect(Math.round(x - L * .7), y - W, Math.round(L * 1.4), W * 2);
        c.fillStyle = pal[0]; c.fillRect(x, Math.round(y - L), T, Math.round(L * 2)); c.fillRect(Math.round(x - L * .7), y, Math.round(L * 1.4), T);
        const R = (6 + 12 * bp) * z;
        for (let a = 0; a < TAU; a += .8 / R) { c.fillStyle = pal[2]; c.fillRect(Math.round(x + Math.cos(a) * R), Math.round(y + Math.sin(a) * R * .8), T, T); }
        c.globalAlpha = 1;
        return true;
      }
      case 'holy': case 'starburst': {
        const star = G.boom === 'starburst', R = (4 + 12 * Math.min(1, bp * 2.2)) * z * (star ? 1.45 : 1);
        c.globalAlpha = fade;
        if (star) for (let k = 0; k < 12; k++) {
          // Stars raining down round the burst.
          const sx = x + (k - 5.5) * 3 * z + Math.sin(k * 7.3) * 2 * z, sy = y - 16 * z + ((bp * 30 * z + k * 9 * z) % (30 * z));
          c.fillStyle = k % 3 ? pal[1] : pal[0]; c.fillRect(Math.round(sx) - T, Math.round(sy), 3 * T, T); c.fillRect(Math.round(sx), Math.round(sy) - T, T, 3 * T);
        }
        for (let a = 0; a < 8; a++) {
          const ang = a * TAU / 8 + .2, len = G.boom === 'starburst' && a % 2 ? R * .55 : R;
          for (let i = 2; i < len; i++) { c.fillStyle = i < len * .5 ? pal[1] : pal[2]; c.fillRect(Math.round(x + Math.cos(ang) * i), Math.round(y + Math.sin(ang) * i), wpx(1.3, z), wpx(1.3, z)); }
        }
        this.pixBall(c, x, y, 2.6 * z * (1 - bp * .5), pal[2]); this.pixBall(c, x, y, 1.6 * z * (1 - bp * .5), pal[0]);
        for (let k = 0; k < 6; k++) {
          const a = k * TAU / 6 + bp * 2, d = R * 1.1;
          c.fillStyle = k % 2 ? pal[0] : pal[2]; c.fillRect(Math.round(x + Math.cos(a) * d), Math.round(y + Math.sin(a) * d), wpx(1.5, z), wpx(1.5, z));
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'shock': {
        // Jagged rays of a shock, flickering.
        c.globalAlpha = fade;
        for (let k = 0; k < 7; k++) {
          let px = x, py = y;
          const a = k * TAU / 7 + .4, seg = (3 + 4 * Math.min(1, bp * 2)) * z;
          for (let i = 0; i < 4; i++) {
            const j = Math.sin(k * 12.9 + i * 3.1 + b.t / 40) * 2 * z;
            const nx = px + Math.cos(a) * seg - Math.sin(a) * j, ny = py + Math.sin(a) * seg + Math.cos(a) * j;
            this.pixLine(c, px, py, nx, ny, wpx(1.3, z), i < 2 ? pal[1] : pal[2]); px = nx; py = ny;   // the deeper colors: pale ones vanish on a light sky
          }
        }
        this.pixBall(c, x, y, 2.6 * z, pal[2]); this.pixBall(c, x, y, 1.8 * z, pal[1]); this.pixBall(c, x, y, z, pal[0]);
        c.globalAlpha = 1;
        return true;
      }
      case 'petals': {
        // The thorny vine winds round the target and tightens, then rose petals scatter.
        const squeeze = 1 - .25 * Math.min(1, bp * 3), rx0 = b.rx || 9 * z, gap = b.gap || 5 * z;
        c.globalAlpha = bp < .6 ? 1 : Math.max(0, (1 - bp) / .4);
        // Only a whip winds round the target first (the flower cannon's petals just scatter).
        if (G.shot === 'vine') for (let k = -1; k <= 1; k++) {
          const rx = (rx0 - Math.abs(k) * rx0 * .2) * squeeze, ry = Math.max(2.2, rx0 * .18), cy = y + k * gap;
          for (let a = 0; a < TAU; a += Math.min(.2, 1.2 / rx)) {
            c.fillStyle = Math.sin(a) > 0 ? pal[2] : '#1f4f28'; c.fillRect(Math.round(x + Math.cos(a) * rx), Math.round(cy + Math.sin(a) * ry), T, T);
          }
        }
        c.globalAlpha = fade;
        for (let k = 0; k < 12; k++) {
          const a = k * TAU / 12 + .3, d = bp * 14 * z * (1 + (k % 3) * .25);
          const px = Math.round(x + Math.cos(a) * d), py = Math.round(y + Math.sin(a) * d * .6 + bp * bp * 10 * z), flip = Math.floor(b.t / 90 + k) % 2;
          c.fillStyle = k % 2 ? pal[1] : '#ff8fb8'; c.fillRect(px, py, flip ? wpx(2, z) : T, flip ? T : wpx(2, z));
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'stuck': {
        const L = Math.round(6 * z);
        c.globalAlpha = fade;
        c.fillStyle = pal[1]; c.fillRect(Math.min(x, x - dir * L), y, L, T);
        c.fillStyle = (b.n || 0) % 2 ? '#2b2f38' : '#e0452c'; c.fillRect(x - dir * L, y - T * 2, T, T * 5);
        for (let a = 0; a < 6; a++) { const ang = a * TAU / 6 + .5, R = (2 + 5 * Math.min(1, bp * 2.5)) * z; c.fillStyle = pal[2]; c.fillRect(Math.round(x + Math.cos(ang) * R), Math.round(y + Math.sin(ang) * R), T, T); }
        c.globalAlpha = 1;
        return true;
      }
      case 'spiritfire': {
        // Three flickering spirit flames rising round the target.
        c.globalAlpha = fade;
        for (let k = -1; k <= 1; k++) {
          const fx = x + k * 5 * z, fy = y + 3 * z - bp * 8 * z - Math.abs(k) * 2 * z, r = (2.2 + Math.sin(b.t / 60 + k) * .5) * z;
          this.pixBall(c, fx, fy, r, pal[2]); this.pixBall(c, fx, fy - r * .4, r * .65, pal[1]); this.pixBall(c, fx, fy - r * .6, r * .3, pal[0]);
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'claw5': {
        // Five dark slashes falling across the target one after another, in a dark mist.
        c.globalAlpha = .3 * fade; this.pixBall(c, x, y, 9 * z, pal[1]); c.globalAlpha = fade;
        for (let k = 0; k < 5; k++) {
          if (bp < k * .07) continue;
          const x0 = x - 8 * z + k * 3.2 * z, W = wpx(2, z);
          this.pixLine(c, x0, y - 10 * z, x0 + 6 * z, y + 10 * z, W + T, pal[2]);
          this.pixLine(c, x0, y - 10 * z, x0 + 6 * z, y + 10 * z, T, pal[0]);
        }
        c.globalAlpha = 1;
        return true;
      }
      case 'pawprint': {
        // A paw print stamped on the target.
        c.globalAlpha = fade;
        const g = Math.min(1, bp * 4);
        this.pixBall(c, x, y + 2 * z, 3.4 * z * g, pal[1]);
        for (let k = 0; k < 4; k++) { const a = -2.4 + k * .55; this.pixBall(c, x + Math.cos(a) * 5 * z * g, y + 2 * z + Math.sin(a) * 5 * z * g, 1.4 * z * g, pal[2]); }
        c.globalAlpha = 1;
        return true;
      }
      case 'gate': {
        // The gate of heaven opening over the target: a golden arch, light pouring out of it.
        const g = Math.min(1, bp / .3), W = 12 * z, H = 18 * z * g, top = y + 6 * z - H;
        c.globalAlpha = fade * .5; c.fillStyle = pal[0]; c.fillRect(Math.round(x - W / 2 + 2 * z), Math.round(top + 2 * z), Math.round(W - 4 * z), Math.round(Math.max(0, H - 2 * z)));
        c.globalAlpha = fade;
        c.fillStyle = pal[2];
        c.fillRect(Math.round(x - W / 2), Math.round(top), wpx(2, z), Math.round(H)); c.fillRect(Math.round(x + W / 2 - wpx(2, z)), Math.round(top), wpx(2, z), Math.round(H));
        for (let a = Math.PI; a <= TAU; a += .1) c.fillRect(Math.round(x + Math.cos(a) * W / 2), Math.round(top + Math.sin(a) * W / 3), wpx(2, z), wpx(2, z));
        for (let k = 0; k < 6; k++) { const a = -Math.PI / 2 + (k - 2.5) * .35, L = (6 + 10 * bp) * z; this.pixLine(c, x, top + H * .4, x + Math.cos(a) * L, top + H * .4 + Math.sin(a) * L, T, pal[1]); }
        c.globalAlpha = 1;
        return true;
      }
      case 'hearts': {
        c.globalAlpha = fade;
        for (let k = 0; k < 6; k++) { const a = k * TAU / 6 + .4, d = (2 + bp * 14) * z; this.drawHeart(c, x + Math.cos(a) * d, y + Math.sin(a) * d * .7 - bp * 6 * z, pal, wpx(1, z)); }
        c.globalAlpha = 1;
        return true;
      }
      case 'scatter': {
        c.globalAlpha = fade;
        for (let k = 0; k < 6; k++) {
          const a = k * TAU / 6 + .5, d = bp * 18 * z;
          this.drawFlier(c, Math.round(x + Math.cos(a) * d), Math.round(y + Math.sin(a) * d * .7), Math.floor(b.t / 80 + k) % 2, pal, z);
        }
        c.globalAlpha = 1;
        return true;
      }
    }
    return false;
  }
  // ---- Move demo (step 24): the dex plays one Digimon's move at a training target ----
  startDemo() {
    this.demoMode = true; this.bugIn = 1e9; S.still = true;
    this.x = Math.round(this.worldW * .1); this.facing = 1; this.flipX = -1;
    this.dummy(); this.enter('idle', {dur: 99999}); this.t = 1800;
  }
  dummy() { this.bug = {x: this.worldW * .7, dir: 0, t: 0, dead: false, noticed: true, big: true, sc: 2, hp: 1e9, hit: 0, golden: false}; }
  // ---- Hit reactions (step 23) ----
  react(who, el) {
    if (!el) return;
    this.status = this.status || {};
    this.status[who] = {el, t: 0, life: REACT_LIFE};
  }
  // A tint over the target's own shape (`draw` paints an image where its sprite is): sooty, iced, a white
  // flicker, a dark shade, a glow or a wet sheen, fading out.
  drawStatusTint(c, st, A, draw) {
    const fade = 1 - st.t / st.life, el = st.el;
    const layers = {burn: [[0, .4]], freeze: [[2, .55], [1, .2]], shock: Math.floor(st.t / 60) % 2 ? [[1, .8]] : [],
                    gloom: [[0, .3]], shine: [[1, .35]], wet: [[2, .25]], poison: []}[el] || [];
    for (const [i, a] of layers) { c.globalAlpha = a * fade; draw(A.sil[i]); }
    c.globalAlpha = 1;
  }
  // Around the target: smoke and embers, ice crystals, sparks, bubbles, mist, sparkles or drops.
  drawStatusFx(c, st, box) {
    const p = st.t / st.life, fade = 1 - p, h = box.b - box.t, w = box.r - box.l, z = Math.max(1, h / 30), T = wpx(1, z);
    const cx = (box.l + box.r) / 2, P = (x, y, col, n = T) => { c.fillStyle = col; c.fillRect(Math.round(x), Math.round(y), n, n); };
    c.globalAlpha = fade;
    switch (st.el) {
      case 'burn':
        for (let k = 0; k < 3; k++) {
          const x = box.l + w * (.25 + k * .25), y = box.t - p * 10 * z - (k % 2) * 3 * z;
          c.globalAlpha = .55 * fade; this.pixBall(c, x, y, (1.5 + p * 3) * z, k % 2 ? '#9aa0aa' : '#5b616c');
        }
        c.globalAlpha = fade;
        for (let k = 0; k < 5; k++) P(box.l + w * ((k * .37 + .1) % 1), box.t + h * .3 - p * 14 * z - k * 2 * z, k % 2 ? '#ff7a2a' : '#ffd84a');
        break;
      case 'freeze':
        for (let k = 0; k < 4; k++) {
          const x = k % 2 ? box.r - 2 * z : box.l + 2 * z, y = box.t + h * (.2 + k * .2), on = Math.floor(st.t / 120 + k) % 2;
          P(x - T, y, '#ffffff', T); P(x + T, y, '#ffffff', T); P(x, y - T, on ? '#ffffff' : '#c7f3ff', T); P(x, y + T, '#c7f3ff', T); P(x, y, '#59b4ff', T);
        }
        break;
      case 'shock':
        for (let k = 0; k < 4; k++) {
          if (Math.floor(st.t / 50 + k) % 2) continue;
          const a = k * TAU / 4 + .5, x0 = cx + Math.cos(a) * w * .5, y0 = box.t + h * .5 + Math.sin(a) * h * .45;
          this.pixLine(c, x0, y0, x0 + 3 * z, y0 - 2 * z, T, '#fff27a'); this.pixLine(c, x0 + 3 * z, y0 - 2 * z, x0 + 2 * z, y0 + 2 * z, T, '#f0b400');
        }
        break;
      case 'poison':
        for (let k = 0; k < 5; k++) {
          const x = box.l + w * (.15 + k * .18), y = box.t + h * .2 - ((p * 16 + k * 3) % 14) * z, r = (1 + (k % 2)) * z;
          for (let a = 0; a < TAU; a += .7) P(x + Math.cos(a) * r, y + Math.sin(a) * r, k % 2 ? '#a6e35a' : '#5e8f2a');
        }
        break;
      case 'gloom':
        c.globalAlpha = .35 * fade;
        for (let k = 0; k < 4; k++) this.pixBall(c, box.l + w * (k / 3), box.t + h * (.3 + (k % 2) * .35) - p * 4 * z, (3 + p * 2) * z, k % 2 ? '#4d4560' : '#7a4ab0');
        break;
      case 'shine':
        for (let k = 0; k < 5; k++) {
          if (Math.floor(st.t / 90 + k) % 3 === 0) continue;
          const x = box.l + w * ((k * .29 + .1) % 1), y = box.t + h * ((k * .41 + .15) % 1) - p * 4 * z;
          P(x - T, y, '#fff3b0'); P(x + T, y, '#fff3b0'); P(x, y - T, '#fff3b0'); P(x, y + T, '#fff3b0'); P(x, y, '#ffffff');
        }
        break;
      case 'wet':
        for (let k = 0; k < 6; k++) {
          const x = box.l + w * ((k * .23 + .05) % 1), y = box.t + ((p * 20 + k * 5) % (h + 4)) * 1;
          P(x, y, '#9fdcff'); P(x, y + T, '#2f86d6');
        }
        break;
    }
    c.globalAlpha = 1;
  }
  drawStars(c, dark) {
    // White on a dark scene; gold on a light one, where white would vanish.
    const head = dark ? '#ffffff' : '#e0a52a', tail = dark ? '#fff2b0' : '#f0c75e';
    for (const st of this.stars) {
      const fade = 1 - st.t / st.life;
      for (let k = 0; k < 11; k++) {
        c.globalAlpha = fade * (1 - k / 11);
        c.fillStyle = k === 0 ? head : tail;
        c.fillRect(Math.round(st.x - st.vx * k * .006), Math.round(st.y - st.vy * k * .006), 1, 1);
      }
    }
    c.globalAlpha = 1;
  }
  drawFoe(c, gy, dark) {
    const F = this.fight, A = assets[F.foe];
    if (!A) return;
    const bb = A.bb, cx = F.fx + (bb.l + bb.r) / 2, lost = F.done && F.won;
    c.globalAlpha = F.alpha;
    c.fillStyle = this.desk ? 'rgba(0,0,0,.22)' : (dark ? 'rgba(0,0,0,.35)' : 'rgba(60,50,30,.13)');
    c.beginPath(); c.ellipse(cx, gy + .5, (bb.r - bb.l) * .39, this.desk ? 2 : 2.4, 0, 0, TAU); c.fill();
    const flash = F.foeHurt > 0 && Math.floor(F.foeHurt / 80) % 2 === 0;
    c.save(); c.translate(cx + F.dir * 2 * Math.sin(Math.PI * (F.lunge || 0) / 260), gy); c.scale(F.dir === 1 ? -1 : 1, lost ? .92 : 1);
    // Merging flickers in silhouette like an evolution (dark on a light scene, light on a dark one).
    const img = F.white ? A.sil[(dark && !this.desk) ? 1 : 0] : flash ? A.sil[1] : A.img;
    c.drawImage(img, -(bb.l + bb.r) / 2, -bb.b, 64, 64);
    const st = this.status && this.status.foe;
    if (st && !F.white) this.drawStatusTint(c, st, A, im => c.drawImage(im, -(bb.l + bb.r) / 2, -bb.b, 64, 64));
    c.restore();
    if (st && !F.white) this.drawStatusFx(c, st, {l: cx - (bb.r - bb.l) / 2, r: cx + (bb.r - bb.l) / 2, t: gy - (bb.b - bb.t), b: gy});
    c.globalAlpha = 1;
  }
  // ---- idle activities (issue #5): wash, cook, climb, nap, ball, code ----
  // Prop pixel size (whole pixels): 1 for a baby, 2 from Child up, where single pixels read as crumbs.
  actP() { return S.stage <= 2 ? 1 : 2; }
  propX() { return Math.round(this.worldW * (this.desk ? .12 : .08)); }
  // Where a prop `w` wide stands in front of the pet, `gap` away; it turns around when that side has no room.
  // A ball's flight: gravity, bounces that lose speed, rolling friction, the scene's edges for walls. It
  // moves in fixed ticks of BALL_TICK ms whatever the frames are, so it flies the same way at any frame rate
  // and `ballRest` knows exactly where it will lie. Moved by each frame's time, an uneven frame changed its
  // path, the guessed resting place jumped, and the chasing pet twitched after it (2026-11-29).
  ballStep(B, dt, gy, W) {
    B.acc = (B.acc || 0) + dt;
    for (; B.acc >= BALL_TICK; B.acc -= BALL_TICK) this.ballTick(B, gy, W);
  }
  ballTick(B, gy, W) {
    const h = BALL_TICK / 1000;
    B.vy += 320 * h; B.x += B.vx * h; B.y += B.vy * h;
    if (B.y >= gy - B.r) { B.y = gy - B.r; B.vy = Math.abs(B.vy) > 25 ? -B.vy * .5 : 0; B.vx *= 1 - 1.6 * h; }
    if (B.x - B.r < 1) { B.x = 1 + B.r; B.vx = Math.abs(B.vx) * .6; }
    if (B.x + B.r > W - 1) { B.x = W - 1 - B.r; B.vx = -Math.abs(B.vx) * .6; }
    if (Math.abs(B.vx) < 3 && B.vy === 0) B.vx = 0;
  }
  ballRest(B, gy, W) {
    const p = {x: B.x, y: B.y, vx: B.vx, vy: B.vy, r: B.r};
    for (let i = 0; i < 3000 && (p.vx !== 0 || p.vy !== 0); i++) this.ballTick(p, gy, W);
    return p.x;
  }
  actSpot(w, gap = 2) {
    const b = this.bb(), W = this.worldW;
    for (const f of [this.facing, -this.facing]) {
      const x = f < 0 ? this.x + b.l - gap - w : this.x + b.r + gap;
      if (x >= 2 && x + w <= W - 2) return {x, f};
    }
    return null;
  }
  // What it may start now, with weights: nothing for an egg, while asleep, or with anything else going on.
  // Staying in place (Settings) leaves out the ball, the only one that runs around.
  actChoices() {
    if (this.isEgg() || S.sleeping || this.state !== 'idle' || this.fight || this.joining || this.chip || this.guest || this.guests.length) return [];
    if (this.bug && !this.bug.dead) return [];
    const P = this.actP(), b = this.bb(), out = [];
    if (this.actSpot(12 * P)) out.push(['wash', 1]);
    if (this.actSpot(12 * P, 11 * P + 3)) out.push(['cook', 1]);
    if (this.actSpot(7 * P, -2 * P) && this.ground() - (b.b - b.t) - 2 >= 10) out.push(['climb', 1]);
    out.push(['nap', S.mood === 'sleepy' ? 3 : 1]);
    if (!S.still && this.worldW - (b.r - b.l) >= 70 && this.actSpot(4 * P + 2, 1)) out.push(['ball', 1]);
    if (this.working && this.actSpot(11 * P, 0)) out.push(['code', 3]);
    return out;
  }
  // From next(): now and then (ACT_CHANCE a pick, never within ACT_GAP of the last one) start one.
  // `force` (tests) skips the dice and the quiet time, never the rules. Returns what started, or null.
  tryActivity(force = false) {
    if (this.demoMode) return null;   // a move demo shows the move only
    if (!force) {
      if (this.clock - this.actAt < ACT_GAP[VIEW]) return null;
      const chance = ACT_CHANCE[VIEW] * (S.mood === 'sick' ? .5 : 1) * (this.working ? 2 : 1);
      if (Math.random() >= chance) return null;
    }
    const ch = this.actChoices();
    if (!ch.length) return null;
    let r = Math.random() * ch.reduce((n, c) => n + c[1], 0);
    const kind = (ch.find(c => (r -= c[1]) < 0) || ch[ch.length - 1])[0];
    return this.startActivity(kind) ? kind : null;
  }
  startActivity(kind) {
    if (!this.actChoices().some(c => c[0] === kind)) return false;
    const P = this.actP(), b = this.bb(), hgt = b.b - b.t, gy = this.ground(), a = {kind, P, fade: 0};
    const place = (w, gap) => { const sp = this.actSpot(w, gap); this.facing = sp.f; a.px = sp.x; a.pw = w; };
    if (kind === 'wash') place(12 * P, 2);
    else if (kind === 'cook') { place(12 * P, 11 * P + 3); a.steam = []; a.steamIn = 0; }
    else if (kind === 'code') { place(11 * P, 0); a.dur = rand(14000, 20000); a.tick = 0; }
    else if (kind === 'climb') {
      place(7 * P, -2 * P);   // the wall stands a little into its front, so it holds on to it
      a.lift = Math.min(20, gy - hgt - 2);
      a.wallH = Math.min(gy - 2, a.lift + Math.round(hgt * .75));
      a.fade = 1;
    } else if (kind === 'ball') {
      const r = 2 * P + 1, sp = this.actSpot(2 * r, 1);
      this.facing = sp.f;
      a.ball = {x: sp.x + r, y: gy - r, vx: 0, vy: 0, r, rot: 0};
      a.kicks = 0; a.phase = 'kick'; a.pt = 0; a.kicked = false;
    } else if (kind === 'nap') a.bub = 0;
    this.enter('act', {});
    this.act = a;
    return true;
  }
  // The nose bubble of a nap: in front of the face, growing and breathing.
  noseAt() {
    const a = this.act, b = this.bb(), f = this.facing, hgt = b.b - b.t, P = a ? a.P : 1;
    const r = (1.2 + 4.3 * (a && a.bub || 0)) * P * (1 + .18 * Math.sin(this.t / 325));
    // Just inside the front edge (arms and tails often stick out past the face), hanging off the nose.
    return {x: (f < 0 ? this.x + b.l : this.x + b.r) + this.lean - f * (b.r - b.l) * .08 + f * r * .6, y: this.ground() - this.y - hgt * .58, r};
  }
  updateAct(dt, idleBreath) {
    const a = this.act;
    if (!a) { this.enter('idle'); return; }
    const t = this.t, f = this.facing, P = a.P, b = this.bb(), hgt = b.b - b.t, gy = this.ground();
    const front = f < 0 ? this.x + b.l : this.x + b.r;
    if (a.kind === 'wash') {
      // Two dips to the water, a good shake with droplets flying off, a sparkle; the bowl fades away.
      const bx = a.px + a.pw / 2, by = gy - BOWL.length * P;
      if (t < 1400) {
        const ph = (t % 700) / 700, dip = Math.sin(Math.PI * ph);
        this.lean = f * 2.4 * dip; this.sway = -2 * dip; this.sy = 1 - .05 * dip; this.sx = 1 / this.sy; this.breath = .02;
        const n = Math.floor(t / 700);
        if (ph > .5 && a.dips !== n + 1) {
          a.dips = n + 1;
          for (let i = 0; i < 5; i++) this.parts.push({x: bx + rand(-3, 3) * P, y: by, vx: rand(-18, 18), vy: rand(-55, -30), t: 0, life: rand(350, 600), c: Math.random() < .5 ? '#8fd0ff' : '#ffffff', s: P});
        }
      } else if (t < 2800) {
        this.sway = 3.2 * Math.sin(t / 26); this.lean = -this.sway * .5; this.sy = 1 + .03 * Math.sin(t / 19); this.breath = .02;
        a.drop = (a.drop || 0) + dt;
        if (a.drop >= 70) {
          a.drop = 0;
          const cx = this.x + (b.l + b.r) / 2, side = Math.random() < .5 ? -1 : 1;
          this.parts.push({x: cx + side * (b.r - b.l) * .45, y: gy - rand(.3, .9) * hgt, vx: side * rand(30, 65), vy: rand(-45, -15), t: 0, life: rand(300, 520), c: Math.random() < .7 ? '#5fb8e6' : '#bfe8ff', s: P});
        }
      } else {
        idleBreath();
        if (!a.shone) { a.shone = true; this.sparkle(this.x + (b.l + b.r) / 2, gy - hgt + 2, 8); }
        a.fade = Math.min(1, (t - 2800) / 600);
        if (t >= 3400) this.enter('idle', {dur: rand(900, 1800)});
      }
      return;
    }
    if (a.kind === 'cook') {
      // Stirring a pot on a little fire (steam rising), a ding, a piece of meat hops out and is eaten in three bites.
      const potTop = gy - (POT.length + 3) * P;
      a.steam = a.steam.filter(w => { w.t += dt; w.y -= 12 * dt / 1000; w.x += w.vx * dt / 1000; return w.t < w.life; });
      if (t < 3000) {
        a.steamIn -= dt;
        if (a.steamIn <= 0) { a.steamIn = 260; a.steam.push({x: a.px + rand(2, a.pw - 2), y: potTop, vx: rand(-4, 4), t: 0, life: rand(700, 1100)}); }
        const st = Math.sin(t / 240);
        this.lean = f * 1.4 * st; this.sway = .9 * st; this.rot = .035 * st; this.breath = .02;
        return;
      }
      if (!a.meat) {
        this.excl = 600;
        const mw = MEAT[0].length * P;
        a.meat = {x0: a.px + a.pw / 2, y0: potTop - 2 * P, x1: front + f * (mw / 2 + 1), y1: gy - MEAT.length * P, t: 0, bites: 0, x: 0, y: 0};
      }
      const m = a.meat; m.t += dt;
      const fly = Math.min(1, m.t / 450);
      m.x = m.x0 + (m.x1 - m.x0) * fly; m.y = m.y0 + (m.y1 - m.y0) * fly - 16 * Math.sin(Math.PI * fly);
      a.fade = Math.min(1, m.t / 900);   // the pot goes; the meat stays until eaten
      const k = m.t - 600;
      if (k < 0) { idleBreath(); return; }
      const bite = 420, n = Math.floor(k / bite), kk = k % bite;
      if (n >= 3) { this.enter('hop', {h: this.hopH * .6, dur: 460, then: () => this.enter('hop', {h: this.hopH * .4, dur: 380})}); return; }
      const dip = kk < 160 ? Math.sin(Math.PI * kk / 160) : 0;
      this.lean = 1.6 * dip * f; this.sway = -2.4 * dip; this.sy = 1 - .04 * dip; this.breath = .02;
      const bites = n + (kk >= 160 ? 1 : 0);
      if (bites > m.bites) {
        m.bites = bites;
        for (let i = 0; i < 3; i++) this.parts.push({x: m.x, y: m.y + 2 * P, vx: rand(-15, 15), vy: rand(-30, -10), t: 0, life: rand(250, 420), c: MEAT_C.M, s: 1});
      }
      return;
    }
    if (a.kind === 'climb') {
      // A little climbing wall in front: it fades in, three pulls up, a wobble at the top, a slide down, a landing.
      a.fade = t < 300 ? 1 - t / 300 : t > 3950 ? Math.min(1, (t - 3950) / 300) : 0;
      if (t < 300) { idleBreath(); return; }
      if (t < 2700) {
        const k = t - 300, st = Math.floor(k / 800), p = (k % 800) / 800, from = a.lift * st / 3, to = a.lift * (st + 1) / 3;
        if (p < .3) { this.y = from; this.sy = 1 - .1 * Math.sin(Math.PI * p / .3); this.sx = 1 / this.sy; }
        else { const e = easeIO((p - .3) / .7); this.y = from + (to - from) * e; this.sy = 1 + .05 * Math.sin(Math.PI * e); this.sx = 1 / this.sy; }
        this.lean = f * 1.2; this.rot = f * .07; this.breath = .02;
        if (p >= .3 && a.pull !== st + 1) {
          a.pull = st + 1;
          for (let i = 0; i < 2; i++) this.parts.push({x: a.px + rand(0, a.pw), y: gy - this.y, vx: rand(-10, 10), vy: rand(-12, 4), t: 0, life: 380, c: '#9a8a72', s: 1});
        }
        return;
      }
      if (t < 3300) { this.y = a.lift; this.rot = f * .07; this.sway = 2.2 * Math.sin(t / 80); this.lean = f * 1.2 + .8 * Math.sin(t / 110); this.breath = .02; return; }
      if (t < 3700) {
        const p = (t - 3300) / 400; this.y = a.lift * (1 - p * p); this.sy = 1.06; this.sx = .95; this.lean = f * .8;
        return;
      }
      if (!a.landed) {
        a.landed = true;
        for (let i = 0; i < 6; i++) this.parts.push({x: front + rand(-4, 4), y: gy - 1, vx: rand(-22, 22), vy: rand(-18, -6), t: 0, life: rand(250, 420), c: '#c9b99c', s: 1});
      }
      if (t < 3950) { this.sy = .88; this.sx = 1.08; return; }
      idleBreath();
      if (t >= 4250) this.enter('idle', {dur: rand(900, 1800)});
      return;
    }
    if (a.kind === 'nap') {
      // It nods off, a nose bubble swells with each breath, pops, and it wakes with a start.
      const e = easeIO(Math.min(1, t / 900)), slow = t > 900 ? Math.sin((t - 900) / 650) : 0;
      this.lean = f * (1.3 * e + .4 * slow); this.sy = 1 - .03 * e; this.sx = 1 / this.sy;
      this.breath = .02 + (t > 900 ? .04 * (.5 + .5 * slow) : 0);
      if (t > 900) a.bub = Math.min(1, (t - 900) / 4400);
      if (t >= 5300) {
        const nb = this.noseAt();
        for (let i = 0; i < 10; i++) {
          const ang = TAU * i / 10;
          this.parts.push({x: nb.x + Math.cos(ang) * nb.r, y: nb.y + Math.sin(ang) * nb.r, vx: Math.cos(ang) * 30, vy: Math.sin(ang) * 30 - 10, t: 0, life: rand(250, 400), c: Math.random() < .5 ? '#ffffff' : '#bfe8ff', s: 1});
        }
        this.excl = 700;
        this.enter('hop', {h: this.hopH * .9, dur: 480});
      }
      return;
    }
    if (a.kind === 'ball') {
      // A ball with gravity, bounces that lose speed, rolling friction and the scene's edges for walls.
      const B = a.ball, W = this.worldW;
      this.ballStep(B, dt, gy, W);
      B.rot += B.vx * dt / 1000 / B.r;
      // Rolling slowly on the ground: near enough at rest to kick it, or to call the game over. Waiting for a
      // dead stop kept it standing for seconds before a ball that no longer seemed to move.
      const settled = B.vy === 0 && Math.abs(B.vx) < 10, still = B.vx === 0 && B.vy === 0;
      a.pt += dt;
      if (a.phase === 'kick') {
        // Wind up, kick: the third kick goes high, and then it watches the ball come to rest.
        if (a.pt < 220) { const p = a.pt / 220; this.lean = -f * 2 * p; this.sy = 1 - .08 * p; this.sx = 1 / this.sy; }
        else if (a.pt < 340) {
          this.lean = f * 4; this.sx = 1.06; this.sy = .95;
          if (!a.kicked) {
            a.kicked = true; a.kicks++;
            const last = a.kicks >= 3;
            B.vx = f * (last ? rand(45, 60) : rand(60, 95)); B.vy = -(last ? rand(120, 140) : rand(60, 100));
            for (let i = 0; i < 3; i++) this.parts.push({x: B.x, y: gy - 1, vx: rand(-12, 12), vy: rand(-14, -4), t: 0, life: 300, c: '#c9b99c', s: 1});
          }
        } else { a.phase = 'chase'; a.pt = 0; a.kicked = false; }
        return;
      }
      if (a.phase === 'end') {
        idleBreath();
        a.fade = Math.min(1, a.pt / 500);
        if (a.pt >= 500) {
          if (a.thrown && a.surprise) { this.enter('idle'); this.startle(a.surprise); return; }
          if (a.thrown) this.beHappy(a.say);
          this.enter('hop', {h: this.hopH * 1.1, dur: 520});
        }
        return;
      }
      if (this.t > 15000 || (a.kicks >= 3 && settled && a.pt > 400)) { a.phase = 'end'; a.pt = 0; return; }
      // Run to where the ball will come to rest and stand with its front just behind it, then kick the ball
      // once it has rolled up. Following where the ball was made it stop and start on every frame while the
      // ball rolled slowly on, and turn about whenever the ball flew over it (2026-11-29).
      const rest = this.ballRest(B, gy, W), cx = this.x + (b.l + b.r) / 2, lo = -b.l + 2, hi = W - b.r - 2;
      // The side it stands on: kept until the spot is clearly past it, or there is no room there by a wall.
      if (!a.side || (Math.sign(rest - cx) === -a.side && Math.abs(rest - cx) > 6)) a.side = Math.sign(rest - cx) || f;
      const spot = side => side > 0 ? rest - B.r - 1 - b.r : rest + B.r + 1 - b.l;
      if (spot(a.side) < lo || spot(a.side) > hi) a.side = -a.side;
      const goal = Math.max(lo, Math.min(hi, spot(a.side))), gap = goal - this.x;
      // The spot holds until the next kick (the ball's path is fixed), so it runs there once and stays.
      // A few pixels it shuffles, standing. Making room for a ball coming back to it, it steps back still
      // facing the ball; it turns its back on the ball only for a real run (turning away and straight back
      // looked like shaking its head).
      if (Math.abs(gap) > 1) {
        if (!a.running) { a.running = true; a.runT = 0; a.shuffle = true; }
        if (Math.abs(gap) > 6) a.shuffle = false;
        if (Math.abs(gap) > (Math.sign(gap) === a.side ? 6 : 16)) this.facing = Math.sign(gap);
        a.runT += dt;
        this.x += Math.sign(gap) * Math.min(this.speed * 1.4 * dt / 1000, Math.abs(gap));
        if (a.shuffle) idleBreath();
        else {
          const ph = (a.runT % 300) / 300, lift = Math.sin(Math.PI * ph);
          this.y = 1.6 * lift; this.sy = 1 - .035 * (1 - lift); this.sx = 1 / this.sy; this.sway = -1.6; this.breath = .02;
        }
      } else {
        a.running = false; this.facing = a.side;
        idleBreath();
        // Kick a settled ball lying at its front (a moving one goes on rolling into its spot first).
        const foot = a.side > 0 ? this.x + b.r + 1 + B.r : this.x + b.l - 1 - B.r;
        // A ball at a dead stop it kicks from where it stands, as before (a wall may leave no room at the ball).
        const reach = Math.abs(B.x - foot) <= 2 || still;
        if (settled && reach && a.kicks < 3 && a.pt > 250) { a.phase = 'kick'; a.pt = 0; }
      }
      return;
    }
    if (a.kind === 'code') {
      // At a little laptop while the coding agent works: typing in bursts, keys clicking.
      if (!this.working || t >= a.dur) { this.enter('stretch', {dur: 1100}); return; }
      const k = Math.floor(t / 110) % 2, burst = Math.sin(t / 900) > -.3;
      this.breath = .02; this.lean = f * (1 + (burst ? .5 * k : 0)); this.sy = 1 - (burst ? .02 * k : 0); this.sx = 1 / this.sy;
      a.tick += dt;
      if (burst && a.tick > 260) {
        a.tick = 0;
        this.parts.push({x: a.px + rand(2, a.pw - 2), y: gy - 2 * P, vx: rand(-6, 6), vy: rand(-26, -14), t: 0, life: 260, c: '#ffffff', s: 1});
      }
      return;
    }
  }
  // An activity's props: those behind the pet (`front` false) and those in front of it.
  drawAct(c, gy, dark, front) {
    const a = this.act, P = a.P, desk = this.desk;
    const bits = (rows, col, x, y, skip) => rows.forEach((row, r) => [...row].forEach((v, k) => {
      if (v === '.' || !col[v] || (skip && skip(k))) return;
      c.fillStyle = col[v]; c.fillRect(Math.round(x) + k * P, Math.round(y) + r * P, P, P);
    }));
    const shadow = (cx, w) => {
      c.fillStyle = desk ? 'rgba(0,0,0,.2)' : (dark ? 'rgba(0,0,0,.3)' : 'rgba(60,50,30,.12)');
      c.beginPath(); c.ellipse(cx, gy + .5, w / 2, desk ? 1.6 : 2, 0, 0, TAU); c.fill();
    };
    const alpha = 1 - (a.fade || 0);
    if (!front && a.kind === 'wash') {
      c.globalAlpha = alpha;
      shadow(a.px + a.pw / 2, a.pw);
      bits(BOWL, BOWL_C, a.px, gy - BOWL.length * P);
      // A glint drifting across the water.
      const gx = Math.round(a.px) + P * (2 + Math.floor(performance.now() / 160) % 8);
      c.fillStyle = '#ffffff'; c.fillRect(gx, gy - (BOWL.length - 1) * P, P, P);
    }
    if (!front && a.kind === 'cook') {
      const top = gy - (POT.length + 3) * P;
      c.globalAlpha = alpha;
      shadow(a.px + a.pw / 2, a.pw);
      // Logs and a flickering fire under the pot.
      c.fillStyle = '#7a4a2a'; c.fillRect(Math.round(a.px + 2 * P), gy - P, 8 * P, P);
      const fl = Math.floor(performance.now() / 120) % 2;
      for (let i = 0; i < 3; i++) {
        const fx = Math.round(a.px + (3 + i * 2.5) * P), h = ((i + fl) % 2 ? 2 : 1) * P;
        c.fillStyle = '#ff7a2a'; c.fillRect(fx, gy - P - h, P, h);
        c.fillStyle = '#ffd84a'; c.fillRect(fx, gy - P - h, P, P);
      }
      bits(POT, POT_C, a.px, top);
      c.fillStyle = desk || dark ? '#f1f3f7' : '#c8cfd9';
      for (const w of a.steam) {
        c.globalAlpha = alpha * .8 * (1 - w.t / w.life);
        c.fillRect(Math.round(w.x), Math.round(w.y), P, P);
        c.fillRect(Math.round(w.x) + (Math.sin(w.t / 120) > 0 ? P : -P), Math.round(w.y) - P, P, P);
      }
      c.globalAlpha = 1;
      const m = a.meat;
      if (m) {
        // Bitten from the side that faces the pet: three columns a bite, the far bone stays to the end.
        const cols = MEAT[0].length, cut = m.bites * 3, nearLeft = this.facing > 0;
        bits(MEAT, MEAT_C, m.x - cols * P / 2, m.y, k => nearLeft ? k < cut : k >= cols - cut);
      }
    }
    if (!front && a.kind === 'climb') {
      const H = a.wallH, x = Math.round(a.px), w = a.pw, top = gy - H;
      c.globalAlpha = alpha;
      shadow(x + w / 2, w + 2);
      c.fillStyle = '#6e604c'; c.fillRect(x, top, w, H);
      c.fillStyle = '#9a8a72'; c.fillRect(x + P, top + P, w - 2 * P, H - P);
      c.fillStyle = '#bfae92'; c.fillRect(x + P, top + P, P, H - P);
      c.fillStyle = '#857660';
      for (let yy = top + 4 * P; yy < gy - P; yy += 4 * P) c.fillRect(x + P, yy, w - 2 * P, P);
      // Colorful holds, the way a climbing wall has them.
      for (let i = 0, yy = gy - 4 * P; yy > top + P; i++, yy -= 5 * P) {
        c.fillStyle = HOLDS[i % HOLDS.length];
        c.fillRect(x + (i % 2 ? w - 3 * P : P), yy, 2 * P, P);
      }
    }
    if (!front && a.kind === 'ball') {
      const B = a.ball;
      c.globalAlpha = alpha;
      shadow(B.x, B.r * 2 * (1 - Math.min(1, (gy - B.r - B.y) / 30) * .5));
      this.pixBall(c, B.x, B.y, B.r, '#3a3f4a');
      this.pixBall(c, B.x, B.y, B.r - .8, '#ffffff');
      // Two stripes that turn as it rolls.
      for (const [off, col] of [[0, '#ff5a6a'], [Math.PI / 2, '#59b4ff']]) {
        c.fillStyle = col;
        for (let k = -(B.r - 1.2); k <= B.r - 1.2; k += .5) {
          c.fillRect(Math.round(B.x + Math.cos(B.rot + off) * k), Math.round(B.y + Math.sin(B.rot + off) * k), 1, 1);
        }
      }
    }
    if (front && a.kind === 'code') {
      const top = gy - LAPTOP.length * P;
      shadow(a.px + a.pw / 2, a.pw);
      bits(LAPTOP, LAPTOP_C, a.px, top);
      // Lines of code scrolling up the screen.
      const scroll = Math.floor(performance.now() / 350);
      for (let r = 0; r < 4; r++) {
        const n = scroll + r, len = 2 + (n * 7 + r * 3) % 6;
        c.fillStyle = CODE_C[n % CODE_C.length];
        c.fillRect(Math.round(a.px) + 2 * P + ((n % 3) ? P : 0), top + (1 + r) * P, Math.min(len, 6) * P, P);
      }
    }
    if (front && a.kind === 'nap' && a.bub > 0) {
      const nb = this.noseAt();
      c.globalAlpha = .85;
      this.pixBall(c, nb.x, nb.y, nb.r, '#7cc0ea');
      this.pixBall(c, nb.x, nb.y, Math.max(.5, nb.r - .9), '#d6f0ff');
      c.fillStyle = '#ffffff'; c.fillRect(Math.round(nb.x - nb.r * .4), Math.round(nb.y - nb.r * .45), P, P);
    }
    c.globalAlpha = 1;
  }
  // ---- update ----
  update(dt) {
    dt = Math.min(dt, 50);
    const T = performance.now();
    this.t += dt;
    this.clock += dt;
    this.loves = this.loves.filter(h => { h.t += dt; if (h.t > 0) { h.y -= 16 * dt / 1000; h.x += h.vx * dt / 1000; } return h.t < h.life; });
    // The way it leans (step 30): a few motes in its attribute's color rise around it, swaying, and fade.
    if (AURA[S.aura] && !this.isEgg() && !this.fight && this.state !== 'evolve' && this.state !== 'sleep') {
      this.moteIn -= dt;
      if (this.moteIn <= 0) {
        const b = this.bb();
        // Beside the body (on it they were lost), a few bigger than one point.
        this.moteIn = rand(320, 620);
        const side = Math.random() < .5 ? this.x + b.l - rand(1, 7) : this.x + b.r + rand(1, 7);
        this.motes.push({x: side, y: this.ground() - this.y - rand(0, (b.b - b.t) * .7), vy: -rand(8, 14),
                         t: 0, life: rand(1600, 2500), c: AURA[S.aura], ph: rand(0, 6.28), s: Math.random() < .4 ? 2 : 1});
      }
    }
    this.motes = this.motes.filter(m => { m.t += dt; m.y += m.vy * dt / 1000; m.x += Math.sin(m.ph + m.t / 320) * 2.4 * dt / 1000; return m.t < m.life; });
    this.sx = 1; this.sy = 1; this.lean = 0; this.y = 0; this.breath = 0; this.sway = 0; this.rot = 0;
    const target = this.facing === -1 ? 1 : -1, fstep = dt / 90;
    this.flipX = this.flipX < target ? Math.min(target, this.flipX + fstep) : Math.max(target, this.flipX - fstep);
    if (this.state !== 'sleep') this.dim = Math.max(0, this.dim - dt / 500);
    if (this.flash > 0) this.flash = Math.max(0, this.flash - dt / 550);
    if (this.shake > 0) this.shake -= dt;
    if (this.excl > 0) this.excl -= dt;
    this.zs = this.zs.filter(z => (z.t += dt) < z.life);
    this.updateGuest(dt); this.updateStars(dt);
    // Interrupted anyway (a new egg, ...): drop the fight, and what waited for it runs now instead of never.
    if (this.fight && this.state !== 'duel' && this.state !== 'attack' && this.state !== 'merge') { this.fight = null; if (!this.joining) this.runLater(); }
    this.updateJoin(dt);
    if (S.mood === 'sleepy' && this.state !== 'sleep' && this.state !== 'evolve') {
      this.moodT = (this.moodT || 0) + dt;
      if (this.moodT > 4200) {
        this.moodT = 0; const b = this.bb();
        this.zs.push({x: this.facing < 0 ? this.x + b.l + 2 : this.x + b.r - 7, y: this.ground() - 64 + b.t - 4, t: 0, life: 2200, dir: this.facing});
      }
    }
    this.parts = this.parts.filter(p => { p.t += dt; p.x += p.vx * dt / 1000; p.y += p.vy * dt / 1000; p.vy += 60 * dt / 1000; return p.t < p.life; });
    this.shots = this.shots.filter(s => {
      if (s.hold !== undefined) { s.t += dt; s.hold -= dt; return s.hold > 0; }   // a landed beam or bolt lingers
      if (s.wait > 0) { s.wait -= dt; return true; }   // a bullet waiting its turn in a burst
      const px = s.x, py = s.y;   // where it was: hits are checked along the whole step, not just where it lands
      if (s.g) s.vy += s.g * dt / 1000;   // a thrown shot falls
      s.t += dt; s.x += s.vx * dt / 1000; s.y += s.vy * dt / 1000;
      const back = -Math.sign(s.vx);
      // Step 35: an Ultimate's shot leaves afterimage sparks in its colors.
      if ((s.size || 1) >= 2.1 && !SOFT.includes(s.kind) && s.form !== 'bullets' && Math.random() < .45) {
        this.parts.push({x: s.x + back * rand(0, s.r), y: s.y + rand(-s.r, s.r) * .5, vx: back * rand(6, 18), vy: rand(-10, 4), t: 0,
                         life: rand(180, 320), c: s.pal[Math.random() < .5 ? 0 : 1], s: 1});
      }
      if (s.sig) {
        this.sigTrail(s, back);
      } else if (s.form) {
        this.formTrail(s, back);
      } else if (s.kind === 'missile') {
        // Speeds up, so it steers to its target every frame: the other Digimon's body or a bug.
        const k = s.size || 1, sp = Math.min(300, Math.abs(s.vx) + 300 * dt / 1000);
        s.vx = (Math.sign(s.vx) || 1) * sp;
        const g = this.bug;
        if (s.duel && s.ty !== undefined) s.vy = (s.ty - s.y) / Math.max(.06, Math.abs(s.tx - s.x) / sp);
        else if (!s.duel && g && !g.dead) s.vy = (this.ground() - 4 * g.sc - s.y) / Math.max(.06, Math.abs(g.x + 5 * g.sc - s.x) / sp);
        // A thick smoke trail with sparks from the exhaust.
        const tail = s.x + back * 5 * k;
        for (let i = 0; i < Math.ceil(k * 1.5); i++) this.parts.push({x: tail + back * rand(0, 3 * k), y: s.y + rand(-k, k), vx: back * rand(3, 10), vy: rand(-10, -2), t: 0, life: rand(380, 700), c: Math.random() < .5 ? '#d5d9df' : '#9aa0aa', s: Math.random() < .5 ? Math.round(2 * k) : Math.round(1.5 * k) || 1});
        if (Math.random() < .5) this.parts.push({x: tail, y: s.y, vx: back * rand(10, 25), vy: rand(-6, 6), t: 0, life: rand(120, 220), c: Math.random() < .5 ? '#ffb53b' : '#fff3c4', s: 1});
      } else if (s.kind === 'ice') {
        for (let i = 0; i < 2; i++) this.parts.push({x: s.x + back * rand(0, s.r * 1.5), y: s.y + rand(-s.r, s.r), vx: s.vx * .1, vy: rand(-6, 6), t: 0, life: rand(250, 500), c: Math.random() < .5 ? '#ffffff' : '#c7f3ff', s: Math.random() < .5 ? wpx(2, s.size || 1) : wpx(1, s.size || 1)});
      } else if (s.kind === 'light') {
        const z = s.size || 1;
        for (let i = 0; i < 2; i++) if (Math.random() < .8) this.parts.push({x: s.x + back * rand(2, 8) * z, y: s.y + rand(-4, 4) * z, vx: back * rand(4, 14), vy: rand(-8, 8), t: 0, life: rand(300, 550), c: [s.pal[2], s.pal[1], s.pal[0]][Math.floor(rand(0, 3))], s: Math.random() < .4 ? wpx(2, z) : wpx(1, z)});
      } else if (s.kind !== 'claw' && s.kind !== 'beam' && s.kind !== 'electric' && !SOFT.includes(s.kind)) {
        for (let i = 0; i < (s.kind === 'gaia' ? 2 : 1) * Math.round(s.size || 1); i++) if (Math.random() < .75) this.parts.push({x: s.x + back * s.r * .7 + rand(-1, 1), y: s.y + rand(-s.r * .5, s.r * .5), vx: -s.vx * .05, vy: rand(-14, -4), t: 0, life: rand(200, 380), c: s.pal[Math.random() < .5 ? 1 : 2], s: wpx(.8, s.size || 1)});
      }
      if (s.duel) {
        if (!s.done && (s.vx > 0 ? s.x >= s.tx : s.x <= s.tx)) {
          s.done = true;
          if (s.hit) {
            this.boom(s.x, s.y, s);
            if (this.fight) { if (s.mine) this.fight.foeHurt = 520; else this.fight.hurt = 520; }
            this.react(s.mine ? 'foe' : 'me', elementOf(s));
            if (lingers(s)) { s.hold = 220; return true; }
            return false;
          }
          if (s.kind === 'bind' || s.kind === 'melee') return false;   // a missed tendril or punch is gone
        }
        return s.x > -12 && s.x < this.worldW + 12;
      }
      if (s.kind === 'bind' && Math.abs(s.x - s.ox) > 120) return false;   // out of reach
      const g = this.bug;
      // A fast move (a beam crosses 23-26 points in one frame at 20 frames a second) can pass a bug that
      // stands right in front within one step, so test the segment it travelled, not only its end point.
      const at = g && !g.dead && (s.form === 'strike'
        ? (Math.min(px, s.x) - 2 <= g.x + 5.5 * g.sc && Math.max(px, s.x) + 2 >= g.x + 5.5 * g.sc ? {x: g.x + 5.5 * g.sc, y: this.ground() - 4 * g.sc} : null)
        : segmentHit(px, py, s.x, s.y, g.x + 5.5 * g.sc, this.ground() - 4 * g.sc, s.r + 6 * g.sc));
      if (at) {
        s.x = at.x; s.y = at.y;
        this.boom(s.x, s.y, s);
        const el = elementOf(s);
        if (el) g.status = {el, t: 0, life: REACT_LIFE};
        g.hp -= 1; g.hit = 220;
        if (g.hp <= 0) {
          g.dead = true; g.t = 0; post({cmd: 'bugDefeated', count: g.big ? 3 : 1, golden: !!g.golden});
          if (g.golden) { this.sparkle(g.x + 5.5, this.ground() - 4, 16); if (S.goldenText) this.callout = {text: S.goldenText, t: 0, life: 1500}; }
        }
        else g.x -= g.dir * 6;   // knocked back, still coming
        if (lingers(s)) { s.hold = 220; return true; }
        return false;
      }
      if (s.x < 3 || s.x > this.worldW - 3 || s.y > this.ground()) { this.boom(s.x, Math.min(s.y, this.ground() - 2), s); return false; }
      return true;
    });
    this.booms = this.booms.filter(b => (b.t += dt) < (b.life || 320));
    for (const who of ['me', 'foe']) { const st = this.status && this.status[who]; if (st && (st.t += dt) >= st.life) delete this.status[who]; }
    if (this.bug && this.bug.status && (this.bug.status.t += dt) >= this.bug.status.life) this.bug.status = null;
    if (this.callout && (this.callout.t += dt) > this.callout.life) this.callout = null;
    if (!this.callout && this.tellQ && this.tellQ.length && this.state !== 'evolve' && this.state !== 'graduate') {
      this.callout = {text: this.tellQ.shift(), t: 0, life: 2300};
    }
    this.rings = this.rings.filter(g => (g.t += dt) < g.life);
    if (this.banner && (this.banner.t += dt) > this.banner.life) this.banner = null;
    if (this.bug) {
      const g = this.bug; g.t += dt;
      if (g.hit > 0) g.hit -= dt;
      if (g.dead) { if (g.t > 300) this.bug = null; }
      else if (this.state !== 'held') {
        g.x += g.dir * (g.big ? 9 : 14) * dt / 1000;
        const b = this.bb(), petL = this.x + b.l, petR = this.x + b.r, w = 11 * g.sc;
        if (g.dir > 0 && g.x + w > petL - 4 && g.x < petR) g.x = petL - 4 - w;
        if (g.dir < 0 && g.x < petR + 4 && g.x + w > petL) g.x = petR + 4;
      }
    } else if (!this.isEgg() && (this.canAct() || this.state === 'act') && this.state !== 'alert') {
      this.bugIn -= dt;
      if (this.bugIn <= 0) { this.spawnBug(); this.bugIn = (this.desk ? rand(40000, 110000) : rand(25000, 60000)) * (S.fortune === 'bugSwarm' ? .5 : 1); }
    }
    const g0 = this.bug;
    if (g0 && !g0.dead && !g0.noticed && g0.x > -4 && g0.x < this.worldW - 7 && (this.canAct() || this.state === 'act') && this.state !== 'alert' && !this.isEgg()) {
      g0.noticed = true; this.excl = 600; this.facing = (g0.x + 5) < (this.x + 32) ? -1 : 1; this.enter('alert', {});
    }
    const d = this.d;
    const idleBreath = () => { this.breath = .03 * (.5 + .5 * Math.sin(TAU * T / 1900)); this.sway = .6 * Math.sin(TAU * T / 3700); };
    switch (this.state) {
      case 'duel': idleBreath(); this.updateDuel(dt); break;
      case 'merge': idleBreath(); this.updateMerge(dt); break;
      case 'act': this.updateAct(dt, idleBreath); break;
      case 'idle':
        idleBreath();
        if (this.demoMode) {
          // The dex's move demo: the move again every couple of seconds at a target that never runs or falls.
          if (!this.bug || this.bug.dead) this.dummy();
          if (this.t > 2200) this.attack();
          break;
        }
        if (this.bug && !this.bug.dead && this.bug.noticed && this.t > 350) { this.attack(); break; }
        if (this.t >= d.dur) this.next();
        break;
      case 'alert': idleBreath(); if (this.t >= 550) this.attack(); break;
      case 'attack': {
        if (d.pu === undefined) {
          // Step 35: a Perfect or an Ultimate gathers itself first (a signature has its own charge).
          d.tier = d.sig ? 0 : fxTier(sizeOf(S.stage));
          d.pu = POWER_UP[d.tier];
          if (d.pu) {
            const mv = moveOf(this.key);
            d.puPal = this.shotFrom(k0(d), this.x, this.bb(), this.facing, S.line, 0, 0, 0, mv.tint, S.stage, d.form, null, null).pal;
          }
        }
        if (this.t < d.pu) { this.powerUp(this.t / d.pu, d); break; }
        const t = this.t - d.pu, f = this.facing, k = d.kind, [w, s1, rc] = (d.sig && SIGS[d.sig].time) || TIMING[k] || TIMING.fire, t1 = w, t2 = w + s1;
        const fm = d.form;
        if (t < t1 && fm && this.formPose(fm, 'charge', t / w, f)) {
          // the form's own wind-up
        } else if (t >= t1 && t < t2 && fm && this.formPose(fm, 'release', (t - t1) / s1, f)) {
          if (!d.fired) { d.fired = true; d.ft = t; this.fire(k, 0); }
        } else if (t < t1) {
          const p = t / w;
          if (k === 'gaia') { this.sy = 1 + .08 * p; this.sx = 1 - .04 * p; this.y = 1.5 * p; }
          else if (k === 'claw') { this.sy = 1 - .1 * p; this.sx = 1 + .06 * p; this.lean = -f * 1.2 * p; }
          else if (k === 'melee') { this.sy = 1 - .1 * p; this.sx = 1 + .05 * p; this.lean = -f * 3 * p; }
          else if (k === 'beam') { this.sy = 1 + .05 * p; this.sx = 1 - .03 * p; this.lean = -f * .8 * p; }
          else { this.lean = -f * 1.4 * p; this.sway = 1.6 * p; this.sy = 1 - .08 * p; this.sx = 1 + .05 * p; }
        } else if (t < t2) {
          const p = (t - t1) / s1;
          if (k === 'claw') { this.lean = f * (-1.2 + 7 * p); this.sx = 1.08; this.sy = .96; }
          else if (k === 'melee') { this.lean = f * (-3 + 17 * Math.sin(Math.PI / 2 * p)); this.sx = 1.1; this.sy = .94; }
          else if (k === 'beam') { this.lean = f * -1.5 * p; this.sy = 1.04; }
          else if (k === 'gaia') { this.lean = f * 2.5 * p; this.sway = -3 * p; this.sy = 1.08 - .12 * p; this.y = 1.5 * (1 - p); }
          else { this.lean = f * (-1.4 + 3.6 * p); this.sway = 1.6 - 4 * p; this.sy = .92 + .12 * p; this.sx = 1.05 - .07 * p; }
          if (!d.fired) { d.fired = true; d.ft = t; this.fire(k, 0); }
        } else if (t < t2 + rc) {
          const e = 1 - easeIO((t - t2) / rc);
          // Back from where the release left it (a form's lunge or hop can end further out).
          if (fm && d.lean0 === undefined) { d.lean0 = this.lean; d.y0 = this.y; this.sx = 1; }
          this.lean = fm ? d.lean0 * e : f * (k === 'claw' ? 5.8 : k === 'melee' ? 14 : 2.2) * e;
          if (fm) this.y = (d.y0 || 0) * e;
          this.sway = (k === 'claw' || k === 'melee' ? 0 : -2.4) * e; this.sy = 1 + .04 * e;
        } else if (this.fight) { this.fight.pending = null; this.enter('duel', {}); }
        else this.enter('idle', {dur: rand(700, 1500)});
        if (k === 'missile' && !d.form && !d.sig && d.fired && !d.fired2 && t - d.ft >= 130) { d.fired2 = true; this.fire('missile', 1); }
        break; }
      case 'wobble': { const p = this.t / d.dur; this.rot = .16 * Math.sin(this.t / 70) * (1 - p); if (p >= 1) this.enter('idle'); break; }
      case 'stretch': { const p = Math.min(1, this.t / d.dur); this.breath = .03 + .13 * Math.sin(Math.PI * p); this.sx = 1 - .03 * Math.sin(Math.PI * p); if (p >= 1) this.enter('idle', {dur: rand(900, 2000)}); break; }
      case 'turn': idleBreath(); if (this.t >= 260) this.enter('walk', {x0: this.x, tx: d.tx, dir: d.dir}); break;
      case 'walk': {
        if (!d.dur) d.dur = Math.abs(d.tx - d.x0) / (this.speed * moodSlow()) * 1000 + 400;
        const p = Math.min(1, this.t / d.dur); this.x = d.x0 + (d.tx - d.x0) * easeIO(p);
        const ph = (this.t % 320) / 320, lift = Math.sin(Math.PI * ph), moving = Math.min(1, Math.sin(Math.PI * p) * 3);
        this.y = 1.6 * lift * moving;
        this.sy = 1 - .035 * (1 - lift) * moving; this.sx = 1 / this.sy;
        this.sway = -1.6 * Math.min(1, moving * .85); this.breath = .02;
        if (p >= 1) this.enter('idle', {dur: rand(600, 1800)});
        break; }
      case 'hop': {
        const dur = d.dur || 560, h = d.h || this.hopH, t = this.t, a = 110, l = 110, air = dur - a - l;
        if (t < a) { this.sy = .86; this.sx = 1.1; }
        else if (t < a + air) { const p = (t - a) / air; this.y = h * Math.sin(Math.PI * p); const st = p < .45 ? 1.07 : 1; this.sy = st; this.sx = 1 / st; }
        else if (t < dur) { this.sy = .88; this.sx = 1.08; }
        else { const then = d.then; this.enter('idle', {dur: rand(900, 2000)}); if (then) then(); }
        break; }
      case 'held': {
        const k = .00025, c = .006;
        d.v += (-k * d.s - c * d.v) * dt; d.s += d.v * dt; d.s = Math.max(-9, Math.min(9, d.s));
        this.y = 3; this.sy = 1.05; this.sx = .97;
        this.sway = d.s + .6 * Math.sin(this.t / 90); this.lean = -this.sway;
        break; }
      case 'sleep': {
        this.dim = Math.min(1, this.dim + dt / 700);
        this.breath = .06 * (.5 + .5 * Math.sin(TAU * T / 2800)); this.sy = .97;
        d.zacc += dt;
        if (this.t > 500 && d.zacc >= 1200) {
          d.zacc = 0; const b = this.bb();
          const hx = this.facing < 0 ? this.x + b.l + 2 : this.x + b.r - 7;
          this.zs.push({x: hx, y: this.ground() - 64 + b.t - 6, t: 0, life: 2800, dir: this.facing});
        }
        break; }
      case 'eat': {
        const ch = this.chip; if (!ch) { this.enter('idle'); break; }
        if (!ch.landed) {
          ch.vy += 260 * dt / 1000; ch.y += ch.vy * dt / 1000;
          const g = this.ground() - 12;
          if (ch.y >= g) { ch.y = g; if (ch.vy > 45) ch.vy = -ch.vy * .32; else { ch.landed = true; ch.vy = 0; d.ct = this.t; } }
          idleBreath(); break;
        }
        const k = this.t - d.ct;
        if (this.isEgg()) {
          if (k < 650) { ch.shrink = k / 650; this.rot = .1 * Math.sin(k / 45); }
          else { this.chip = null; this.sparkle(ch.x + 6, ch.y + 6, 10); this.enter('wobble', {dur: 700}); }
          break;
        }
        const bite = 420, n = Math.floor(k / bite), kk = k % bite;
        if (n >= 3) {
          const done = this.chip; this.chip = null;
          if (done.meat && done.surprise) { this.startle(done.surprise); break; }
          if (done.meat) this.beHappy(done.say);
          this.enter('hop', {h: this.hopH * .6, dur: 460, then: () => this.enter('hop', {h: this.hopH * .4, dur: 380})}); break;
        }
        const dip = kk < 160 ? Math.sin(Math.PI * kk / 160) : 0;
        this.lean = 1.6 * dip * this.facing; this.sway = -2.4 * dip; this.sy = 1 - .04 * dip; this.breath = .02;
        ch.bites = n + (kk >= 160 ? 1 : 0);
        break; }
      case 'graduate': {
        const n = d.path.length, T2 = GRAD_BYE + n * GRAD_FORM;
        if (this.t < GRAD_BYE) {
          // Two little goodbye hops.
          const ph = (this.t % 700) / 700; this.y = Math.sin(Math.PI * ph) * this.hopH * .5;
        } else if (this.t < T2) {
          // The forms it grew through, from the first, each a moment with a small flash.
          const i = Math.min(n - 1, Math.floor((this.t - GRAD_BYE) / GRAD_FORM));
          if (i !== d.shown) {
            d.shown = i; this.key = d.path.at(i); this.clampX(); this.flash = Math.max(this.flash, .25);
            const b = this.bb(); this.sparkle(this.x + (b.l + b.r) / 2, this.ground() - 64 + (b.t + b.b) / 2, 5);
          }
          this.dim = Math.max(this.dim, .35);
        } else if (!d.done) {
          d.done = true; this.key = d.home; this.clampX(); this.flash = .7;
          const b = this.bb(), cx = this.x + (b.l + b.r) / 2, cy = this.ground() - 64 + (b.t + b.b) / 2;
          this.sparkle(cx, cy, 30);
          this.rings.push({x: cx, y: cy, t: 0, life: 800, c: '#ffe27a'});
          this.banner = {text: d.title, t: 0, life: GRAD_RISE + 300};
        } else if (this.t < T2 + GRAD_RISE) {
          // It rises a little, sparkling, while its title shows.
          const p = (this.t - T2) / GRAD_RISE; this.y = 26 * p * p;
          if (Math.random() < dt / 160) { const b = this.bb(); this.sparkle(this.x + rand(b.l, b.r), this.ground() - this.y - rand(0, b.b - b.t), 2, GOLD_SPARK); }
        } else {
          this.key = d.home;
          if (S.sleeping) this.sleep(); else this.enter('idle', {dur: 900});
          this.runLater();
        }
        break; }
      case 'evolve': {
        // The biggest moment (step 30): the scene darkens and specks of light gather while it flickers faster,
        // a flash, a ring and a shake at the change, then its new name across the top.
        const T1 = EVOLVE_BUILD;
        if (this.t < T1) {
          const iv = 260 - 220 * (this.t / T1); d.acc += dt; if (d.acc >= iv) { d.acc = 0; d.show = !d.show; }
          const pulse = 1 + .05 * Math.sin(this.t / 50) * (this.t / T1); this.sx = pulse; this.sy = pulse;
          this.dim = Math.max(this.dim, .75 * this.t / T1);
          d.pacc += dt;
          if (d.pacc >= 70) {
            d.pacc = 0;
            const b = this.bb(), cx = this.x + (b.l + b.r) / 2, cy = this.ground() - 64 + (b.t + b.b) / 2, a = rand(0, 6.28), r = rand(26, 40);
            this.parts.push({x: cx + Math.cos(a) * r, y: cy + Math.sin(a) * r, vx: -Math.cos(a) * r * 1.6, vy: -Math.sin(a) * r * 1.6 - 18,
                             t: 0, life: 560, c: d.golden ? '#ffe27a' : '#ffffff', s: 1});
          }
          if (d.golden) {
            d.gacc += dt;
            if (d.gacc >= 320) {
              d.gacc = 0;
              const b = this.bb(); this.sparkle(this.x + rand(b.l, b.r), this.ground() - 64 + rand(b.t, b.b), 3, GOLD_SPARK);
            }
          }
        } else if (!d.swapped) {
          d.swapped = true; this.key = d.to; this.clampX(); this.flash = 1; this.shake = Math.max(this.shake || 0, 300);
          const b = this.bb(), cx = this.x + (b.l + b.r) / 2, cy = this.ground() - 64 + (b.t + b.b) / 2;
          this.sparkle(cx, cy, 28);
          if (d.golden) this.sparkle(cx, cy, 18, GOLD_SPARK);
          this.rings.push({x: cx, y: cy, t: 0, life: 750, c: d.golden ? '#ffd24a' : '#ffffff'});
          if (d.title) this.banner = {text: d.title, t: 0, life: EVOLVE_REVEAL + 400};
        } else if (this.t > T1 + EVOLVE_REVEAL) {
          this.enter('hop', {h: this.hopH});
          if (S.sleeping) this.d.then = () => this.sleep();
          // A battle that arrived mid-evolution plays now (a Jogress's evolution hands over in `updateJoin`).
          if (!this.joining && !this.fight) this.runLater();
        }
        break; }
    }
  }
  // An evolution's title across the top: big, outlined, in and out (step 30).
  drawBanner(c, W, dark) {
    const B = this.banner, p = B.t / B.life, a = Math.min(1, B.t / 220, (B.life - B.t) / 380);
    const size = 9, y = this.desk ? 14 : 18 - 4 * (1 - Math.min(1, B.t / 260));
    c.save(); c.globalAlpha = a; c.font = `800 ${size}px -apple-system, "Apple SD Gothic Neo", sans-serif`;
    c.textAlign = 'center'; c.textBaseline = 'middle';
    c.lineJoin = 'round'; c.lineWidth = 2.4; c.strokeStyle = dark ? 'rgba(0,0,0,.85)' : 'rgba(20,24,40,.9)'; c.strokeText(B.text, W / 2, y);
    c.fillStyle = '#ffffff'; c.fillText(B.text, W / 2, y);
    c.restore();
  }
  // ---- draw ----
  blit(c, img, bb, ox) {
    const bot = bb.b, Ht = Math.max(1, bot - bb.t), breath = this.breath, sway = this.sway;
    if (!breath && !sway) { c.drawImage(img, ox, -bot, 64, 64); return; }
    for (let r = bb.t; r < bot; r++) {
      const h0 = bot - r, h1 = bot - r - 1;
      const Y0 = -(h0 + breath * h0 * h0 / Ht), Y1 = -(h1 + breath * h1 * h1 / Ht);
      const f = (h0 - .5) / Ht;
      c.drawImage(img, 0, r, 64, 1, ox + sway * f * f, Y0, 64, Y1 - Y0);
    }
  }
  draw() {
    const c = this.ctx, s = this.scale * DPR, W = this.worldW, H = this.worldH, dark = isDark(), desk = this.desk;
    c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, this.cv.width, this.cv.height);
    c.setTransform(s, 0, 0, s, 0, 0); c.imageSmoothingEnabled = false;
    if (!desk && S.backdrop) drawBackdrop(c, S.backdrop, W, H, dark, performance.now());
    if (!desk) drawGarden(c, W, H, dark, performance.now());
    if (this.shake > 0) c.translate(Math.round(rand(-1, 1)), Math.round(rand(-1, 1)));   // a quake shakes the scene
    const evolving = this.state === 'evolve' && !this.d.swapped;
    let A = assets[this.key], img = A.img;
    if (evolving) { A = assets[this.d.show ? this.d.to : this.d.from] || A; img = A.sil[(dark && !desk) ? 1 : 0]; }
    const bb = A.bb, gy = this.ground(), cx = this.x + (bb.l + bb.r) / 2 + this.lean, hgt = bb.b - bb.t;
    if (this.stars.length) this.drawStars(c, dark);
    if (this.state === 'attack' && this.d.pu && this.t < this.d.pu) this.drawPowerUp(c, cx, gy);
    // The desktop pet can leave its prop in storage (a per-Mac setting); the popover still shows it.
    if (S.prop && PROPS[S.prop] && !(desk && S.propOnDesk === false)) drawProp(c, S.prop, this.propX(), gy, dark, desk, performance.now());

    const sw = (bb.r - bb.l) * .78 * (1 - Math.min(this.y, 16) / 16 * .5);
    c.fillStyle = desk ? 'rgba(0,0,0,.22)' : (dark ? 'rgba(0,0,0,.35)' : 'rgba(60,50,30,.13)');
    c.beginPath(); c.ellipse(cx, gy + .5, sw / 2, desk ? 2 : 2.4, 0, 0, TAU); c.fill();
    const glow = desk ? Math.max(evolving ? .55 : 0, this.flash) : 0;
    if (glow > 0) {
      const gcy = gy - this.y - hgt / 2, rad = Math.max(bb.r - bb.l, hgt) * .9;
      const g = c.createRadialGradient(cx, gcy, 0, cx, gcy, rad);
      g.addColorStop(0, `rgba(255,252,235,${glow})`); g.addColorStop(1, 'rgba(255,252,235,0)');
      c.fillStyle = g; c.fillRect(cx - rad, gcy - rad, rad * 2, rad * 2);
    }
    if (this.bug && !this.bug.dead) {
      const g = this.bug, k = g.sc, bx = Math.round(g.x), by = Math.round(gy - 7 * k);
      c.fillStyle = desk ? 'rgba(0,0,0,.2)' : 'rgba(60,50,30,.12)';
      c.beginPath(); c.ellipse(bx + 5.5 * k, gy + .5, 5 * k, 1.4 * k, 0, 0, TAU); c.fill();
      const flash = g.hit > 0 && Math.floor(g.hit / 55) % 2 === 0, colors = g.golden ? BUG_GOLD : BUG_C;
      BUG[Math.floor(g.t / (g.big ? 200 : 140)) % 2].forEach((row, r) => [...row].forEach((v, col) => {
        if (v !== '.') { c.fillStyle = flash ? '#ffffff' : colors[v]; c.fillRect(bx + col * k, by + r * k, k, k); }
      }));
      if (g.golden && Math.floor(g.t / 260) % 3 === 0) { c.fillStyle = '#ffffff'; c.fillRect(bx + 8, by - 2, 1, 1); }
      if (g.status) this.drawStatusFx(c, g.status, {l: bx, r: bx + 11 * k, t: by, b: gy});
    }
    if (this.chip) {
      const ch = this.chip, rem = Math.min(12, ch.bites * 4);
      c.save();
      if (ch.shrink) { const k = 1 - ch.shrink; c.translate(ch.x + 6, ch.y + 6); c.scale(k, k); c.translate(-ch.x - 6, -ch.y - 6); }
      if (ch.meat) {
        // A piece of meat on the bone, bitten from the side that faces the pet.
        const P = this.actP(), cols = MEAT[0].length, cut = ch.bites * 3, x0 = ch.x + 6 - cols * P / 2, y0 = ch.y + 12 - MEAT.length * P;
        MEAT.forEach((row, r) => [...row].forEach((v, k) => {
          if (v === '.' || !MEAT_C[v] || (ch.fromRight ? k >= cols - cut : k < cut)) return;
          c.fillStyle = MEAT_C[v]; c.fillRect(Math.round(x0 + k * P), Math.round(y0 + r * P), P, P);
        }));
      } else if (rem < 12) { if (ch.fromRight) c.drawImage(COIN, 0, 0, 12 - rem, 12, ch.x, ch.y, 12 - rem, 12); else c.drawImage(COIN, rem, 0, 12 - rem, 12, ch.x + rem, ch.y, 12 - rem, 12); }
      c.restore();
    }
    if (this.act) this.drawAct(c, gy, dark, false);
    if (this.fight && this.fight.hurt > 0 && Math.floor(this.fight.hurt / 80) % 2 === 0 && !evolving) img = A.sil[1];
    if (this.state === 'merge' && this.d.white) img = A.sil[(dark && !desk) ? 1 : 0];
    c.save();
    c.translate(cx, gy - this.y);
    if (this.rot) c.rotate(this.rot);
    c.scale(this.flipX * this.sx, this.sy);
    this.blit(c, img, bb, -(bb.l + bb.r) / 2);
    if (desk && this.dim > 0 && !evolving) { c.globalAlpha = .35 * this.dim; this.blit(c, A.sil[0], bb, -(bb.l + bb.r) / 2); c.globalAlpha = 1; }
    if (S.mood === 'sick' && !evolving && A.sil[2]) { c.globalAlpha = .22; this.blit(c, A.sil[2], bb, -(bb.l + bb.r) / 2); c.globalAlpha = 1; }
    const myStatus = this.status && this.status.me;
    if (myStatus && !evolving) this.drawStatusTint(c, myStatus, A, im => this.blit(c, im, bb, -(bb.l + bb.r) / 2));
    if (S.holiday === 'christmas' && !evolving && !this.isEgg()) this.drawHat(c, A);
    c.restore();
    if (myStatus && !evolving) this.drawStatusFx(c, myStatus, {l: cx - (bb.r - bb.l) / 2, r: cx + (bb.r - bb.l) / 2, t: gy - this.y - hgt, b: gy - this.y});
    if (this.fight) this.drawFoe(c, gy, dark);
    if (this.guest) this.drawGuest(c, gy, dark);
    if (this.act) this.drawAct(c, gy, dark, true);
    if (S.mood === 'sick' && !evolving && this.state !== 'sleep') {
      // A sweat drop beside the head.
      const sx = Math.round(cx + (bb.r - bb.l) / 2 * (this.facing < 0 ? -1 : 1) * .6), sy = Math.round(gy - this.y - hgt + 3 + Math.sin(performance.now() / 260));
      c.fillStyle = '#8fd0ff'; c.fillRect(sx, sy, 2, 2); c.fillRect(sx, sy + 2, 2, 1); c.fillStyle = '#ffffff'; c.fillRect(sx, sy, 1, 1);
    }

    if (!desk && this.dim > 0) { c.fillStyle = `rgba(12,16,34,${.38 * this.dim})`; c.fillRect(0, 0, W, H); }
    if (this.state === 'attack' && this.d.sig && !this.d.fired) this.drawSigCharge(c, bb, gy, hgt, cx);
    else if (this.state === 'attack' && this.d.kind === 'beam' && !this.d.fired) {
      // Light gathers in front of the mouth before the beam.
      const p = Math.min(1, this.t / TIMING.beam[0]), r = (1 + 3.5 * p + Math.sin(this.t / 25) * .5 * p) * sizeOf(S.stage);
      const pal = linePal(S.line) || PAL.beam, bx = this.facing < 0 ? this.x + bb.l + this.lean : this.x + bb.r + this.lean;
      const by = gy - this.y - hgt * .62;
      this.pixBall(c, bx, by, r, pal[2]); this.pixBall(c, bx, by, r * .6, pal[1]); this.pixBall(c, bx, by, r * .3, pal[0]);
    }
    if (this.state === 'attack' && this.d.kind === 'gaia' && !this.d.fired && !this.d.sig) {
      const g = gaiaSize(sizeOf(S.stage)), p = easeIO(Math.min(1, this.t / TIMING.gaia[0])), r = (9 * p + Math.sin(this.t / 30) * .5 * p) * g;
      const bx = cx + this.facing * 4, by = Math.max(9 * g + 1, gy - this.y - hgt - 9 * g);
      if (r > .8) { this.pixBall(c, bx, by, r, PAL.gaia[2]); this.pixBall(c, bx, by, r * .7, PAL.gaia[1]); this.pixBall(c, bx, by, r * .35, PAL.gaia[0]); }
    }
    for (const s of this.shots) {
      const back = -Math.sign(s.vx), z = s.size || 1;
      if (s.wait > 0) continue;   // still at the muzzle
      if (s.tilt) { c.save(); c.translate(s.x, s.y); c.rotate(s.tilt); c.translate(-s.x, -s.y); }
      try {
      if (s.sig && this.drawSigShot(c, s, z, back)) continue;
      if (s.form && this.drawFormShot(c, s, z, back)) continue;
      if (s.kind === 'missile') {
        // A rocket that scales with the stage: flickering exhaust, fins, a body with a highlight, a red nose.
        const k = s.size || 1, L = Math.round(8 * k), H = Math.max(2, Math.round(2.4 * k)), F = Math.round((3 + Math.random() * 3) * k);
        c.save(); c.translate(Math.round(s.x), Math.round(s.y)); c.rotate(Math.atan2(s.vy, s.vx));
        c.fillStyle = '#ffb53b'; c.fillRect(-L / 2 - F, -Math.ceil(H / 3), F, Math.ceil(H * .66));
        c.fillStyle = '#fff3c4'; c.fillRect(-L / 2 - Math.ceil(F / 2), -Math.ceil(H / 6), Math.ceil(F / 2), Math.max(1, Math.ceil(H / 3)));
        c.fillStyle = '#5b616c'; c.fillRect(-L / 2, -H / 2 - Math.round(k), Math.max(1, Math.round(2 * k)), H + 2 * Math.round(k));
        c.fillStyle = '#9aa0aa'; c.fillRect(-L / 2, -H / 2, L, H);
        c.fillStyle = '#d5dae2'; c.fillRect(-L / 2, -H / 2, L, Math.max(1, Math.round(H * .4)));
        c.fillStyle = '#e0452c'; c.fillRect(L / 2, -H / 2, Math.max(1, Math.round(2 * k)), H);
        c.fillRect(L / 2 + Math.max(1, Math.round(2 * k)), -Math.ceil(H / 4), Math.max(1, Math.round(k)), Math.max(1, Math.ceil(H / 2)));
        c.restore();
      } else if (s.kind === 'claw') {
        const n = Math.round(10 * z), T = wpx(1, z);
        for (let i = -1; i <= 1; i++) for (let k = 0; k < n; k++) {
          const cx0 = Math.round(s.x + i * 3 * z * -back + back * (k - n / 2) * .45 + Math.sin(k / (n - 1) * Math.PI) * -back * 1.2 * z), cy0 = Math.round(s.y - 7 * z + k * 1.4);
          c.fillStyle = s.pal[2]; c.fillRect(cx0 + back * T, cy0, T, T);
          c.fillStyle = s.pal[0]; c.fillRect(cx0, cy0, T, T);
        }
      } else if (s.kind === 'gas') {
        // A drifting cloud: puffs that swell as it travels.
        const R = s.r + 2.5 * z * Math.min(1, s.t / 500);
        c.globalAlpha = .85;
        for (let i = 0; i < 4; i++) {
          const a = i * TAU / 4 + s.t / 260, px = s.x + Math.cos(a) * R * .8, py = s.y + Math.sin(a) * R * .5;
          this.pixBall(c, px, py, R * .7, s.pal[2]); this.pixBall(c, px, py, R * .5, s.pal[1]);
        }
        this.pixBall(c, s.x, s.y, R * .45, s.pal[0]);
        c.globalAlpha = 1;
      } else if (s.kind === 'wave') {
        // Rings of a sound (or a mind's power) opening as they fly.
        const dir = Math.sign(s.vx) || 1;
        const D = wpx(2, z);
        for (let i = 0; i < 3; i++) {
          const R = (5 + i * 4 + Math.min(5, s.t / 100)) * z, cx0 = s.x - dir * i * 5 * z;
          c.fillStyle = i === 0 ? s.pal[2] : s.pal[1];
          for (let a = -1.1; a <= 1.1; a += .08 / z) c.fillRect(Math.round(cx0 + dir * Math.cos(a) * R * .55), Math.round(s.y + Math.sin(a) * R), D, D);
        }
      } else if (s.kind === 'wind') {
        // A small tornado: spinning streaks in a funnel, wide at the top.
        // Its foot stays on the ground; it grows taller and wider.
        for (let k = 0; k < 12; k++) {
          const w = (2 + k * 1.3) * z, yy = s.y + 9 - k * 2 * z;
          for (let j = 0; j < 4; j++) {
            const a = s.t / 60 + j * TAU / 4 + k * .5;
            c.fillStyle = Math.sin(a) > 0 ? s.pal[1] : s.pal[2];
            c.fillRect(Math.round(s.x + Math.cos(a) * w), Math.round(yy), wpx(3, z), wpx(2, z));
          }
        }
      } else if (s.kind === 'water') {
        // A jet from the mouth with droplets along it; it stays a moment where it lands.
        const fade = s.hold !== undefined ? Math.max(0, s.hold / 220) : 1, len = Math.abs(s.x - s.ox), dir = Math.sign(s.x - s.ox) || 1;
        c.globalAlpha = fade;
        this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(3, z), s.pal[2]); this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(1, z), s.pal[1]);
        c.fillStyle = s.pal[0];
        for (let i = 4; i < len; i += 7) c.fillRect(Math.round(s.ox + dir * i), Math.round(s.oy + (s.y - s.oy) * i / (len || 1) - 2 * z + Math.sin(i + s.t / 40) * z), wpx(1, z), wpx(1, z));
        this.pixBall(c, s.x, s.y, 2.4 * z, s.pal[1]);
        c.globalAlpha = 1;
      } else if (s.kind === 'light') {
        // A twinkling star; its glitter is left behind in update.
        const tw = (5 + Math.sin(s.t / 45) * 2) * z, T = wpx(.8, z), o = Math.floor(T / 2);
        c.fillStyle = s.pal[2];
        c.fillRect(Math.round(s.x - tw), Math.round(s.y) - o, Math.round(tw * 2 + 1), T);
        c.fillRect(Math.round(s.x) - o, Math.round(s.y - tw), T, Math.round(tw * 2 + 1));
        c.fillStyle = s.pal[1];
        c.fillRect(Math.round(s.x - tw * .5), Math.round(s.y - tw * .5), T, T); c.fillRect(Math.round(s.x + tw * .5), Math.round(s.y + tw * .5), T, T);
        c.fillRect(Math.round(s.x - tw * .5), Math.round(s.y + tw * .5), T, T); c.fillRect(Math.round(s.x + tw * .5), Math.round(s.y - tw * .5), T, T);
        this.pixBall(c, s.x, s.y, 2.4 * z, s.pal[1]); this.pixBall(c, s.x, s.y, 1.3 * z, s.pal[0]);
      } else if (s.kind === 'swarm') {
        // A flock: small fliers flapping around the group's center.
        // A bigger Digimon's flock is bigger and has more fliers.
        const n = 6 + Math.round((z - 1) * 5);
        for (let i = 0; i < n; i++) {
          const a = i * 2.4 + s.t / 180, fx = Math.round(s.x + Math.cos(a) * (4 + (i % 3) * 3) * z), fy = Math.round(s.y + Math.sin(a * 1.3) * 6 * z);
          this.drawFlier(c, fx, fy, Math.floor(s.t / 90 + i) % 2, s.pal, z);
        }
      } else if (s.kind === 'heart') {
        this.drawHeart(c, s.x, s.y + Math.sin(s.t / 90) * 1.5 * z, s.pal, wpx(2, z));
      } else if (s.kind === 'poop') {
        this.drawPoop(c, s.x, s.y, s.pal, wpx(1.5, z));
      } else if (s.kind === 'quake') {
        // A crack running along the ground with rocks hopping at its tip.
        const dir = Math.sign(s.x - s.ox) || 1, len = Math.abs(s.x - s.ox);
        const T = wpx(1, z), R = wpx(2, z);
        c.fillStyle = s.pal[2];
        for (let i = 0; i < len; i += 2) c.fillRect(Math.round(s.ox + dir * i), Math.round(s.y + ((i / 2) % 2 ? T : 0)), 2, T);
        for (let k = 0; k < 3; k++) {
          const hop = Math.abs(Math.sin(s.t / 90 + k)) * 5 * z;
          c.fillStyle = k ? s.pal[1] : s.pal[0];
          c.fillRect(Math.round(s.x - dir * k * 3 * z), Math.round(s.y - R - hop), R, R);
        }
      } else if (s.kind === 'beam') {
        const fade = s.hold !== undefined ? Math.max(0, s.hold / 220) : 1;
        c.globalAlpha = fade;
        this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(5, z), s.pal[2]);
        this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(3, z), s.pal[1]);
        this.pixLine(c, s.ox, s.oy, s.x, s.y, wpx(1, z), s.pal[0]);
        this.pixBall(c, s.ox, s.oy, 3.2 * z, s.pal[1]); this.pixBall(c, s.ox, s.oy, 1.6 * z, s.pal[0]);
        c.globalAlpha = 1;
      } else if (s.kind === 'electric') {
        // A jagged bolt, new zigzags every frame so it flickers.
        const dx = s.x - s.ox, dy = s.y - s.oy, len = Math.hypot(dx, dy) || 1, nx = -dy / len, ny = dx / len;
        const pts = [[s.ox, s.oy]];
        for (let i = 6; i < len - 3; i += 6) { const j = rand(-4, 4) * z; pts.push([s.ox + dx * i / len + nx * j, s.oy + dy * i / len + ny * j]); }
        pts.push([s.x, s.y]);
        c.globalAlpha = s.hold !== undefined ? Math.max(0, s.hold / 220) : 1;
        for (let i = 1; i < pts.length; i++) {
          this.pixLine(c, pts[i - 1][0], pts[i - 1][1], pts[i][0], pts[i][1], wpx(3, z), s.pal[2]);
          this.pixLine(c, pts[i - 1][0], pts[i - 1][1], pts[i][0], pts[i][1], wpx(1, z), s.pal[0]);
        }
        c.globalAlpha = 1;
      } else if (s.kind === 'melee') {
        // The shock of a punch or charge, with speed lines behind it.
        const back = -Math.sign(s.vx) || -1;
        const L = Math.round(7 * z), T = wpx(1, z);
        c.fillStyle = s.pal[1];
        for (let k = -1; k <= 1; k++) c.fillRect(Math.round(s.x + back * (5 + Math.abs(k) * 3) * z - (back < 0 ? L : 0)), Math.round(s.y + k * 3 * z), L, T);
        this.pixBall(c, s.x, s.y, 2.6 * z, s.pal[2]); this.pixBall(c, s.x, s.y, 1.4 * z, s.pal[0]);
      } else if (s.kind === 'bind') {
        // A wavy tendril from where it was thrown to its tip.
        const dir = Math.sign(s.vx) || 1, len = Math.abs(s.x - s.ox);
        const wave = i => Math.sin(i / (4.5 * z) - s.t / 55) * 2.4 * z * Math.min(1, i / 8), T = wpx(1, z);
        for (let i = 0; i <= len; i++) {
          const tx = Math.round(s.ox + dir * i), ty = Math.round(s.oy + (s.y - s.oy) * i / (len || 1) + wave(i));
          c.fillStyle = s.pal[2]; c.fillRect(tx, ty - T, 1, 2 * T + 1);
          c.fillStyle = s.pal[1]; c.fillRect(tx, ty, 1, T);
        }
        this.pixBall(c, s.x, s.y + wave(len), 2.4 * z, s.pal[2]); this.pixBall(c, s.x, s.y + wave(len), 1.2 * z, s.pal[0]);
      } else if (s.kind === 'ice') {
        const r = s.r;
        c.fillStyle = s.pal[2]; for (let dy = -r; dy <= r; dy++) { const w = Math.round((r - Math.abs(dy)) * 1.6); c.fillRect(Math.round(s.x - w), Math.round(s.y + dy), w * 2 + 1, 1); }
        const ri = r - 2 * z;
        c.fillStyle = s.pal[1]; for (let dy = -ri; dy <= ri; dy++) { const w = Math.round((ri - Math.abs(dy)) * 1.6); c.fillRect(Math.round(s.x - w), Math.round(s.y + dy), w * 2 + 1, 1); }
        c.fillStyle = s.pal[0]; c.fillRect(Math.round(s.x - back * z), Math.round(s.y - z), wpx(2, z), wpx(2, z));
      } else {
        const r = s.r + Math.sin(s.t / 40) * (s.kind === 'gaia' ? .8 : .4);
        this.pixBall(c, s.x + back * r * .8, s.y, r * .75, s.pal[2]);
        this.pixBall(c, s.x, s.y, r, s.pal[2]);
        this.pixBall(c, s.x, s.y, r * .72, s.pal[1]);
        this.pixBall(c, s.x - back * r * .15, s.y, r * .4, s.pal[0]);
      }
      } finally { if (s.tilt) c.restore(); }
    }
    for (const b of this.booms) {
      const bp = b.t / (b.life || 320), z = b.size || 1;
      if (b.tilt) { c.save(); c.translate(b.x, b.y); c.rotate(b.tilt); c.translate(-b.x, -b.y); }
      try {
      if (b.sig && this.drawSigBoom(c, b, bp, z)) continue;
      if (b.form && this.drawFormBoom(c, b, bp, z)) continue;
      if (b.kind === 'missile') {
        // A fireball that swells fast, then smoke rolling up and out.
        const k = b.size || 1, R = (3 + 7 * Math.min(1, bp * 3)) * k;
        if (bp < .55) {
          c.globalAlpha = 1 - bp / .55;
          this.pixBall(c, b.x, b.y, R, '#e0452c'); this.pixBall(c, b.x, b.y, R * .72, '#ffb53b'); this.pixBall(c, b.x, b.y, R * .4, '#fff3c4');
        }
        c.globalAlpha = Math.max(0, .75 * (1 - bp));
        for (let i = 0; i < 6; i++) {
          const a = i * TAU / 6 + .4, d = R * (.55 + bp * .9);
          this.pixBall(c, b.x + Math.cos(a) * d, b.y + Math.sin(a) * d * .6 - bp * 7 * k, (1.5 + 2.5 * bp) * k, i % 2 ? '#d5d9df' : '#9aa0aa');
        }
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'gas') {
        // The cloud wraps the target, spreads and thins out.
        const R = (5 + 8 * Math.min(1, bp * 2)) * z;
        c.globalAlpha = .8 * (1 - bp);
        for (let i = 0; i < 6; i++) {
          const a = i * TAU / 6 + bp * 2, px = b.x + Math.cos(a) * R * .7, py = b.y + Math.sin(a) * R * .4;
          this.pixBall(c, px, py, R * .45, b.pal[2]); this.pixBall(c, px, py, R * .3, b.pal[1]);
        }
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'wave') {
        c.globalAlpha = 1 - bp;
        for (let k = 0; k < 2; k++) {
          const R = (4 + 12 * Math.min(1, bp * 1.6 + k * .3)) * z;
          c.fillStyle = k ? b.pal[1] : b.pal[2];
          for (let a = 0; a < TAU; a += .12 / z) c.fillRect(Math.round(b.x + Math.cos(a) * R), Math.round(b.y + Math.sin(a) * R * .8), wpx(2, z), wpx(2, z));
        }
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'wind') {
        c.globalAlpha = 1 - bp;
        for (let j = 0; j < 4; j++) {
          const a0 = j * TAU / 4 + bp * 6;
          c.fillStyle = j % 2 ? b.pal[1] : b.pal[2];
          for (let i = 0; i < 8; i++) { const a = a0 + i * .25, R = (3 + i * 1.2 + bp * 8) * z; c.fillRect(Math.round(b.x + Math.cos(a) * R), Math.round(b.y + Math.sin(a) * R * .6), wpx(1, z), wpx(1, z)); }
        }
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'water') {
        c.globalAlpha = 1 - bp;
        for (let i = 0; i < 7; i++) {
          const a = Math.PI + i * Math.PI / 6, R = (3 + 10 * bp) * z;
          c.fillStyle = i % 2 ? b.pal[0] : b.pal[1];
          c.fillRect(Math.round(b.x + Math.cos(a) * R), Math.round(b.y + Math.sin(a) * R + 12 * bp * bp * z), wpx(2, z), wpx(2, z));
        }
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'light') {
        const R = (5 + 14 * Math.min(1, bp * 2)) * z, T = wpx(.8, z);
        c.globalAlpha = 1 - bp;
        for (let a = 0; a < 8; a++) {
          const ang = a * TAU / 8;
          c.fillStyle = a % 2 ? b.pal[1] : b.pal[0];
          for (let i = 2; i < R * (a % 2 ? .6 : 1); i++) c.fillRect(Math.round(b.x + Math.cos(ang) * i), Math.round(b.y + Math.sin(ang) * i), T, T);
        }
        this.pixBall(c, b.x, b.y, (3 * (1 - bp) + 1) * z, b.pal[0]);
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'swarm') {
        c.globalAlpha = 1 - bp;
        for (let i = 0; i < 6 + Math.round((z - 1) * 5); i++) {
          const a = i * TAU / (6 + Math.round((z - 1) * 5)) + .3, R = (3 + 16 * bp) * z;
          this.drawFlier(c, Math.round(b.x + Math.cos(a) * R), Math.round(b.y + Math.sin(a) * R * .7 - 6 * bp * z), 0, b.pal, z);
        }
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'poop') {
        // A splat on the ground under the hit and two flies buzzing over it, then it fades.
        const gy0 = this.ground(), w = Math.round((7 + 6 * Math.min(1, bp * 3)) * z), hh = wpx(2, z);
        c.globalAlpha = 1 - Math.max(0, bp - .6) / .4;
        c.fillStyle = b.pal[2]; c.fillRect(Math.round(b.x - w / 2), gy0 - hh, w, hh);
        c.fillStyle = b.pal[1]; c.fillRect(Math.round(b.x - w / 3), gy0 - hh * 2, Math.round(w * 2 / 3), hh);
        c.fillStyle = '#2a2233';
        for (let i = 0; i < 2; i++) {
          const a = b.t / 110 + i * Math.PI;
          c.fillRect(Math.round(b.x + Math.cos(a) * 6 * z), Math.round(gy0 - 10 * z + Math.sin(a * 1.7) * 3 * z), wpx(1, z), wpx(1, z));
        }
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'heart') {
        c.globalAlpha = 1 - bp;
        for (let k = -1; k <= 1; k++) this.drawHeart(c, b.x + k * 6 * z, b.y - (4 + bp * 12 + Math.abs(k) * 2) * z, b.pal, wpx(1, z));
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'quake') {
        // Rocks thrown up from the ground, and the crack under the target.
        const gy0 = this.ground();
        c.globalAlpha = 1 - bp * bp;
        for (let i = 0; i < 5; i++) {
          // A bigger quake throws rocks higher and wider (the same arc, `z` times as big).
          const t = bp * .48, rx = b.x + (i - 2) * 9 * t * z, ry = gy0 - 2 + ((-38 - (i % 2) * 14) * t + 140 * t * t) * z;
          c.fillStyle = i % 2 ? b.pal[1] : b.pal[2]; c.fillRect(Math.round(rx), Math.round(Math.min(ry, gy0 - 1)), wpx(2, z), wpx(2, z));
        }
        c.fillStyle = b.pal[2];
        for (let i = -8 * z; i <= 8 * z; i += 2) c.fillRect(Math.round(b.x + i), gy0 - 1 + ((Math.round(i / 2)) % 2 ? 1 : 0), 2, 1);
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'melee') {
        // An impact star: eight spikes, long and short, flung out and fading.
        const p = b.t / b.life, R = (4 + 10 * Math.min(1, p * 2.4)) * z, T = wpx(1, z), C = wpx(3, z);
        c.globalAlpha = 1 - p * p;
        for (let a = 0; a < 8; a++) {
          const ang = a * TAU / 8 + .2, len = a % 2 ? R * .55 : R;
          for (let i = 2; i < len; i++) {
            c.fillStyle = i < len * .5 ? b.pal[0] : b.pal[1];
            c.fillRect(Math.round(b.x + Math.cos(ang) * i), Math.round(b.y + Math.sin(ang) * i), T, T);
          }
        }
        c.fillStyle = b.pal[0]; c.fillRect(Math.round(b.x) - Math.floor(C / 2), Math.round(b.y) - Math.floor(C / 2), C, C);
        c.globalAlpha = 1;
        continue;
      }
      if (b.kind === 'bind') {
        // Three loops wound around the target, tightening, then fading.
        const p = b.t / b.life, squeeze = 1 - .25 * Math.min(1, p * 3);
        c.globalAlpha = p < .7 ? 1 : (1 - p) / .3;
        const rx0 = b.rx || 9, gap = b.gap || 5;
        for (let k = -1; k <= 1; k++) {
          const rx = (rx0 - Math.abs(k) * rx0 * .2) * squeeze, ry = Math.max(2.2, rx0 * .18), cy = b.y + k * gap;
          for (let a = 0; a < TAU; a += Math.min(.2, 1.2 / rx)) {
            c.fillStyle = Math.sin(a) > 0 ? b.pal[1] : b.pal[2];
            c.fillRect(Math.round(b.x + Math.cos(a) * rx), Math.round(cy + Math.sin(a) * ry), 1, 1);
          }
        }
        c.globalAlpha = 1;
        continue;
      }
      const p = b.t / 320, R = b.r * (1 + 1.8 * p);
      c.globalAlpha = 1 - p;
      this.pixBall(c, b.x, b.y, R, b.pal[2]); this.pixBall(c, b.x, b.y, R * .65, b.pal[1]); this.pixBall(c, b.x, b.y, R * .3, b.pal[0]);
      c.globalAlpha = 1;
      } finally { if (b.tilt) c.restore(); }
    }
    for (const z of this.zs) {
      const p = z.t / z.life, u = 1 + p * .6, zx = z.x + z.dir * 6 * p, zy = z.y - 12 * p;
      const glyph = (ox, oy) => { c.fillRect(zx + ox, zy + oy, 5 * u, u); c.fillRect(zx + ox + 3 * u, zy + oy + u, u, u); c.fillRect(zx + ox + 2 * u, zy + oy + 2 * u, u, u); c.fillRect(zx + ox + u, zy + oy + 3 * u, u, u); c.fillRect(zx + ox, zy + oy + 4 * u, 5 * u, u); };
      c.globalAlpha = 1 - p;
      if (desk) { c.fillStyle = 'rgba(0,0,0,.45)'; glyph(.5, .5); c.fillStyle = '#ffffff'; }
      else c.fillStyle = dark ? '#dfe3ee' : '#3a3f52';
      glyph(0, 0);
    }
    c.globalAlpha = 1;
    if (this.excl > 0) {
      const ex = Math.round(cx), ey = Math.round(gy - this.y - hgt - 12);
      if (desk) { c.fillStyle = 'rgba(0,0,0,.45)'; c.fillRect(ex - .5, ey + .5, 2, 6); c.fillRect(ex - .5, ey + 8.5, 2, 2); }
      c.fillStyle = '#e0452c'; c.fillRect(ex - 1, ey, 2, 6); c.fillRect(ex - 1, ey + 8, 2, 2);
    }
    for (const p of this.parts) { c.globalAlpha = 1 - p.t / p.life; c.fillStyle = p.c; c.fillRect(p.x, p.y, p.s, p.s); }
    for (const m of this.motes) { c.globalAlpha = Math.min(1, m.t / 250, (m.life - m.t) / 500); c.fillStyle = m.c; c.fillRect(Math.round(m.x), Math.round(m.y), m.s, m.s); }
    for (const h of this.loves) if (h.t > 0) { c.globalAlpha = Math.min(1, 2.2 * (1 - h.t / h.life)); this.drawHeart(c, h.x, h.y, PAL.heart, 1); }
    c.globalAlpha = 1;
    if (!desk && S.winter) drawSnowfall(c, W, H, dark, performance.now());
    if (!desk && this.flash > 0) { c.fillStyle = `rgba(255,255,250,${this.flash})`; c.fillRect(0, 0, W, H); }
    // Nothing else speaks over an evolution (step 30).
    if (this.callout && this.state !== 'evolve') this.drawCallout(c, cx, gy - this.y - hgt, dark);
    for (const g of this.rings) {
      if (g.t < 0) continue;   // a ring that starts a little later (step 35)
      const p = g.t / g.life;
      c.globalAlpha = 1 - p; c.strokeStyle = g.c; c.lineWidth = g.w || 1.5;
      c.beginPath(); c.arc(g.x, g.y, 6 + (g.R || 54) * p, 0, Math.PI * 2); c.stroke();
    }
    c.globalAlpha = 1;
    if (this.banner) this.drawBanner(c, W, dark);
    else if (this.note) this.drawNote(c, cx, gy - this.y - hgt, dark);
    else if (this.working && this.state !== 'sleep') this.drawBusy(c, cx, gy - this.y - hgt - 9, dark);
  }
  // Three dots over the head while a coding agent works; one at a time is lit.
  drawBusy(c, x, y, dark) {
    const lit = Math.floor(performance.now() / 320) % 3, desk = this.desk;
    for (let i = 0; i < 3; i++) {
      const dx = Math.round(x) - 5 + i * 4, dy = Math.round(y);
      if (desk) { c.fillStyle = 'rgba(0,0,0,.45)'; c.fillRect(dx + .5, dy + .5, 2, 2); }
      c.fillStyle = i === lit ? (desk || !dark ? '#ffffff' : '#f1f2f5') : (desk || !dark ? 'rgba(255,255,255,.55)' : 'rgba(241,242,245,.4)');
      if (!desk && !dark) c.fillStyle = i === lit ? '#3a3f52' : 'rgba(58,63,82,.35)';
      c.fillRect(dx, dy, 2, 2);
    }
  }
  // A lasting bubble for a coding agent (waiting for input, or done). Shortened to fit the view.
  drawNote(c, headX, headY, dark) {
    const sc = this.scale, desk = this.desk, light = desk || !dark, fs = 12;
    c.setTransform(DPR, 0, 0, DPR, 0, 0);
    c.font = `600 ${fs}px -apple-system, BlinkMacSystemFont, "Apple SD Gothic Neo", system-ui, sans-serif`;
    let text = this.note;
    const maxW = this.cssW - 26;
    if (c.measureText(text).width > maxW) {
      while (text.length > 1 && c.measureText(text + '…').width > maxW) text = text.slice(0, -1);
      text += '…';
    }
    const bw = c.measureText(text).width + 18, bh = fs + 10, ax = headX * sc;
    const bx = Math.max(4, Math.min(this.cssW - bw - 4, ax - bw / 2)), by = Math.max(2, (headY - 6) * sc - bh - 8);
    const tx = Math.max(bx + 12, Math.min(bx + bw - 12, ax));
    c.save();
    c.fillStyle = light ? '#ffffff' : '#2c2d33'; c.strokeStyle = light ? 'rgba(0,0,0,.18)' : 'rgba(255,255,255,.16)'; c.lineWidth = 1;
    c.beginPath(); c.roundRect(bx, by, bw, bh, 8); c.fill(); c.stroke();
    c.beginPath(); c.moveTo(tx - 5, by + bh - 1); c.lineTo(tx, by + bh + 6); c.lineTo(tx + 5, by + bh - 1); c.closePath(); c.fill();
    c.beginPath(); c.moveTo(tx - 5, by + bh); c.lineTo(tx, by + bh + 6); c.lineTo(tx + 5, by + bh); c.stroke();
    c.fillStyle = light ? '#1c1d21' : '#f1f2f5'; c.textAlign = 'center'; c.textBaseline = 'middle';
    c.fillText(text, bx + bw / 2, by + bh / 2 + .5);
    c.restore();
  }
  // A Santa hat on Christmas Eve and Day (step 33), in the pet's own frame so it flips and squashes with it.
  drawHat(c, A) {
    const rows = ['....w..', '...rr..', '..rrrr.', '.rrrrr.', 'wwwwwww'], col = {r: '#d8342c', w: '#ffffff'};
    const x0 = Math.round(A.head.x - (A.bb.l + A.bb.r) / 2) - 3, y0 = -(A.bb.b - A.head.y) - rows.length + 2;
    rows.forEach((row, r) => [...row].forEach((v, k) => { if (col[v]) { c.fillStyle = col[v]; c.fillRect(x0 + k, y0 + r, 1, 1); } }));
  }
  // What happened while the user was away (step 33): a little hop and hearts, then each line in turn.
  tell(lines) {
    if (!lines || !lines.length) return;
    if (this.state === 'sleep') this.wake();
    this.tellQ = lines.slice();
    if (this.canAct() && !this.isEgg()) this.enter('hop', {h: this.hopH * .7, dur: 420});
    const b = this.bb(), cx = this.x + (b.l + b.r) / 2, top = this.ground() - (b.b - b.t) - this.y;
    for (let i = 0; i < 3; i++) this.loves.push({x: cx + rand(-8, 8), y: top + rand(0, 6), vx: rand(-5, 5), t: -i * 160, life: 1100});
  }
  drawCallout(c, headX, headY, dark) {
    const co = this.callout, p = co.t / co.life, sc = this.scale, desk = this.desk;
    const pop = co.t < 160 ? .55 + .5 * Math.sin(Math.PI / 2 * co.t / 160) : (co.t < 240 ? 1.05 - .05 * (co.t - 160) / 80 : 1);
    const alpha = p > .8 ? (1 - p) / .2 : 1;
    const light = desk || !dark, fs = desk ? 13 : 12.5;
    c.setTransform(DPR, 0, 0, DPR, 0, 0);
    c.font = `700 ${fs}px -apple-system, BlinkMacSystemFont, "Apple SD Gothic Neo", system-ui, sans-serif`;
    const bw = c.measureText(co.text).width + 18, bh = fs + 10;
    const ax = headX * sc;
    const bx = Math.max(4, Math.min(this.cssW - bw - 4, ax - bw / 2)), by = Math.max(2, (headY - 6) * sc - bh - 8);
    const tx = Math.max(bx + 12, Math.min(bx + bw - 12, ax));
    c.save(); c.globalAlpha = alpha;
    c.translate(tx, by + bh); c.scale(pop, pop); c.translate(-tx, -(by + bh));
    c.fillStyle = light ? '#ffffff' : '#2c2d33'; c.strokeStyle = light ? 'rgba(0,0,0,.18)' : 'rgba(255,255,255,.16)'; c.lineWidth = 1;
    c.beginPath(); c.roundRect(bx, by, bw, bh, bh / 2); c.fill(); c.stroke();
    c.beginPath(); c.moveTo(tx - 5, by + bh - 1); c.lineTo(tx, by + bh + 6); c.lineTo(tx + 5, by + bh - 1); c.closePath(); c.fill();
    c.beginPath(); c.moveTo(tx - 5, by + bh); c.lineTo(tx, by + bh + 6); c.lineTo(tx + 5, by + bh); c.stroke();
    c.fillStyle = light ? '#1c1d21' : '#f1f2f5'; c.textAlign = 'center'; c.textBaseline = 'middle';
    c.fillText(co.text, bx + bw / 2, by + bh / 2 + .5);
    c.restore();
  }
}

// ---------- bridge ----------
const native = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.app;
const post = m => { if (native) native.postMessage(m); };
const cv = document.getElementById('cv');
let pet = null;

// A visitor sent before the pet exists (a scene just opened, the pet's sprite still loading) waits here.
const earlyGuests = [];
function startPet() {
  if (pet || !S.key || !assets[S.key]) return;
  pet = new Pet(cv, {desk: VIEW === 'desk', hopH: 14, speed: VIEW === 'desk' ? 26 : 30, key: S.key});
  earlyGuests.splice(0).forEach(c => pet.visit(c));
  if (S.sleeping) pet.sleep();
  if (S.agent) pet.setAgent(Object.assign({}, S.agent, {react: null}));
}

window.app = {
  sprite(key, uri) { addSprite(key, uri).then(startPet); },
  apply(s) {
    S = Object.assign({}, S, s);
    if (VIEW === 'popover') { if (S.backdrop) document.body.dataset.bg = S.backdrop; else delete document.body.dataset.bg; }
    if (!pet) { startPet(); return; }
    if (pet.state !== 'evolve') pet.setNow(S.key);
    if (S.sleeping) pet.sleep(); else pet.wake();
  },
  cmd(c) {
    if (c.type === 'evolve') { whenAsset(c.key, () => { if (pet) pet.evolve(c.key, !!c.golden, c.title || null); }); return; }
    // Only the latest battle plays: one still waiting for its foe's sprite must not start after a newer one began,
    // or the scene would show an older battle under the newer battle's result line (issue #7).
    if (c.type === 'battle') { const n = ++battleSeq; whenAsset(c.foe, () => { if (pet && n === battleSeq) pet.duel(c); }); return; }
    if (c.type === 'jogress') { whenAsset(c.partner, () => { if (pet) pet.merge(c); }); return; }
    // The dex's move demo: this scene shows the Digimon it was given attacking a training target.
    if (c.type === 'demo') { whenAsset(S.key, () => { startPet(); if (pet) pet.startDemo(); }); return; }
    if (c.type === 'visit') { whenAsset(c.visitor, () => { if (pet) pet.visit(c); else earlyGuests.push(c); }); return; }
    // Agent state is kept, so a pet created later (sprite still loading) shows it too.
    if (c.type === 'agent') { S.agent = c; if (pet) pet.setAgent(c); return; }
    // The desktop pet's size: kept, so a pet created later takes it too.
    if (c.type === 'scale') { S.scale = c.value; if (pet) pet.resize(); return; }
    if (!pet) return;
    // A hand on the desktop pet (stroke, click, drag) resets its boredom.
    if (['pat', 'attack', 'grab', 'drag', 'drop'].includes(c.type) || c.touch) pet.touch();
    if (c.type === 'feed') { if (pet.state === 'sleep') pet.wake(); setTimeout(() => pet.feed(), pet.state === 'hop' ? 500 : 0); }
    else if (c.type === 'treat') pet.treat(c);
    else if (c.type === 'toss') pet.toss(c);
    else if (c.type === 'jump') pet.jump();
    else if (c.type === 'lineDone') pet.beHappy(c.text);   // a line completed (step 26)
    else if (c.type === 'tell') pet.tell(c.lines);   // the time away (step 33)
    else if (c.type === 'notice') pet.notice();
    else if (c.type === 'graduate') pet.graduate(c);

    else if (c.type === 'attack') pet.attack();
    else if (c.type === 'grab') pet.grab();
    else if (c.type === 'drag') pet.dragMove(c.dx || 0);
    else if (c.type === 'drop') pet.drop((c.shift || 0) / pet.scale);
    else if (c.type === 'place') pet.place(c.offset || 0);
    else if (c.type === 'pat') pet.pat(c.text);
    else if (c.type === 'surprised') pet.startle(c.text);
    else if (c.type === 'shift') pet.shiftBy((c.shift || 0) / pet.scale);
  },
};

COIN = makeCoin();
if (VIEW === 'popover') cv.addEventListener('click', () => { if (!pet) return; if (pet.state === 'sleep') pet.wake(); else pet.attack(); });
window.addEventListener('resize', () => { if (pet) pet.resize(); });
// About 30 frames a second is plenty for pixel art and halves the work of a 60 Hz loop.
let last = performance.now(), lastRect = null, lastRectT = 0;
function loop(now) {
  requestAnimationFrame(loop);
  if (!pet || now - last < 30) return;
  const dt = now - last; last = now;
  pet.update(dt); pet.draw();
  if (VIEW === 'desk' && now - lastRectT > 100) {
    // Where the pet is, so the app can let clicks through everywhere else (top-left origin, pt).
    const b = assets[pet.key].bb, sc = pet.scale, w = b.r - b.l, h = b.b - b.t;
    const r = {x: (pet.x + b.l) * sc, y: (pet.ground() - pet.y - h) * sc, w: w * sc, h: (h + pet.y + 3) * sc};
    if (!lastRect || Math.abs(r.x - lastRect.x) + Math.abs(r.y - lastRect.y) + Math.abs(r.w - lastRect.w) + Math.abs(r.h - lastRect.h) > 1) {
      post({cmd: 'petRect', ...r}); lastRect = r; lastRectT = now;
    }
  }
}
requestAnimationFrame(loop);
post({cmd: 'ready'});
</script>
</body>
</html>
"""#
}
