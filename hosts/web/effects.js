const SCHEMES = new Set(['http:', 'https:', 'mailto:', 'tel:']);
const LONGEST_TIMER = 0x7fffffff;

export function runEffect(effect, reply) {
  if (effect.fx === 'fetch') load(effect, reply);
  else if (effect.fx === 'after') wait(Math.max(0, effect.ms ?? 0), () => reply(effect.to, ''));
  else if (effect.fx === 'open') open(effect.url);
  else if (effect.fx === 'copy') copy(effect.text ?? '');
}

async function load({ url, method = 'GET', body, ok, err }, reply) {
  let target = err;
  let value;
  try {
    const response = await fetch(url, { method, body, signal: AbortSignal.timeout(30000) });
    value = await response.text();
    if (response.ok) target = ok;
    else value = `HTTP ${response.status}`;
  } catch (error) {
    value = error.name === 'TimeoutError' ? 'Timed out' : error.message;
  }
  reply(target, value);
}

function wait(ms, done) {
  if (ms > LONGEST_TIMER) setTimeout(wait, LONGEST_TIMER, ms - LONGEST_TIMER, done);
  else setTimeout(done, ms);
}

function open(address) {
  const url = URL.parse?.(address) ?? tryUrl(address);
  if (!url || !SCHEMES.has(url.protocol)) return console.warn('open: refused', address);
  if (url.protocol.startsWith('http')) window.open(url.href, '_blank', 'noopener');
  else location.href = url.href;
}

function tryUrl(address) {
  try {
    return new URL(address);
  } catch {
    return null;
  }
}

async function copy(text) {
  try {
    await navigator.clipboard.writeText(text);
  } catch {
    // No clipboard API on plain http. This way needs no focus change.
    const write = (event) => {
      event.clipboardData.setData('text/plain', text);
      event.preventDefault();
    };
    document.addEventListener('copy', write, { once: true });
    if (!document.execCommand('copy')) console.warn('copy: refused by the browser');
    document.removeEventListener('copy', write);
  }
}
