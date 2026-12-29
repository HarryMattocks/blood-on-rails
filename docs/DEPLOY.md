# Deploying a Rails app on the engine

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
+RUN bor build --slim
```

Everything else in the file Rails generates stays: `assets:precompile`, the entrypoint, `bin/thrust`, `bin/rails server`, `bin/jobs`.
Add `.bor` to `.dockerignore`, so that a local build is not copied in.

## What happens

- The base image is the official Ruby image with the engine in `/opt/bor` beside CRuby. The versions of Ruby must match: 3.3.14 for now.
- Until `bor build` has run, `ruby` is CRuby, so `bundle install` works as it always did.
- `bor build` compiles the C gems named in `Gemfile.lock` against the engine's own headers, into `.bor/ext`. For gems that come compiled
  (nokogiri, sqlite3, ffi), it fetches the source of the same version. It asks only the gem source that
  `Gemfile.lock` names for that gem, compares the file with the lockfile's checksum when there is one for the source gem, and
  fails if that source does not have it; it lists the gems it fetched without a checksum to compare with. It takes a few minutes, and Docker keeps the result until `Gemfile.lock` changes.
- From then on `ruby` is the engine in that app, whoever calls it: `bin/rails`, `bundle exec puma`, a script with
  `#!/usr/local/bin/ruby`, or a program that such a script starts.
- Bootsnap's cache for the engine is kept in `.bor/cache`, apart from CRuby's. With `--slim`, CRuby's is removed.
- `.bor` holds a `.gitignore`, so Git and tools such as Tailwind leave it out.

To go back, undo the two changes.

## What a server needs

- **Workers or a supervisor, as with CRuby.** A fault in the engine's own code is its `rb_bug`: the process prints what
  failed and where in the engine, a `[BUG]` block that asks for a report, and ends at once by `SIGABRT`, without running
  `at_exit`. Nothing can go on after it, because the engine's state may be half changed. Puma in cluster mode
  (`WEB_CONCURRENCY` of 1 or more) starts a new worker and the other requests are served; a single process is gone until
  something restarts it (`engine/test/crash_report.sh` shows both).
- **Memory.** One request for an amount that cannot be had (`"a" * (1 << 40)`, `Array.new(1 << 45)`) raises `NoMemoryError`,
  as on CRuby. A program that grows piece by piece until nothing is left ends the process with a message on stderr; in a
  container with a memory limit the kernel ends CRuby in the same place. Give the container a limit and run workers.
- **The user.** The image runs as the official Ruby image does, and it is the app's own Dockerfile that sets the user,
  as the one Rails generates does (`USER 1000:1000`). `bor build` belongs before that line, in the build stage.

## Making the base image

`package.sh` builds the engine for the C library of the system it runs on, so it runs inside the official Ruby image, with `clang`, `lld`,
`llvm` (for `llvm-profdata`, of the same version as `clang`), `libclang-rt-19-dev` (on Debian; the version of `clang` again), `build-essential`, `pkg-config`, `git`, `rsync` and the headers of OpenSSL, zlib, libyaml and libffi installed:

```sh
sh engine/package.sh /opt/bor /path/to/ruby-3.3.14      # an unpacked release of Ruby
cp engine/docker/ruby /opt/bor/
docker build -t blood-on-rails:3.3.14-slim -f engine/docker/Dockerfile /opt/bor
```

A release is laid out by a profile of real work: `package.sh` builds the engine once to count what runs, runs it on the
benchmarks in `engine/bench` (the last is a small web application with ERB pages), and builds it again with those counts.
That is one more build of the engine and under a minute of training. If `llvm-profdata` is missing or cannot read the
counts, or a step fails, the package is a plain build and `package.sh` says so in one line; `BOR_PGO=0` asks for that.

## Locally

```sh
bor build          # after bundle install, once per Gemfile.lock
bor server
bor rails console
```
