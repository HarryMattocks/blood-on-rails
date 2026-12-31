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
| Ruby | `blocks.rb`, `objects.rb`, `hashes.rb`, `defaults.rb`, `memos.rb`, `names.rb`, `sets.rb`, `decimals.rb`, `ruby.rb`, `text.rb` | The Ruby an app is written in besides Rails: its own classes, blocks, hashes, lists and sets, errors, text and patterns. |
| Cache | `cache.rb` | `Rails.cache` and `rate_limit`, kept where and as Rails keeps them. |
| Rails | `models.rb`, `web.rb`, `overrides.rb` | Queries, saving, controllers, helpers, forms and templates, and what an app overrides of Rails. The parts of a page that never change become plain text. |
| Around | `middleware.rb`, `regex.rb` | The app's own middleware, `config.hosts` and its policies, compiled around every page. |
| Facts | `facts.rb`, `start.rb` | What the compiled code took from the app that may be another value where the app is served, and how to ask for it again. |
| Write | `build.rb` | One Blood program. A route that cannot be compiled is left out, with its reason. |

The compiler never guesses. What it does not know stops that route, with the file and the line.

## Plain Ruby

- **Objects of the app's own classes** are numbers too: a place in the pool of their class, where the instance variables stand with the types the compiler found. `Data` and `Struct` classes, inheritance, modules, `super`, `==` as the class defines it. An object a constant holds is made once when the program starts, below the memory a request may use, and may not be changed afterwards.
- **A method that takes a block is written out where it is called**, with the block in it. So is a method given something only the compiler can hold: a lambda, or a hash whose keys the source spells out. `return`, `next` and `break` out of such code are jumps that the place they leave for catches.
- **One function for all pages that mean the same by it.** While a function is compiled, what it asked of its surroundings is written down: the controller's name, a class attribute, an instance variable's kind. Another page whose answers are the same shares it. Functions that come out alike are merged, and those too long for Blood are cut into blocks.
- **A word known in the source is known in the method.** A method or partial called with a symbol, a small number or `true` is compiled for that value, up to eight of them, so what hangs on it is decided at the build.
- **What a record answers to** (`respond_to?`, `try`) counts the readers of its columns, which Active Record itself only makes once it has a database.
- **A hash with fixed keys costs nothing**: `opts[:size]` is the value itself. Any other hash is two lists side by side, searched from the front. `[name, 3]` is a tuple. A value that may be of several types carries a mark that says which, and what is asked of it is compiled once for each.
- **A hash with a default** (`Hash.new(0)`, `Hash.new { |h, k| h[k] = [] }`) has the default in its type, so every `h[k]` knows what a missing key gives. The block is compiled where a key is asked for, so it may use only its hash, its key and what it makes itself.
- **A memo of many things** (`def memo(key) = (@memo ||= {}).key?(key) ? @memo[key] : (@memo[key] = yield)`) is one hash in Ruby, and would make every answer a value of every kind. Where a class only ever looks up and keeps by names the source spells out, each name is a variable of its own.
- **`BigDecimal`** is the text it is written in, and compared by its digits, never by way of a `Float`.
- **`ActiveSupport::Notifications.instrument`** runs its block. Whether somebody listens is asked at the start; then the request is Rails'.
- **What a module keeps for itself** (`@config ||= ...`) is taken as it is when the app has started, or worked out by Ruby when it cannot differ between requests; the server checks at its start that it is the same there. Anything else a class or module keeps is kept in the compiled server as in any Ruby process, and forgotten before and after every request Rails answers that may have changed it.
- **`ENV` and `Rails.env`** are asked for when the server starts, never fixed at the build.
- **A `Set`** is a list in which nothing stands twice, in the order things were put in, as Ruby keeps it. `<<`, `add?`, `|`, `&`, `-`, `==`, `subset?` and `intersect?` mean what they mean for a set; `select` gives a set, `map` a list.
- **Patterns** are small programs for a matcher that knows groups, `$1`, look-ahead, look-behind of any fixed length, possessive repeats and `\\g<name>`. The text is read as UTF-8. A letter past ASCII in the pattern is matched by its bytes. What such a letter stands for without regard to case, and what a class with such letters takes, is asked of Ruby itself while building, over every character there is: Ruby is not regular there (`/[àâ]/i` does not take `À`, `/à/i` does). `\\p{L}` and its kin are tables of ranges of characters, made the same way and kept after the program. Without regard to case, a text holding one of the few letters that are the same as two letters or as an ASCII one (ß, the Kelvin sign) goes to Rails; so does a text that is not ASCII for `[[:alpha:]]`. `URI.parse` is Ruby's own two patterns, compiled like any other.
- **Pages.** A block given to a helper gives its content by writing or by its value, as `capture` takes it. A partial's `locals:` line is its signature. A layout may read the page it wraps (`content_for(:layout)`), and a helper may read what was written so far. What a helper works out once and cannot differ between requests (the modules an entry point reaches, say) is worked out by Ruby at the build and checked at the start. `render "dir/#{name}"` picks among the partials that are there.

