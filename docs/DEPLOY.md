# Deploying a Rails app

## With Ruby behind the compiled routes

This is the default. Ruby stays installed and serves what is not compiled.

You need, where the app is built: clang, git, Blood 0.0.25 at `~/.blood/bin/blood`, the headers of the database the app uses
(`libsqlite3-dev` or `libpq-dev`), `zlib1g-dev` and `libssl-dev`. Where it runs: the libraries themselves, which a Rails image has already.

On macOS on Apple silicon, the same steps work with Ruby behind the compiled routes (the Blood engine is Linux's only):
Blood 0.0.25's macos-arm64 release, Xcode's command line tools, and from Homebrew `openssl` (and `libpq` for PostgreSQL,
`brotli` for Rack::Brotli), linked into `/opt/homebrew`. SQLite and zlib are the system's. Blood reads only a package's own
files, so the headers are copied into what is built.

```sh
git clone https://github.com/HarryMattocks/blood-on-rails
sh blood-on-rails/framework/package.sh /opt/bor     # bor, the front server and the route compiler; under a minute
export PATH="/opt/bor/bin:$PATH"

cd shop
bin/rails assets:precompile     # first: compiled pages name the assets as they are now
bor build                       # writes .bor/front; again after every change to the app
bor server -p 3000              # Rails listens on 3001, on this machine only
```

- **Memory for the build.** A small app needs 1 to 4 GB. For a large one count on 5 GB for a dozen big pages; all routes of a 94,000-line app did not fit in 12 GB as a release build.
- **Settings.** `bor server` reads what the app reads. The compiled routes need the app's secret, from `SECRET_KEY_BASE` or
  from the credentials with `RAILS_MASTER_KEY` or `config/master.key`, and the database, from `DATABASE_URL`, or for SQLite
  `DATABASE_PATH` (`storage/production.sqlite3` if neither is set). Without them, Rails answers every request.
- **HTTPS.** Neither Thruster's certificates nor HTTP/2 are here: put a proxy in front that ends HTTPS.
- **An existing `CMD ["./bin/thrust", "./bin/rails", "server"]`** becomes `CMD ["bor", "thrust", "./bin/rails", "server"]`:
  the same settings, our front in Thruster's place.
- **In a Docker image**, make a small image that holds `/opt/bor`, built on the same Debian as the app's image, and copy it into
  the app's final stage: `COPY --from=blood-on-rails-front /opt/bor /opt/bor` and `ENV PATH="/opt/bor/bin:$PATH"`. To compile the
  routes, run `bor build --slim` in the build stage after `assets:precompile`; that stage needs Blood and clang. The first part
  was tried with a large app's own Dockerfile, the second only outside Docker, on a clean Debian 13.
- **Values from the environment** are not fixed at build time: a route that needs a constant made from `ENV`, the credentials or
  the clock is not compiled.
- **To go back**, start Rails as before. Nothing in the app has changed.

## With no Ruby: the Blood engine

`bor build --engine`, then `bor server --engine`. This needs the engine, which is made once per machine or image, below.
In an image from it, `ruby` is the engine for whoever calls it, and `./bin/thrust ./bin/rails server` needs no change.

The app does not change. Its Dockerfile changes in two places.

```diff
-FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base
+FROM blood-on-rails:$RUBY_VERSION-slim AS base
```

and in the build stage, right after the gems are installed:

```diff
 RUN bundle install && ...
+
+# Compile the C gems for Blood
+RUN bor build --engine --slim
```

Everything else in the file Rails generates stays: `assets:precompile`, the entrypoint, `bin/thrust`, `bin/rails server`, `bin/jobs`.
Add `.bor` to `.dockerignore`, so that a local build is not copied in.

`CMD ["./bin/thrust", "./bin/rails", "server"]` then starts three things, all on Blood: a small supervisor, the front
server in Thruster's place, and `bin/rails server` on the engine behind it.

## What happens

- The base image is the official Ruby image with the engine in `/opt/bor` beside CRuby. The versions of Ruby must match: 3.3.14 for now.
- Until `bor build` has run, `ruby` is CRuby, so `bundle install` works as it always did.
- `bor build --engine` compiles the C gems named in `Gemfile.lock` against the engine's own headers, into `.bor/ext`. For gems that come compiled
  (nokogiri, sqlite3, ffi), it fetches the source of the same version. It asks only the gem source that
  `Gemfile.lock` names for that gem, compares the file with the lockfile's checksum when there is one for the source gem, and
  fails if that source does not have it; it lists the gems it fetched without a checksum to compare with. It takes a few minutes, and Docker keeps the result until `Gemfile.lock` changes.
- From then on `ruby` is the engine in that app, whoever calls it: `bin/rails`, `bundle exec puma`, a script with
  `#!/usr/local/bin/ruby`, or a program that such a script starts.
- Bootsnap's cache for the engine is kept in `.bor/cache`, apart from CRuby's. With `--slim`, CRuby's is removed.
- `bin/thrust COMMAND` no longer starts Thruster's program. The engine sees that the script is Thruster's and starts
  `bor thrust COMMAND` instead: the front server described below, with Thruster's settings and defaults, and
  `COMMAND` on the engine. The `thruster` gem stays in the Gemfile; its program is not run.
- `.bor` holds a `.gitignore`, so Git and tools such as Tailwind leave it out.

To go back, undo the two changes.

## The front server

It stands where Thruster stands, and is written in Blood (`framework/runtime/front*.blood`). It was written from
Thruster's source and Go's `net/http`, which Thruster is made of, and is compared with the `thrust` program request by
request: status line, every header and its order, and the body.

What it does as Thruster does:

- **Passes requests to the app** on `TARGET_PORT` as Go's reverse proxy would: the same `Host`, every header (those
  that belong to one connection are not passed on), the body as it comes, with or without a length. The answer comes
  back as it is: streamed, with early answers (`103`), for `HEAD`, `304`, chunked, of any size.
