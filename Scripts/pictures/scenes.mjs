// Photographs the scenes: scenes.mjs WORK OUTPUT [NAME ...]
import { mkdir, readFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chrome, serve } from './shoot.mjs';

const here = dirname(fileURLToPath(import.meta.url)), [, , work, output, ...wanted] = process.argv, limit = 200_000;
const all = [...(await readFile(join(here, 'scenes.js'), 'utf8')).matchAll(/^ {2}'?([a-z-]+)'?: \{ size:/gm)].map(m => m[1]), names = wanted.length ? wanted : all;
await mkdir(output, { recursive: true });
const server = await serve({ '/': here, '/pieces/': join(work, 'pieces'), '/docs/': join(here, '../../docs') }), browser = await chrome();
// One after the other: a headless Chrome only paints the page in front.
for (const name of names) {
  const page = await browser.open(`${server.address}/scenes.html?name=${name}`, { width: 2000, height: 1300 }), { width, height } = await page.run('window.size');
  // As good as possible, and small enough for a slow connection.
  let bytes; for (const quality of [88, 87, 86, 84, 82, 80, 77, 74]) { bytes = await page.save(join(output, `${name}.webp`), { quality, clip: { x: 0, y: 0, width, height } }); if (bytes < limit) { console.log(`${name}: ${width} × ${height}, ${Math.round(bytes / 1000)} KB, quality ${quality}`); break; } }
  if (bytes >= limit) console.log(`${name} is too large: ${Math.round(bytes / 1000)} KB`);
  await page.close();
}
await browser.close(); server.close();
