import { loadCore, REDRAW } from './core.js';
import { createDrawer } from './draw.js';
import { runEffect } from './effects.js';

const store = `bor:${new URL('.', location.href).pathname}`;
const root = document.getElementById('app');

let call;
let draw;
let current = null;
let busy = false;

function dispatch(target, value) {
  // Removing a focused control can fire events from inside a draw; those are not the user's.
  if (busy) return;
  const next = call(current.state, target, value);
  if (next) {
    show(next);
    for (const effect of next.frame.fx ?? []) runEffect(effect, dispatch);
  } else {
    show(current); // Puts the controls back to the state the core still has.
  }
}

function show(next) {
  current = next;
  busy = true;
  try {
    document.title = next.frame.title ?? '';
    draw(next.frame.tree);
  } finally {
    busy = false;
  }
  if (next.frame.persist) save(next.state);
}

function save(state) {
  try {
    localStorage.setItem(store, btoa(Array.from(state, (byte) => String.fromCharCode(byte)).join('')));
  } catch (error) {
    console.warn('state not saved:', error.message);
  }
}

function restore() {
  try {
    const saved = localStorage.getItem(store);
    return saved ? Uint8Array.from(atob(saved), (char) => char.charCodeAt(0)) : null;
  } catch {
    return null;
  }
}

async function start() {
  call = await loadCore(new URL('core.wasm', import.meta.url));
  draw = createDrawer(root, dispatch);
  const saved = restore();
  const restored = saved && call(saved, REDRAW);
  if (restored) return show(restored);
  const first = call(null);
  if (!first) throw new Error('the core trapped at start');
  show(first);
  for (const effect of first.frame.fx ?? []) runEffect(effect, dispatch);
}

start().catch((error) => {
  console.error(error);
  const message = document.createElement('p');
  message.setAttribute('role', 'alert');
  message.textContent = 'The app did not start. Reload the page.';
  root.replaceChildren(message);
});

if ('serviceWorker' in navigator) {
  navigator.serviceWorker.register('sw.js', { updateViaCache: 'none' })
    .catch((error) => console.warn('offline use is off:', error.message));
}
