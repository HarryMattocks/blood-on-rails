# Roadmap

**Goal: every Rails app works, as much of it as we can prove correct is compiled, and in the end nothing is left for Ruby.**

Two measures, kept apart:

- **Runs:** the app works, whoever answers. This is where we are.
- **Compiled:** the share of requests answered by native code.

## Runs

| | State |
|---|---|
| Rails 8 apps, SQLite and PostgreSQL, C gems, jobs, WebSockets | Works |
| Two large private apps (94,000 and 161,000 lines of Ruby) | Work, the first with its compiled routes in front: every page we compared, signed out, as a member and as an admin, and the forms on them, give the same as Rails |
| Ruby 3.4 and 4.0 | Not tested with the compiler. The Blood engine is Ruby 3.3 |
| arm64, macOS | Not tested |

## Compiled

Done: an app's own middleware and policies, helpers and constants, branches handed over one by one, `rescue_from`, optional route parts, `rate_limit`, `Rails.cache`, translations in the default language, time zones, joins and `through`, JSON and date columns, Turbo Streams, password sign-in, jobs and mail through Solid Queue, hashes with a default, polymorphic readers, attached files and rich text as they are read.

Next:

1. The main pages of large apps, whole. Most of their pages still have a branch that goes to Ruby
2. Middleware of gems: sessions kept in the database, compression
3. Pages in the app's other languages
4. Encrypted attributes, uploads, WebSockets and broadcasts
5. Builds that need less memory

## Limits we do not expect to remove

Text that becomes code while serving, and classes rewritten while serving, stay with Ruby or the engine.

## Devices

`hosts/` holds native shells for web, Linux, Windows and Apple devices, which speak [PROTOCOL.md](PROTOCOL.md). Rails apps do not run in them yet.
