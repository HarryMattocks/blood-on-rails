// A small Chrome DevTools driver for the host tests. Needs Node 22+ and Chromium.
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { extname, join, normalize } from 'node:path';

export const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

export async function launch() {
  const profile = mkdtempSync(join(tmpdir(), 'bor-chrome-'));
  const child = spawn(process.env.CHROMIUM ?? 'chromium', [
    '--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--no-first-run',
    '--disable-gpu', '--disable-extensions', '--disable-background-timer-throttling', '--disable-renderer-backgrounding', 'about:blank',
  ], { stdio: ['ignore', 'ignore', 'pipe'] });
  const address = await new Promise((done, fail) => {
    let text = '';
    child.stderr.on('data', (data) => {
      text += data;
      const found = /listening on (ws:\S+)/.exec(text);
      if (found) done(found[1]);
    });
    child.on('exit', () => fail(new Error(`Chromium ended: ${text}`)));
  });
  const socket = new WebSocket(address);
  await new Promise((done) => socket.addEventListener('open', done));
  const waiting = new Map();
  const listeners = new Set();
  let id = 0;
  socket.addEventListener('message', ({ data }) => {
    const message = JSON.parse(data);
    if (!message.id) return listeners.forEach((listen) => listen(message));
    const { done, fail, method } = waiting.get(message.id);
    waiting.delete(message.id);
    if (message.error) fail(new Error(`${method}: ${message.error.message}`));
    else done(message.result);
  });
  const send = (method, params = {}, sessionId) => new Promise((done, fail) => {
    waiting.set(++id, { done, fail, method });
    socket.send(JSON.stringify({ id, method, params, sessionId }));
  });

  async function open(url, { width = 1024, height = 800, dark = false, touch = false } = {}) {
    const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
    const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
    const call = (method, params) => send(method, params, sessionId);
    const log = [];
    listeners.add((message) => {
      if (message.sessionId !== sessionId) return;
      if (message.method === 'Runtime.consoleAPICalled') log.push(message.params.args.map((a) => a.value ?? a.description).join(' '));
      if (message.method === 'Runtime.exceptionThrown') log.push(`exception ${message.params.exceptionDetails.exception?.description}`);
      if (message.method === 'Log.entryAdded' && message.params.entry.source !== 'recommendation') log.push(`${message.params.entry.source} ${message.params.entry.text}`);
    });
    await Promise.all(['Page.enable', 'Runtime.enable', 'Log.enable', 'Network.enable'].map((m) => call(m)));
    await call('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: touch });
    // Every page acts as the front one, so tests can share a browser.
    await call('Emulation.setFocusEmulationEnabled', { enabled: true });
    if (touch) await call('Emulation.setTouchEmulationEnabled', { enabled: true });
    await call('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: dark ? 'dark' : 'light' }] });
    const page = {
      call, log,
      close: () => send('Target.closeTarget', { targetId }),
      async goto(to) {
        const loaded = new Promise((done) => {
          const listen = (m) => {
            if (m.sessionId === sessionId && m.method === 'Page.loadEventFired') { listeners.delete(listen); done(); }
          };
          listeners.add(listen);
        });
        await call('Page.navigate', { url: to });
        await loaded;
      },
      async eval(expression) {
        const { result, exceptionDetails } = await call('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true, userGesture: true });
        if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
        return result.value;
      },
      async until(expression, what = expression) {
        for (let i = 0; i < 100; i++) {
          if (await page.eval(expression).catch(() => false)) return;
          await sleep(50);
        }
        throw new Error(`timed out: ${what}`);
      },
      async click(x, y) {
        for (const type of ['mousePressed', 'mouseReleased']) await call('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 });
      },
      async type(text) {
        for (const char of text) {
          const params = { key: char, windowsVirtualKeyCode: /[a-z0-9]/i.test(char) ? char.toUpperCase().charCodeAt(0) : 0 };
          await call('Input.dispatchKeyEvent', { type: 'keyDown', text: char, unmodifiedText: char, ...params });
          await call('Input.dispatchKeyEvent', { type: 'keyUp', ...params });
        }
      },
      async key(key, code, extra = {}) {
        const params = { key, code: key, windowsVirtualKeyCode: code, ...extra };
        await call('Input.dispatchKeyEvent', { type: 'keyDown', ...params });
        await call('Input.dispatchKeyEvent', { type: 'keyUp', ...params });
      },
      async shot(file) {
        const { data } = await call('Page.captureScreenshot', { format: 'png' });
        writeFileSync(file, Buffer.from(data, 'base64'));
      },
    };
    await page.goto(url);
    return page;
  }

  return {
    open, send,
    async close() {
      const ended = new Promise((done) => child.on('exit', done));
      child.kill();
      await ended;
      rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
    },
  };
}

const TYPES = {
  '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png',
  '.wasm': 'application/wasm', '.webmanifest': 'application/manifest+json',
};

// Serves `dir`, plus /ok, /echo and /missing for the fetch tests.
export async function serve(dir) {
  const server = createServer(async (request, response) => {
    const path = decodeURIComponent(new URL(request.url, 'http://x').pathname);
    if (path === '/ok') return response.writeHead(200, { 'content-type': 'text/plain', 'access-control-allow-origin': '*' }).end('all aboard');
    if (path === '/echo') {
      let body = '';
      for await (const part of request) body += part;
      return response.end(`${request.method} ${body}`);
    }
    try {
      const file = join(dir, normalize(path.endsWith('/') ? `${path}index.html` : path));
      const body = await readFile(file);
      response.writeHead(200, { 'content-type': TYPES[extname(file)] ?? 'application/octet-stream' }).end(body);
    } catch {
      response.writeHead(404).end('no such file');
    }
  });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  return { url: `http://127.0.0.1:${server.address().port}/`, close: () => { server.closeAllConnections(); server.close(); } };
}

export function checker() {
  let failed = 0;
  return {
    check(name, pass, seen) {
      if (!pass) failed += 1;
      console.log(`${pass ? 'ok  ' : 'FAIL'} ${name}${pass || seen === undefined ? '' : `: ${JSON.stringify(seen)}`}`);
    },
    end() {
      console.log(failed ? `${failed} failed` : 'all passed');
      process.exit(failed ? 1 : 0); // Also ends a server that a failed test left open.
    },
  };
}
