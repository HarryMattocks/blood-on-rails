// Usage: node web.mjs SITE_DIR SHOTS_DIR. SITE_DIR is hosts/fixture built with hosts/web/build.sh.
import { cpSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { checker, launch, serve, sleep } from './browser.mjs';

const [site, shots] = process.argv.slice(2);
mkdirSync(shots, { recursive: true });
const { check, end } = checker();
const browser = await launch();

const helpers = `
  window.button = (label) => [...document.querySelectorAll('button')].find((b) => b.textContent === label && !b.closest('[hidden]'));
  window.control = (label) => [...document.querySelectorAll('label')].find((l) => l.textContent === label)?.control;
  window.field = (name) => control(name) ?? document.querySelector('[aria-label="' + name + '"]');
  window.body = () => document.querySelector('#app').innerText;
`;
async function open(url, options) {
  const page = await browser.open(url, options);
  await page.until("document.querySelector('h1')", 'first frame');
  await page.eval(helpers);
  return page;
}
const press = (page, label) => page.eval(`button(${JSON.stringify(label)}).click()`);
const state = (page) => page.eval('({ body: body(), title: document.title })');

// Each test has its own server, so storage and service workers do not mix.
async function events() {
  const server = await serve(site);
  const page = await open(server.url);
  await press(page, 'Add');
  await press(page, 'Add');
  await press(page, 'Subtract');
  const counted = await state(page);
  check('buttons send events', counted.body.includes('Count 1') && counted.title === 'Fixture 1', counted);
  check('disabled follows the frame', await page.eval("!button('Reset').disabled"));

  await page.eval("window.input = field('Name'); input.focus()");
  await page.type('Ada');
  const typed = await page.eval("({ value: input.value, same: input === field('Name'), focus: document.activeElement === input, body: body() })");
  check('typing keeps the element and focus while a node appears above', typed.value === 'Ada' && typed.same && typed.focus && typed.body.includes('Hello, Ada'), typed);
  await page.eval('input.setSelectionRange(1, 1)');
  await page.type('XY');
  const middle = await page.eval('({ value: input.value, at: input.selectionStart })');
  check('typing in the middle keeps the cursor', middle.value === 'AXYda' && middle.at === 3, middle);

  await page.eval("window.code = field('Code'); code.focus()");
  await page.type('abc');
  await page.eval('code.setSelectionRange(1, 1)');
  await page.type('zz');
  const code = await page.eval('({ value: code.value, at: code.selectionStart })');
  check('the cursor stays when the core rewrites the text', code.value === 'AZZBC' && code.at === 3, code);

  await page.eval('code.select()');
  await page.call('Input.imeSetComposition', { text: 'ni', selectionStart: 2, selectionEnd: 2 });
  const composing = await page.eval('code.value');
  await page.call('Input.insertText', { text: 'nihao' });
  const composed = await page.eval('code.value');
  check('IME composition is not disturbed', composing === 'ni' && composed === 'NIHAO', { composing, composed });

  await page.eval("field('Notify me').focus()");
  await page.key(' ', 32, { text: ' ' });
  check('Space flips a toggle', await page.eval("field('Notify me').checked && field('Notify me').role === 'switch'"));
  await page.eval("field('Volume').focus()");
  await page.key('ArrowRight', 39);
  check('an arrow key moves a slider one step', (await state(page)).body.includes('Volume 35'));
  await page.eval("field('Size').value = 'Large'; field('Size').dispatchEvent(new Event('change'))");
  check('a picker sends its option', await page.eval("JSON.parse(JSON.stringify(field('Size').value)) === 'Large'"));
  check('progress: one value, one indeterminate', await page.eval("[...document.querySelectorAll('progress')].map((p) => p.position).join() === '0.4,-1'"));

  await page.goto(server.url);
  await page.until("document.querySelector('h1')");
  await page.eval(helpers);
  const restored = await page.eval("({ body: body(), name: field('Name').value, on: field('Notify me').checked, size: field('Size').value })");
  check('state survives a reload', restored.body.includes('Count 1') && restored.name === 'AXYda' && restored.on && restored.size === 'Large', restored);

  await page.eval("document.querySelector('[role=tab]').focus()");
  await page.key('ArrowRight', 39);
  const tabs = await page.eval("({ selected: document.querySelector('[aria-selected=true]').textContent, focus: document.activeElement.textContent, stops: document.querySelectorAll('[role=tab][tabindex=\"0\"]').length })");
  check('arrow keys move between tabs', tabs.selected === 'List' && tabs.focus === 'List' && tabs.stops === 1, tabs);
  await page.eval("window.draft = field('New item'); draft.focus()");
  await page.type('Coal');
  await page.key('Enter', 13, { text: '\r' });
  const added = await page.eval("({ body: body(), value: draft.value, focus: document.activeElement === draft })");
  check('Enter submits, clears and keeps focus', added.body.includes('Coal') && added.value === '' && added.focus, added);
  await page.eval("window.last = [...document.querySelectorAll('.bor-scroll > .bor-row')].at(-1); button('Remove').click()");
  check('removing the first row keeps the last row element', await page.eval("last.isConnected && last.innerText.includes('Coal') && !body().includes('Oil')"));
  for (let i = 0; i < 30; i++) await page.eval(`draft.value = 'Item ${i}'; draft.dispatchEvent(new Event('input')); button('Add').click()`);
  const scrolled = await page.eval(`(() => {
    const s = document.querySelector('.bor-scroll'); s.scrollTop = 300;
    [...s.querySelectorAll('button')].find((b) => b.textContent === 'Done').click();
    return { top: s.scrollTop, inner: s.scrollHeight > s.clientHeight, page: document.querySelector('#app').scrollHeight <= innerHeight };
  })()`);
  check('a list scrolls inside the window and keeps its place', scrolled.top === 300 && scrolled.inner && scrolled.page, scrolled);
  await page.shot(join(shots, 'web-list-desktop-light.png'));
  check('no errors or CSP reports', !page.log.length, page.log);
  await page.close();
  server.close();
}

async function effects() {
  const server = await serve(site);
  const page = await open(server.url);
  await browser.send('Browser.grantPermissions', { permissions: ['clipboardReadWrite', 'clipboardSanitizedWrite'] });
  await page.eval("field('Name').value = 'Ada'; field('Name').dispatchEvent(new Event('input'))");
  await press(page, 'Effects');
  const load = async (url, want) => {
    await page.eval(`field('Address').value = ${JSON.stringify(url)}; field('Address').dispatchEvent(new Event('input')); button('Load').click()`);
    await page.until(`body().includes(${JSON.stringify(want)})`, want).then(() => check(`fetch: ${want}`, true), async () => check(`fetch: ${want}`, false, await state(page)));
  };
  await load(`${server.url}ok`, 'Loaded: all aboard');
  await load(`${server.url}missing`, 'Failed: HTTP 404');
  await page.eval(`field('Address').value = '${server.url}echo'; field('Address').dispatchEvent(new Event('input')); button('Send').click()`);
  await page.until("body().includes('Loaded: POST Ada')").then(() => check('fetch sends a method and body', true));
  await page.eval(`field('Address').value = '${server.url}icon.png'; field('Address').dispatchEvent(new Event('input'))`);
  await page.until("document.querySelector('img')?.naturalWidth > 0").then(() => check('a remote image loads', true));
  await load('http://127.0.0.1:9/', 'Failed: Failed to fetch');
  await press(page, 'Wait');
  const early = (await state(page)).body.includes('Ticks 0');
  await page.until("body().includes('Ticks 1')");
  await sleep(500);
  check('after replies once, later', early && (await state(page)).body.includes('Ticks 1'));
  await page.eval('window.opened = []; window.open = (...a) => opened.push(a)');
  await press(page, 'Open Site');
  check('open', await page.eval("opened.length === 1 && opened[0][0] === 'https://example.com/' && opened[0][2] === 'noopener'"));
  await press(page, 'Copy Name');
  await sleep(100);
  const copied = await page.eval('navigator.clipboard.readText()');
  check('copy', copied === 'Ada', copied);
  await page.eval("Object.defineProperty(navigator, 'clipboard', { value: undefined }); addEventListener('copy', (e) => setTimeout(() => { window.fallback = true; }))");
  await press(page, 'Copy Name');
  await sleep(100);
  check('copy without the clipboard API', await page.eval('window.fallback === true'));
  const before = await state(page);
  const quiet = page.log.length;
  await press(page, 'Trap');
  check('a trap keeps the frame and is logged', (await state(page)).body === before.body && page.log.slice(quiet).some((l) => l.includes('core trapped')), page.log);
  await press(page, 'Wait');
  await page.until("body().includes('Ticks 2')");
  check('the app works after a trap', true);
  await page.close();
  server.close();
}

async function offline() {
  const copy = mkdtempSync(join(tmpdir(), 'bor-site-'));
  cpSync(site, copy, { recursive: true });
  let server = await serve(copy);
  const page = await open(server.url);
  await press(page, 'Add');
  await page.eval('navigator.serviceWorker.ready.then(() => 1)');
  await page.until('navigator.serviceWorker.controller');

  const { errors, manifest } = await page.call('Page.getAppManifest').then((r) => ({ errors: r.errors, manifest: JSON.parse(r.data) }));
  const install = await page.call('Page.getInstallabilityErrors').then((r) => r.installabilityErrors.map((e) => e.errorId));
  check('installable', !errors.length && manifest.name.length > 0 && install.every((id) => id === 'in-incognito'), { errors, install });

  // A new build: same files, new folder name.
  const old = readdirSync(copy).find((name) => name.startsWith('build-'));
  const fresh = 'build-ffffffffffffffff';
  renameSync(join(copy, old), join(copy, fresh));
  for (const file of ['index.html', 'sw.js']) writeFileSync(join(copy, file), readFileSync(join(copy, file), 'utf8').replaceAll(old, fresh));
  await page.goto(server.url);
  const loaded = await page.eval("document.querySelector('script').getAttribute('src')");
  check('a new build shows on the next load', loaded === `${fresh}/main.js`, loaded);
  await page.until(`caches.keys().then((k) => k.length === 1 && k[0].endsWith('${fresh}'))`, 'old cache removed');
  check('the old cache is gone', true);

  server.close();
  await sleep(100);
  await page.goto(server.url);
  await page.until("document.querySelector('h1')").then(() => check('loads with the server down', true), () => check('loads with the server down', false, page.log));
  check('offline load has the saved state', (await page.eval("document.querySelector('#app').innerText")).includes('Count 1'));
  await page.eval(helpers);
  await press(page, 'Look');
  await sleep(200);
  check('assets load offline', await page.eval("document.querySelector('img').naturalWidth === 128"));
  await page.close();
  rmSync(copy, { recursive: true });
}

async function look() {
  const server = await serve(site);
  for (const [width, height, dark] of [[320, 640, false], [320, 640, true], [1280, 800, false], [1280, 800, true]]) {
    const page = await open(server.url, { width, height, dark, touch: width === 320 });
    const name = `web-${width}-${dark ? 'dark' : 'light'}`;
    for (const tab of ['Controls', 'List', 'Effects', 'Look']) {
      await press(page, tab);
      await sleep(100);
      const wide = await page.eval("({ page: document.documentElement.scrollWidth, app: document.querySelector('#app').scrollWidth })");
      check(`${name} ${tab} fits`, wide.page <= width && wide.app <= width, wide);
      const { nodes } = await page.call('Accessibility.getFullAXTree');
      const unnamed = nodes.filter((n) => ['button', 'textbox', 'switch', 'slider', 'combobox', 'tab', 'progressbar', 'image'].includes(n.role?.value) && !n.name?.value);
      check(`${name} ${tab}: every control has a name`, !unnamed.length, unnamed.map((n) => n.role.value));
      await page.shot(join(shots, `${name}-${tab.toLowerCase()}.png`));
    }
    await page.close();
  }
  server.close();
}

const guard = setTimeout(() => { console.log('FAIL took over 60 s'); process.exit(1); }, 60000);
for (const test of [events, effects, offline, look]) await test().catch((error) => check(error.stack, false));
await browser.close();
clearTimeout(guard);
end();
