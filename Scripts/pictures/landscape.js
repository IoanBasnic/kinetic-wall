// Draws the place that all pictures share: mountains in the haze, at any time of the day.
// The same `seed` always gives the same mountains, so that only the light changes.

/** Colors through the day, from the top of the sky down to the closest hill. */
const DAY = [
  // hour, sky (top to horizon), glow, far mountains, close hills, mist
  { hour: 0,    sky: ['#040918', '#0b1836', '#1b3358', '#345377'], glow: '#9fbde0', far: '#2a4568', near: '#03060f', mist: '#3a5a80' },
  { hour: 4.6,  sky: ['#0a1230', '#1c2a5a', '#46508a', '#8a7ba6'], glow: '#d9b3c4', far: '#5d6194', near: '#0a0f24', mist: '#7f7fae' },
  { hour: 6,    sky: ['#2f4788', '#7a86c6', '#e6a6b8', '#ffd0a0'], glow: '#ffcf92', far: '#c49cc0', near: '#232850', mist: '#f3bcbc' },
  { hour: 7.5,  sky: ['#5c93cc', '#97bfe0', '#d5dfe4', '#ffeccb'], glow: '#ffedc0', far: '#a6bdd6', near: '#1f3b4e', mist: '#ebe6dc' },
  { hour: 9.5,  sky: ['#4690d3', '#84bbe6', '#bfdeee', '#eaf4f0'], glow: '#ffffff', far: '#9bbdd4', near: '#1b4448', mist: '#dcebee' },
  { hour: 12.5, sky: ['#2b7fcb', '#63aee6', '#a5d4ee', '#dcf0f5'], glow: '#ffffff', far: '#8ab3cd', near: '#17463e', mist: '#d2e8ee' },
  { hour: 15,   sky: ['#3780bf', '#7ab2d8', '#bfd6d8', '#f6ebcf'], glow: '#fff6d8', far: '#9bb3bf', near: '#24442f', mist: '#e6e4d2' },
  { hour: 17.2, sky: ['#5a83b4', '#b9b3ae', '#f3c78f', '#ffdf9c'], glow: '#ffdc8c', far: '#dcab83', near: '#43302a', mist: '#f8d3a0' },
  { hour: 18.4, sky: ['#3d4c8c', '#9c6a9c', '#ee8d74', '#ffbd74'], glow: '#ffbf70', far: '#b9738a', near: '#2b1c35', mist: '#f0a283' },
  { hour: 19.4, sky: ['#1f2a64', '#574a8e', '#ac6694', '#f0977f'], glow: '#ffb48a', far: '#7c5a90', near: '#17142f', mist: '#b87a9c' },
  { hour: 20.6, sky: ['#0d1a47', '#243c7a', '#5470a8', '#9fb2cf'], glow: '#c9d6e8', far: '#445c94', near: '#091029', mist: '#6d86b4' },
  { hour: 22,   sky: ['#060d26', '#10214a', '#25426f', '#45678f'], glow: '#b5cdea', far: '#2e4a74', near: '#04081a', mist: '#486a92' },
  { hour: 24,   sky: ['#040918', '#0b1836', '#1b3358', '#345377'], glow: '#9fbde0', far: '#2a4568', near: '#03060f', mist: '#3a5a80' },
];

