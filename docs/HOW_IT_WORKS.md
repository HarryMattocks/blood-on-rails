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
| Ruby | `blocks.rb`, `objects.rb`, `hashes.rb`, `sets.rb`, `ruby.rb`, `text.rb` | The Ruby an app is written in besides Rails: its own classes, blocks, hashes, lists and sets, errors, text and patterns. |
| Cache | `cache.rb` | `Rails.cache` and `rate_limit`, kept where and as Rails keeps them. |
| Rails | `models.rb`, `web.rb` | Queries, saving, controllers, helpers, forms and templates. The parts of a page that never change become plain text. |
| Around | `middleware.rb`, `regex.rb` | The app's own middleware, `config.hosts` and its policies, compiled around every page. |
| Facts | `facts.rb`, `start.rb` | What the compiled code took from the app that may be another value where the app is served, and how to ask for it again. |
| Write | `build.rb` | One Blood program. A route that cannot be compiled is left out, with its reason. |

The compiler never guesses. What it does not know stops that route, with the file and the line.

## Plain Ruby

- **Objects of the app's own classes** are numbers too: a place in the pool of their class, where the instance variables stand with the types the compiler found. `Data` and `Struct` classes, inheritance, modules, `super`, `==` as the class defines it. An object a constant holds is made once when the program starts, below the memory a request may use, and may not be changed afterwards.
- **A method that takes a block is written out where it is called**, with the block in it. So is a method given something only the compiler can hold: a lambda, or a hash whose keys the source spells out. `return`, `next` and `break` out of such code are jumps that the place they leave for catches.
- **A hash with fixed keys costs nothing**: `opts[:size]` is the value itself. Any other hash is two lists side by side, searched from the front. `[name, 3]` is a tuple. A value that may be of several types carries a mark that says which, and what is asked of it is compiled once for each.
- **What a module keeps for itself** (`@config ||= ...`) is taken as it is when the app has started, or worked out by Ruby when it cannot differ between requests; the server checks at its start that it is the same there. Anything else kept between requests is refused.
- **`ENV` and `Rails.env`** are asked for when the server starts, never fixed at the build.
- **A `Set`** is a list in which nothing stands twice, in the order things were put in, as Ruby keeps it. `<<`, `add?`, `|`, `&`, `-`, `==`, `subset?` and `intersect?` mean what they mean for a set; `select` gives a set, `map` a list.
- **Patterns** are small programs for a matcher that knows groups, `$1`, look-ahead, look-behind of any fixed length, possessive repeats and `\\g<name>`. The text is read as UTF-8. A letter past ASCII in the pattern is matched by its bytes. What such a letter stands for without regard to case, and what a class with such letters takes, is asked of Ruby itself while building, over every character there is: Ruby is not regular there (`/[àâ]/i` does not take `À`, `/à/i` does). `\\p{L}` and its kin are tables of ranges of characters, made the same way and kept after the program. Without regard to case, a text holding one of the few letters that are the same as two letters or as an ASCII one (ß, the Kelvin sign) goes to Rails; so does a text that is not ASCII for `[[:alpha:]]`. `URI.parse` is Ruby's own two patterns, compiled like any other.
- **Pages.** A block given to a helper gives its content by writing or by its value, as `capture` takes it. A partial's `locals:` line is its signature. A layout may read the page it wraps (`content_for(:layout)`), and a helper may read what was written so far. What a helper works out once and cannot differ between requests (the modules an entry point reaches, say) is worked out by Ruby at the build and checked at the start. `render "dir/#{name}"` picks among the partials that are there.

## Memory

Every Ruby value in compiled code is a small number. What it stands for, such as a record, a list or a text, lives in memory that belongs to the request, and that memory is cut back to where it was when the answer is sent. So there is no garbage collector and no counting, and Ruby's rule that two names can mean one object holds by itself. It is also why nothing asks you about ownership.

## Handing over

The front gives a request to Rails when no compiled route matches, or when compiled code meets something it does not do exactly as Rails does: unusual HTML in `simple_format`, an error the app handles with `rescue_from`, or anything that would be an error 500. This only happens before anything has been written. A request is never run twice after a write.

## Writing

`writes.rb` makes, changes and removes records the way Active Record does, in Active Record's order.