- **`X-Forwarded-For`, `-Host`, `-Proto`**, `X-Request-Id` (kept when the client sent one, else made) and
  `X-Request-Start`, by Thruster's rules, `FORWARD_HEADERS` included.
- **WebSockets** and other upgrades: the app answers the request itself, and from then on bytes pass both ways untouched.
- **The cache** of answers that say `Cache-Control: public` with a lifetime: the same key (method, host, path and
  query as sent, and the headers named by `Vary`), the same rules for what is kept, the same limits (`CACHE_SIZE`,
  `MAX_CACHE_ITEM_SIZE`), `X-Cache: hit`, `miss` or `bypass`. The rules are those of Thruster 0.1.30, which keeps less
  than 0.1.27 did: nothing for a request with an underscore in a header name or with other words in `Connection`,
  no partial answers, and the path is compared as it was sent.
- **`X-Sendfile`**: the file an answer names is sent as Go's `ServeFile` sends it: `Range`, `If-Modified-Since`,
  `If-None-Match`, `If-Range`, `Last-Modified`, `HEAD`. This is how the files in `public/` are served: Rails' own
  static-file code answers the request with the app's settings (its headers, its `.gz` and `.br` files), and the
  front sends the bytes; with a lifetime, the answer is in the cache from then on.
- **Compression** with gzip or zstd, whichever the browser prefers (zstd when it likes both alike, as Thruster 0.1.27
  does), from 1,024 bytes, not for images, video, audio and archives, with the padding against length attacks
  (`GZIP_COMPRESSION_JITTER`), and not at all on request (`GZIP_COMPRESSION_ENABLED`, `GZIP_COMPRESSION_DISABLE_ON_AUTH`).
- **The 502 page** (`BAD_GATEWAY_PAGE`, `public/502.html`) when the app cannot be reached, `413` over
  `MAX_REQUEST_BODY`, Go's own answers to requests that cannot be read, the three timeouts (`HTTP_IDLE_TIMEOUT`,
  `HTTP_READ_TIMEOUT`, `HTTP_WRITE_TIMEOUT`), and a line of JSON for every request (`LOG_REQUESTS`).

Its settings are Thruster's, under the same names, with or without `THRUSTER_` in front:

| Setting | Default | |
|---|---|---|
| `HTTP_PORT` | 80 | where the front listens |
| `TARGET_PORT` | 3000 | where the app listens; `PORT` is set to it for the app |
| `CACHE_SIZE`, `MAX_CACHE_ITEM_SIZE` | 64 MB, 1 MB | the cache |
| `X_SENDFILE_ENABLED`, `GZIP_COMPRESSION_ENABLED` | on | |
| `GZIP_COMPRESSION_DISABLE_ON_AUTH`, `GZIP_COMPRESSION_JITTER` | off, 32 | |
| `MAX_REQUEST_BODY` | 0, no limit | |
| `BAD_GATEWAY_PAGE` | `./public/502.html` | |
| `HTTP_IDLE_TIMEOUT`, `HTTP_READ_TIMEOUT`, `HTTP_WRITE_TIMEOUT` | 60, 30, 30 seconds | |
| `FORWARD_HEADERS`, `LOG_REQUESTS`, `DEBUG` | on, on, off | |

Where it differs from Thruster:

- **No TLS.** It does not get certificates (`TLS_DOMAIN`, `ACME_DIRECTORY`, `EAB_KID`, `EAB_HMAC_KEY`, `STORAGE_PATH`,
  `HTTPS_PORT`), and it does not speak HTTP/2 (`H2C_ENABLED`). With `TLS_DOMAIN` set it refuses to start and says so,
  rather than serve on port 80 what was meant for 443. Behind Kamal's proxy or a load balancer nothing changes.
- **It keeps the app running.** Thruster ends when the app ends. Here an app that ends after it has once answered is
  started again (after a second, more slowly if it keeps failing), and so is the front if it should end. An app that
  never gets as far as answering ends everything, with its status, as before. `TERM`, `INT` and `QUIT` go to the app;
  when it has ended, the front finishes the requests it has in hand (five seconds at most) and the status is the app's.
  Nothing that was started outlives the supervisor, however that ends.
- **A request waits for an app that is starting**, up to `BOR_ENGINE_WAIT` seconds (30; 0 gives the 502 page at once, as
  Thruster does). A request is never sent to the app twice: if a connection fails after anything was written to it,
  the answer is 502.
- **A compressed file or cached answer is kept compressed** (`BOR_COMPRESSED_CACHE`, 32 MB; 0 for none), so the same
  bytes are not compressed again for every request. What the browser gets is the same.
- **Several ranges in one request** (`Range: bytes=0-9,20-29`) get the whole file, which is a correct answer, where
  Go sends a multipart answer. A file named by `X-Sendfile` that is a folder gets 403, where Go lists the folder.
  Trailers after a chunked body are not passed on.

`bor server` is the same three programs for use by hand: `-p` or `PORT` (3000) is where the app is reached, and the
engine listens on the next port, on this machine only.

## Compiled routes

`bor check` says which of the app's routes compile to Blood and what keeps the others with the engine; `bor check
--all` lists every route. It starts the app once, on the engine, and writes nothing.

`bor build` compiles those routes into `.bor/front`, a front server with them inside, when the app's code and the
Blood compiler are both there. A compiled route is answered by the front itself, with no Ruby; every other request,
and any request a compiled route finds is not its own before it has written anything, goes to the engine as above.
The health page (`/up`) is always the engine's, so that it means the whole app is up.

In Rails' Dockerfile the app's code arrives after the gems, so compiling the routes is a third change, after
`assets:precompile`, in an image that has Blood (0.0.25, with our fork's standard library; see below) as `blood` on
the `PATH` or under `/opt/bor/blood`:

```diff
 RUN SECRET_KEY_BASE_DUMMY=1 ./bin/rails assets:precompile