const parse = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255);
const linear = c => c.map(v => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
const gamma = c => c.map(v => (v <= 0.0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - 0.055));
/** Mixes in linear light, so that nothing turns muddy on the way. */
const mix = (a, b, t) => gamma(linear(a).map((v, i) => v + (linear(b)[i] - v) * t));
const css = (c, alpha = 1) => `rgba(${c.map(v => Math.round(Math.min(Math.max(v, 0), 1) * 255)).join(',')},${alpha})`;
const clamp = (v, low = 0, high = 1) => Math.min(Math.max(v, low), high);
const smooth = (a, b, v) => { const t = clamp((v - a) / (b - a)); return t * t * (3 - 2 * t); };

export function light(hour) {
  const h = ((hour % 24) + 24) % 24, i = DAY.findIndex(k => k.hour > h), a = DAY[i - 1], b = DAY[i];
  const t = (h - a.hour) / (b.hour - a.hour), of = key => mix(parse(a[key]), parse(b[key]), t);
  return {
    hour: h, sky: a.sky.map((c, k) => mix(parse(c), parse(b.sky[k]), t)),
    glow: of('glow'), far: of('far'), near: of('near'), mist: of('mist'),
    night: h < 12 ? 1 - smooth(4.4, 6, h) : smooth(19, 21.2, h),
  };
}

/** Random numbers that are the same every time. */
export function random(seed) {
  let s = seed >>> 0;
  return () => { s = (s + 0x6d2b79f5) >>> 0; let t = s; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}

function noise(seed) {
  const next = random(seed), values = Array.from({ length: 512 }, next);
  return x => { const i = Math.floor(x), f = x - i, u = f * f * (3 - 2 * f); return values[i & 511] * (1 - u) + values[(i + 1) & 511] * u; };
}

/** Soft hills: the height between 0 and 1. */
function hills(seed, frequency, octaves = 5) {
  const n = noise(seed);
  return x => { let sum = 0, size = 1, total = 0, f = frequency; for (let o = 0; o < octaves; o++) { sum += size * n(x * f + 37.7 * o); total += size; size *= 0.45; f *= 2.1; } return sum / total; };
}

/** A range of peaks. Each one has straight, rough sides, and the highest one stands off the middle. */
function peaks(seed, count, rough) {
  const next = random(seed), n = noise(seed + 1), highest = 0.60 + 0.12 * next(), list = [{ x: highest, y: 1, left: 2.5, right: 2.1 }];
  for (let i = 0; i < count; i++) { const x = (i + 0.15 + 0.7 * next()) / count; list.push({ x, y: (0.40 + 0.36 * next()) * (1 - 0.32 * Math.abs(x - highest)), left: 1.9 + 1.5 * next(), right: 1.9 + 1.5 * next() }); }
  return x => {
    let y = 0; for (const p of list) y = Math.max(y, p.y - Math.abs(x - p.x) * (x < p.x ? p.left : p.right));
    const coarse = n(x * 21) - 0.5, fine = n(x * 63 + 9) - 0.5, finest = n(x * 170 + 4) - 0.5;
    return y + rough * (0.13 * coarse + 0.055 * fine + 0.022 * finest);
  };
}

/** From far to near. All measures are shares of the height, and `depth` is 0 for the farthest and 1 for the closest. */
const ridges = seed => [
  { base: 0.60, height: 0.20, shape: hills(seed * 101, 3.2), depth: 0 },
  { base: 0.70, height: 0.44, shape: peaks(seed * 103, 5, 1), depth: 0.13, snow: 0.40 },
  { base: 0.74, height: 0.25, shape: peaks(seed * 107 + 3, 6, 0.9), depth: 0.33, snow: 0.20 },
  { base: 0.765, height: 0.15, shape: hills(seed * 109, 4.4), depth: 0.52, trees: 0.007 },
  { base: 0.785, height: 0.09, shape: hills(seed * 113, 3.4), depth: 0.68, trees: 0.016, isShore: true },
  // The two closest ones open up in the middle, so that the lake can be seen.
  { base: 1.035, height: 0.25, shape: valley(seed * 127, 0.55, 2.0), depth: 0.87, trees: 0.034 },
  { base: 1.075, height: 0.27, shape: valley(seed * 131, 0.50, 2.7), depth: 1, trees: 0.105 },
];

function valley(seed, middle, power) { const n = hills(seed, 3.1); return x => 0.86 * (Math.abs(x - middle) * 2) ** power + 0.34 * (n(x) - 0.3); }

const SHORE = 0.795;

/**
 * Returns a canvas with the landscape.
 *
 * The graphics chip can lose a canvas when it has a lot to do. It is black then, and has to be drawn again.
 */
export async function landscape(width, height, options) {
  for (let i = 0; i < 6; i++) {
    const canvas = document.createElement('canvas'); canvas.width = width; canvas.height = height; draw(canvas, options);
    const c = canvas.getContext('2d'), points = [[0.5, 0.06], [0.06, 0.45], [0.94, 0.95]].map(([x, y]) => c.getImageData(Math.floor(width * x), Math.floor(height * y), 1, 1).data);
    if (points.every(p => p[0] + p[1] + p[2] > 0)) return canvas;
    await new Promise(done => setTimeout(done, 300));
  }
  throw new Error('The landscape stays black');
}

/**
 * Draws the landscape into a canvas of any size.
 *
 * `view` moves and enlarges the part that is shown: { x, y, zoom } with 0.5, 0.5 and 1 for everything.
 */
function draw(canvas, { hour = 9, seed = 7, view = {}, clouds = 1, cabin = true, aurora = 0, trees = 1, fog = 0, flip = false } = {}) {
  const c = canvas.getContext('2d'), W = canvas.width, H = canvas.height, l = light(hour);
  // The place is as wide as 16:9. A canvas of another shape shows less of it.
  const zoom = (view.zoom ?? 1) * Math.max(W / 1600, H / 900), w = 1600, h = 900; if (flip) view = { ...view, x: 1 - (view.x ?? 0.5) };
  const x0 = clamp((view.x ?? 0.5) * w - W / zoom / 2, 0, w - W / zoom), y0 = clamp((view.y ?? 0.5) * h - H / zoom / 2, 0, h - H / zoom);
  c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, W, H); c.setTransform(zoom, 0, 0, zoom, -x0 * zoom, -y0 * zoom);

  // The sun rises on the left and sets on the right. The moon takes its place at night.
  const day = clamp((l.hour - 5.4) / 13.6), isNight = l.night > 0.55;
  const sun = isNight ? { x: w * 0.815, y: h * 0.155 } : { x: w * (0.17 + 0.66 * day), y: h * (0.60 - 0.50 * Math.sin(Math.PI * day)) };
  const side = isNight ? 1 : Math.sign(0.5 - day) || 1; // -1: the light comes from the right
  const low = isNight ? 0 : 1 - smooth(0.06, 0.34, Math.min(day, 1 - day));

  const sky = c.createLinearGradient(0, 0, 0, h * 0.72);
  [0, 0.38, 0.72, 1].forEach((stop, i) => sky.addColorStop(stop, css(l.sky[i])));
  c.fillStyle = sky; c.fillRect(0, 0, w, h);

  if (l.night > 0.02) drawStars(c, w, h, seed, l);
  if (aurora > 0) drawAurora(c, w, h, seed, aurora);

  // Light around the sun.
  const reach = isNight ? 230 : 400 + 330 * low, halo = c.createRadialGradient(sun.x, sun.y, 0, sun.x, sun.y, reach);
  const strength = isNight ? 0.34 : 0.50 + 0.40 * low;
  [[0, strength], [0.12, strength * 0.62], [0.35, strength * 0.22], [1, 0]].forEach(([s, a]) => halo.addColorStop(s, css(l.glow, a)));
  c.fillStyle = halo; c.fillRect(0, 0, w, h);
  if (isNight) drawMoon(c, sun.x, sun.y, 25, l);
  else { c.fillStyle = css(mix(l.glow, [1, 1, 1], 0.72), 0.97); c.beginPath(); c.arc(sun.x, sun.y, 23 + 11 * low, 0, 7); c.fill(); }

  if (clouds > 0) drawClouds(c, w, h, seed, l, sun, clouds);

  const all = ridges(seed);
  all.forEach((r, i) => {
    const color = mix(l.far, l.near, r.depth ** 0.82), points = [];
    for (let x = -4; x <= w + 4; x += 2) points.push([x, h * (r.base - r.height * r.shape(x / w))]);
    const top = Math.min(...points.map(p => p[1])), foot = h * Math.min(r.base + 0.04, 1.02);
    const outline = () => { c.beginPath(); c.moveTo(-4, h + 4); points.forEach(p => c.lineTo(p[0], p[1])); c.lineTo(w + 4, h + 4); c.closePath(); };

    // Mist gathers at the foot of each ridge, so that the next one stands out.
    const body = c.createLinearGradient(0, top, 0, foot), thin = 1 - r.depth;
    body.addColorStop(0, css(color)); body.addColorStop(0.45, css(mix(color, l.mist, 0.06 + 0.16 * thin))); body.addColorStop(1, css(mix(color, l.mist, 0.12 + 0.66 * thin)));
    if (r.isShore) { c.save(); c.beginPath(); c.rect(-4, 0, w + 8, h * SHORE); c.clip(); }
    c.fillStyle = css(mix(color, l.mist, 0.05 * thin)); if (r.trees && trees) plantTrees(c, points, w, h, r.trees * trees, seed + i * 7, i === all.length - 1);
    outline(); c.fillStyle = body; c.fill();
    if (r.snow) { c.save(); outline(); c.clip(); shade(c, points, h * r.base, h * r.height, r, l, color, side, seed + i * 31); c.restore(); }
    if (r.isShore) { if (cabin) drawCabin(c, w, h, l); c.restore(); drawLake(c, canvas, { zoom, x0, y0, W, H }, w, h, l, sun, isNight, seed); }
    else if (i < 4) drawMist(c, w, h, r, l, seed + i * 17);
    if (fog > 0 && i > 1 && i < 5) drawFog(c, w, h, r.base + (r.isShore ? 0.035 : 0.01), l, seed + i * 41, fog);
  });

  // The light of a low sun lies over everything.
  if (low > 0) {
    const veil = c.createRadialGradient(sun.x, sun.y, 0, sun.x, sun.y, 1150);
    veil.addColorStop(0, css(l.glow, 0.36 * low)); veil.addColorStop(0.30, css(l.glow, 0.13 * low)); veil.addColorStop(0.62, css(l.glow, 0.03 * low)); veil.addColorStop(1, css(l.glow, 0));
    c.globalCompositeOperation = 'screen'; c.fillStyle = veil; c.fillRect(0, 0, w, h); c.globalCompositeOperation = 'source-over';
  }
  if (flip) mirror(canvas);
}

/** Every peak has a side in the light and one in the shade, and the highest ones have snow. */
function shade(c, points, base, height, r, l, color, side, seed) {
  const next = random(seed), span = 13, found = [];
  for (let i = span; i < points.length - span; i++) {
    const y = points[i][1], near = points.slice(i - span, i + span + 1);
    if (near.every(p => p[1] >= y) && Math.max(near[0][1], near.at(-1)[1]) - y > 7 && (!found.length || i - found.at(-1) > span)) found.push(i);
  }
  const dark = mix(color, l.near, 0.40), bright = mix(color, l.glow, 0.30), snow = mix(mix(l.glow, [1, 1, 1], 0.55), l.sky[2], 0.12 + 0.52 * l.night), foot = base + 6, line = base - height * (1 - r.snow);
  found.forEach((p, k) => {
    const [px, py] = points[p], left = k ? found[k - 1] : 0, right = k < found.length - 1 ? found[k + 1] : points.length - 1;
    const lowest = (a, b) => { let m = a; for (let i = a; i <= b; i++) if (points[i][1] > points[m][1]) m = i; return m; };
    const from = lowest(left, p), to = lowest(p, right);
    // The edge between light and shade wanders down from the peak.
    const spine = [[px, py]]; let x = px, lean = (next() - 0.5) * 0.5 - side * 0.12;
    for (let y = py + 7; y < foot; y += 7 + next() * 8) { x += ((next() - 0.5) * 1.15 + lean) * 11; spine.push([x, y]); }
    const end = spine.at(-1), away = side > 0 ? points.slice(p, to + 1) : points.slice(from, p + 1).reverse(), toward = side > 0 ? points.slice(from, p + 1).reverse() : points.slice(p, to + 1);
    const face = (edge, fill, strength) => {
      const last = edge.at(-1), g = c.createLinearGradient(0, py, 0, foot); g.addColorStop(0, css(fill, strength)); g.addColorStop(0.55, css(fill, strength * 0.5)); g.addColorStop(1, css(fill, 0));
      c.beginPath(); c.moveTo(px, py); edge.forEach(q => c.lineTo(q[0], q[1])); c.lineTo(last[0] + (end[0] - last[0]) * 0.55, (last[1] + foot * 2) / 3); c.lineTo(end[0], end[1]); [...spine].reverse().forEach(q => c.lineTo(q[0], q[1])); c.closePath(); c.fillStyle = g; c.fill();
    };
    face(away, dark, 0.66); face(toward, bright, 0.22);
    if (py > line) return;
    // Snow, down to a ragged line. It reaches further down in the shade.
    for (const isLit of [true, false]) {
      const edge = isLit ? toward : away, limit = Math.min(line + (isLit ? 0 : 9), py + (foot - py) * 0.55), middle = spine.filter(q => q[1] < limit), outer = []; for (const q of edge) { if (q[1] > limit) break; outer.push(q); }
      if (outer.length < 3 || middle.length < 2) continue;
      const a = outer.at(-1), b = middle.at(-1), size = Math.min(1, (limit - py) / 70), way = Math.abs(a[0] - b[0]);
      c.beginPath(); c.moveTo(px, py); outer.forEach(q => c.lineTo(q[0], q[1]));
      // Rocks reach up into it, and it lies longer in the gullies. No two of them are alike.
      for (let at = 5 + 9 * next(), up = true; at < way - 5; at += (4 + 21 * next() ** 1.6) * (0.5 + 0.5 * size), up = !up) { const t = at / way; c.lineTo(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t + (up ? -34 * next() ** 1.5 : 15 * next()) * size); }
      [...middle].reverse().forEach(q => c.lineTo(q[0], q[1])); c.closePath();
      c.fillStyle = css(isLit ? snow : mix(snow, dark, 0.58), isLit ? 0.92 : 0.72); c.fill();
    }
  });
}

/** The lake shows everything above its far shore once more, upside down and a little darker. */
function drawLake(c, canvas, { zoom, x0, y0, W, H }, w, h, l, sun, isNight, seed) {
  const shore = h * SHORE, y = (shore - y0) * zoom, depth = h * 0.24;
  if (y >= H) return;
  const above = document.createElement('canvas'); above.width = W; above.height = Math.max(1, Math.round(y)); above.getContext('2d').drawImage(canvas, 0, 0);
  c.save(); c.setTransform(1, 0, 0, 1, 0, 0); c.beginPath(); c.rect(0, y, W, H - y); c.clip();
  // The water is seen at a low angle, so the mirrored picture is shorter than the real one.
  c.filter = `blur(${1.1 * zoom}px)`; c.translate(0, y); c.scale(1, -0.62); c.drawImage(above, 0, -y); c.filter = 'none'; c.restore();
  const water = c.createLinearGradient(0, shore, 0, shore + depth), deep = mix(l.near, l.sky[1], 0.42);
  water.addColorStop(0, css(l.mist, 0.26)); water.addColorStop(0.12, css(deep, 0.12)); water.addColorStop(1, css(deep, 0.62)); c.fillStyle = water; c.fillRect(-4, shore, w + 8, h - shore + 4);
  const next = random(seed + 61);
  for (let i = 0; i < 230; i++) {
    const t = next() ** 1.7, py = shore + 2 + t * depth, length = (9 + 72 * next()) * (0.35 + t), glitter = Math.exp(-(((next() - 0.5) * 2) ** 2) * 2), isLight = next() < 0.55;
    const px = isLight ? sun.x + (next() - 0.5) * (70 + 330 * t) * glitter : next() * w, a = isLight ? (isNight ? 0.30 : 0.42) * (0.25 + 0.75 * next()) : 0.07 + 0.08 * next();
    c.fillStyle = css(isLight ? mix(l.glow, [1, 1, 1], 0.3) : l.sky[3], a); c.beginPath(); c.ellipse(px, py, length / 2, 0.45 + 0.85 * t, 0, 0, 7); c.fill();
  }
}

/** The same place, seen from the other side. */
function mirror(canvas) {
  const copy = document.createElement('canvas'), c = canvas.getContext('2d'); copy.width = canvas.width; copy.height = canvas.height; copy.getContext('2d').drawImage(canvas, 0, 0);
  c.setTransform(-1, 0, 0, 1, canvas.width, 0); c.drawImage(copy, 0, 0); c.setTransform(1, 0, 0, 1, 0, 0);
}

function drawStars(c, w, h, seed, l) {
  const next = random(seed + 5);
  // A pale band across the sky.
  c.save(); c.translate(w * 0.36, h * 0.24); c.rotate(-0.52);
  for (let i = 0; i < 34; i++) {
    const x = (next() - 0.5) * w * 1.1, y = (next() - 0.5) * h * 0.13, r = 70 + next() * 130, g = c.createRadialGradient(x, y, 0, x, y, r);
    g.addColorStop(0, `rgba(190,205,240,${0.045 * l.night})`); g.addColorStop(1, 'rgba(190,205,240,0)'); c.fillStyle = g; c.fillRect(x - r, y - r, 2 * r, 2 * r);
  }
  c.restore();
  for (let i = 0; i < 620; i++) {
    const x = next() * w, y = next() ** 1.35 * h * 0.62, size = 0.35 + next() ** 7 * 1.7, fade = 1 - smooth(h * 0.30, h * 0.62, y);
    c.fillStyle = `rgba(${225 + next() * 30},${228 + next() * 20},255,${(0.25 + 0.75 * next()) * fade * l.night})`; c.beginPath(); c.arc(x, y, size, 0, 7); c.fill();
  }
}

function drawMoon(c, x, y, r, l) {
  c.save(); c.globalAlpha = l.night; c.fillStyle = '#f3f1e4'; c.beginPath(); c.arc(x, y, r, 0, 7); c.fill(); c.clip();
  c.fillStyle = 'rgba(150,160,185,.32)'; [[-9, -6, 7], [5, 3, 9], [-4, 11, 5], [11, -11, 4]].forEach(([dx, dy, s]) => { c.beginPath(); c.arc(x + dx, y + dy, s, 0, 7); c.fill(); });
  const edge = c.createRadialGradient(x - 7, y - 5, r * 0.4, x, y, r); edge.addColorStop(0, 'rgba(70,85,120,0)'); edge.addColorStop(1, 'rgba(70,85,120,.40)'); c.fillStyle = edge; c.fillRect(x - r, y - r, 2 * r, 2 * r); c.restore();
}

function drawAurora(c, w, h, seed, strength) {
  const n = noise(seed + 77), scale = c.getTransform().a; c.save(); c.globalCompositeOperation = 'screen'; c.filter = `blur(${7 * scale}px)`;
  [['96,255,190', 0.36, 0.30, 0.34], ['70,215,235', 0.27, 0.26, 0.24], ['178,120,255', 0.19, 0.22, 0.20]].forEach(([rgb, middle, length, a], k) => {
    for (let x = -10; x < w + 10; x += 4) {
      const u = x / w, y = h * (middle + 0.15 * (n(u * 2.6 + k * 9) - 0.5) + 0.03 * Math.sin(u * 9 + k)), shine = strength * a * (0.15 + 0.85 * n(u * 5 + k * 31)) * (0.55 + 0.45 * n(u * 44 + k * 50)), tall = length * (0.7 + 0.6 * n(u * 7 + k * 71));
      const g = c.createLinearGradient(0, y - h * tall, 0, y + h * 0.035); g.addColorStop(0, `rgba(${rgb},0)`); g.addColorStop(0.72, `rgba(${rgb},${shine * 0.75})`); g.addColorStop(0.9, `rgba(${rgb},${shine})`); g.addColorStop(1, `rgba(${rgb},0)`); c.fillStyle = g; c.fillRect(x, y - h * tall, 4.6, h * (tall + 0.035));
    }
  });
  c.restore();
}

/** Flat clouds with soft tops. Close to a low sun they glow. */
function drawClouds(c, w, h, seed, l, sun, amount) {
  const next = random(seed + 21), body = mix(mix(l.sky[1], l.sky[3], 0.70), [1, 1, 1], 0.42 * (1 - l.night)), lit = mix(l.glow, [1, 1, 1], 0.34), scale = c.getTransform().a;
  c.save(); c.filter = `blur(${2.2 * scale}px)`;
  for (let i = 0; i < 6 * amount; i++) {
    const x = (i + next()) / (6 * amount) * w, y = h * (0.09 + 0.30 * next()), length = 120 + next() ** 1.5 * 420, tall = 9 + 24 * next(), a = (0.10 + 0.13 * next()) * (1 - 0.72 * l.night), tops = noise(seed * 7 + i);
    for (let k = 0; k < length / 5; k++) {
      const u = next() * 2 - 1, room = (1 - u * u) * tops(u * 3 + 9), px = x + u * length / 2, py = y - next() ** 1.4 * tall * 2.2 * room, r = 7 + 34 * next() * (0.35 + room), color = mix(body, lit, Math.exp(-(((px - sun.x) / 430) ** 2)));
      c.save(); c.translate(px, py); c.scale(r * 1.9, r * 0.42); const g = c.createRadialGradient(0, 0, 0, 0, 0, 1); g.addColorStop(0, css(color, a)); g.addColorStop(0.55, css(color, a * 0.55)); g.addColorStop(1, css(color, 0)); c.fillStyle = g; c.fillRect(-1, -1, 2, 2); c.restore();
    }
  }
  c.restore();
}

function drawMist(c, w, h, r, l, seed) {
  const next = random(seed), thin = 1 - r.depth;
  for (let i = 0; i < 9; i++) {
    const x = next() * w, y = h * (r.base + 0.035 + 0.05 * next()), rx = 190 + 330 * next(), ry = 13 + 25 * next(), a = (0.10 + 0.20 * next()) * (0.35 + 0.65 * thin);
    c.save(); c.translate(x, y); c.scale(rx, ry); const g = c.createRadialGradient(0, 0, 0, 0, 0, 1); g.addColorStop(0, css(l.mist, a)); g.addColorStop(1, css(l.mist, 0)); c.fillStyle = g; c.fillRect(-1, -1, 2, 2); c.restore();
  }
}

/** A bank of fog that lies on the water and between the hills. */
function drawFog(c, w, h, base, l, seed, amount) {
  const next = random(seed), scale = c.getTransform().a, color = mix(l.mist, [1, 1, 1], 0.42 * (1 - l.night)); c.save(); c.filter = `blur(${9 * scale}px)`;
  for (let i = 0; i < 16; i++) { c.fillStyle = css(color, (0.16 + 0.26 * next()) * amount); c.beginPath(); c.ellipse(next() * w, h * (base + 0.05 * (next() - 0.5)), 130 + 330 * next(), 9 + 21 * next(), 0, 0, 7); c.fill(); }
  c.restore();
}

function plantTrees(c, points, w, h, size, seed, isClosest) {
  const next = random(seed), density = noise(seed + 3), step = isClosest ? 6 : size > 0.03 ? 4 : size > 0.01 ? 3 : 2;
  for (let i = 0; i < points.length; i += step) {
    const [x, y] = points[i]; if (density(x / w * 11) < (isClosest ? 0.30 : 0.24)) continue;
    // The closest trees frame the picture and leave the middle free.
    const frame = isClosest ? 0.16 + 0.98 * smooth(0.20, 0.50, Math.abs(x / w - 0.5)) : 1, tall = h * size * frame * (0.5 + 0.85 * next()), px = x + (next() - 0.5) * step * 2, foot = y + tall * 0.12;
    const wide = tall * (0.15 + 0.06 * next()), rows = isClosest ? 11 : size > 0.03 ? 7 : 4, right = [], left = [];
    for (let k = 1; k <= rows; k++) { const t = k / rows, at = foot - tall * (1 - t), out = wide * (t ** 0.85); right.push([px + out * (0.82 + 0.36 * next()), at + tall * 0.022], [px + out * 0.46, at - tall * 0.012]); left.push([px - out * (0.82 + 0.36 * next()), at + tall * 0.022], [px - out * 0.46, at - tall * 0.012]); }
    c.beginPath(); c.moveTo(px, foot - tall); right.forEach(q => c.lineTo(q[0], q[1])); [...left].reverse().forEach(q => c.lineTo(q[0], q[1])); c.closePath(); c.fill();
  }
}

/** A small cabin at the far shore. Somebody turns on the light when it gets dark. */
function drawCabin(c, w, h, l) {
  const x = w * 0.292, y = h * SHORE - 1, wall = mix(l.near, l.far, 0.20), roof = mix(l.near, [0, 0, 0], 0.25), on = l.hour > 12 ? smooth(18.2, 19.4, l.hour) : 1 - smooth(5.6, 6.8, l.hour);
  if (on > 0) { const g = c.createRadialGradient(x, y - 8, 0, x, y - 8, 66); g.addColorStop(0, `rgba(255,190,96,${0.55 * on})`); g.addColorStop(1, 'rgba(255,190,96,0)'); c.fillStyle = g; c.fillRect(x - 70, y - 78, 140, 140); }
  c.fillStyle = css(wall); c.fillRect(x - 15, y - 15, 30, 16); c.fillStyle = css(roof); c.beginPath(); c.moveTo(x - 20, y - 14); c.lineTo(x, y - 29); c.lineTo(x + 20, y - 14); c.closePath(); c.fill(); c.fillRect(x + 7, y - 31, 4.5, 10);
  c.fillStyle = css(on > 0 ? mix(wall, [1, 0.82, 0.45], on) : mix(wall, l.sky[3], 0.5)); c.fillRect(x - 9, y - 11, 6.5, 6.5); c.fillRect(x + 2.5, y - 11, 6.5, 6.5);
}
