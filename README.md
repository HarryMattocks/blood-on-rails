# Blood on Rails

Write a normal Rails app. `bor` compiles it to one native server in [Blood](https://blood-lang.org), and keeps Rails behind it for everything it cannot compile.

It is early and experimental. The aim is every Rails app with the same answers as Rails; the [roadmap](docs/ROADMAP.md) says how far that is.

## Start

You need Ruby 3.3 or newer, Rails 8 and [Blood](https://blood-lang.org) 0.0.25. It is tested on Linux x86-64.

```sh
git clone https://github.com/HarryMattocks/blood-on-rails
export PATH="$PWD/blood-on-rails/bin:$PATH"

bor new shop
cd shop
bin/rails generate scaffold Product name price:decimal
bin/rails db:migrate
bin/rails server                 # develop as usual

export RAILS_ENV=production LOCAL=1
bin/rails db:prepare assets:precompile
bin/bor routes                   # what compiles, and why the rest does not
bin/bor verify                   # compare with Rails on a copy of the database
bin/bor server                   # run it
```

It works on an existing app too: run `bor routes` in its folder. Nothing in the app has to change.

## How it works

1. `bor` boots the real app in Ruby. Gems, `method_missing`, `eval` and metaprogramming have all run by then, so it reads the finished classes, routes, callbacks and validations instead of guessing at them from source.
2. Each route becomes one Blood function: callbacks, action, template and layout together. SQL is what ActiveRecord really sends. Helper output is what the real helper returns, with holes for run-time values.
3. A path that cannot be compiled is handed to Rails, whether that is a whole route or one branch of an action. The same goes for any odd request: strange parameters, a bad token, a missing record. Rails runs as a private process on the same machine and shares the database and the session cookie.

Ruby's own parser (Prism) and Rails' own ERB compiler read the source, so new Ruby and Rails versions parse as they arrive. New syntax runs on Rails until the compiler learns it.

## What compiles today

- Resource routes, `before_action`, strong parameters, `redirect_to`, `render`, `respond_to` (HTML), flash
- ERB templates, partials, layouts, `content_for`, `form_with`, and the link, tag, asset and text helpers
- `find`, `where`, scopes, `order`, `limit`, `count`, `first`, `find_by`, `has_many`, `belongs_to`
- `save`, `update`, `destroy`, `dependent: :destroy`, presence and length validation, required `belongs_to`
- Rails 8 login (`bin/rails generate authentication`): signed-in pages are native; signing in and out is on Rails

These run on Rails for now: JSON and Jbuilder, `rescue`, Ruby loops other than `each`, model callbacks, other validations, `cookies` and `session` writes, file uploads, and Action Cable, whose WebSockets pass through a relay. The database must be SQLite for now.

## Speed

Requests per second for a small notes app, one server process each:

| Page | Blood | Rails | |
|---|---|---|---|
| List | 21,455 | 437 | 49× |
| One note | 17,111 | 437 | 39× |
| New form | 40,441 | 418 | 97× |

Production builds on a Ryzen 5 5500U, SQLite, `oha` with 16 connections, mean of two 5-second runs. Time spent waiting on a database or another service does not shrink.

## Before you use it for real

- Blood is an early pre-alpha language. Its TLS and cryptography have not been audited, and its own SQLite engine writes to your database file. Keep backups, and do not start with data you cannot lose.
- Native requests do not appear in the Rails log and send no `ActiveSupport` notifications.
- Rails must stay installed and running.
- Put a proxy in front that sets `X-Forwarded-For` if you need visitors' IP addresses.

## Device hosts

`hosts/` holds native shells for apps whose screens are described as data: web, Linux, Windows, macOS, iOS and iPadOS, with tvOS, watchOS and visionOS built but never launched. They speak `docs/PROTOCOL.md`. Rails apps do not compile to them yet.

## More

- [How it works](docs/HOW_IT_WORKS.md), [roadmap](docs/ROADMAP.md) and [contributing](CONTRIBUTING.md)
- [AGENTS.md](AGENTS.md), for agents working on this repository
- [blood-engine](https://github.com/HarryMattocks/blood-engine), our fork of Blood

MIT licensed. Independent, and not affiliated with Ruby on Rails or Blood.
