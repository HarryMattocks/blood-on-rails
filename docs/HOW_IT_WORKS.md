# How it works

```
browser ──► front ──► compiled route ──► database
              │
              └─ everything else ──► Rails, on Ruby with YJIT ──► database
```

The front and the compiled routes are one Blood program. It shares the database, the session cookie and the app's keys with Rails, which listens on this machine only. `bor server --engine` runs Rails on our own Ruby engine instead.

## The compiler

`framework/compiler`, written in Ruby and run at build time.

| Step | File | What happens |
|---|---|---|
| Ask | `app.rb` | Starts the app once and asks Rails for its finished routes, callbacks, validations, associations, enums and constants. Concerns, macros and gems have had their say by then. Columns come from `db/schema.rb`, so a build needs no database. |
| Compile | `core.rb` | Reads the methods with Prism and works out every type, going over the program until nothing changes. A method is compiled once for each set of argument types. Blocks are written out where they are called. |
| Rails | `models.rb`, `web.rb` | Queries, saving, controllers, helpers, forms and templates. The parts of a page that never change become plain text. |
| Write | `build.rb` | One Blood program. A route that cannot be compiled is left out, with its reason. |

The compiler never guesses. What it does not know stops that route, with the file and the line.

## Memory

Every Ruby value in compiled code is a small number. What it stands for, such as a record, a list or a text, lives in memory that belongs to the request, and that memory is cut back to where it was when the answer is sent. So there is no garbage collector and no counting, and Ruby's rule that two names can mean one object holds by itself. It is also why nothing asks you about ownership.

## Handing over

The front gives a request to Rails when no compiled route matches, or when compiled code meets something it does not do exactly as Rails does: unusual HTML in `simple_format`, an error the app handles with `rescue_from`, or anything that would be an error 500. This only happens before anything has been written. A request is never run twice after a write.

An app's own middleware, `config.hosts` and security policies may guard its pages. A compiled page would go round them, so for such an app no page is compiled.

## The engine

`engine/` runs Rails apps as they are, in place of CRuby 3.3, for a server with no Ruby on it. It has its own compiler from Ruby source to Ruby's bytecode, an interpreter, a collector and Ruby's C interface, so gems written in C are compiled against it unchanged. [TRANSLATOR.md](TRANSLATOR.md) describes it. It passes all 31,443 examples of [ruby/spec](https://github.com/ruby/spec) for Ruby 3.3.

We also compiled ordinary Ruby ahead of time inside the engine. Small loops became much faster, whole pages slower, so it is not used: [COMPILED-LANE.md](COMPILED-LANE.md) has the measurements. The speed of compiled routes comes from knowing the types, not from skipping an interpreter.

## Proof

`framework/test/compare.py` sends the same requests to Rails and to the compiled app, each with its own copy of the database, and compares status, headers and body: pages, forms, wrong tokens, bad input, signed in and signed out. Times, tokens and ids are the only differences allowed. The club site gives 156 answers of 156 on SQLite and on PostgreSQL, and 132 of 132 when `bor server` answers, with Rails behind it and people signing in and out.
