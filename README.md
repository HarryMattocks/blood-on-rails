# Blood on Rails

Write a normal Rails app. The compiler turns the pages it understands into native code in [Blood](https://blood-lang.org). Ruby with YJIT serves the rest, so the whole app works from the first day.

It is early and experimental.

| | Compiled | The rest |
|---|---|---|
| **What** | A route, its callbacks, queries and templates, turned into machine code at build time | Your Rails app as it is, with its gems |
| **Speed** | 14 to 20 times Rails with YJIT on our test site, 3.2 to 5.1 times on a large app | The same as Rails with YJIT |
| **Runs on** | Blood | Ruby, or our own [Ruby engine](#no-ruby-at-all) written in Blood |

One server holds both. `bor check` says which routes are compiled, and why the others are not. Nothing has to be rewritten to start, and each route that compiles is a step away from Ruby.

## Start

You need Linux x86-64 or a Mac with Apple silicon, a Rails 8 app that already runs, clang, and [Blood](https://blood-lang.org) 0.0.25.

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
- **Times and texts:** every time zone, translations and numbers in every language of the app
- **Around the pages:** the app's own middleware, `config.hosts`, the content security and permissions policies. Settings and secrets are asked for when the server starts, not fixed at the build
- **Ruby:** your own classes, `Data` and `Struct`, blocks, hashes, sets, patterns, errors

You write no types. The compiler finds them from `db/schema.rb` and from how methods are called, and the source stays valid Rails.

When one branch of a page cannot be compiled, the page still is: only the requests that come to that branch go to Ruby.

## What Ruby serves

- Running jobs, sending mail, uploads, WebSockets, broadcasts
- Encrypted attributes, counter caches, `insert_all`, tables shared by several classes
- Every page of an app with a middleware the compiler cannot follow. `bor check` names it
- Any request a compiled page is not sure about

The [roadmap](docs/ROADMAP.md) has what comes next.

## Speed

**Compiled.** A small club site (logins, articles, comments, search), served by `bor server` and by Rails with YJIT behind Thruster. Requests per second, one process each, SQLite:

| Page | Blood | Rails | |
|---|---|---|---|
| List of 10 articles | 3,911 | 279 | 14× |
| Second page | 3,813 | 281 | 14× |
| Article with comments | 5,255 | 269 | 20× |
| Sign-in form | 6,840 | 454 | 15× |

This table has said 19 to 31 times. The site now has a dozen middleware of its own and a policy with a nonce, as real apps do, and each page does more.

**A new app.** `rails new`, two scaffolds and `rails g authentication`: every route the app writes is compiled, none of it left to Ruby. 103 requests, signed in and out, forms with errors included, gave the same as Rails.

**A large app.** A private Rails app of 94,000 lines on PostgreSQL, ten pages answered by compiled code, with the app's page caches off:

| Page | Blood | Rails | |
|---|---|---|---|
| Sign-in form | 500 | 98 | 5.1× |
| Schedule | 238 | 61 | 3.9× |
| Event, draw | 213 | 53 | 4.0× |
| Event, results | 143 | 45 | 3.2× |
| Match page | 75 | 22 | 3.5× |

The ten range from 3.2 to 5.1 times, with a mean of 4.0. In a mix of nine of them where Ruby answers one request in ten it is 3.5 times, and one in five, 3.3.

What it answers was compared with Rails at one commit, 66632fb: status, headers and body, and for forms the rows they write.

| | Compared | The same | Answered by compiled code |
|---|---|---|---|
| Pages, signed out | 400 | 400 | 365 |
| Pages, signed in, no paid plan | 400 | 400 | 295 |
| Pages, a paying member | 392 | 392 | 267 |
| Pages in six languages | 180 | 180 | 52 |
| Pages of five accounts: paying, on trial, lapsed, no plan, new | 750 | 746 | about a third |
| Their forms, video starts and beats | 438 | 438 | part |
| Admin pages | 300 | 295 | 0 |
| Admin forms | 162 | 162 | 7 |

Ruby answers the rest. Of the 9 that differ, 4 show a clock read a second apart, and the 5 admin pages an id one higher, skipped when a request was handed to Ruby after an insert. The signed-in pages were built in halves, so many of those Ruby answered are routes left out of a half.

Not shown: 15 kinds of admin form that send, call out or end a session, a trial cut off in the middle of a live, and real traffic. The app was a sealed copy with test data.

**A second large app,** of 161,000 lines, has one page answered by compiled code so far, its signed-in dashboard: 176 requests a second against 60, 3.0×. Before any of its routes compiled it ran at 1.00× with `bor server`.

Ryzen 5 5500U, one process each, medians of five rounds taken in turns: `oha` as a current Chrome, 8 connections and one-second rounds for the first table, 4 connections and two-second rounds for the others. Other work ran on the machine during those. The club site is `framework/test/apps/club`.

## No Ruby at all

`engine/` is a Ruby 3.3 engine of our own, written in Blood. It runs whole Rails apps, C extensions included, and passes all 31,443 examples of [ruby/spec](https://github.com/ruby/spec). `bor server --engine` puts it in Ruby's place. On two large apps it ran at 0.56 and 0.66 times the speed of Ruby with YJIT, so it is a choice and not the default.

## Before you use it for real

- Blood is a pre-alpha language. Keep backups, and do not start with data you cannot lose. Sessions, tokens and signatures are made by OpenSSL, not by Blood's own code, which has not been audited.
- An error in compiled code is not shown: what it wrote is taken back, and Rails gets the request, answers it, and logs whatever is wrong.
- If `bor check` compiles little of your app, you gain little. You lose nothing either.
- Compiled pages do not appear in the Rails log and send no `ActiveSupport` notifications.
- Whole numbers in compiled code are 64 bits wide. A result that does not fit is an error, never a wrong number.
- The Blood engine is Ruby 3.3 only. The compiler is tested with Ruby 3.3 and Rails 8.1. On a Mac it is new.

## More

- [How it works](docs/HOW_IT_WORKS.md), [deploying](docs/DEPLOY.md), [roadmap](docs/ROADMAP.md), [the engine](docs/TRANSLATOR.md) and [contributing](CONTRIBUTING.md)
- [AGENTS.md](AGENTS.md), for agents working on this repository
- [blood-engine](https://github.com/HarryMattocks/blood-engine), our fork of Blood

MIT licensed. Independent, and not affiliated with Ruby on Rails or Blood.
