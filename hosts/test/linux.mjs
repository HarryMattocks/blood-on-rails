// Usage: node linux.mjs APP SHOTS_DIR. APP is hosts/fixture built with hosts/linux/build.sh.
// Runs the app on GTK's broadway server and sends real mouse and key input through headless
// Chromium, so no window opens on the desktop. Needs gtk4-broadwayd, Chromium and a C compiler.
import { execFileSync, spawn } from 'node:child_process';
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { checker, launch, serve, sleep } from './browser.mjs';

const [app, shots] = process.argv.slice(2);
mkdirSync(shots, { recursive: true });
const { check, end } = checker();
const guard = setTimeout(() => { console.log('FAIL took over 60 s'); stop(); process.exit(1); }, 60000);
const work = mkdtempSync(join(tmpdir(), 'bor-linux-'));
const children = [];
const stop = () => { children.forEach((child) => child.kill()); rmSync(work, { recursive: true, force: true }); };

const probe = join(work, 'probe.so');
const flags = execFileSync('pkg-config', ['--cflags', '--libs', 'gtk4'], { encoding: 'utf8' }).trim().split(/\s+/);
execFileSync('cc', ['-shared', '-fPIC', '-o', probe, join(dirname(fileURLToPath(import.meta.url)), 'probe.c'), ...flags]);

// A stand-in browser that records the address `open` hands it.
for (const folder of ['config', 'data/applications', 'state', 'cache']) mkdirSync(join(work, folder), { recursive: true });
writeFileSync(join(work, 'opener'), `#!/bin/sh\nprintf %s "$1" > '${work}/opened'\n`);
chmodSync(join(work, 'opener'), 0o755);
writeFileSync(join(work, 'data/applications/opener.desktop'), `[Desktop Entry]\nType=Application\nName=Opener\nExec=${work}/opener %u\nMimeType=x-scheme-handler/https;\n`);
writeFileSync(join(work, 'config/mimeapps.list'), '[Default Applications]\nx-scheme-handler/https=opener.desktop\n');

const display = `:${50 + (process.pid % 900)}`;
const port = 9000 + (process.pid % 900);
const env = {
  ...process.env, GDK_BACKEND: 'broadway', BROADWAY_DISPLAY: display, GTK_A11Y: 'test', DBUS_SESSION_BUS_ADDRESS: 'disabled:',
  XDG_STATE_HOME: join(work, 'state'), XDG_CONFIG_HOME: join(work, 'config'), XDG_DATA_HOME: join(work, 'data'), XDG_CACHE_HOME: join(work, 'cache'),
  DISPLAY: '', WAYLAND_DISPLAY: '', GTK_THEME: '',
};
delete env.GTK_THEME;
children.push(spawn('gtk4-broadwayd', ['--address', '127.0.0.1', '--port', String(port), display], { env, stdio: 'ignore' }));
await sleep(300);
const browser = await launch();
const page = await browser.open(`http://127.0.0.1:${port}/`, { width: 520, height: 780 });

