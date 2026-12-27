# Contributing

Blood on Rails is MIT licensed. Contributions from people and agents are held to the same rule: **the native answer is identical to Rails', or Rails gives the answer.** Being fast and slightly wrong is a bug.

## Set up

You need Ruby 3.3 or newer, Rails 8 and [Blood](https://blood-lang.org) 0.0.25. Everything is tested on Linux x86-64; reports from other systems are welcome.

```sh
git clone https://github.com/HarryMattocks/blood-on-rails
cd blood-on-rails
ruby test/unit_test.rb        # seconds
test/end_to_end.sh            # minutes: makes an app, builds it, compares it with Rails
```

## Teach the compiler something new

1. Find a reason in `bor routes` on a real app.
2. Look up what Rails does in its source, for the edge cases too.
3. Add it to `lib/bor/compiler.rb`. Raise `Unsupported` for every case you do not cover.
4. Add a case to `test/unit_test.rb`, and to `test/fixtures` if it needs a page.
5. Run `bor verify` on an app that uses it. The count of different answers must be 0.

## Pull requests

Say what now compiles, paste the last lines of `bor verify`, and give numbers for any speed claim: the command, the machine and two runs.

Changes to Blood itself go to [blood-engine](https://github.com/HarryMattocks/blood-engine); read its `FORK.md`.
