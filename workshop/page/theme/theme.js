// The theme's drawing helpers. Everything returns SVG markup; a page puts it into its
// <svg class="scene"> with T.draw(). The look: flat stickers on the sky, each with a thick navy
// outline, a white die-cut edge and a hard shadow in the sky's own deep teal. See README.md.
var T = {};
T.C = { navy: '#171545', red: '#c8202c', dred: '#6c1f25', green: '#34c759', yellow: '#ffd23f', teal: '#0f7f86',
  aqua: '#55dce1', mint: '#c3ecdf', shade: '#d6eaf2', editor: '#1b1a4f' };
T.FONT = { fat: '400 100px "Carter One"', say: '800 100px "Nunito"' };
T.MONO = `font-family="Consolas, 'Courier New', monospace" font-weight="700"`;

T.draw = function (markup, sel) { document.querySelector(sel || 'svg.scene').innerHTML = markup; };
function r1(n) { return Math.round(n * 10) / 10; }

// ---- start: fonts, the moment to draw, the magenta check ----------------------------------
// T.start(stillT, draw): waits for the web fonts, then calls draw(t, moving). With ?t=0..1 in
// the address t is that moment of the page's loop (1 is the same as 0) and moving is true;
// without it t is stillT, the moment that makes the best still picture. draw must be a pure
// function of t. Only then does the magenta cover (theme.css) go away.
T.start = function (stillT, draw) {
  window.addEventListener('load', function () {
    Promise.all(Object.keys(T.FONT).map(function (f) { return document.fonts.load(T.FONT[f], 'CodingMate'); })).then(function (res) {
      var ok = res.every(function (r) { return r.length > 0; });
      document.documentElement.dataset.fonts = ok ? 'ok' : 'missing';
      if (!ok) return;
      var q = new URLSearchParams(location.search).get('t'), moving = q !== null && q !== '', t = stillT;
      if (moving) { t = parseFloat(q) || 0; t -= Math.floor(t); }
      draw(t, moving);
      document.documentElement.classList.add('fonts-ok');
    });
  });
};
// Timing helpers, all pure. win: 0..1 through [a,b]. bump: 0 -> 1 -> 0 through [a,b].
// ease: smooth 0..1. flip: true on every other picture of an n-picture loop.
T.win = function (t, a, b) { return Math.max(0, Math.min(1, (t - a) / (b - a))); };
T.ease = function (u) { return u * u * (3 - 2 * u); };
T.bump = function (t, a, b) { return Math.sin(Math.PI * T.win(t, a, b)); };
T.flip = function (t, n) { return Math.floor(t * n + 0.001) % 2 === 1; };