## Memory

Every Ruby value in compiled code is a small number. What it stands for, such as a record, a list or a text, lives in memory that belongs to the request, and that memory is cut back to where it was when the answer is sent. So there is no garbage collector and no counting, and Ruby's rule that two names can mean one object holds by itself. It is also why nothing asks you about ownership.

## Handing over

The front gives a request to Rails when no compiled route matches, or when compiled code comes to something it does not do exactly as Rails does.

- **A branch is enough.** Where one arm of an `if`, one kind of a value or the rest of a method after a guard cannot be compiled, the route compiles all the same, and only the requests that come to that place go to Rails. `bor build` counts such routes apart ("53 of 71 routes, 8 of them with branches that are Rails'"), and `BOR_LEFT=1` lists every such place with its reason.
- **It is right at any point.** With Rails behind, everything a request writes to the database is one transaction, kept only when the answer is ready. Handed over, the writes are taken back, notes for the cache are dropped, and Rails runs the request from its start. Nothing runs twice.
- **An error is Rails' too.** Compiled code that would answer 500 hands the request over; Rails raises the error again and logs it.
- **A route that nearly always ends at Rails** is tried once in 16 requests, so it costs next to nothing.

- **A crash is not repeated.** If compiled code ever ends the server, it is started again at once, and the route it was in is Rails' for as long as the server runs. The log names it.

With no Rails behind (the compiled program alone), such a request is an error 500.

## Asked of Ruby, one value at a time

Some values only a gem can give: what is left of a text after the HTML parser and a scrubber of the app have been over it, or what Action Text makes of the HTML it keeps. The page around it stays compiled. The compiled code asks the app's own Ruby for that one value, over a socket only the app's user can open, and keeps the answer for the next request that asks the same (`runtime/values.c`, `runtime/bor_values.rb`). Only values made of their arguments alone may be asked for: a scrubber that reads the time, the request or a record is refused at the build. When nobody answers, the request is Rails'.

## What Rails calls by itself

An app may have a version of its own of a method that Rails calls: `_render_template`, `protect_against_forgery?`, `token_tag`, `default_url_options`, `allow_browser`. Those are compiled with Rails' own work where they say `super`. A controller or a helper that has any other such method keeps its routes with Ruby, and `bor check` names the method.

## Reading

`models.rb`, `relations.rb` and `grouped.rb` make the queries. A relation is not run before something asks for its rows.

