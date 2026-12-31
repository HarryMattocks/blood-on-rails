# Agents

This repository is Blood on Rails: a compiler for Rails apps, the server that puts compiled routes in front of Rails, and a Ruby engine that can stand in for Ruby. Apps are ordinary Rails apps and need no knowledge of this code.

**The rule:** a compiled answer is identical to Rails', or Rails gives the answer. When unsure, raise `Unsupported` while compiling, or `cx.rt.elsewhere("why")` while serving.

| To change | Read |
|---|---|
| What compiles | `framework/compiler`: `core.rb` (Ruby), `models.rb` (Active Record), `web.rb` (controllers, views) |
| What compiled code calls | `framework/runtime` |
| The server in front | `framework/runtime/front.blood` |
| How Ruby runs | `engine/README.md`, `docs/TRANSLATOR.md` |
| C extensions | `docs/C-EXTENSIONS.md` |
| Blood itself | `ENGINE_REV` pins a commit of the `blood-engine` fork |

Background: `docs/HOW_IT_WORKS.md`. What to do next: `docs/ROADMAP.md`.

## Check your work

- Compiler: build an app in `framework/test/apps`, serve it beside Rails on a copy of the same database, and run `framework/test/compare.py RAILS_PORT BLOOD_PORT framework/test/club.asks`. It must end with `0 different`.
- Engine: `cd engine && ./dev.sh build` compares every test with CRuby; `./spec.sh FOLDER` runs ruby/spec.

## Do not

- Let a compiled page skip a check the app makes. `App#guarded` decides; add to its list only what you have read.
- Write keys or tokens into generated code. They come from the environment.
- Report a speed without the command, the machine, and what else was running.

## Publish the site

There is no CI. After changing `site/`, run `python3 site/gen.py` and commit, then copy the files onto the `gh-pages` branch and push it.
