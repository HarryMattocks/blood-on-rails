# Windows host

Draws a Blood on Rails core with native Win32 controls on 64-bit Windows 10 (1809) or later.
It follows [docs/PROTOCOL.md](../../docs/PROTOCOL.md). The app is one `.exe`, `core.dll` and `assets\`.

## Build, from Linux

You need Blood, clang, `ld.lld` and `lld-link`, `llvm-ar`, `llvm-windres`, `zip`, and ImageMagick
if you pass `--icon`. No Microsoft SDK is needed.

```sh
hosts/windows/toolchain.sh    # once: mingw-w64 headers and import libraries, signature checked (needs pacman-key)
hosts/windows/build.sh --core-dir hosts/windows/fixture --entry winfixture \
    --name "Rail Fixture" --app-id org.example.railfixture --version 1.2.3 \
    --icon hosts/windows/fixture/assets/mark.png --assets hosts/windows/fixture/assets --out build
```

This writes `build/Rail Fixture-1.2.3-windows-x64.zip`. `--icon` and `--assets` are optional.

| Variable | Default |
|---|---|
| `BOR_MINGW` | `~/.local/share/bor/mingw` |
| `BOR_LLD` | `~/.local/share/bor/lld/usr`, used if it exists; otherwise lld comes from `PATH` |
| `BLOOD_CPU` | `x86-64`, which runs on every 64-bit PC |

Blood asks the linker for `msvcrt.lib` and seven other Microsoft libraries. `build.sh` gives it
mingw-w64 import libraries under those names, and `src/corecrt.c` supplies the only four symbols
left: `_DllMainCRTStartup`, `_tls_index`, `__chkstk` and `_fltused`. The C runtime itself is the
`ucrtbase.dll` that ships with Windows.

## Data

`%LOCALAPPDATA%\<app-id>\state.bin` is the saved state. `host.log` beside it records traps.

## Choices the protocol leaves open

- A row centres its kids and a column stretches boxes, text, inputs and sliders when `align` is absent.
- Text with no `color` on a box with `bg` is black or white, whichever reads better.
- `fetch` sends `Content-Type: application/json` when `body` starts with `{` or `[`, else `text/plain`.
- An `input` without `on` keeps what was typed until the core changes `value` or `submit` fires.

## Known gaps

- Never run on real Windows. It was tested with Wine 11.23 only.
- Dark mode uses Windows theme names and a `uxtheme` ordinal that Microsoft does not document. Wine has no dark
  control theme, so only the parts the host paints were seen dark. Sliders and progress bars keep light tracks.
- UI Automation comes from the standard controls plus `IAccPropServices` names. No screen reader was tried.
- `scroll` is vertical only. Button labels do not wrap. Images are still: no SVG, no animation.
- The `.exe` is not signed, so SmartScreen warns on download.
- `x86_64` only.
