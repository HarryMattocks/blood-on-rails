# How it works

```
browser ──► Blood server ──► native route: SQL, HTML, reply
                 │
                 ├─ anything it cannot reproduce exactly ──► Rails (private port)
                 └─ WebSocket ──► relay, byte for byte ─────► Rails (Action Cable)
```

## Build

| Step | Where | What happens |
|---|---|---|
| Boot | `lib/bor/app.rb` | Starts the real app. Gems and metaprogramming run, so the compiler reads finished classes, routes, callbacks and validators. `blockers` lists what keeps the whole app on Rails. |
| Read models | `lib/bor/model.rb` | Columns, associations, validations and the SQL ActiveRecord really sends. |
| Compile | `lib/bor/compiler.rb` | One route becomes one Blood function: callbacks, action, template and layout. Ruby is parsed by Prism, ERB by Rails' own compiler. |
| Probe | `lib/bor/probe.rb` | Calls real helpers with marker values, then turns the markers into holes for run-time values. |
| Write | `lib/bor/builder.rb` | Writes the Blood package to `tmp/bor`. A route that Blood refuses goes back to Rails. |

An error inside the compiler costs one route, never the build.

## Run

`lib/bor/server.rb` starts the native servers and one Puma behind them. They share the database, the session cookie and the app's keys. Keys are passed at start and never written into the binary.

- **Hand-over.** Native code raises `bor.Punt` when it meets something it does not reproduce exactly. The request then goes to Rails as if Blood had never seen it. After a write it never replays: it answers 500.
- **Host and headers.** Blood's HTTP client writes its own `Host`, so the original travels as `x-bor-host` and `lib/bor/behind.rb` puts it back. Any `x-bor-*` header from outside is dropped.
- **WebSockets.** `runtime/tunnel.blood` joins the browser's connection to one with Rails. Rails accepts or refuses it. One task runs every tunnel, and a slow reader pauses its writer at 256 KB.

## Action Cable and AnyCable

In-process Action Cable works through the relay. With AnyCable, browsers connect to the AnyCable server instead, so nothing passes through `bor`. Broadcasts come from Rails in both cases.

## Proof

`bor verify` copies the database twice, sends the same requests to Rails and to the compiled app, and compares status, headers, body and tables. It exits 1 on any difference.

## The engine

The server uses [our fork of Blood](https://github.com/HarryMattocks/blood-engine), pinned by commit in `ENGINE`. To work on the fork, set `BOR_ENGINE=file:///path/to/blood-engine`.
