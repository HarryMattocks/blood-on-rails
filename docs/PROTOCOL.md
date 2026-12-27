# Host protocol, version 1

A Blood on Rails app compiles to a **core**: a library with no I/O, no threads and no
memory between calls. A **host** is the native program around it. The host keeps the state,
draws the tree with the platform's own controls, and performs effects.

## C ABI

```c
uint64_t bor_start(uint64_t now_ms, int32_t tz_min, uint64_t seed,
                   uint8_t *out, size_t out_len);
uint64_t bor_step(const uint8_t *state, size_t state_len, uint32_t target,
                  const uint8_t *value, size_t value_len,
                  uint64_t now_ms, int32_t tz_min, uint64_t seed,
                  uint8_t *out, size_t out_len);
```

- `now_ms` is Unix time, `tz_min` the UTC offset in minutes, `seed` any random number.
- Both write a **frame** to `out` and return its full length. If that is more than `out_len`,
  grow the buffer and call again with the same arguments. Calls are pure, so this is safe.
- `0` means the core trapped. Keep the previous state and frame, and log
  `blood_last_trap_msg()`.
- Never pass NULL with a non-zero length. An empty slice may be `(NULL, 0)`.
- WebAssembly: call `__wasm_call_ctors()` once, use `blood_alloc(n, 16)` and
  `blood_free(p, n)` for buffers, pass `u64` as BigInt, and re-read `memory.buffer` after a call.

## Frame

`u32 little-endian state_len`, then `state_len` opaque state bytes, then UTF-8 JSON to the end.

```json
{"v":1,"title":"Todos","tree":{...},"fx":[...]}
```

Save the state bytes on every frame if `"persist":true`. To restore, call `bor_step` with the
saved bytes and target `4294967295`, which only redraws. State from an incompatible build starts fresh.

## Events

Handlers are numbers in the frame (`on`, `submit`). To fire one, call `bor_step` with the
**current** state, the number as `target`, and a UTF-8 `value`. Numbers are valid only for the
frame they came in, so handle events one at a time on one thread.

## Nodes

Every node has `"t"`. Containers have `"kids"`. Unknown types draw their kids; unknown fields are ignored.
Any field except `t` can be absent.

| `t` | Fields | Value sent |
|---|---|---|
| `col`, `row` | `kids`, `gap`, `align` (`start` `center` `end`), `wrap` (row, bool), box fields | |
| `scroll` | `kids`, `gap`, box fields | |
| `text` | `s`, `size` (`title` `heading` `body` `caption`), `bold`, `muted`, `strike`, `color` | |
| `button` | `label`, `on`, `role` (`primary` `danger` `plain`), `disabled` | empty |
| `input` | `value`, `placeholder`, `label`, `on`, `submit`, `secure` | new text; submit sends current text |
| `toggle` | `label`, `value` (bool), `on` | `true` / `false` |
| `slider` | `label`, `value`, `min`, `max`, `step`, `on` | decimal number |
| `picker` | `label`, `options` (strings), `value` (string), `on` | chosen option |
| `progress` | `value` 0 to 1, absent means indeterminate; `label` | |
| `image` | `src` (URL or `assets/` name), `label`, `width`, `height` | |
| `spacer`, `divider` | | |
| `tabs` | `value` (selected label), `on`, `kids` of `tab` | chosen label |
| `tab` | `label`, `kids` (empty unless selected) | |

Box fields: `pad`, `width`, `height`, `grow` (bool), `bg`, `radius`. Lengths are points/dp/CSS px.
Colours are `#rrggbb`. With no colour given, use the platform's own, including dark mode.
`label` on a control is also its accessibility name. Keep focus and cursor position when an
input's `value` equals what the user typed.

A platform without a control uses its nearest one (a watch has no slider drag, so it uses the crown).

## Effects

Each frame's `fx` run once, in order, after drawing. Do not re-run them on restore.

| `fx` | Fields | Reply |
|---|---|---|
| `fetch` | `url`, `method`, `body`, `ok`, `err` | `ok` with the body for 2xx, else `err` with a message |
| `after` | `ms`, `to` | `to` with an empty value |
| `open` | `url` (http, https, mailto, tel only) | |
| `copy` | `text` | |

Reply targets have the top bit set (`>= 2147483648`) and stay valid across frames.