var _cv;
T.width = function (text, face, size) {
  _cv = _cv || document.createElement('canvas').getContext('2d');
  _cv.font = T.FONT[face].replace('100px', size + 'px');
  return _cv.measureText(text).width;
};
T.fontAttr = function (face, size) {
  var m = T.FONT[face].match(/^(\d+) 100px "(.+)"$/);
  return `font-family="${m[2]}" font-weight="${m[1]}" font-size="${size}"`;
};
function esc(s) { return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;'); }

// ---- stickers -----------------------------------------------------------------------------
function dieFilter(id, grow, dx, dy) {
  return `<filter id="${id}" x="-20%" y="-30%" width="140%" height="160%" color-interpolation-filters="sRGB">
    <feGaussianBlur in="SourceAlpha" stdDeviation="${grow}"/><feComponentTransfer result="fat"><feFuncA type="linear" slope="60" intercept="-3"/></feComponentTransfer>
    <feFlood flood-color="#fff"/><feComposite in2="fat" operator="in" result="white"/>
    <feOffset in="fat" dx="${dx}" dy="${dy}" result="off"/><feFlood flood-color="${T.C.teal}" flood-opacity=".8"/><feComposite in2="off" operator="in" result="shadow"/>
    <feMerge><feMergeNode in="shadow"/><feMergeNode in="white"/><feMergeNode in="SourceGraphic"/></feMerge></filter>`;
}
// Put first in every scene. die / dieS: the white edge and teal shadow, big and small.
T.defs = '<defs>' + dieFilter('die', 5.5, 6, 9) + dieFilter('dieS', 3.2, 4, 6) +
  '<filter id="blur" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="38"/></filter></defs>';
// Wraps markup into one sticker. small: the thinner edge. tf: an SVG transform.
T.die = function (inner, small, tf) { return `<g ${tf ? `transform="${tf}"` : ''} filter="url(#${small ? 'dieS' : 'die'})">${inner}</g>`; };
// A gentle light on the sky behind the focal point. It belongs to the sky: never move it.
T.light = function (x, y, rx, ry, o) { return `<ellipse cx="${x}" cy="${y}" rx="${rx}" ry="${ry}" fill="#fff" opacity="${o || 0.4}" filter="url(#blur)"/>`; };

// White letters, red edge, dark red block, navy outline. o: size, anchor, ws (word spacing),
// depth, fill, edgeCol, blockCol.
T.letters = function (text, x, y, o) {
  o = Object.assign({ size: 100, anchor: 'start', fill: '#fff', edgeCol: T.C.red, blockCol: T.C.dred, ws: 0 }, o);
  var edge = o.size * 0.1, depth = o.depth == null ? Math.round(o.size * 0.09) : o.depth, outer = Math.max(4, o.size * 0.035), s = '', i;
  var a = `x="${x}" y="${y}" ${T.fontAttr('fat', o.size)} text-anchor="${o.anchor}" word-spacing="${o.ws}" stroke-linejoin="round" stroke-linecap="round"`;
  for (i = depth; i >= 0; i -= 2) s += `<text ${a} transform="translate(${r1(0.5 * i)},${i})" fill="${T.C.navy}" stroke="${T.C.navy}" stroke-width="${r1(edge + outer * 2)}">${esc(text)}</text>`;
  for (i = depth; i >= 1; i--) s += `<text ${a} transform="translate(${r1(0.5 * i)},${i})" fill="${o.blockCol}" stroke="${o.blockCol}" stroke-width="${r1(edge)}">${esc(text)}</text>`;
  return s + `<text ${a} fill="${o.edgeCol}" stroke="${o.edgeCol}" stroke-width="${r1(edge)}">${esc(text)}</text><text ${a} fill="${o.fill}">${esc(text)}</text>`;
};
// Plain text in one of the faces. o: anchor, fill.
T.text = function (text, x, y, face, size, o) {
  o = Object.assign({ anchor: 'middle', fill: T.C.navy }, o);
  return `<text x="${x}" y="${y}" ${T.fontAttr(face, size)} text-anchor="${o.anchor}" fill="${o.fill}">${esc(text)}</text>`;
};
// A small label sticker (E2, SF, </>), centred on x,y. Wrap it in T.die(..., true).
T.chip = function (x, y, rot, w, h, fill, inner) {
  return `<g transform="translate(${x},${y}) rotate(${rot})"><rect x="${-w / 2}" y="${-h / 2}" width="${w}" height="${h}" rx="14" fill="${fill}" stroke="${T.C.navy}" stroke-width="5"/>${inner}</g>`;
};
T.chipText = function (t, size, fill) { return `<text y="${size * 0.36}" text-anchor="middle" ${T.fontAttr('fat', size)} fill="${fill}">${esc(t)}</text>`; };
T.codeMark = `<path d="M-22,-18 L-44,0 L-22,18 M10,-24 L-10,24 M22,-18 L44,0 L22,18" fill="none" stroke="${T.C.navy}" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>`;
// A strip with words on it (taglines, captions). Top-left at x,y; returns its width in .w.
T.tag = function (text, x, y, o) {
  o = Object.assign({ size: 35, fill: T.C.red, col: '#fff', pad: 22, h: 58, lead: 0 }, o);
  var w = T.width(text, 'fat', o.size) + o.pad * 2 + o.lead;
  var s = `<rect x="${x}" y="${y}" width="${r1(w)}" height="${o.h}" fill="${o.fill}" stroke="${T.C.navy}" stroke-width="5"/>` +
    `<text x="${x + o.pad + o.lead}" y="${y + o.h / 2 + o.size * 0.35}" ${T.fontAttr('fat', o.size)} fill="${o.col}">${esc(text)}</text>`;
  return { markup: s, w: w };
};
// A round number badge.
T.badge = function (x, y, r, n, fill) {
  return `<circle cx="${x}" cy="${y}" r="${r}" fill="${fill || T.C.red}" stroke="${T.C.navy}" stroke-width="5"/>` +
    `<text x="${x}" y="${y + r * 0.42}" text-anchor="middle" ${T.fontAttr('fat', r * 1.25)} fill="${fill === T.C.yellow ? T.C.navy : '#fff'}">${n}</text>`;
};

// ---- the robot ----------------------------------------------------------------------------
// After addon/lua/codingmate/client/cl_robot.lua (x10, in a 320x320 box): antenna with a green
// light, dark rounded body, white face, two eyes. x/y/s place and scale it.
// eyes: open | happy | wide | wink | shut.  dx/dy move the pupils.  mouth: smile | o | flat.
// led: the light's colour.  glasses.  rot: degrees round its feet.
T.robot = function (o) {
  o = Object.assign({ x: 0, y: 0, s: 1, rot: 0, eyes: 'open', dx: 0, dy: 0, mouth: '', led: T.C.green, glasses: false }, o);
  var I = T.C.navy, e = '';
  function open(c) { return `<rect x="${c - 20 + o.dx}" y="${140 + o.dy}" width="40" height="60" rx="20" fill="${I}"/>`; }
  function happy(c) { return `<path d="M${c - 24},186 q24,-50 48,0" fill="none" stroke="${I}" stroke-width="16" stroke-linecap="round"/>`; }
  function wide(c) { return `<circle cx="${c + o.dx}" cy="${170 + o.dy}" r="32" fill="${I}"/><circle cx="${c + o.dx + 10}" cy="${158 + o.dy}" r="9" fill="#fff"/>`; }
  function shut(c) { return `<path d="M${c - 24},172 h48" stroke="${I}" stroke-width="14" stroke-linecap="round"/>`; }
  var kinds = { open: [open, open], happy: [happy, happy], wide: [wide, wide], wink: [open, happy], shut: [shut, shut] }[o.eyes];
  e += kinds[0](120) + kinds[1](200);
  if (o.glasses) e += `<circle cx="116" cy="170" r="46" fill="rgba(140,215,255,.45)" stroke="${I}" stroke-width="12"/><circle cx="204" cy="170" r="46" fill="rgba(140,215,255,.45)" stroke="${I}" stroke-width="12"/><path d="M60,160 h12 M248,160 h12" stroke="${I}" stroke-width="12"/>`;
  if (o.mouth === 'smile') e += `<path d="M134,226 q26,26 52,0" fill="none" stroke="${I}" stroke-width="11" stroke-linecap="round"/>`;
  if (o.mouth === 'o') e += `<ellipse cx="160" cy="240" rx="15" ry="18" fill="${I}"/>`;
  if (o.mouth === 'flat') e += `<path d="M138,238 h44" stroke="${I}" stroke-width="11" stroke-linecap="round"/>`;
  return `<g transform="translate(${o.x},${o.y}) scale(${o.s}) rotate(${o.rot} 160 300)">
    <rect x="150" y="40" width="20" height="60" fill="${I}"/>
    <rect x="133" y="8" width="54" height="54" rx="20" fill="${o.led}" stroke="${I}" stroke-width="10"/>
    <rect x="146" y="19" width="16" height="12" rx="6" fill="#fff" opacity=".7"/>
    <rect x="40" y="80" width="240" height="220" rx="70" fill="${I}"/>
    <rect x="60" y="100" width="200" height="180" rx="58" fill="#fff"/>
    <path d="M60,222 q0,58 58,58 h84 q58,0 58,-58 q-10,36 -58,36 h-84 q-48,0 -58,-36Z" fill="${T.C.shade}"/>
    ${e}
  </g>`;
};
// The antenna light's colour at moment t: n slow pulses a loop, in flat steps.
T.led = function (t, n) { return ['#2bb24e', '#34c759', '#5fe07f', '#34c759'][Math.floor(((t * (n || 2)) % 1) * 4 + 0.001) % 4]; };
// The robot's hand: a white mitt.
T.mitt = function (x, y, r) { r = r || 16; return `<circle cx="${r1(x)}" cy="${r1(y)}" r="${r}" fill="#fff" stroke="${T.C.navy}" stroke-width="${Math.max(5, r1(r * 0.26))}"/>`; };
// A shield with a tick, centred on 0,0 (about 92 x 112).
T.shield = function (fill) {
  return `<path d="M0,-44 q23,14 46,12 v30 q0,36 -46,56 q-46,-20 -46,-56 v-30 q23,2 46,-12Z" fill="${fill || T.C.red}" stroke="${T.C.navy}" stroke-width="7" stroke-linejoin="round"/>` +
    `<path d="M-20,2 L-6,16 L20,-14" fill="none" stroke="#fff" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/>`;
};

// ---- code ---------------------------------------------------------------------------------
// A piece of the editor: a dark card with lines of code. lines: arrays of [text, colour].
// n: how many characters are typed so far (all if left out). cursor: draw it. Top-left at 0,0.
T.card = function (w, h, lines, size, n, cursor) {
  size = size || 28;
  var s = `<rect width="${w}" height="${h}" rx="16" fill="${T.C.editor}" stroke="${T.C.navy}" stroke-width="6"/>`, cw = size * 0.55, left = n == null ? 1e9 : n;
  var cx = 24, cy = 24 + size * 0.8;
  lines.forEach(function (ln, i) {
    var x = 24, y = 24 + size * 0.8 + i * size * 1.42;
    if (left <= 0 && i > 0) return;
    ln.forEach(function (p) {
      var txt = p[0].slice(0, Math.max(0, left)); left -= p[0].length;
      if (txt) s += `<text x="${r1(x)}" y="${r1(y)}" ${T.MONO} font-size="${size}" fill="${p[1]}" xml:space="preserve">${esc(txt)}</text>`;
      x += txt.length * cw;
    });
    cx = x; cy = y;
  });
  if (cursor !== false) s += `<rect x="${r1(cx + 2)}" y="${r1(cy - size * 0.82)}" width="${r1(size * 0.5)}" height="${size}" fill="#fff"/>`;
  return s;
};
T.cardLength = function (lines) { return lines.reduce(function (a, ln) { return a + ln.reduce(function (b, p) { return b + p[0].length; }, 0); }, 0); };

// ---- people and speech ----------------------------------------------------------------------
// A speech bubble. o: x, y, w, h, lines[], size, tail [x on the edge, tip x, tip y], up (tail
// on top), fill, face.
T.bubble = function (o) {
  o = Object.assign({ size: 32, r: 26, face: 'say', fill: '#fff', lh: 1.14 }, o);
  var I = T.C.navy, s = '', t = o.tail, ey;
  if (t) {
    ey = o.up ? o.y + 6 : o.y + o.h - 6;
    s += `<path d="M${t[0] - 18},${ey} L${t[1]},${t[2]} L${t[0] + 18},${ey}Z" fill="${o.fill}" stroke="${I}" stroke-width="12" stroke-linejoin="round"/>`;
  }
  s += `<rect x="${o.x}" y="${o.y}" width="${o.w}" height="${o.h}" rx="${o.r}" fill="${o.fill}" stroke="${I}" stroke-width="6"/>`;
  if (t) s += `<path d="M${t[0] - 18},${ey} L${t[1]},${t[2]} L${t[0] + 18},${ey}Z" fill="${o.fill}"/>`;
  var n = o.lines.length, lh = o.size * o.lh, y0 = o.y + o.h / 2 - (n - 1) * lh / 2 + o.size * 0.35;
  o.lines.forEach(function (line, i) { s += T.text(line, o.x + o.w / 2, r1(y0 + i * lh), o.face, o.size); });
  return s;
};
// The player: a plain cartoon head with a headset and an orange hoodie, in a 200x260 box.
// mouth: talk | smile | shout.
T.player = function (o) {
  o = Object.assign({ x: 0, y: 0, s: 1, mouth: 'smile' }, o);
  var I = T.C.navy, m = '';
  if (o.mouth === 'talk') m = `<ellipse cx="100" cy="132" rx="15" ry="11" fill="${I}"/>`;
  if (o.mouth === 'shout') m = `<ellipse cx="100" cy="134" rx="17" ry="15" fill="${I}"/><path d="M90,142 q10,-8 20,0" fill="#ee3a2c"/>`;
  if (o.mouth === 'smile') m = `<path d="M82,126 q18,18 36,0" fill="none" stroke="${I}" stroke-width="8" stroke-linecap="round"/>`;
  return `<g transform="translate(${o.x},${o.y}) scale(${o.s})">
    <path d="M4,270 q0,-104 96,-104 q96,0 96,104Z" fill="#ff8f1f" stroke="${I}" stroke-width="8" stroke-linejoin="round"/>
    <path d="M70,172 q30,34 60,0" fill="none" stroke="${I}" stroke-width="7"/>
    <circle cx="100" cy="92" r="68" fill="#ffcfa3" stroke="${I}" stroke-width="8"/>
    <path d="M33,84 q-6,-74 67,-74 q73,0 67,74 q-28,-36 -67,-32 q-42,-2 -67,32Z" fill="#5b3a1e" stroke="${I}" stroke-width="8" stroke-linejoin="round"/>
    <path d="M26,92 q0,-90 74,-90 q74,0 74,90" fill="none" stroke="${I}" stroke-width="20"/>
    <path d="M26,92 q0,-90 74,-90 q74,0 74,90" fill="none" stroke="${T.C.red}" stroke-width="9"/>
    <rect x="8" y="74" width="30" height="50" rx="12" fill="${T.C.red}" stroke="${I}" stroke-width="7"/>
    <rect x="162" y="74" width="30" height="50" rx="12" fill="${T.C.red}" stroke="${I}" stroke-width="7"/>
    <path d="M22,124 q4,34 44,30" fill="none" stroke="${I}" stroke-width="7" stroke-linecap="round"/>
    <circle cx="68" cy="153" r="8" fill="${I}"/>
    <ellipse cx="76" cy="98" rx="8" ry="12" fill="${I}"/><ellipse cx="124" cy="98" rx="8" ry="12" fill="${I}"/>
    ${m}
  </g>`;
};

// ---- a section header, 1260x140 -------------------------------------------------------------
// The words as one sticker on the left; the page adds its own small scene on the right.
T.headerWords = function (text) {
  return T.die(T.letters(text, 46, 100, { size: 80, ws: 8, depth: 6 }), true, 'rotate(-1.5 400 70)');
};
T.headerLight = function (x) { return `<ellipse cx="${x}" cy="70" rx="170" ry="60" fill="#fff" opacity=".4" filter="url(#blur)"/>`; };