- **Conditions:** hashes, lists, ranges, other queries, associations, written SQL with `?` or names, `not`, `or`, `merge`, `where.missing`; scopes and class methods are the app's own code. Joins by association or by written SQL, `has_many :through`, `has_one`, associations with a rule of their own.
- **The SQL of a query** (`to_sql`) is the query as this program asks it, with its values written in. It says what Rails' SQL says but is not the same text, so it is a kind of its own that may only go into other SQL: `where("EXISTS (#{links.select(1).to_sql})")`, `from("(#{a.to_sql} UNION #{b.to_sql}) AS posts")`. It is never shown, compared or kept. `squish` on it squishes outside its values; a value squish would change (two spaces in a row, a tab) is Rails' to write. `select("links.post_id AS id")`, one column under the name of another, is a query of which only the SQL can be asked. A query that reads from a place of its own names every column, which Rails does not: should the database refuse it, Rails answers. The digest of such SQL (`Digest::SHA256.hexdigest(query.to_sql)`) may be a part of a cache key and nothing else: the entry is then this program's own. A list fills its place in written SQL (`where("round IN (?)", names)`) with one mark for each value. A range of whole numbers with an end missing or left out, or one picked only when the program runs (in a pair, in a list, out of a hash by a key known only then), is a value of the program too, of which `cover?` and a condition are asked: `where(seconds: [0...300, 3600..])`. A query grouped by written `GROUPING SETS (...)` is plucked (its columns, each of which may be nil there, `GROUPING(...)`, `COUNT(*)`, a `CASE` that gives words); SQL kept in a constant that is asked for at the start is read at the build, and the start must say the same.
- **Figures:** `count`, `sum`, `maximum`, `minimum`, `pluck` and `pick`; `group` by one or more columns with `having` and `order`. Of written SQL (`pick(Arel.sql("MAX(updated_at)"))`) the kind has to be plain from the text: a count, the most or least of a column, a text out of JSON.
- **More than the columns:** `select("shows.*, halls.name AS hall_name")` gives whole records that remember what else was asked of their rows.
- **Arel** that the source spells out is written as SQL by Arel itself while building.
- **JSON columns** are fetched only when some code looks into them. A value is the piece of the stored text that says it, looked into where it stands; what a use needs it to be is checked there, and anything else goes to Rails.

## Times and languages

Every zone Rails can be asked for is in the program, with the moments its clock changed; a time in a zone is the moment and the zone. Calendar steps (`+ 1.month`, `beginning_of_week`, `all_day`) are Rails'. Translations are taken from the app's own files at the build in its default language, with plurals, `_html` keys and defaults. A page asked for in another language is Rails'.

## Writing

`writes.rb` makes, changes and removes records the way Active Record does, in Active Record's order.

- **A record knows what it was.** Before its first change it is copied, so `title_changed?`, `title_was`, `saved_change_to_title?` and `previously_new_record?` answer as Rails does, an UPDATE names only the columns that are really other than they were, and `updated_at` moves only when something did.
- **A save is one transaction.** Validations in the order they were written, each with its `if:`, `unless:`, `on:`, `allow_nil` and `allow_blank`; then `before_save`, `before_create` or `before_update`, the row, and the callbacks after, as methods or blocks. `throw :abort` stops it. `after_commit` runs when the app's own outermost transaction ends. `dependent:` and `touch: true` are done where a record is destroyed or saved.
- **The words of a failed validation** are found at the build, where the app's translations are known: its own message for a model and attribute first, then Rails'. Only `%{value}` is filled in while serving.
- **What the request sent** is a tree; `params.expect`, `permit`, `require`, `fetch`, `dig`, `slice`, `except` and `merge` work on it, and what a permit lets through is assigned in the order it was sent. What the app puts there itself (`given[:author_id] = id`) stands where the request's own would: a text as text, a number as a number of a JSON body. A value sent in parts (`day(1i)`), or a hash where text is read, is Rails' to read.
- **Kinds of column:** whole numbers with the width of their column, texts, booleans, floats, times, dates, decimals as exact text rounded to their scale, PostgreSQL lists (a list changed where it stands is seen by comparing it with what the database gave), enums by their words. A `jsonb` column may be given a value on PostgreSQL, where the database says whether it is another. It is read again before the record is only where JSON gives the value back as it was: texts for keys, and texts, whole numbers, true, false, nil, lists and hashes for values.
- **`belongs_to ..., polymorphic: true`** is read as one of the models that say `has_many ..., as:` (any model of the app where none says so), with a mark that says which; what is asked of it is compiled once for each. A record is looked up once for the record that asks, `includes` brings each kind in one query, and a row that names any other kind is Rails' to read.
- **An association through another that is loaded beforehand** (`includes(:players)`, `preload`, under the record a row belongs to, or by `ActiveRecord::Associations::Preloader`) is loaded as Rails' preloader loads it: the join rows of all the records in one query, what they name in a second, and each record's own in the order of its join rows, once for every join row. Read one record at a time it stays the one query with the `INNER JOIN`; the database gives the two in different orders. Where the records are held and Rails answers from them (`pluck`, `ids`, `take`, `first(2)`), or where something was loaded beforehand in a way that is not followed (deeper down, by names chosen while the program runs), the request goes to Rails. The club has no Rails behind it, so those hand-overs have no club test.
- **Attached files** (Active Storage) are read, never worked on: whether one is attached, `variable?`, `content_type`, `variant(:name)` or `variant(resize_to_limit: [..])`, and the address of the file or the variant (`url_for`, `rails_blob_path`, `rails_representation_url`, `rails_storage_proxy_path`), with the signed id and the variation key as Rails makes them. A record with a file is Rails' to destroy.
- **Signed things** are written byte for byte as Rails writes them, which a sample proves at the build and at each start: `signed_id` and `find_signed`, password reset tokens, signed global ids (`to_sgid`, `GlobalID::Locator.locate_signed` with `for:` and `only:`) and `message_verifier(:name).generate` for what JSON can hold. The keys are asked for at the start. What is signed and yet not as expected is Rails' to judge.
- **Jobs and mail** are put in the queue as Active Job writes them where the app uses Solid Queue: `perform_later`, `set(wait:)`, `deliver_later`. A job with callbacks around enqueueing or a limit on how many run at once, and any other queue, is Rails'. So is the running of jobs.
- **Not done here, so Rails does it:** broadcasts; a lock by version, a counter cache, encrypted attributes, classes that share a table, a default scope; `insert_all` and `upsert`; an association saved with its owner. A record built on an association and not saved keeps that association from being read here.

