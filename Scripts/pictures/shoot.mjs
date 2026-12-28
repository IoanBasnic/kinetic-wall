// Opens pages in a headless Chrome and photographs them. Needs nothing but Chrome and Node 22 or later.
import { spawn } from 'node:child_process';
import { mkdtemp, rm, writeFile, readFile } from 'node:fs/promises';
import { rmSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { extname, join, normalize } from 'node:path';

const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.webp': 'image/webp', '.jpg': 'image/jpeg' };

/** Serves folders on this Mac only: { '/': folder, '/pieces/': another folder }. */
export async function serve(folders) {
  const server = createServer(async (request, response) => {
    const path = decodeURIComponent(new URL(request.url, 'http://x').pathname), mount = Object.keys(folders).filter(m => path.startsWith(m)).sort((a, b) => b.length - a.length)[0];
    try {
      const file = normalize(join(folders[mount], path.slice(mount.length))); if (!file.startsWith(normalize(folders[mount]))) throw new Error();
      const bytes = await readFile(file);
      response.writeHead(200, { 'content-type': TYPES[extname(file)] ?? 'application/octet-stream' }).end(bytes);
    } catch { response.writeHead(404).end(); }
  });
  await new Promise(done => server.listen(0, '127.0.0.1', done));
  return { address: `http://127.0.0.1:${server.address().port}`, close: () => server.close() };
}

export async function chrome() {
  const profile = await mkdtemp(join(tmpdir(), 'pictures-'));
  const process_ = spawn(CHROME, ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--no-first-run', '--no-default-browser-check', '--hide-scrollbars', '--force-color-profile=srgb', '--disable-extensions', '--disable-background-networking', '--disable-sync', '--mute-audio', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] });
  // Also when something goes wrong, so that nothing stays behind.
  process.on('exit', () => { process_.kill(); rmSync(profile, { recursive: true, force: true, maxRetries: 3 }); });
  const address = await new Promise((done, fail) => { let text = ''; process_.stderr.on('data', d => { text += d; const m = text.match(/DevTools listening on (ws:\S+)/); if (m) done(m[1]); }); process_.on('exit', () => fail(new Error('Chrome has ended: ' + text.slice(-400)))); });
  const socket = new WebSocket(address); await new Promise((done, fail) => { socket.onopen = done; socket.onerror = fail; });
  let last = 0; const waiting = new Map(), listeners = [];
  socket.onmessage = event => { const m = JSON.parse(event.data); if (m.id) { const w = waiting.get(m.id); waiting.delete(m.id); m.error ? w.fail(new Error(m.error.message)) : w.done(m.result); } else listeners.forEach(l => l(m)); };
  const send = (method, params = {}, sessionId) => new Promise((done, fail) => { const id = ++last; waiting.set(id, { done, fail }); socket.send(JSON.stringify({ id, method, params, sessionId })); });

  /** Opens an address in a page of its own. The page says that it is ready with `window.ready = true`. */
  async function open(url, { width, height, scale = 1, dark = false }) {
    const { targetId } = await send('Target.createTarget', { url: 'about:blank' }), { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true }), on = (m, p) => send(m, p, sessionId), problems = [];
    listeners.push(m => { if (m.sessionId !== sessionId) return; if (m.method === 'Runtime.exceptionThrown') problems.push(m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text); if (m.method === 'Network.responseReceived' && m.params.response.status >= 400 && !m.params.response.url.endsWith('/favicon.ico')) problems.push(`${m.params.response.status} ${m.params.response.url}`); });
    await on('Runtime.enable'); await on('Page.enable'); await on('Network.enable');
    await on('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: scale, mobile: false });
    await on('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: dark ? 'dark' : 'light' }] });
    await on('Emulation.setDefaultBackgroundColorOverride', { color: { r: 0, g: 0, b: 0, a: 0 } });
    await on('Page.navigate', { url });
    const run = async expression => { const r = await on('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }); if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text); return r.result.value; };
    for (let i = 0; !(await run('window.ready === true').catch(() => false)); i++) { if (problems.length) throw new Error(`${url}: ${problems.join('\n')}`); if (i > 600) throw new Error(`${url} was not ready after 30 seconds`); await new Promise(d => setTimeout(d, 50)); }
    if (problems.length) throw new Error(`${url}: ${problems.join('\n')}`);
    return {
      run,
      /** Saves a picture. Its format follows from the name. */
      async save(file, { quality = 87, clip } = {}) {
        const format = { '.webp': 'webp', '.png': 'png', '.jpg': 'jpeg' }[extname(file)];
        const { data } = await on('Page.captureScreenshot', { format, ...(format === 'png' ? {} : { quality }), captureBeyondViewport: true, ...(clip ? { clip: { scale: 1, ...clip } } : {}) });
        const bytes = Buffer.from(data, 'base64'); await writeFile(file, bytes); return bytes.length;
      },
      close: () => send('Target.closeTarget', { targetId }),
    };
  }
  return { open, async close() { await send('Browser.close').catch(() => {}); await new Promise(d => { if (process_.exitCode !== null) d(); else process_.on('exit', d); }); await rm(profile, { recursive: true, force: true, maxRetries: 5 }); } };
}