- **A record knows what it was.** Before its first change it is copied, so `title_changed?`, `title_was`, `saved_change_to_title?` and `previously_new_record?` answer as Rails does, an UPDATE names only the columns that are really other than they were, and `updated_at` moves only when something did.
- **A save is one transaction.** Validations in the order they were written, each with its `if:`, `unless:`, `on:`, `allow_nil` and `allow_blank`; then `before_save`, `before_create` or `before_update`, the row, and the callbacks after, as methods or blocks. `throw :abort` stops it. `after_commit` runs when the app's own outermost transaction ends. `dependent:` and `touch: true` are done where a record is destroyed or saved.
- **The words of a failed validation** are found at the build, where the app's translations are known: its own message for a model and attribute first, then Rails'. Only `%{value}` is filled in while serving.
- **What the request sent** is a tree; `params.expect`, `permit`, `require`, `fetch`, `dig`, `slice`, `except` and `merge` work on it, and what a permit lets through is assigned in the order it was sent. A value sent in parts (`day(1i)`), or a hash where text is read, is Rails' to read.
- **Kinds of column:** whole numbers with the width of their column, texts, booleans, floats, times, dates, decimals as exact text rounded to their scale, PostgreSQL lists (a list changed where it stands is seen by comparing it with what the database gave), enums by their words. A `jsonb` column may be given a value on PostgreSQL, where the database says whether it is another; it is not read again before the record is.
- **Not done here, so Rails does it:** jobs, mail and broadcasts; a lock by version, a counter cache, encrypted attributes, classes that share a table, a default scope; `insert_all` and `upsert`; an association saved with its owner. A record built on an association and not saved keeps that association from being read here.

With Rails behind, everything a request writes is one transaction that is kept when the answer is ready. So a branch that cannot be compiled may come after a write: what was written is taken back and Rails runs the request from its start. For the same reason an error that leaves a save or a transaction after a write is never given to a `rescue` of the app: the save cannot be taken back alone, so Rails meets the error.

## The cache

`Rails.cache` is one cache for compiled code and Rails: each reads what the other wrote. `runtime/cache.blood` keeps it as the app's store keeps it.

- **Solid Cache:** a row for a key, found by the first eight bytes of the key's SHA-256. The key has its namespace, a list is its things with `/` between, and a key too long is cut and ends in a digest. The value is the entry as Active Support packs it: two bytes that sign it, the kind of payload, the time it expires, its version, the payload. A text is its own bytes; anything else is what `Marshal` writes; from the threshold on the payload is deflated when that makes it shorter, by the same zlib. Rows written here and by Rails are the same byte for byte, but for the time. The cache may be in the app's database or in one of its own, whose place is asked at the start.
- **MemoryStore** is a store of the program's own, forgotten when Rails answers a request that may have changed what the program keeps. **NullStore** keeps nothing past the request. Any other store does not compile.
- **Values:** texts, whole numbers of any size a number here holds, floats, true, false, nil, symbols, and lists and hashes of these. The block of `fetch` says what kind is kept under a key; `read` alone takes one of the plain kinds. A value of another kind in the cache is Rails' to read.
- **Within a request** the store is asked once for a key, as Active Support's local cache does. What a request writes is written when the request is kept, so a request handed to Rails leaves nothing for Rails to find twice. What must be known at once, a count or a write only when nothing is there, is done at once and noted; if the request goes to Rails after all, it is undone first, and Rails does it once.
- **`rate_limit`** counts in the cache under Rails' own key, by `request.remote_ip` or what `by:` gives, so the limit holds over compiled code and Rails together. `with:` answers past the limit; left to Rails' own, the request goes to Rails. `remote_ip` is worked out from `X-Forwarded-For` and the app's list of trusted proxies; anything but plain addresses there goes to Rails. Solid Cache's trimming of old entries is left to Rails.

`test/cache_shared.py` serves the test app twice on one database and proves it both ways, entry by entry; `test/cache_rows.py` compares the rows.

## Around the pages

A compiled page must not go round what the app puts before its pages. So the app's middleware stack is compiled too, in its own order: each middleware is one function that calls the next, as in Rack.

