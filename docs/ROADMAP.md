# Roadmap

**Goal: every Rails app works, as much of it as we can prove correct is compiled, and in the end nothing is left for Ruby.**

Two measures, kept apart:

- **Runs:** the app works, whoever answers. This is where we are.
- **Compiled:** the share of requests answered by native code.

## Runs

| | State |
|---|---|
| Rails 8 apps, SQLite and PostgreSQL, C gems, jobs, WebSockets | Works |
| Two large private apps (55,000 and 158,000 lines of Ruby) | Work: 9,377 tests of their own and every page we compared give the same results as on CRuby |
| Ruby 3.4 and 4.0 | Not tested with the compiler. The Blood engine is Ruby 3.3 |
| arm64, macOS | Not tested |

## Compiled, in this order

1. Done: an app's own middleware, `config.hosts`, content security and permissions policies are compiled around the pages, and what may differ on the server is asked at the start ([how](HOW_IT_WORKS.md#around-the-pages)). Open there: patterns on text that is not ASCII, a nonce made from the session, nonces put into asset tags, Sentry while it is switched on
2. Helper methods and constants that pages take from gems and from their helpers
3. `rescue => error`, `ensure`, and `rescue_from` on actions that write
4. Optional parts, patterns and fixed values in routes; engines
5. `rate_limit`, `Rails.cache` and fragment caches
6. Translations and time zones
7. Polymorphic and `through` associations, joins, decimal, date and JSON columns
8. Turbo Streams
9. Password sign-in, encrypted cookies, starting mail and jobs
10. Values of more than one type, so that code whose types cannot be found is slower, not refused

## Limits we do not expect to remove

Text that becomes code while serving, and classes rewritten while serving, stay with Ruby or the engine.

## Devices

`hosts/` holds native shells for web, Linux, Windows and Apple devices, which speak [PROTOCOL.md](PROTOCOL.md). Rails apps do not run in them yet.
