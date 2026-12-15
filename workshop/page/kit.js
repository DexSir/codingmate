// Drawing helpers shared by every Workshop picture, and the web-font check.
// Everything returns SVG markup; a page puts it into its <svg class="scene"> with K.draw().
var K = {};
K.INK = '#121212';

K.draw = function (markup, sel) { document.querySelector(sel || 'svg.scene').innerHTML = markup; };

// The robot, after addon/lua/codingmate/client/cl_robot.lua (x10, in a 320x320 box): antenna
// with a green LED, dark rounded body, white face, two eyes. o.x/o.y/o.s place and scale it.
// eyes: open | happy | wide | wink | shut.  dx/dy move the pupils.  mouth: smile | o | flat.
K.robot = function (o) {
  o = Object.assign({ x: 0, y: 0, s: 1, rot: 0, eyes: 'open', dx: 0, dy: 0, mouth: '', led: '#34c759', glasses: false }, o);
  var I = K.INK, e = '';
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
    ${e}
  </g>`;
};

// The robot's hand: a white mitt.
K.mitt = function (x, y, r) { return `<circle cx="${x}" cy="${y}" r="${r || 16}" fill="#fff" stroke="${K.INK}" stroke-width="6"/>`; };

// A jagged burst with a hard shadow.
K.burst = function (cx, cy, points, rOut, rIn, fill, sh) {
  var d = '';
  for (var i = 0; i < points * 2; i++) {
    var r = i % 2 ? rIn : rOut * (i % 4 ? 1 : 0.9), a = Math.PI * i / points - Math.PI / 2 + 0.1;
    d += (i ? 'L' : 'M') + (cx + Math.cos(a) * r).toFixed(1) + ',' + (cy + Math.sin(a) * r).toFixed(1);
  }
  sh = sh == null ? 9 : sh;
  return `<path d="${d}Z" transform="translate(${sh},${sh})" fill="${K.INK}"/><path d="${d}Z" fill="${fill}" stroke="${K.INK}" stroke-width="8" stroke-linejoin="round"/>`;
};

// Outlined Bangers lettering inside an SVG. o: size, fill, sw (outline), sh (shadow), rot, anchor.
K.pop = function (text, x, y, o) {
  o = Object.assign({ size: 40, fill: '#fff', sw: 8, sh: 4, rot: 0, anchor: 'start', ls: 2 }, o);
  var a = `x="${x}" y="${y}" font-size="${o.size}" text-anchor="${o.anchor}" letter-spacing="${o.ls}" stroke="${K.INK}" stroke-width="${o.sw}" stroke-linejoin="round" paint-order="stroke fill"`;
  return `<g transform="rotate(${o.rot} ${x} ${y})"><text ${a} fill="${K.INK}" transform="translate(${o.sh},${o.sh})">${text}</text><text ${a} fill="${o.fill}">${text}</text></g>`;
};

// A speech bubble. o: x, y, w, h, lines[], size, tail [x on the edge, tip x, tip y], up (tail on top).
K.bubble = function (o) {
  o = Object.assign({ size: 32, r: 26, cls: 'say', fill: '#fff', lh: 1.12 }, o);
  var I = K.INK, s = '', t = o.tail;
  if (t) {
    var ey = o.up ? o.y + 6 : o.y + o.h - 6;
    s += `<path d="M${t[0] - 18},${ey} L${t[1]},${t[2]} L${t[0] + 18},${ey}Z" fill="${o.fill}" stroke="${I}" stroke-width="12" stroke-linejoin="round"/>`;
  }
  s += `<rect x="${o.x + 7}" y="${o.y + 7}" width="${o.w}" height="${o.h}" rx="${o.r}" fill="${I}"/>`;
  s += `<rect x="${o.x}" y="${o.y}" width="${o.w}" height="${o.h}" rx="${o.r}" fill="${o.fill}" stroke="${I}" stroke-width="6"/>`;
  if (t) s += `<path d="M${t[0] - 18},${ey} L${t[1]},${t[2]} L${t[0] + 18},${ey}Z" fill="${o.fill}"/>`;
  var n = o.lines.length, lh = o.size * o.lh, y0 = o.y + o.h / 2 - (n - 1) * lh / 2 + o.size * 0.34;
  o.lines.forEach(function (line, i) {
    s += `<text class="${o.cls}" x="${o.x + o.w / 2}" y="${y0 + i * lh}" font-size="${o.size}" text-anchor="middle" fill="${I}">${line}</text>`;
  });
  return s;
};

// The player: a plain cartoon head with a headset and an orange hoodie, in a 200x260 box.
// mouth: talk | smile | shout.
K.player = function (o) {
  o = Object.assign({ x: 0, y: 0, s: 1, mouth: 'smile', flip: false }, o);
  var I = K.INK, m = '';
  if (o.mouth === 'talk') m = `<ellipse cx="100" cy="132" rx="15" ry="11" fill="${I}"/>`;
  if (o.mouth === 'shout') m = `<ellipse cx="100" cy="134" rx="17" ry="15" fill="${I}"/><path d="M90,142 q10,-8 20,0" fill="#ee3a2c"/>`;
  if (o.mouth === 'smile') m = `<path d="M82,126 q18,18 36,0" fill="none" stroke="${I}" stroke-width="8" stroke-linecap="round"/>`;
  return `<g transform="translate(${o.x},${o.y}) scale(${o.flip ? -o.s : o.s},${o.s})">
    <path d="M4,270 q0,-104 96,-104 q96,0 96,104Z" fill="#ff8f1f" stroke="${I}" stroke-width="8" stroke-linejoin="round"/>
    <path d="M70,172 q30,34 60,0" fill="none" stroke="${I}" stroke-width="7"/>
    <circle cx="100" cy="92" r="68" fill="#ffcfa3" stroke="${I}" stroke-width="8"/>
    <path d="M33,84 q-6,-74 67,-74 q73,0 67,74 q-28,-36 -67,-32 q-42,-2 -67,32Z" fill="#5b3a1e" stroke="${I}" stroke-width="8" stroke-linejoin="round"/>
    <path d="M26,92 q0,-90 74,-90 q74,0 74,90" fill="none" stroke="${I}" stroke-width="20"/>
    <path d="M26,92 q0,-90 74,-90 q74,0 74,90" fill="none" stroke="#ee3a2c" stroke-width="9"/>
    <rect x="8" y="74" width="30" height="50" rx="12" fill="#ee3a2c" stroke="${I}" stroke-width="7"/>
    <rect x="162" y="74" width="30" height="50" rx="12" fill="#ee3a2c" stroke="${I}" stroke-width="7"/>
    <path d="M22,124 q4,34 44,30" fill="none" stroke="${I}" stroke-width="7" stroke-linecap="round"/>
    <circle cx="68" cy="153" r="8" fill="${I}"/>
    <ellipse cx="76" cy="98" rx="8" ry="12" fill="${I}"/><ellipse cx="124" cy="98" rx="8" ry="12" fill="${I}"/>
    ${m}
  </g>`;
};

// A sticker with the code mark </> drawn in ink strokes, 150x90, its top-left at x,y.
K.codeMark = function (x, y, rot, tail) {
  var I = K.INK, s = `<g transform="translate(${x},${y}) rotate(${rot || 0} 75 45)">`;
  if (tail) s += `<path d="M40,80 L${tail[0]},${tail[1]} L84,80Z" fill="#fff" stroke="${I}" stroke-width="14" stroke-linejoin="round"/>`;
  s += `<rect x="8" y="8" width="150" height="90" rx="24" fill="${I}"/><rect width="150" height="90" rx="24" fill="#fff" stroke="${I}" stroke-width="7"/>`;
  if (tail) s += `<path d="M40,80 L${tail[0]},${tail[1]} L84,80Z" fill="#fff"/>`;
  s += `<path d="M48,24 L24,45 L48,66 M88,18 L64,72 M102,24 L126,45 L102,66" fill="none" stroke="${I}" stroke-width="12" stroke-linecap="round" stroke-linejoin="round"/></g>`;
  return s;
};

// The font check. <html> gets the class fonts-ok (which takes kit.css's magenta cover away)
// only once every family in <body data-fonts="A,B"> has a loaded face.
window.addEventListener('load', function () {
  var want = (document.body.dataset.fonts || '').split(',').map(function (s) { return s.trim(); }).filter(Boolean);
  document.fonts.ready.then(function () {
    var missing = want.filter(function (name) {
      return !Array.from(document.fonts).some(function (f) { return f.family.replace(/["']/g, '') === name && f.status === 'loaded'; });
    });
    document.documentElement.dataset.fonts = missing.length ? 'missing: ' + missing.join(', ') : 'ok';
    if (!missing.length) document.documentElement.classList.add('fonts-ok');
  });
});