With Rails behind, everything a request writes is one transaction that is kept when the answer is ready. So a branch that cannot be compiled may come after a write: what was written is taken back and Rails runs the request from its start. For the same reason an error that leaves a save or a transaction after a write is never given to a `rescue` of the app: the save cannot be taken back alone, so Rails meets the error.

## The cache

`Rails.cache` is one cache for compiled code and Rails: each reads what the other wrote. `runtime/cache.blood` keeps it as the app's store keeps it.

- **Solid Cache:** a row for a key, found by the first eight bytes of the key's SHA-256. The key has its namespace, a list is its things with `/` between, and a key too long is cut and ends in a digest. The value is the entry as Active Support packs it: two bytes that sign it, the kind of payload, the time it expires, its version, the payload. A text is its own bytes; anything else is what `Marshal` writes; from the threshold on the payload is deflated when that makes it shorter, by the same zlib. Rows written here and by Rails are the same byte for byte, but for the time. The cache may be in the app's database or in one of its own, whose place is asked at the start.
- **MemoryStore** is a store of the program's own, forgotten when Rails answers a request that may have changed what the program keeps. **NullStore** keeps nothing past the request. Any other store does not compile.
- **Values:** texts, whole numbers of any size a number here holds, floats, true, false, nil, symbols, times in a zone and dates (as Marshal writes `ActiveSupport::TimeWithZone` and `Date`), and lists and hashes of these. The block of `fetch` says what kind is kept under a key; `read` alone takes one of the plain kinds. A value of another kind in the cache is Rails' to read.
- **Within a request** the store is asked once for a key, as Active Support's local cache does. What a request writes is written when the request is kept, so a request handed to Rails leaves nothing for Rails to find twice. What must be known at once, a count or a write only when nothing is there, is done at once and noted; if the request goes to Rails after all, it is undone first, and Rails does it once.
- **Fragments of pages** are kept as Rails keeps them: `cache name do ... end`, `cache_if`, `cache_unless`, `render partial:, collection:, cached:` (true, `{ expires_in: }` or a condition), and by hand (`cache_fragment_name`, `combined_fragment_cache_key`, `read_fragment`, `write_fragment`, `cache_store.read_multi`). The key is `[:views, RAILS_CACHE_ID or RAILS_APP_VERSION, *fragment_cache_key, "virtual/path:digest", *name]` laid out by ActiveSupport: a record is its `cache_key`, a list its things with strokes between, nil at the top left out and inside a list nothing between two strokes. The version is the versions of the records in it, or, with none, a text of strokes in US-ASCII, written as Marshal writes it. The digest is Action View's Digestor's for the template in hand (the innermost one rendering, as `@current_template`), asked at the build; a page whose controller has a `view_cache_dependency` or other view paths, or an app with templates for one language or variant, is Rails'. A text is a hit, html_safe; nil and false are none, and the block's output is written as a String and put on the page; anything else under the key is Rails' to read. The app's own `cache` helper, `read_fragment` and `write_fragment` are compiled with their `super` as Rails' own, and the page has what `write_fragment` gives. A helper that asks for a fragment's name is written in place, in its template. `render list, cached: true` hands `cached` to the partial as a local, as Rails does, and keeps nothing.
- **`rate_limit`** counts in the cache under Rails' own key, by `request.remote_ip` or what `by:` gives, so the limit holds over compiled code and Rails together. `with:` answers past the limit; left to Rails' own, the request goes to Rails. `remote_ip` is worked out from `X-Forwarded-For` and the app's list of trusted proxies; anything but plain addresses there goes to Rails. Solid Cache's trimming of old entries is left to Rails.

