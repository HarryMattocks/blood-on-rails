# Linux host

Draws a Blood on Rails core with GTK 4 controls. The core is linked in as a static library.

## Requirements

- To build: Bash, Blood, a C compiler, `pkg-config`, and the development files of GTK 4.12 or
  later, json-glib and libsoup 3.
- To run: those three libraries. HTTPS needs `glib-networking`.

## Build

```sh
hosts/linux/build.sh --core-dir hosts/fixture --entry borfixture --name Fixture --version 1.0 \
  --icon icon.png --assets hosts/fixture/assets --app-id org.example.Fixture --out build/linux
```

`--out` gets the program `<app id>`, `<app id>.desktop`, `<app id>.png` and `assets/`. Keep
`assets/` beside the program. To install, put the program on `PATH`, the desktop file in
`share/applications` and the icon in `share/icons/hicolor/<size>/apps`.

`--arch` is `x64` or `arm64`, by default this machine's. Building for the other one needs a cross
compiler (`aarch64-linux-gnu-gcc`, or `CC`) and a `pkg-config` that finds that machine's GTK 4,
json-glib and libsoup 3 (`aarch64-linux-gnu-pkg-config`, or `PKG_CONFIG`).

## Behaviour

- State is in `$XDG_STATE_HOME/<app id>/state`, by default under `~/.local/state`.
- Ctrl+W closes the window and Ctrl+Q quits.
- An image `src` that is not http or https is a name in `assets/`.

## Test

```sh
node hosts/test/linux.mjs build/linux/org.example.Fixture build/shots
```

Needs Node 22, Chromium and `gtk4-broadwayd`. It opens no window on the desktop.

## Known gaps

- Dark mode follows the desktop on GTK 4.20 or later. Older versions stay light.
- `width` and `height` are minimums: a box grows when its content cannot fit.
- `after` timers and running fetches end when the program closes.
- An image that fails to load leaves its space empty.
- arm64 is not tested.
