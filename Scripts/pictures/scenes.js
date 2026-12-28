// The scenes of the README. Each one has its own time of the day, so that the page runs from morning to night.
import { landscape, light } from './landscape.js';

const LARGE = { width: 2000, height: 1125, round: 48 }, CARD = { width: 1200, height: 720, round: 44 };

/** Loads a photograph of the interface. `density` says how many of its pixels are one point on the screen. */
async function photo(name, density) {
  const image = new Image(); image.src = `/pieces/${name}.png`; await image.decode();
  return { image, width: image.naturalWidth / density, height: image.naturalHeight / density };
}

/** Cuts a part out of a photograph. Everything is in points of the interface, except for the final `width` in pixels. */
async function cut(kind, name, { x = 0, y = 0, w, h, width, left, top, dark = false, inset = 0, density = 4 }) {
  const { image, width: whole, height } = await photo(name, density), k = (width - 2 * inset) / (w ?? whole), box = document.createElement('div');
  box.className = `${kind}${dark ? ' dark' : ''}`;
  Object.assign(box.style, { left: `${left}px`, top: `${top}px`, width: `${width}px`, height: `${Math.round((h ?? height) * k + 2 * inset)}px` });
  const clip = document.createElement('div'); Object.assign(clip.style, { position: 'absolute', inset: `${inset}px`, overflow: 'hidden' });
  Object.assign(image.style, { width: `${whole * k}px`, left: `${-x * k}px`, top: `${-y * k}px` });
  clip.append(image); box.append(clip); return box;
}

const panel = (name, options) => cut('panel', name, options), windowOf = (name, options) => cut('window', name, { density: 2, ...options });

/** The landscape behind everything. `soft` blurs it a little, so that the interface in front of it stands out. */
async function place({ width, height }, options, soft = 0) {
  const canvas = await landscape(width, height, { seed: 7, ...options });
  if (soft) { const copy = document.createElement('canvas'), c = copy.getContext('2d'); copy.width = width; copy.height = height; c.filter = `blur(${soft}px)`; const m = soft * 3; c.drawImage(canvas, -m, -m, width + 2 * m, height + 2 * m); return copy; }
  return canvas;
}

/** The sky from the morning at the top to the night at the bottom. */
function wholeDay({ width, height }) {
  const canvas = document.createElement('canvas'), c = canvas.getContext('2d'), g = c.createLinearGradient(0, 0, 0, height), css = v => `rgb(${v.map(n => Math.round(n * 255)).join(',')})`; canvas.width = width; canvas.height = height;
  for (let i = 0; i <= 16; i++) { const sky = light(7 + 15 * i / 16).sky; g.addColorStop(i / 16, css(sky[1].map((v, k) => (v + sky[2][k]) / 2))); }
  c.fillStyle = g; c.fillRect(0, 0, width, height); return canvas;
}

/** All pages of the app, the bright ones first. */
async function wall() {
  const rows = [
    ['playlist-day', 'screens-day', 'library-day', 'storage-day', 'connectors-day'],
    ['library-day', 'connectors-day', 'details-day', 'screens-day', 'discover-day'],
    ['creator-day', 'discover-day', 'playlist-day', 'storage-day', 'library-day'],
    ['discover-night', 'library-night', 'tour-night', 'creator-night', 'playlists-night'],
    ['playlists-night', 'screens-night', 'details-night', 'favorites-night', 'library-night'],
  ], box = document.createElement('div'); box.className = 'wall';
  for (const [index, row] of rows.entries()) for (const page of row) box.append(await windowOf(`window-${page}`, { h: 700, width: 860, left: 0, top: 0, dark: index > 2 }));
  return box;
}

function drawing(markup, style) { const box = document.createElement('div'); box.className = 'step'; box.style.cssText = style; box.innerHTML = markup; return box; }

