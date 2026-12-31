# Blood on Rails

Write a normal Rails app. The compiler turns the pages it understands into native code in [Blood](https://blood-lang.org). Ruby with YJIT serves the rest, so the whole app works from the first day.

It is early and experimental.

| | Compiled | The rest |
|---|---|---|
| **What** | A route, its callbacks, queries and templates, turned into machine code at build time | Your Rails app as it is, with its gems |
| **Speed** | 15 to 21 times Rails with YJIT on our test site | The same as Rails with YJIT |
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

- **Routes and controllers:** resources, callbacks, concerns, strong parameters, `redirect_to`, `render`, `respond_to`, `rescue_from`, flash, sessions, signed cookies, `rate_limit`, `allow_browser`, password sign-in and reset, webhooks that check a signature
- **Models** on SQLite and PostgreSQL: conditions, joins, `through`, `group` and `having`, `pluck`, scopes, enums, JSON columns and lists; saving with validations, callbacks, transactions and `dependent:`
- **Views:** ERB, partials, layouts, forms and their fields, tag, link and asset helpers, your own helpers, Jbuilder, Turbo Frames and Streams
- **Caching:** `Rails.cache` on Solid Cache or in memory, shared with Rails entry by entry
- **Jobs and mail** put in Solid Queue. Ruby runs them
- **Times and texts:** every time zone, translations in the app's default language
- **Around the pages:** the app's own middleware, `config.hosts`, the content security and permissions policies. Settings and secrets are asked for when the server starts, not fixed at the build
- **Ruby:** your own classes, `Data` and `Struct`, blocks, hashes, sets, patterns, errors

You write no types. The compiler finds them from `db/schema.rb` and from how methods are called, and the source stays valid Rails.

When one branch of a page cannot be compiled, the page still is: only the requests that come to that branch go to Ruby.

## What Ruby serves

- Running jobs, sending mail, uploads, WebSockets, broadcasts
- Pages in a language other than the app's default
- Encrypted attributes, counter caches, `insert_all`, tables shared by several classes
- Every page of an app with a middleware the compiler cannot follow. `bor check` names it
- Any request a compiled page is not sure about

The [roadmap](docs/ROADMAP.md) has what comes next.

## Speed

**Compiled.** A small club site (logins, articles, comments, search), served by `bor server` and by Rails with YJIT behind Thruster. Requests per second, one process each, SQLite:

| Page | Blood | Rails | |
|---|---|---|---|
| List of 10 articles | 4,425 | 291 | 15× |
| Second page | 4,289 | 282 | 15× |
| Article with comments | 5,982 | 285 | 21× |
| Sign-in form | 8,314 | 484 | 17× |

Until 30 December this table said 19 to 31 times. The site now has a dozen middleware of its own and a policy with a nonce, as real apps do, and each page does more.

**Nothing compiled.** Two large private Rails apps, six pages each, none of them compiled yet. The middle page, next to Rails with YJIT:

| App | `bor server` |
|---|---|
| 94,000 lines | 0.98× |
| 161,000 lines | 1.00× |

Ryzen 5 5500U, one process each, medians of five rounds taken in turns: `oha` as a current Chrome, 8 connections and one-second rounds for the first table, 4 connections and two-second rounds for the second. Other work ran on the machine during the second. The club site is `framework/test/apps/club`.

## No Ruby at all

`engine/` is a Ruby 3.3 engine of our own, written in Blood. It runs whole Rails apps, C extensions included, and passes all 31,443 examples of [ruby/spec](https://github.com/ruby/spec). `bor server --engine` puts it in Ruby's place. On two large apps it ran at 0.56 and 0.66 times the speed of Ruby with YJIT, so it is a choice and not the default.

## Before you use it for real

- Blood is a pre-alpha language. Keep backups, and do not start with data you cannot lose. Sessions, tokens and signatures are made by OpenSSL, not by Blood's own code, which has not been audited.
- An error in compiled code is not shown: what it wrote is taken back, and Rails gets the request, answers it, and logs whatever is wrong.
- If `bor check` compiles little of your app, you gain little. You lose nothing either.
- Compiled pages do not appear in the Rails log and send no `ActiveSupport` notifications.
- Whole numbers in compiled code are 64 bits wide. A result that does not fit is an error, never a wrong number.
- The Blood engine is Ruby 3.3 only. The compiler is tested with Ruby 3.3 and Rails 8.1.

## More

- [How it works](docs/HOW_IT_WORKS.md), [deploying](docs/DEPLOY.md), [roadmap](docs/ROADMAP.md), [the engine](docs/TRANSLATOR.md) and [contributing](CONTRIBUTING.md)
- [AGENTS.md](AGENTS.md), for agents working on this repository
- [blood-engine](https://github.com/HarryMattocks/blood-engine), our fork of Blood

MIT licensed. Independent, and not affiliated with Ruby on Rails or Blood.
