# Contributing

Blood on Rails is MIT licensed. People and agents are held to one rule: **a compiled answer is identical to Rails', or Rails gives the answer.** Fast and slightly wrong is a bug.

You need Ruby 3.3.14, Rails 8 and [Blood](https://blood-lang.org) 0.0.25 on Linux x86-64, or on macOS on Apple silicon with Ruby behind the compiled routes. [DEPLOY.md](docs/DEPLOY.md) has the set-up, step by step.

## Teach the compiler something new

1. Run `bor check` on a real app and pick a reason.
2. Read what Rails does in its source, the edge cases too.
3. Add it to `framework/compiler`. Raise `Unsupported` for every case you leave out.
4. Use it in `framework/test/apps/club`, and add requests to `framework/test/club.asks` that would show a difference. The compiler is many modules laid over one class: `ruby framework/test/names.rb` finds a method that hides another of the same name.
5. Compare with Rails. The count of different answers must be 0.

## Pull requests

Say what now compiles, paste the last line of the comparison, and give the command, the machine and what else was running for any speed.

Changes to Blood itself go to [blood-engine](https://github.com/HarryMattocks/blood-engine); read its `FORK.md`.