const SCENES = {
  hero: { size: LARGE, parts: async size => [
    await place(size, { hour: 6.6, flip: true }),
    await windowOf('window-library-day', { width: 1290, left: 72, top: 128 }),
  ] },
  'two-screens': { size: CARD, parts: async size => [
    await place(size, { hour: 8, view: { x: 0.62, y: 0.9, zoom: 1.15 } }, 3),
    await panel('screens', { x: 8, y: 8, w: 444, h: 254, width: 1088, left: 56, top: 49 }),
  ] },
  sources: { size: CARD, parts: async size => [
    await place(size, { hour: 10.2, view: { x: 0.45, y: 0.95, zoom: 1.2 } }, 3),
    await panel('connectors', { x: 6, y: 33, w: 458, h: 293, width: 988, left: 106, top: 44 }),
  ] },
  'time-of-day': { size: CARD, parts: async size => [
    await place(size, { hour: 12.6, view: { x: 0.62, y: 0.95, zoom: 1.2 } }, 3),
    await panel('times', { x: 4, y: 157, w: 462, h: 294, width: 996, left: 102, top: 43 }),
  ] },
  mood: { size: CARD, parts: async size => [
    await place(size, { hour: 15.4, view: { x: 0.4, y: 0.95, zoom: 1.2 } }, 3),
    await panel('mood', { x: 0, y: 0, w: 650, h: 340, width: 1560, left: 64, top: 64, inset: 16 }),
  ] },
  guide: { size: CARD, parts: async size => [
    await place(size, { hour: 17.4, view: { x: 0.62, y: 0.5, zoom: 1.2 } }, 3),
    await panel('guide', { x: 0, y: 0, w: 380, h: 246, width: 920, left: 140, top: 62 }),
  ] },
  battery: { size: CARD, dark: true, parts: async size => [
    await place(size, { hour: 19.3, view: { x: 0.40, y: 0.62, zoom: 1.35 } }),
    await panel('settings', { x: 8, y: 98, w: 444, h: 110, width: 1088, left: 56, top: 72, dark: true }),
  ] },
  creator: { size: { width: 2000, height: 1160, round: 48 }, dark: true, parts: async size => [
    await place(size, { hour: 20.4, view: { x: 0.5, y: 0.5, zoom: 1 } }),
    await panel('creator', { width: 1660, left: 170, top: 77, dark: true }),
  ] },
  scenes: { size: { width: 2000, height: 1060, round: 48 }, dark: true, parts: async size => [
    await place(size, { hour: 22.4, view: { x: 0.5, y: 0.53, zoom: 1 } }),
    await panel('scenes', { x: 0, y: 0, w: 1010, h: 380, width: 1800, left: 100, top: 168, dark: true, inset: 24 }),
  ] },
  everything: { size: { width: 2000, height: 950, round: 48 }, parts: async size => [wholeDay(size), await wall()] },
  install: { size: { width: 2000, height: 820, round: 48 }, parts: async size => [
    await place(size, { hour: 5.5, view: { x: 0.42, y: 0.52, zoom: 1.1 } }),
    drawing('<img src="/docs/icon.png" width="250"><p>KineticWall</p>', 'left:120px;top:236px;width:250px'),
    drawing('<svg width="240" height="120" viewBox="0 0 240 120" fill="none" stroke="#fff" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 76C62 30 142 26 206 62" stroke-dasharray="2 23"/><path d="M180 28l34 38-49 13"/></svg>', 'left:408px;top:276px;width:240px'),
    drawing('<svg width="250" height="250" viewBox="0 0 250 250"><defs><linearGradient id="a" x2="0" y2="1"><stop stop-color="#b9cdf4"/><stop offset="1" stop-color="#7d95dd"/></linearGradient><linearGradient id="b" x2="0" y2="1"><stop stop-color="#93aaea"/><stop offset="1" stop-color="#6b80cc"/></linearGradient></defs><path d="M24 62q0-20 20-20h48q9 0 15 7l13 15h86q20 0 20 20v100q0 20-20 20H44q-20 0-20-20z" fill="url(#b)"/><path d="M24 96q0-16 16-16h170q16 0 16 16v88q0 20-20 20H44q-20 0-20-20z" fill="url(#a)"/></svg><p>Applications</p>', 'left:676px;top:236px;width:250px'),
    await panel('welcome', { x: 0, y: 12, w: 480, h: 476, width: 716, left: 1150, top: 55 }),
  ] },
  download: { size: { width: 640, height: 144, round: 40 }, parts: async size => {
    const box = document.createElement('div'); box.className = 'download';
    box.innerHTML = '<svg width="46" height="46" viewBox="0 0 46 46" fill="none" stroke="#fff" stroke-width="5.5" stroke-linecap="round" stroke-linejoin="round"><path d="M23 5v24M12 20l11 11 11-11M6 40h34"/></svg><span>Download for Mac</span>'; return [box];
  } },
};

const name = new URLSearchParams(location.search).get('name'), scene = SCENES[name], root = document.createElement('div');
window.size = scene.size;
root.className = `scene${scene.dark ? ' dark' : ''}`; root.style.cssText = `--width:${scene.size.width}px;--height:${scene.size.height}px;--round:${scene.size.round}px`;
root.append(...(await scene.parts(scene.size)).filter(Boolean)); document.querySelector('main').append(root);
await Promise.all([...document.images].map(i => i.decode())); await document.fonts.ready;
await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)));
window.ready = true;
