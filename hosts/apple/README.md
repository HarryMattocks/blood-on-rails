# Apple host

One SwiftUI program that draws a Blood on Rails core on macOS, iOS, iPadOS, tvOS, watchOS and visionOS. It follows
[`docs/PROTOCOL.md`](../../docs/PROTOCOL.md). `build.sh` calls `swiftc` directly; there is no Xcode project.

## Requirements

- An Apple silicon Mac with Xcode (tested with 27.3) and the SDK of each platform you build for.
- [Blood](https://blood-lang.org) on `PATH` or in `~/.blood/bin` (tested with 0.0.25).
- To run a simulator build, that platform's simulator runtime.

## Build and run

```sh
./build.sh --core-dir fixture --entry borfix --platform ios-sim --name "Bor Fixture" \
  --bundle-id org.example.fixture --version 1.0.0 --icon fixture/assets/dot.png --assets fixture/assets --out out
./run.sh "out/Bor Fixture.app" --device "iPhone 17e"
```

| Option | Meaning |
|---|---|
| `--core-dir`, `--entry` | Blood package and its build entry |
| `--platform` | `macos` `ios` `ios-sim` `tvos` `tvos-sim` `watchos` `watchos-sim` `visionos` `visionos-sim` |
| `--name`, `--bundle-id`, `--version`, `--out` | As they say. The app is `OUT/NAME.app`, and its path is the last line printed |
| `--icon` | Optional square PNG, ideally 1024 x 1024 and opaque |
| `--assets` | Optional directory, copied into the app for `image` nodes |
| `--team` | Optional team ID. Signs `macos` and device builds with that team's certificate from the keychain; device builds also need an existing provisioning profile |
| `--debug` | Compiles in the test hook |

macOS and simulator builds are signed ad hoc. Device builds are unsigned without `--team`.
`run.sh APP` uses the booted simulator, or boots the one given by `--device NAME_OR_UDID`; it opens a macOS app directly.
`--no-launch` only installs.

In a `--debug` build, `BOR_FIRE` fires controls by label or type after launch, `!` meaning submit:
`BOR_FIRE='More;New todo=milk;New todo!=milk;tabs=Form'`.

## Minimum versions

macOS 15.0, iOS and iPadOS 17.4, tvOS 17.4, visionOS 1.1, watchOS 26.0 on a device and 10.4 in the simulator.
These are Blood's own floors. arm64 only.

## Choices the protocol leaves open

- With no `gap`, the platform's own spacing is used. With no `align`, a column starts at the leading edge and a row centres.
- A column, row or scroll fills the width of its column unless that column sets `align`. `grow` acts along the parent's direction.
- Text and controls on a `bg` use light or dark style by that colour's brightness.
- An `input` without `on` keeps its own text until the core sends a different `value`.
- A `fetch` body is sent as `text/plain;charset=UTF-8`.
- State is one file in Application Support. On tvOS it is in user defaults up to 400 kB, then in Caches, which the system may empty.

## Known gaps

- tvOS, watchOS and visionOS builds compile but have not been launched. No device build has been run, and signing with a team is untested.
- tvOS and watchOS have no clipboard, so `copy` only logs. `open` on watchOS handles what the system allows, mainly `tel`.
- tvOS has no slider; it gets minus and plus buttons around a bar. A tvOS `scroll` moves only by focus, so one with no controls cannot be scrolled.
- watchOS shows `tabs` as pages with the label as the title.
- Plain `http` works only for local addresses, because of App Transport Security.
- One window per app. Lists have no keys in the protocol, so focus stays with a position, not an item.
- CarPlay is not supported. It allows only Apple's fixed templates for certain app categories, with no text input, toggles, sliders
  or free layout, and a device build needs an entitlement granted by Apple.
