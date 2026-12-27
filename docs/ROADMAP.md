# Roadmap

**Goal: any Rails app runs on Blood, with the same answers as Rails.**

There are two measures, and they are kept apart:

- **Runs**: the app works through `bor server`, whichever side answers. The target is every app.
- **Native**: the share of requests Blood answers itself. The target is as close to all of them as we can prove correct.

The yardstick is a large existing Rails app on Postgres, with stored sessions, its own middleware and error handlers. Today **none** of its routes compile.

## Runs

| | State |
|---|---|
| WebSockets, Action Cable | Works |
| Default Rails 8 apps on SQLite | Works |
| An app where nothing compiles yet | Not started: `bor` refuses to serve it |
| Visitor's IP address | Rails sees 127.0.0.1 unless a proxy in front sets `X-Forwarded-For` |

## Native, in the order that app needs it

1. Postgres, through Blood's own driver
2. Sessions stored in the database, and session options
3. Rack middleware: run it natively when it is simple, or prove it does nothing for this request
4. `rescue_from`, `rescue`, `around_action`
5. Route constraints, defaults and engines
6. Session and cookie writes, sign-in and sign-out
7. JSON and Jbuilder
8. Model callbacks, transactions, the remaining validations
9. Turbo Streams and broadcasts, including to AnyCable
10. Rails.cache, jobs, mail
11. Uploads and Active Storage

## Limits we do not expect to remove

Some code has no source to compile: gems written in C, `eval` of text that arrives at run time, and code that rewrites classes while serving. Those paths stay on Ruby. `bor routes` names them.

## Devices

`hosts/` holds native shells for web, Linux, Windows and Apple devices. Rails apps do not run in them yet.