`test/cache_shared.py` serves the test app twice on one database and proves it both ways, entry by entry, fragments of pages too; `test/cache_rows.py` compares the rows.

## Around the pages

A compiled page must not go round what the app puts before its pages. So the app's middleware stack is compiled too, in its own order: each middleware is one function that calls the next, as in Rack.

- **A middleware the app wrote** is compiled from its `call(env)`. `env` is the request (its path, method, query and headers, `Rack::Request` and `ActionDispatch::Request` on it), `@app.call(env)` is the call of the next function, and what the instance holds (`@secret`) is asked for at the start. What it changes in `env` is kept for the middleware and the page after it. On the way out it sees the status and exactly the headers that Rails' own middleware inside it have written by then, and may change them.
- **Whatever a middleware answers itself is not compiled:** a 403 from a guard, a redirect in the place of a 404, a raised error. There Rails answers the request. That is right as long as nothing was written, so a route that may write is not compiled behind a middleware that may replace its answer afterwards.
- **`config.hosts`:** a host the plain names of the list allow goes on; for any other, Rails decides.
- **The content security policy** is written as Rails builds it, report-only or not, with the nonce of the request in the header and in `csp_meta_tag`. A source that is code is compiled. The permissions policy and the default headers are written too.
- **Middleware of gems** that do nothing for an ordinary request are listed by hand in `middleware.rb`, each with what was read in its source, the digest of the file it was read in, and which requests still go to Rails: RequestStore, Sentry, OmniAuth with OpenID Connect for every path but its own.
- **Sessions kept in the database** (activerecord-session_store as it ships: its own store and record class, Marshal data) are read and never written here. The row is found by the digest of the id in the cookie, as the gem finds it, and read whole or not at all: its data must be a hash of plain things under texts, with no flash, that Marshal would write back byte for byte. A page may read texts out of it; anything else in it that a page asks for is Rails' to read. Rack writes a session the page looked at, and with `expire_after` every session that came with a cookie and holds something: where nothing changed that is no write at all and the cookie again with its new end, which is what the compiled server sends. A session that would be made, changed, or hidden under its digest for the first time is handed to Rails.
- **Rack::Deflater and Rack::Brotli**, with no options of their own (Brotli inside Deflater where there are both), are done by the compiled server at their own place in the stack, on the answer that comes out of what stands inside them: the same conditions for leaving an answer alone, the same choice among what the request's `Accept-Encoding` wants (`Rack::Utils.select_best_encoding`), `Vary` given `Accept-Encoding`, the body packed by the same libraries at the same settings with a flush after it, `Content-Length` taken off, and no `ETag`, since Rack marks only a body it can read whole. Brotli's bytes are Rails' own; gzip's are too but for the four bytes of the time in its header, which is the answer's `Last-Modified` or the moment it is packed. A request that neither can answer acceptably (406), one whose choice would hang on how Ruby's sort leaves equals standing, and an answer with a `Last-Modified` of its own to be packed by gzip are handed to Rails.
- **Sentry** does nothing while it is not initialized. Initialized without tracing or profiling, all it would send for a request that ends well is the count of sessions, so a compiled page is answered here; a request that ends in an error Sentry would report is handed to Rails whole, which raises the error again where Sentry sees it. What the app notes for a report (`Sentry.set_user`) is skipped, and a report it makes itself (`Sentry.capture_exception`) sends the request to Rails. With tracing or profiling on, Sentry follows every request, and the compiled routes stay off. Which of these holds is asked at the build and at every start.
- **Gems that put something of their own around every action** are read by hand and known by the digest of their source, like the middleware: wicked_pdf's `render` (it makes a PDF where the first thing given is a hash with `pdf:` in it, which is not compiled, and is Rails' `render` otherwise), and the audited gem's around callback (it keeps the request's address and who asks, for the audits of records written while the action runs; compiled code writes no audited record, so all that is left of it is that a request which names its own address, the one case where asking for it can be an error, goes to Rails).

