# Roadmap

**Goal: every Rails app works, as much of it as we can prove correct is compiled, and in the end nothing is left for Ruby.**

Two measures, kept apart:

- **Runs:** the app works, whoever answers. This is where we are.
- **Compiled:** the share of requests answered by native code.

## Runs

| | State |
|---|---|
| Rails 8 apps, SQLite and PostgreSQL, C gems, jobs, WebSockets | Works |
| A new app: `rails new`, two scaffolds, `rails g authentication` | Every route the app writes is compiled. 103 requests, signed in and out, gave the same as Rails |
| Two large private apps (94,000 and 161,000 lines of Ruby) | Work, the first with its compiled routes in front. The last round on the first, at one commit: 1,372 pages signed out, as a paying member and without a plan and in six languages, all the same as Rails; 600 forms and writes the same; pages of five accounts and of the admin the same but for a skipped id and a clock ([the table](../README.md)) |
| [Campfire](https://github.com/basecamp/once-campfire), on Ruby 4.0 and Rails 8.2 alpha | Works under `bor server`: sign-in, rooms, messages, uploads, search, WebSockets. Of 105 requests compared, compiled code answers 63, the same as Rails, and Ruby the rest |
| Ruby 3.4 and 4.0 | Little tested with the compiler. The Blood engine is Ruby 3.3 |
| macOS on Apple silicon | The test site, a new app and Campfire's compiled pages give the same as Rails |
| Linux arm64, Intel Macs | Not tested |

## Compiled

Done: an app's own middleware and policies, helpers and constants, branches handed over one by one, `rescue_from`, optional route parts, `rate_limit`, `Rails.cache`, `cache` in pages, translations in every language an app has, time zones, joins and `through`, JSON and date columns, Turbo Streams, password sign-in, jobs and mail through Solid Queue, hashes with a default, polymorphic readers, attached files and rich text as they are read.

Next:

1. The last pages of the first large app that go to Ruby
2. The second large app: its dashboard is compiled and the same as Rails; the rest of its pages
3. Encrypted attributes, uploads, WebSockets and broadcasts
4. Builds that need less memory

## Limits we do not expect to remove

Text that becomes code while serving, and classes rewritten while serving, stay with Ruby or the engine.

## Devices

`hosts/` holds native shells for web, Linux, Windows and Apple devices, which speak [PROTOCOL.md](PROTOCOL.md). Rails apps do not run in them yet.
