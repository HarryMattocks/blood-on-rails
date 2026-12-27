// Loads the wasm core and calls it. See docs/PROTOCOL.md.
export const REDRAW = 0xffffffff;

const encoder = new TextEncoder();
const decoder = new TextDecoder();

export async function loadCore(url) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`core: HTTP ${response.status}`);
  const module = await WebAssembly.compile(await response.arrayBuffer());
  let core = instantiate(module);

  // Returns { state, frame }, or null when the core trapped.
  return function call(state, target, value = '') {
    try {
      return run(core, state, target, encoder.encode(value));
    } catch (error) {
      console.error(`core trapped (code ${trapCode(core)})`, error);
      core = instantiate(module); // A trap can leave the old memory half written.
      return null;
    }
  };
}

function instantiate(module) {
  const core = new WebAssembly.Instance(module).exports;
  core.__wasm_call_ctors?.();
  return core;
}

function run(core, state, target, value) {
  const now = BigInt(Date.now());
  const zone = -new Date().getTimezoneOffset();
  const seed = crypto.getRandomValues(new BigUint64Array(1))[0];
  const buffers = [];
  const alloc = (size) => {
    const at = core.blood_alloc(size, 16) >>> 0;
    if (!at) throw new Error(`out of memory for ${size} bytes`);
    buffers.push([at, size]);
    return at;
  };
  const put = (bytes) => {
    if (!bytes?.length) return [0, 0];
    const at = alloc(bytes.length);
    new Uint8Array(core.memory.buffer).set(bytes, at);
    return [at, bytes.length];
  };
  const input = state ? [...put(state), target, ...put(value)] : null;

  for (let size = 65536; ;) {
    const out = alloc(size);
    const length = Number(input
      ? core.bor_step(...input, now, zone, seed, out, size)
      : core.bor_start(now, zone, seed, out, size));
    if (!length) throw new Error('empty frame');
    if (length > size) {
      size = length;
      continue;
    }
    const bytes = new Uint8Array(core.memory.buffer, out, length).slice();
    const split = 4 + new DataView(bytes.buffer).getUint32(0, true);
    for (const [at, n] of buffers) core.blood_free(at, n);
    return { state: bytes.slice(4, split), frame: JSON.parse(decoder.decode(bytes.subarray(split))) };
  }
}

// blood_last_trap_msg() is not exported for wasm. The record starts with the trap code.
function trapCode(core) {
  const at = core.__blood_last_trap_ptr?.() >>> 0;
  return at ? new DataView(core.memory.buffer).getUint32(at, true) : 0;
}
