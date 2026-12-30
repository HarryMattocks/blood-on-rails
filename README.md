# Blood on Rails

Write a normal Rails app. The compiler turns the pages it understands into native code in [Blood](https://blood-lang.org). Ruby with YJIT serves the rest, so the whole app works from the first day.

It is early and experimental.

| | Compiled | The rest |
|---|---|---|
| **What** | A route, its callbacks, queries and templates, turned into machine code at build time | Your Rails app as it is, with its gems |
| **Speed** | 19 to 31 times Rails with YJIT on our test site | The same as Rails with YJIT |
| **Runs on** | Blood | Ruby, or our own [Ruby engine](#no-ruby-at-all) written in Blood |

One server holds both. `bor check` says which routes are compiled, and why the others are not. Nothing has to be rewritten to start, and each route that compiles is a step away from Ruby.

## Start

You need Linux x86-64, a Rails 8 app that already runs, clang, and [Blood](https://blood-lang.org) 0.0.25.

```sh
git clone https://github.com/HarryMattocks/blood-on-rails
sh blood-on-rails/framework/package.sh ~/bor     # under a minute
export PATH="$HOME/bor/bin:$PATH"

cd shop              # your app
bor build            # compile the routes; again after every change to the app
bor check            # which routes are compiled, and why the others are not
bor server           # needs what the app needs in production: SECRET_KEY_BASE, the database
```

[DEPLOY.md](docs/DEPLOY.md) has Docker and the details.

## What compiles today

- **Routes and controllers:** resources, nested resources, callbacks with `only`, `except`, `if` and `unless`, concerns, strong parameters, `redirect_to`, `render`, `respond_to`, `rescue`, `rescue_from` on pages that only read, flash, session text, plain and signed cookies, Turbo Frames
- **Models** on SQLite and PostgreSQL: `find`, `where`, `order`, `limit`, `count`, scopes, class methods, enums, `belongs_to`, `has_many`, `includes`, `normalizes`, `before_save` and `after_save`, `dependent: :destroy`, the presence, length, inclusion and uniqueness validations
- **Views:** ERB, partials, collections, layouts, `content_for`, `form_with`, link, button, tag, asset and text helpers, your own helpers, Jbuilder
- **Around the pages:** the app's own middleware, `config.hosts`, the content security policy with its nonce, the permissions policy. Settings, secrets and constants made from `ENV` are asked for when the server starts, not fixed at the build
- **Ruby:** methods with default and keyword arguments, blocks on lists, strings, whole numbers, floats, times and dates, ranges, constants

You write no types. The compiler finds them from `db/schema.rb` and from how methods are called, and the source stays valid Rails.

## What Ruby serves

- Signing in with a password, `rate_limit`, mailers, jobs, uploads, Turbo Streams, caching, translations, time zones other than UTC, polymorphic and `through` associations, decimal and JSON columns, most of Ruby's less common methods
- A request that one of the app's own middleware answers itself (a guard's 403, a redirect in the place of a 404), and any host `config.hosts` does not plainly allow. The middleware, the host rules and the security policies are compiled around the pages, so a compiled page never goes round them.

The [roadmap](docs/ROADMAP.md) has the order in which this changes.

## Speed

**Compiled.** A small club site (logins, articles, comments, search), served by `bor server` and by Rails with YJIT behind Thruster. Requests per second, one process each, SQLite:

| Page | Blood | Rails | |
|---|---|---|---|
| List of 10 articles | 6,021 | 305 | 20× |
| Second page | 5,863 | 302 | 19× |
| Article with comments | 9,092 | 295 | 31× |
| Sign-in form | 13,383 | 531 | 25× |

With PostgreSQL, the compiled program on its own is 14 times faster on the list and 18 times on the article: more of the time is the database's.

**Nothing compiled.** Two large private Rails apps, six pages each, none of them compiled yet. Speed compared with Rails with YJIT:

| App | `bor server` | `bor server --engine` |
|---|---|---|
| 55,000 lines | 0.99× | 0.56× |
| 158,000 lines | 0.98× | 0.66× |

Ryzen 5 5500U, `oha`, medians of five rounds taken in turns: 8 connections and one-second rounds for the first table, 4 connections and two-second rounds for the second. The club site is `framework/test/apps/club`.

## No Ruby at all

`engine/` is a Ruby 3.3 engine of our own, written in Blood. It runs whole Rails apps, C extensions included, and passes all 31,443 examples of [ruby/spec](https://github.com/ruby/spec). `bor server --engine` puts it in Ruby's place. It is as fast as Ruby without YJIT, or a little slower, and Ruby with YJIT is 1.5 to 1.8 times faster, so it is a choice and not the default.

## Before you use it for real

- Blood is a pre-alpha language. Keep backups, and do not start with data you cannot lose. Sessions, tokens and signatures are made by OpenSSL, not by Blood's own code, which has not been audited.
- An error in compiled code that has written nothing is not shown: Rails gets the request, answers it, and logs whatever is wrong.
- If `bor check` compiles little of your app, you gain little. You lose nothing either.
- Compiled pages do not appear in the Rails log and send no `ActiveSupport` notifications.
- Whole numbers in compiled code are 64 bits wide. A result that does not fit is an error, never a wrong number.
- The Blood engine is Ruby 3.3 only. The compiler is tested with Ruby 3.3 and Rails 8.1.

## More

- [How it works](docs/HOW_IT_WORKS.md), [deploying](docs/DEPLOY.md), [roadmap](docs/ROADMAP.md), [the engine](docs/TRANSLATOR.md) and [contributing](CONTRIBUTING.md)
- [AGENTS.md](AGENTS.md), for agents working on this repository
- [blood-engine](https://github.com/HarryMattocks/blood-engine), our fork of Blood

MIT licensed. Independent, and not affiliated with Ruby on Rails or Blood.