+RUN bor build --routes --slim
```

Without it, or where nothing compiles, the package's own front is used and the engine answers everything; that is the
two-change deploy, and it is complete. This third step has been run on a development machine only, not yet in Docker.

The compiled routes read and write Rails' own session cookie, so they need the app's `secret_key_base`. The front
finds it where Rails does: `SECRET_KEY_BASE`, or the encrypted credentials (`config/credentials/<env>.yml.enc`, then
`config/credentials.yml.enc`) opened with `RAILS_MASTER_KEY` or the key file. It assumes Rails' defaults since 7.0
for the rest (SHA-256, the usual salts). If the secret cannot be found, it says so in one line and leaves every
request to the engine. `BOR_COMPILED=0` does the same on purpose.

**What a build takes.** An app of 94,000 lines (352 of its 745 routes compiled) took 1 minute 41 seconds and 3.1 GB on a
Ryzen 5 5500U; the small test site takes about half a minute and 2.9 GB. Set `BLOOD_JOBS=3` on a machine with little
memory (Blood uses every thread otherwise), and `ulimit -s 1048576` if Blood runs out of stack on a large app.

**Passwords.** Compiled routes hash and check passwords (`has_secure_password`) with the C that the app's own `bcrypt`
gem is made of (Openwall's crypt_blowfish, in the gem's `ext/mri`), compiled into the front where `bor build` runs. A
server needs nothing more for it, and nothing is installed: the gem must only be there with its C source when the
app is built, which it is in any bundle that compiled it. The cost is the one the app has when it starts. An app that
bundles no `bcrypt`, or a gem without that source (JRuby's), keeps these routes with the engine.

**Jobs and mail.** Where the app's jobs are kept by Solid Queue, a compiled route starts them itself
(`perform_later`, `set(wait:, queue:, priority:)`, a mailer's `deliver_later`): it writes the rows Solid Queue's own
`enqueue` writes, and the workers run them as ever. When the queue has a database of its own, the front opens that
database where the app's `database.yml` puts it on this server, and writes the job when the answer is ready. Any
other adapter, and a job with a limit on how many run at once or with callbacks of its own around enqueueing, is
started by the engine as before.

**What the app is on this server.** A build fixes nothing that the server may set otherwise. When `bor server` starts, Rails
answers every request; then a short-lived Ruby process starts the app once more with the server's environment, works out what
the compiled routes need (settings, constants made from `ENV`, what the app's middleware hold) and hands it to them through a
pipe. From then on they answer. This takes as long as the app takes to start, and for that time as much memory as a second
copy of it. If something differs that a build cannot leave open, such as one more middleware, the log says
`Compiled routes stay off` with the reason, and Rails goes on answering everything: build again with the server's environment.

## What a server needs

- **Workers or a supervisor, as with CRuby.** A fault in the engine's own code is its `rb_bug`: the process prints what
  failed and where in the engine, a `[BUG]` block that asks for a report, and ends at once by `SIGABRT`, without running
  `at_exit`. Nothing can go on after it, because the engine's state may be half changed. Puma in cluster mode
  (`WEB_CONCURRENCY` of 1 or more) starts a new worker and the other requests are served; a single process is gone until
  something restarts it (`engine/test/crash_report.sh` shows both).
  A report of such a fault should come with everything the process printed and, if a core was kept, the stack from
  it: `gdb /opt/bor/rb CORE -batch -ex bt` (the Ruby backtrace is not in the printed report).
- **Memory.** When memory runs out the program gets `NoMemoryError`, as on CRuby, and can rescue it: for one request
  that cannot be had (`"a" * (1 << 40)`), and for a string, array or hash that grows, a `join` or a read, until the
  system refuses (`engine/test/no_memory.sh`). Where not even that is possible the process says
  `[FATAL] failed to allocate memory` and ends with status 1. In a container with a memory limit the kernel ends the
  process before any of this, as it does CRuby: give the container a limit and run workers.
- **The user.** The image runs as the official Ruby image does, and it is the app's own Dockerfile that sets the user,
  as the one Rails generates does (`USER 1000:1000`). `bor build` belongs before that line, in the build stage.

## Making the base image

`package.sh` builds the engine for the C library of the system it runs on, so it runs inside the official Ruby image
(`ruby:3.3.14-slim`). Four things must be there first:

```sh
# 1. Tools and headers. llvm is for llvm-profdata and libclang-rt-19-dev for the profile-guided build; both are of
#    clang's version (19 on Debian 13).
apt-get update && apt-get install -y clang lld llvm libclang-rt-19-dev build-essential pkg-config git rsync curl \
  libssl-dev zlib1g-dev libyaml-dev libffi-dev
# 2. Blood 0.0.25 (https://blood-lang.org), installed so that ~/.blood/bin/blood exists.
# 3. Our fork's standard library, at the commit the file ENGINE_REV names, built once (about 2 minutes):
git clone https://github.com/HarryMattocks/blood-engine
(cd blood-engine && git checkout "$(cat ../blood-on-rails/ENGINE_REV)" && ~/.blood/bin/blood build --std-store ~/.local/share/bor/std-store)
# 4. A release of Ruby of the same version, unpacked (a release, not the repository: it has the generated C of Ripper):
curl -L https://cache.ruby-lang.org/pub/ruby/3.3/ruby-3.3.14.tar.gz | tar xz
```

Then, from the folder that holds `blood-on-rails`, `blood-engine` and `ruby-3.3.14`:

```sh
sh blood-on-rails/engine/package.sh /opt/bor "$PWD/ruby-3.3.14"
sh blood-on-rails/framework/package.sh /opt/bor     # the front server (/opt/bor/front) and the route compiler; about a minute
cp blood-on-rails/engine/docker/ruby /opt/bor/
docker build -t blood-on-rails:3.3.14-slim -f blood-on-rails/engine/docker/Dockerfile /opt/bor
```

A release is laid out by a profile of real work: `package.sh` builds the engine once to count what runs, runs it on the
benchmarks in `engine/bench` (the last is a small web application with ERB pages), and builds it again with those counts.
That is one more build of the engine and under a minute of training. If `llvm-profdata` is missing or cannot read the
counts, or a step fails, the package is a plain build and `package.sh` says so in one line; `BOR_PGO=0` asks for that.

## Locally

With a folder made by `package.sh` (here `/opt/bor`) and CRuby 3.3.14 as the `ruby` that installed the gems:

```sh
export PATH="/opt/bor/bin:$PATH"   # bor only; `ruby` stays CRuby outside of bor
bor build --engine   # after bundle install, once per Gemfile.lock; with Blood installed, the routes too
bor check          # which routes compile
bor server --engine  # the front, the compiled routes, and rails server on the engine
bor rails console
```

`bor rails ...` is any Rails command on the engine (`runner`, `db:migrate`, `test`), `bor exec ...` is `bundle exec`
(`bor exec bin/jobs`), and `bor ruby FILE` runs a program. There is one `bor`: `engine/bin/bor`.
