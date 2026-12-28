// Everything "hand painted" on the page is drawn here on 2D canvases:
// clouds, cherry trees, grass, Mt. Fuji, the city, and the car's panels.

export function rng(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export function canvas(w, h) {
  const c = document.createElement('canvas');
  c.width = w; c.height = h;
  return [c, c.getContext('2d')];
}

const grey = (v, a = 1) => { const g = Math.round(v * 255); return `rgba(${g},${g},${g},${a})`; };

/* ---------- Clouds ----------
   Painted in greyscale: white = lit, black = shadow. The sky shader swaps in
   real colours, so one painting serves noon, sunset and night. */

// A lump of light: bright at the upper left, melting into whatever is behind it.
function lump(g, x, y, r, tone, a = 1) {
  const s = g.createRadialGradient(x - r * 0.3, y - r * 0.36, r * 0.1, x - r * 0.06, y - r * 0.08, r);
  s.addColorStop(0, grey(tone, a)); s.addColorStop(0.55, grey(tone, a * 0.92)); s.addColorStop(0.8, grey(tone * 0.93, a * 0.4)); s.addColorStop(1, grey(tone * 0.9, 0));
  g.fillStyle = s; g.beginPath(); g.arc(x, y, r, 0, 7); g.fill();
}

function cumulus(g, R, cx, floor, width, height) {
  const towers = Array.from({ length: 3 }, (_, i) => [(i - 1) * 0.24 + (R() - 0.5) * 0.2, 0.42 + R() * 0.58, 0.09 + R() * 0.1]);
  const profile = (u) => {
    let h = 0.2 * Math.max(0, 1 - Math.pow(Math.abs(u * 2), 4));
    for (const [c, k, w] of towers) h = Math.max(h, k * Math.exp(-Math.pow((u - c) / w, 2)));
    return h * Math.max(0, 1 - Math.pow(Math.abs(u * 2), 8));
  };
  const at = (u, v) => [cx + u * width, floor - v * profile(u) * height];
  // 1. The body, in shadow, with a curly edge
  const N = Math.round(width / 3);
  for (let i = 0; i < N; i++) {
    const u = i / N - 0.5, top = profile(u) * height; if (top < 5) continue;
    for (let y = 0; y < top; y += 13) { const v = y / top, r = 11 + height * 0.022; g.fillStyle = grey(0.2 + v * 0.3); g.beginPath(); g.arc(cx + u * width, floor - y, r, 0, 7); g.fill(); }
  }
  // 2. Big soft masses, then smaller and brighter ones crowding the tops
  for (const [n, r0, r1, vMin, tone, a] of [[width / 8, 0.15, 0.24, 0.1, 0.5, 0.55], [width / 5, 0.08, 0.16, 0.3, 0.74, 0.7], [width / 2.6, 0.035, 0.09, 0.56, 0.95, 0.85], [width / 1.7, 0.014, 0.04, 0.8, 1, 1]]) {
    const L = []; for (let i = 0; i < n; i++) L.push([R() - 0.5, vMin + (1.03 - vMin) * R(), R(), R()]);
    L.sort((p, q) => q[1] - p[1]);
    for (const [u, v, q, k] of L) {
      const top = profile(u) * height; if (top < height * 0.07) continue;
      // Light falls from the left, so right-hand slopes stay in shade
      const slope = (profile(u + 0.03) - profile(u - 0.03)) * 9; if (k > 0.72 + slope) continue;
      const [x, y] = at(u, v), r = (r0 + (r1 - r0) * q) * height * (0.55 + 0.45 * Math.min(1, top / height * 1.6)); lump(g, x, y, r, tone, a);
    }
  }
}

function cirrus(g, R, x, y, len, ang, w) {
  // Dry-brush streaks, all pulled the same way.
  g.save(); g.translate(x, y); g.rotate(ang);
  for (let i = 0; i < 70; i++) {
    const t = R(), px = (t - 0.5) * len, spread = w * (0.25 + Math.sin(t * Math.PI));
    const py = (R() - 0.5) * spread, l = 14 + R() * len * 0.13, h = 0.8 + R() * 4.2;
    g.fillStyle = grey(0.95, 0.28 + R() * 0.55);
    g.beginPath(); g.moveTo(px, py);
    g.quadraticCurveTo(px + l * 0.4, py - h, px + l, py - h * 0.3);
    g.quadraticCurveTo(px + l * 0.5, py + h, px, py);
    g.fill();
  }
  g.restore();
}

export function clouds(W = 4096, H = 1024) {
  const [c, g] = canvas(W, H);
  // Paint everything three times so the panorama joins up with itself.
  const wrap = (seed, x, fn) => { for (const o of [0, -W, W]) fn(rng(seed), x + o); };
  const R = rng(20);
  for (let i = 0; i < 15; i++) { const x = R() * W, y = H * (0.1 + R() * 0.45), l = 380 + R() * 620, a = -0.5 - R() * 0.12, w = 26 + R() * 46; wrap(100 + i, x, (r, X) => cirrus(g, r, X, y, l, a, w)); }
  for (let i = 0; i < 18; i++) { const x = (i + R() * 0.6) * (W / 18), w = 260 + R() * 220, h = 60 + R() * 70; wrap(200 + i, x, (r, X) => cumulus(g, r, X, H * 0.97, w, h)); }
  [[0.15, 560, 330], [0.27, 720, 470], [0.42, 560, 300], [0.56, 760, 440], [0.7, 520, 280], [0.82, 780, 480], [0.95, 460, 210]].forEach(([x, w, h], i) => wrap(300 + i, x * W, (r, X) => cumulus(g, r, X, H * 1.0, w, h)));
  return c;
}

/* ---------- Cherry trees ---------- */

function tree(g, R, ox, S) {
  const X = (v) => ox + v * S, Y = (v) => v * S;
  // Trunk and limbs
  const limb = (pts, w0, w1, col) => {
    g.strokeStyle = col; g.lineCap = 'round';
    for (let i = 0; i < 26; i++) {
      const t0 = i / 26, t1 = (i + 1) / 26;
      const q = (t) => { const a = 1 - t; return [a * a * pts[0] + 2 * a * t * pts[2] + t * t * pts[4], a * a * pts[1] + 2 * a * t * pts[3] + t * t * pts[5]]; };
      const [x0, y0] = q(t0), [x1, y1] = q(t1);
      g.lineWidth = (w0 + (w1 - w0) * t0) * S;
      g.beginPath(); g.moveTo(X(x0), Y(y0)); g.lineTo(X(x1), Y(y1)); g.stroke();
    }
  };
  const limbs = [
    [0.5, 1.0, 0.44, 0.8, 0.5, 0.55, 0.085, 0.045], [0.5, 0.72, 0.36, 0.62, 0.22, 0.46, 0.045, 0.014],
    [0.49, 0.7, 0.62, 0.62, 0.78, 0.44, 0.045, 0.014], [0.5, 0.6, 0.46, 0.45, 0.36, 0.28, 0.036, 0.01], [0.5, 0.58, 0.58, 0.42, 0.62, 0.24, 0.034, 0.01],
  ];
  for (const l of limbs) limb(l, l[6], l[7], '#33203c');
  for (const l of limbs) limb(l.map((v, i) => (i < 6 && i % 2 === 0 ? v - 0.008 : v)), l[6] * 0.45, l[7] * 0.4, '#6d4a5c');

  const blobs = [];
  for (let i = 0; i < 21; i++) {
    const a = R() * 6.283, q = Math.sqrt(R());
    blobs.push([0.5 + Math.cos(a) * q * 0.34, 0.34 + Math.sin(a) * q * 0.2, 0.1 + R() * 0.07]);
  }
  blobs.push([0.5, 0.2, 0.15], [0.33, 0.27, 0.14], [0.68, 0.28, 0.14], [0.5, 0.36, 0.17]);
  blobs.sort((a, b) => b[1] - a[1]);
  const pal = ['#8a3566', '#c14d86', '#ea75a3', '#ff9dbf', '#ffc6d8', '#fff0f4'];
  const dab = (x, y, s, col) => {
    g.fillStyle = col; g.beginPath();
    g.ellipse(X(x), Y(y), s * S, s * S * (0.45 + R() * 0.3), R() * 3.14, 0, 7); g.fill();
  };
  for (const [bx, by, br] of blobs) {
    const N = Math.round(620 * (br / 0.14));
    const dabs = [];
    for (let i = 0; i < N; i++) {
      const a = R() * 6.283, q = Math.pow(R(), 0.55) * (1 + (R() < 0.12 ? 0.18 : 0));
      const dx = Math.cos(a) * q, dy = Math.sin(a) * q * 0.82;
      const lit = 0.52 - dx * 0.36 - dy * 0.52 + (R() - 0.5) * 0.36;
      dabs.push([bx + dx * br, by + dy * br, Math.max(0, Math.min(0.999, lit))]);
    }
    dabs.sort((a, b) => a[2] - b[2]);
    for (const [x, y, l] of dabs) dab(x, y, 0.0065 + R() * 0.0065, pal[Math.floor(l * pal.length)]);
  }
  for (let i = 0; i < 260; i++) { // stray petals at the edge
    const a = R() * 6.283; dab(0.5 + Math.cos(a) * (0.38 + R() * 0.1), 0.33 + Math.sin(a) * (0.24 + R() * 0.07), 0.004 + R() * 0.003, pal[2 + Math.floor(R() * 4)]);
  }
}

export function trees(S = 1024) {
  const [c, g] = canvas(S * 2, S);
  tree(g, rng(3), 0, S); tree(g, rng(11), S, S);
  return c;
}

export function grass(W = 1024, H = 256) {
  const [c, g] = canvas(W, H); const R = rng(8);
  const pal = ['#1d6a4a', '#2c8c50', '#4bb057', '#8ad05c', '#d3ee7d'];
  for (let k = 0; k < pal.length; k++) for (let i = 0; i < 420 - k * 60; i++) {
    const x = 30 + R() * (W - 60), h = (0.3 + R() * 0.62) * H * (1 - k * 0.1) * (0.35 + 0.65 * Math.sin(Math.PI * x / W)), lean = (R() - 0.35) * 46, w = 3 + R() * 4;
    g.fillStyle = pal[k]; g.beginPath(); g.moveTo(x - w, H);
    g.quadraticCurveTo(x, H - h * 0.6, x + lean, H - h); g.quadraticCurveTo(x + w, H - h * 0.5, x + w, H); g.fill();
  }
  for (let i = 0; i < 80; i++) { g.fillStyle = R() < 0.6 ? '#ff9dbf' : '#fff'; g.beginPath(); g.arc(60 + R() * (W - 120), H - 20 - R() * H * 0.42, 3 + R() * 4, 0, 7); g.fill(); }
  return c;
}

/* ---------- Horizon ---------- */

export function fuji(W = 1024, H = 512) {
  const [c, g] = canvas(W, H); const R = rng(5);
  // A flat crater, then the long concave sweep
  const slope = (x) => { const t = Math.max(0, Math.abs((x - W / 2) / (W / 2)) - 0.045); return H - H * 0.93 * Math.exp(-Math.pow(t, 0.95) * 3.4) + (t === 0 ? 5 * Math.sin(x * 0.21) : 0); };
  g.beginPath(); g.moveTo(0, H); for (let x = 0; x <= W; x += 4) g.lineTo(x, slope(x)); g.lineTo(W, H); g.closePath();
  const b = g.createLinearGradient(0, 0, 0, H); b.addColorStop(0, '#5f7fd0'); b.addColorStop(0.6, '#7ea6e6'); b.addColorStop(1, '#b9dcfb');
  g.fillStyle = b; g.fill(); g.save(); g.clip();
  g.fillStyle = 'rgba(58,84,176,.4)'; g.beginPath(); g.moveTo(W * 0.52, 0); g.lineTo(W * 0.5, H * 0.5); g.lineTo(W * 0.58, H); g.lineTo(W, H); g.lineTo(W, 0); g.fill();
  // Snow, with ragged fingers down the slopes
  g.fillStyle = '#fff'; g.beginPath(); g.moveTo(W * 0.25, 0);
  for (let i = 0; i <= 30; i++) g.lineTo(W * (0.25 + 0.5 * i / 30), H * (i % 2 ? 0.34 + R() * 0.06 : 0.45 + R() * 0.14));
  g.lineTo(W * 0.75, 0); g.fill();
  g.fillStyle = 'rgba(140,168,236,.6)'; g.beginPath(); g.moveTo(W * 0.53, 0);
  for (let i = 0; i <= 12; i++) g.lineTo(W * (0.515 + 0.24 * i / 12), H * (i % 2 ? 0.26 + R() * 0.06 : 0.4 + R() * 0.14));
  g.lineTo(W * 0.75, 0); g.fill();
  g.restore(); return c;
}

export function city(W = 2048, H = 384) {
  const [c, g] = canvas(W, H); const R = rng(42);
  for (const [n, col, hh] of [[70, '#232a68', 0.62], [60, '#161b4c', 0.45]]) for (let i = 0; i < n; i++) {
    const w = 18 + R() * 46, x = R() * (W - w), mid = 1 - Math.abs(x / W - 0.5) * 1.5, h = H * hh * (0.25 + 0.75 * R()) * (0.35 + mid * 0.8);
    g.fillStyle = col; g.fillRect(x, H - h, w, h);
    for (let yy = H - h + 6; yy < H - 4; yy += 8) for (let xx = x + 4; xx < x + w - 5; xx += 7)
      if (R() < 0.38) { g.fillStyle = ['#ffe39a', '#ffc46b', '#9fdcff', '#fff6d8'][Math.floor(R() * 4)]; g.fillRect(xx, yy, 3, 4); }
    if (R() < 0.25) { g.fillStyle = '#ff4d5e'; g.beginPath(); g.arc(x + w / 2, H - h - 3, 2.6, 0, 7); g.fill(); }
  }
  // A lattice tower, lit
  const tx = W * 0.6; g.strokeStyle = '#ff7a4d'; g.lineWidth = 4; g.beginPath();
  g.moveTo(tx - 34, H); g.quadraticCurveTo(tx - 7, H * 0.55, tx, H * 0.06); g.quadraticCurveTo(tx + 7, H * 0.55, tx + 34, H); g.stroke();
  g.lineWidth = 3; for (const [y, w] of [[0.8, 20], [0.62, 12], [0.45, 8], [0.3, 5]]) { g.beginPath(); g.moveTo(tx - w, H * y); g.lineTo(tx + w, H * y); g.stroke(); }
  return c;
}

/* ---------- App launch screen, painted on the giant phone's sliding doors ---------- */

export function launchScreen(icon, W = 720, H = 1560) {
  const [c, g] = canvas(W, H);
  g.fillStyle = '#295350'; g.fillRect(0, 0, W, H); // brandDeep and brand from the app's palette
  g.fillStyle = '#227770'; g.save(); g.translate(W / 2, H * 0.44);
  for (let i = 0; i < 18; i++) { g.rotate(Math.PI / 9); g.beginPath(); g.moveTo(0, 0); g.lineTo(-150, -1500); g.lineTo(150, -1500); g.fill(); }
  g.restore();
  g.fillStyle = '#f9f8f5'; g.beginPath(); g.arc(W / 2, H * 0.44, 215, 0, 7); g.fill();
  if (icon) { g.save(); g.beginPath(); g.arc(W / 2, H * 0.44, 200, 0, 7); g.clip(); g.drawImage(icon, W / 2 - 235, H * 0.44 - 245, 470, 470); g.restore(); }
  g.fillStyle = '#fff'; g.textAlign = 'center'; g.font = '92px Audiowide, sans-serif'; g.fillText('REEVVV', W / 2, H * 0.68);
  g.font = '64px "Dela Gothic One", sans-serif'; g.fillText('レヴ', W / 2, H * 0.735);
  return c;
}
