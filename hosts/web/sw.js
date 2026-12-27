// Written by build.sh: BUILD changes with every change to the app.
const BUILD = '{{BUILD}}';
const FILES = [
{{FILES}}];
const PREFIX = `bor|${registration.scope}|`;
const CACHE = PREFIX + BUILD;

addEventListener('install', (event) => {
  event.waitUntil((async () => {
    const cache = await caches.open(CACHE);
    await cache.addAll(FILES.map((file) => new Request(file, { cache: 'reload' })));
    await skipWaiting();
  })());
});

addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const names = await caches.keys();
    await Promise.all(names.filter((name) => name.startsWith(PREFIX) && name !== CACHE).map((name) => caches.delete(name)));
    await clients.claim();
  })());
});

addEventListener('fetch', (event) => {
  const { request } = event;
  if (request.method !== 'GET') return;
  if (request.mode === 'navigate') event.respondWith(page(request));
  else if (request.url.startsWith(`${registration.scope}build-`)) event.respondWith(file(request));
});

// The page comes from the network, so a new build shows on the next load.
async function page(request) {
  try {
    const response = await fetch(request.url, { cache: 'no-cache', signal: AbortSignal.timeout(4000) });
    if (response.ok) return response;
  } catch {
    // Offline or slow.
  }
  return (await cached('./')) ?? Response.error();
}

// The folder is named after its build, so a cached file is never stale.
async function file(request) {
  return (await cached(request)) ?? fetch(request);
}

async function cached(request) {
  return (await caches.open(CACHE)).match(request);
}