async function run(extra = {}) {
  const file = join(work, `probe-${Math.random()}`);
  const child = spawn(app, { env: { ...env, LD_PRELOAD: probe, BOR_PROBE: file, ...extra }, stdio: ['ignore', 'ignore', 'pipe'] });
  children.push(child);
  const self = {
    log: '',
    async see() {
      if (child.exitCode !== null || child.signalCode) throw new Error(`the app ended: ${self.log}`);
      child.kill('SIGUSR1');
      for (let i = 0; i < 100 && !existsSync(file); i++) await sleep(10);
      renameSync(file, `${file}-read`);
      return readFileSync(`${file}-read`, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
    },
    // Waits for `test` on the widget list and returns its value.
    async until(what, test) {
      let value;
      for (let i = 0; i < 60; i++) {
        value = test(await self.see());
        if (value) break;
        await sleep(50);
      }
      check(what, Boolean(value), value ? undefined : (await self.see()).filter((w) => w.text || w.value).map((w) => `${w.type} ${w.text} ${w.value}`));
      return value;
    },
    async find(type, text) {
      const found = (await self.see()).find((w) => w.type === type && (text === undefined || w.text === text));
      if (!found) throw new Error(`no ${type} ${text ?? ''}`);
      return found;
    },
    async click(widget) { await page.click(widget.x + widget.w / 2, widget.y + widget.h / 2); },
    async press(text) { await self.click(await self.find('GtkButton', text)); },
    async tab(text) {
      const find = async () => (await self.see()).find((w) => w.type === 'GtkLabel' && w.text === text);
      let label = await find();
      // A narrow tab bar hides some tabs; the focused one moves with the arrow keys.
      for (let i = 0; i < 3 && !label; i++) {
        await page.key(text === 'Controls' ? 'ArrowLeft' : 'ArrowRight', text === 'Controls' ? 37 : 39);
        await sleep(100);
        label = await find();
      }
      await self.click(label);
      await sleep(100);
    },
    async quit() {
      const ended = new Promise((done) => child.on('exit', done));
      child.kill();
      await ended;
    },
  };
  child.stderr.on('data', (data) => { self.log += data; });
  child.on('exit', () => {});
  await sleep(500);
  return self;
}
const label = (text) => (all) => all.some((w) => w.type === 'GtkLabel' && w.text === text);
const nth = (all, type, n) => all.filter((w) => w.type === type)[n];
const byId = (all, id) => all.find((w) => w.id === id);
const EDIT = { ctrl: { modifiers: 2 } };

async function events() {
  const ui = await run();
  await ui.press('Add');
  await ui.press('Add');
  await ui.press('Subtract');
  await ui.until('buttons send events', label('Count 1'));
  await ui.until('the title follows the frame', (all) => all[0].text === 'Fixture 1');
  await ui.until('disabled follows the frame', (all) => all.some((w) => w.text === 'Reset' && w.on));

  const name = nth(await ui.see(), 'GtkEntry', 0);
  await ui.click(name);
  await page.type('Ada');
  await ui.until('typing keeps the widget and focus while a node appears above', (all) => label('Hello, Ada')(all) && byId(all, name.id)?.text === 'Ada' && byId(all, name.id).focus);
  await page.key('Home', 36);
  await page.key('ArrowRight', 39);
  await page.type('XY');
  await ui.until('typing in the middle keeps the cursor', (all) => byId(all, name.id)?.text === 'AXYda' && byId(all, name.id).cursor === 3);

  const code = nth(await ui.see(), 'GtkEntry', 1);
  await ui.click(code);
  await page.type('abc');
  await page.key('Home', 36);
  await page.key('ArrowRight', 39);
  await page.type('zz');
  await ui.until('the cursor stays when the core rewrites the text', (all) => byId(all, code.id)?.text === 'AZZBC' && byId(all, code.id).cursor === 3);

  await ui.click(await ui.find('GtkPasswordEntry'));
  await page.type('pw');
  await ui.until('a password entry takes text', (all) => nth(all, 'GtkPasswordEntry', 0).text === 'pw');
  await page.key('Tab', 9);
  await page.key(' ', 32, { text: ' ' });
  await ui.until('Tab and Space flip a switch', (all) => nth(all, 'GtkSwitch', 0).value === 1);
  await ui.click(await ui.find('GtkLabel', 'Notify me'));
  await ui.until('its label flips it too', (all) => nth(all, 'GtkSwitch', 0).value === 0);
  await page.key('Tab', 9);
  await page.key('ArrowRight', 39);
  await ui.until('an arrow key moves a slider one step', label('Volume 35'));
  await page.key('Tab', 9);
  await page.key(' ', 32, { text: ' ' });
  await sleep(300);
  await page.shot(join(shots, 'linux-picker.png'));
  // On broadway even a bare GtkDropDown ignores arrow keys in its popup, so this picks by mouse.
  await ui.click(await ui.find('GtkLabel', 'Large'));
  await ui.until('a picker opens with Space and takes a click', (all) => nth(all, 'GtkDropDown', 0).value === 2);

  await ui.quit();
  const again = await run();
  await again.until('state survives a restart', (all) => label('Count 1')(all) && nth(all, 'GtkEntry', 0).text === 'AXYda' && nth(all, 'GtkDropDown', 0).value === 2);
  const file = join(work, 'state', basename(app), 'state');
  check('the state file is private', (statSync(file).mode & 0o777) === 0o600);

  await again.tab('List');
  const draft = await again.find('GtkEntry');
  await again.click(draft);
  await page.type('Coal');
  await page.key('Enter', 13, { text: '\r' });
  await again.until('Enter submits, clears and keeps focus', (all) => label('Coal')(all) && byId(all, draft.id).text === '' && byId(all, draft.id).focus);
  const coal = await again.find('GtkLabel', 'Coal');
  await again.press('Remove');
  await again.until('removing the first row keeps the last row widget', (all) => !label('Oil the rails')(all) && byId(all, coal.id)?.text === 'Coal');
  for (let i = 0; i < 24; i++) {
    await again.click(draft);
    await page.type(`i${i}`);
    await page.key('Enter', 13, { text: '\r' });
  }
  const last = await again.until('many items are added', (all) => all.find((w) => w.text === 'i23'));
  const inner = (all) => nth(all, 'GtkScrolledWindow', 1);
  const area = inner(await again.see());
  await page.call('Input.dispatchMouseEvent', { type: 'mouseMoved', x: area.x + 40, y: area.y + 60 });
  await page.call('Input.dispatchMouseEvent', { type: 'mouseWheel', x: area.x + 40, y: area.y + 60, deltaX: 0, deltaY: 300 });
  const top = await again.until('a list scrolls inside the window', (all) => inner(all).value > 0 && nth(all, 'GtkScrolledWindow', 0).value === 0 && inner(all).value);
  await sleep(1000); // The scroll slows down.
  const settled = inner(await again.see()).value;
  const done = (await again.see()).find((w) => w.text === 'Done' && w.y > area.y + 10);
  await again.click(done);
  await sleep(150);
  const now = inner(await again.see()).value;
  check('an event keeps the scroll position', top > 0 && Math.abs(now - settled) < 2, { top, settled, now, done });
  check('list items stay the same widgets', Boolean(byId(await again.see(), last.id)));
  await page.shot(join(shots, 'linux-list.png'));
  check('no warnings', !/WARNING|CRITICAL/.test(clean(again.log + ui.log)), clean(again.log + ui.log));
  await again.quit();
}

// Messages from GTK about the test display itself.
const clean = (log) => log.split('\n').filter((line) => line.trim() && !/gdk_frame_timings|Vulkan|dconf|session bus|a11y|accessibility bus|settings portal|portal/i.test(line)).join('\n');

async function effects() {
  const server = await serve(dirname(app));
  const ui = await run();
  await ui.tab('Effects');
  const address = await ui.find('GtkEntry');
  const fill = async (url) => {
    await ui.click(address);
    await page.key('a', 65, EDIT.ctrl);
    await page.type(url);
  };
  const load = async (url, want) => {
    await fill(url);
    await page.key('Enter', 13, { text: '\r' });
    await ui.until(`fetch: ${want}`, (all) => all.some((w) => w.type === 'GtkLabel' && w.text.startsWith(want)));
  };
  await load(`${server.url}ok`, 'Loaded: all aboard');
  await load(`${server.url}missing`, 'Failed: HTTP 404');
  await load('http://127.0.0.1:9/', 'Failed: Could not connect');
  await load('file:///etc/hostname', 'Failed: Not an http');
  await fill(`${server.url}echo`);
  await ui.press('Send');
  await ui.until('fetch sends a method and body', label('Loaded: POST AXYda'));
  await fill(`${server.url}${basename(app)}.png`);
  await ui.until('a remote image loads', (all) => nth(all, 'GtkPicture', 0)?.value === 1);
  server.close();
  await ui.press('Wait');
  check('after waits', label('Ticks 0')(await ui.see()));
  await ui.until('after replies', label('Ticks 1'));
  await ui.press('Copy Name');
  await ui.click(address);
  await page.key('a', 65, EDIT.ctrl);
  await page.key('v', 86, EDIT.ctrl);
  await ui.until('copy, then paste', (all) => byId(all, address.id).text === 'AXYda');
  await ui.press('Open Site');
  for (let i = 0; i < 40 && !existsSync(join(work, 'opened')); i++) await sleep(50);
  check('open', existsSync(join(work, 'opened')) && readFileSync(join(work, 'opened'), 'utf8') === 'https://example.com/', ui.log);
  await ui.press('Trap');
  await sleep(200);
  check('a trap keeps the frame and is logged', label('Ticks 1')(await ui.see()) && ui.log.includes('core trapped'), ui.log);
  await ui.press('Wait');
  await ui.until('the app works after a trap', label('Ticks 2'));
  await ui.quit();
  return ui.log;
}

async function look() {
  for (const [name, width, dark] of [['light', 480, false], ['dark', 480, true], ['narrow', 320, false]]) {
    const ui = await run({ BOR_PROBE_WIDTH: String(width), ...(dark && { BOR_PROBE_DARK: '1' }) });
    for (const tab of ['List', 'Controls', 'Effects', 'Look']) {
      await ui.tab(tab);
      await sleep(300);
      const all = await ui.see();
      const window = all[1];
      const controls = all.filter((w) => ['GtkButton', 'GtkEntry', 'GtkPasswordEntry', 'GtkSwitch', 'GtkScale', 'GtkDropDown', 'GtkProgressBar', 'GtkPicture'].includes(w.type));
      const wide = controls.filter((w) => w.x + w.w > window.w + 40);
      check(`${name} ${tab}: ${window.w} px wide, controls fit and have names`, controls.every((w) => w.named) && !wide.length, controls.filter((w) => !w.named).concat(wide));
      if (tab === 'Look') check(`${name}: heading roles and the asset image`, all.filter((w) => w.heading).length === 2 && nth(all, 'GtkPicture', 0).value === 1);
      await page.shot(join(shots, `linux-${name}-${tab.toLowerCase()}.png`));
    }
    await ui.quit();
  }
}

try {
  await events();
  await effects();
  await look();
} catch (error) {
  await page.shot(join(shots, 'linux-failure.png'));
  check(error.stack, false);
}
clearTimeout(guard);
await browser.close();
stop();
end();
