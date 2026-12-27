# Agents

This repository is the compiler and server behind `bor`. Apps made with it are ordinary Rails apps and need no knowledge of this code.

**The rule:** a native answer is identical to Rails', or Rails gives the answer. When unsure, raise `Unsupported` at build time or `bor.Punt` at run time.

| To change | Read |
|---|---|
| What compiles | `lib/bor/compiler.rb`, `lib/bor/model.rb` |
| What stops a whole app | `App#blockers` in `lib/bor/app.rb` |
| The generated server | `lib/bor/builder.rb`, `runtime/bor.blood` |
| WebSockets | `runtime/tunnel.blood` |
| How answers are compared | `lib/bor/verify.rb` |
| Blood itself | `ENGINE` pins a commit of the `blood-engine` fork |

Background: `docs/HOW_IT_WORKS.md`. What to do next: `docs/ROADMAP.md`. Device shells: `docs/PROTOCOL.md`.

## Check your work

```sh
ruby test/unit_test.rb
cd some_app && RAILS_ENV=production LOCAL=1 bin/bor verify --dev   # must end with "0 different"
ruby test/websocket_test.rb PORT                                   # against a running bor server
```

## Do not

- Edit `tmp/bor` in an app. It is generated.
- Write keys or tokens into generated code. They are passed in the environment.
- Report a speed without the command, the machine and two runs.

## Publish the site

There is no CI. After changing `site/`, run `python3 site/gen.py` and commit, then copy the files onto the `gh-pages` branch and push it.