- **A middleware the app wrote** is compiled from its `call(env)`. `env` is the request (its path, method, query and headers, `Rack::Request` and `ActionDispatch::Request` on it), `@app.call(env)` is the call of the next function, and what the instance holds (`@secret`) is asked for at the start. What it changes in `env` is kept for the middleware and the page after it. On the way out it sees the status and exactly the headers that Rails' own middleware inside it have written by then, and may change them.
- **Whatever a middleware answers itself is not compiled:** a 403 from a guard, a redirect in the place of a 404, a raised error. There Rails answers the request. That is right as long as nothing was written, so a route that may write is not compiled behind a middleware that may replace its answer afterwards.
- **`config.hosts`:** a host the plain names of the list allow goes on; for any other, Rails decides.
- **The content security policy** is written as Rails builds it, report-only or not, with the nonce of the request in the header and in `csp_meta_tag`. A source that is code is compiled. The permissions policy and the default headers are written too.
- **Middleware of gems** that do nothing for an ordinary request are listed by hand in `middleware.rb`, each with what was read in its source, the digest of the file it was read in, and which requests still go to Rails: RequestStore, Sentry, OmniAuth with OpenID Connect for every path but its own.
- **Sentry** does nothing while it is not initialized. Initialized without tracing or profiling, all it would send for a request that ends well is the count of sessions, so a compiled page is answered here; a request that ends in an error Sentry would report is handed to Rails whole, which raises the error again where Sentry sees it. What the app notes for a report (`Sentry.set_user`) is skipped, and a report it makes itself (`Sentry.capture_exception`) sends the request to Rails. With tracing or profiling on, Sentry follows every request, and the compiled routes stay off. Which of these holds is asked at the build and at every start.

A middleware that cannot be compiled keeps the whole app with Ruby, and `bor check` names it with file, line and reason. A pattern is matched on ASCII text only and an address is read in its plain forms; anything else in a request goes to Rails.

## What the app is where it is served

Much of what a compiler would fix at build time can be another value on the server: a policy made from `ENV`, a secret a middleware holds, a constant made from `ENV`, `config.hosts`, the name of the session cookie. None of it is fixed. The compiler writes down every such thing it used and how to ask for it again, in `.bor/facts.json`: questions only, never an answer.

When `bor server` starts, Rails answers everything. Once Rails is up, a short-lived Ruby process with the server's own environment starts the app, asks the questions again, and hands the answers to the compiled program through a pipe. Nothing of them is written to a file or a log. Texts, lists of texts, numbers and booleans are used from there. What has to be as it was at the build (the middleware and their order, the shape of a policy, a constant that was nothing and is a text now) is checked, and when it differs the compiled routes stay off and one log line says why. Only after all that are the compiled routes switched on.

## The engine

`engine/` runs Rails apps as they are, in place of CRuby 3.3, for a server with no Ruby on it. It has its own compiler from Ruby source to Ruby's bytecode, an interpreter, a collector and Ruby's C interface, so gems written in C are compiled against it unchanged. [TRANSLATOR.md](TRANSLATOR.md) describes it. It passes all 31,443 examples of [ruby/spec](https://github.com/ruby/spec) for Ruby 3.3.

We also compiled ordinary Ruby ahead of time inside the engine. Small loops became much faster, whole pages slower, so it is not used: [COMPILED-LANE.md](COMPILED-LANE.md) has the measurements. The speed of compiled routes comes from knowing the types, not from skipping an interpreter.

## Proof

`framework/test/compare.py` sends the same requests to Rails and to the compiled app, each with its own copy of the database, and compares status, headers and body: pages, forms, wrong tokens, bad input, signed in and signed out. Times, tokens and ids are the only differences allowed. The club site gives 190 answers of 190 on SQLite and on PostgreSQL, with ten middleware of its own in the stack, a policy with a nonce, `config.hosts` and constants made from `ENV`.

`framework/test/lab.sh` runs plain Ruby methods compiled and on CRuby and compares what they give: four written files (311 cases) and cases made by chance by `lab_gen.rb`, 400 to a seed. The generated cases found some fifteen faults, four of them wrong answers and three a bad index that stopped the program; five seeds after the last fix give 2,000 of 2,000.

`framework/test/guards.asks` runs the club behind `bor server` with a key at the door and settings the build did not know. It compares every answer with Rails' and reads the log of the compiled routes to see who gave it: 272 of 275 answers are the same (the three are in the front's relaying, not in a compiled answer), 253 come from compiled code, and none of the requests a guard stops is among them. The same holds before the facts have come, with one more middleware than at the build, with a constant of another kind, and when the helper fails: then compiled code answers nothing.
