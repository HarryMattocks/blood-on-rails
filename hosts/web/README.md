# Web host

Draws a Blood on Rails core with HTML controls. Plain JavaScript modules, no dependencies.

## Requirements

- To build: Bash, Blood, and `wasm-ld` (set `BLOOD_WASM_LD` if Blood does not find it).
- To run: a browser with JavaScript modules, WebAssembly SIMD, `:has()` and `light-dark()`
  (Chrome 123, Safari 17.5, Firefox 121 or later).

## Build

```sh
hosts/web/build.sh --core-dir hosts/fixture --entry borfixture --name Fixture --version 1.0 \
  --icon icon.png --assets hosts/fixture/assets --out build/web
```

`--assets` is optional. Use a square PNG icon of 512 px or more: it becomes the app icon as it is.
Any static server can host the folder, also in a subfolder. Offline use needs HTTPS or localhost.

## Behaviour

- State is in `localStorage`, one entry for each folder the app is served from.
- App files are in `build-<hash>/`. The page itself comes from the network first, so a new build
  shows on the next load; offline, the cached build runs.
- The page is at most 45rem wide.
- An image `src` that is not http or https is a name in the `--assets` folder.
- The page allows `fetch` and images from any http or https address. The other server must allow
  the request with CORS.

## Test

```sh
node hosts/test/web.mjs build/web build/shots   # Node 22 and Chromium; writes screenshots
```

## Known gaps

- Tested in Chromium only.
- `after` timers and running fetches end when the page closes.
- A trap logs its code only: the wasm core does not export `blood_last_trap_msg()`.
- The page language is always `en`, and no node says that a text is a live status.
- Two tabs with the same app do not share live state; the last one to change wins.
- `frame-ancestors` cannot be set from the page. Send it as a header if framing matters.
