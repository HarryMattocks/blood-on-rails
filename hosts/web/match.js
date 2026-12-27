// Pairs the nodes of two frames, so the DOM of a node survives when its siblings come
// and go. Nodes have no key in the protocol, so this uses content, then label, then type.
const HANDLERS = new Set(['on', 'submit']);

function equal(a, b) {
  if (a === b) return true;
  if (typeof a !== 'object' || typeof b !== 'object' || !a || !b) return false;
  if (Array.isArray(a)) return Array.isArray(b) && a.length === b.length && a.every((x, i) => equal(x, b[i]));
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length && keys.every((k) => HANDLERS.has(k) || equal(a[k], b[k]));
}

// True when one element can show both nodes.
export const reusable = (a, b) => a.t === b.t && (a.t !== 'text' || a.size === b.size);

const similar = (a, b) => reusable(a, b)
  && (a.t === 'button' || (a.label === b.label && a.placeholder === b.placeholder));

// For each new node, the index of the old node it continues, or -1. Indexes only rise,
// so kept elements never move in the DOM.
export function pair(before, after) {
  const result = new Array(after.length).fill(-1);
  let start = 0;
  let oldEnd = before.length;
  let newEnd = after.length;
  for (const same of [equal, similar, reusable]) {
    while (start < oldEnd && start < newEnd && same(before[start], after[start])) {
      result[start] = start;
      start += 1;
    }
    while (oldEnd > start && newEnd > start && same(before[oldEnd - 1], after[newEnd - 1])) {
      newEnd -= 1;
      oldEnd -= 1;
      result[newEnd] = oldEnd;
    }
  }
  let from = start;
  for (let i = start; i < newEnd; i++) {
    const found = before.findIndex((node, j) => j >= from && j < oldEnd && similar(node, after[i]));
    if (found < 0) continue;
    result[i] = found;
    from = found + 1;
  }
  return result;
}
