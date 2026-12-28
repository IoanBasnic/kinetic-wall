// Draws the sample wallpapers, and an evening that passes in a few seconds: landscapes.mjs WORK [TITLE ...]
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chrome, serve } from './shoot.mjs';

const here = dirname(fileURLToPath(import.meta.url)), [, , work, ...wanted] = process.argv, folder = join(work, 'landscapes'), frames = 48;
const wallpapers = JSON.parse(await readFile(join(here, 'wallpapers.json'), 'utf8')).filter(w => !wanted.length || wanted.includes(w.title));
await mkdir(join(folder, 'evening'), { recursive: true });
const jobs = wallpapers.map(options => ({ options, width: 3840, height: 2160, file: join(folder, `${options.title.replaceAll(' ', '_')}.jpg`) }));
if (!wanted.length || wanted.includes('evening')) {
  for (let i = 0; i < frames; i++) jobs.push({ options: { seed: 7, hour: 16.6 + 5.4 * i / (frames - 1) }, width: 1920, height: 1080, file: join(folder, 'evening', `${String(i).padStart(3, '0')}.jpg`) });
}
const server = await serve({ '/': here }), browser = await chrome();
await Promise.all(Array.from({ length: 3 }, async () => {
  const page = await browser.open(`${server.address}/landscape.html`, { width: 400, height: 300 });
  for (let job; (job = jobs.shift());) await writeFile(job.file, Buffer.from(await page.run(`picture(${JSON.stringify(job)})`), 'base64'));
}));
await browser.close(); server.close();