A middleware that cannot be compiled keeps the whole app with Ruby, and `bor check` names it with file, line and reason. A pattern is matched on ASCII text only and an address is read in its plain forms; anything else in a request goes to Rails.

## What the app is where it is served

Much of what a compiler would fix at build time can be another value on the server: a policy made from `ENV`, a secret a middleware holds, a constant made from `ENV`, `config.hosts`, the name of the session cookie. None of it is fixed. The compiler writes down every such thing it used and how to ask for it again, in `.bor/facts.json`: questions only, never an answer.

When `bor server` starts, Rails answers everything. Once Rails is up, a short-lived Ruby process with the server's own environment starts the app, asks the questions again, and hands the answers to the compiled program through a pipe. Nothing of them is written to a file or a log. Texts, lists of texts, numbers and booleans are used from there. What has to be as it was at the build (the middleware and their order, the shape of a policy, a constant that was nothing and is a text now) is checked, and when it differs the compiled routes stay off and one log line says why. Only after all that are the compiled routes switched on.

## The engine

`engine/` runs Rails apps as they are, in place of CRuby 3.3, for a server with no Ruby on it. It has its own compiler from Ruby source to Ruby's bytecode, an interpreter, a collector and Ruby's C interface, so gems written in C are compiled against it unchanged. [TRANSLATOR.md](TRANSLATOR.md) describes it. It passes all 31,443 examples of [ruby/spec](https://github.com/ruby/spec) for Ruby 3.3.

We also compiled ordinary Ruby ahead of time inside the engine. Small loops became much faster, whole pages slower, so it is not used: [COMPILED-LANE.md](COMPILED-LANE.md) has the measurements. The speed of compiled routes comes from knowing the types, not from skipping an interpreter.

## Proof

`framework/test/compare.py` sends the same requests to Rails and to the compiled app, each with its own copy of the database, and compares status, headers and body: pages, forms, wrong tokens, bad input, signed in and signed out. Times, tokens and ids are the only differences allowed. The club site gives 1,334 answers of 1,334 on SQLite and 1,369 of 1,369 on PostgreSQL, with middleware of its own in the stack, a policy with a nonce, `config.hosts` and constants made from `ENV`.

Large apps are checked in sealed copies, with no network, on two databases made alike: every page a crawler finds from the first one, signed out, as a member and as an admin, and the forms on them. The last such run: 3,600 pages in all and 287 forms sent. One list whose order the app leaves open came in another order; nothing else differed but clocks and random tokens, in the pages or in the 161 tables afterwards. Such a run first proves that it is signed in: once it was not, and a member and an admin got the same pages.

`framework/test/lab.sh` runs plain Ruby methods compiled and on CRuby and compares what they give: four written files (311 cases) and cases made by chance by `lab_gen.rb`, 400 to a seed. The generated cases found some fifteen faults, four of them wrong answers and three a bad index that stopped the program; five seeds after the last fix give 2,000 of 2,000.

`framework/test/guards.asks` runs the club behind `bor server` with a key at the door and settings the build did not know. It compares every answer with Rails' and reads the log of the compiled routes to see who gave it: 272 of 275 answers are the same (the three are in the front's relaying, not in a compiled answer), 253 come from compiled code, and none of the requests a guard stops is among them. The same holds before the facts have come, with one more middleware than at the build, with a constant of another kind, and when the helper fails: then compiled code answers nothing.
