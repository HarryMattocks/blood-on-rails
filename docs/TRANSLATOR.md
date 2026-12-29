# The translator (design draft)

**What became of it (29 December 2026).** The interpreter half was built and is `engine/`: Ruby bytecode run by a
loop in Blood, with the values, heap, frames, strands and C extensions much as drafted below (see
`engine/README.md`, `docs/C-EXTENSIONS.md` and `docs/DEPLOY.md`). Three things differ from this draft:

- Nothing is recorded at build time. The engine compiles an app's files from their source when they are loaded, as
  Ruby does, and keeps the result in Bootsnap's cache; only the core library and the `ruby` command are packed
  into an image (`engine/pack.rb`).
- The "compiled second" half does not exist in the product. It was measured (`docs/COMPILED-LANE.md`) and left:
  on Rails pages most of a request is spent outside the loop.
- The proof list at the end is not the test that was run. What is compared with CRuby is in `engine/test`,
  ruby/spec and CRuby's own tests.

The rest of this page is the draft as it was written, kept for the reasoning.

Goal: take any Ruby app that boots on CRuby, and produce one Blood program that behaves the same.
Rails, gems and app code are all just Ruby. Nothing here may special-case a gem or a Rails feature.

## Pipeline

1. **Record.** Boot the app on CRuby at build time and keep every script Ruby compiles, using
   `TracePoint(:script_compiled)`: files, and the strings given to `eval`, `class_eval` and friends. The event hands
   over the compiled bytecode, so generated code needs no source file. In two boots of a large Rails 8 app all 3,155
   distinct strings were the same both times. Booted objects are **not** saved.
2. **Pack.** Write the bytecode to one image: files keyed by path, strings keyed by their digest, file and line.
   Specialised instructions are turned off while recording, so the engine has fewer to implement.
3. **Lower.** Bytecode to a typed IR, then to Blood source for the code worth compiling.
4. **Build.** `blood build` with the engine, the compiled code, the image, and C extensions as `c_sources`.
5. **Run.** The engine boots the app from the image, as Ruby would. Sockets, procs, threads and environment values
   are created normally. A string that was never recorded needs a compiler in the engine (Prism, later); until then it
   raises an error naming the file and line.

## One runtime, two ways to run a method

- **Interpreter first.** A bytecode interpreter in Blood runs every method. It is the correctness baseline.
- **Compiled second.** The same IR compiles to Blood functions over the same values, heap and calls.
  A method may run either way and must behave the same. Tests run both.
- This keeps the build time bounded (cold code is never compiled) and gives run-time `eval` a home.
  `eval` also needs a parser: Prism (C) plus a compiler from its tree to this bytecode.

## Values and heap

- `VALUE` is a tagged `u64`: small integers, inline floats, symbols, nil/true/false, else a kind and a slot number.
- Each kind of object (string, array, hash, object, proc...) has its own slab, a Blood `Vec`. Raw memory access is
  kept to named accessors in one file, checked in test builds; the rest of the engine has none.
- Mark and sweep, only at safepoints between instructions, so built-in methods never see a collection part-way.

## Frames, threads and fibers

- Ruby frames live in the engine's memory, not on the machine stack. A thread or a fiber is a stack of frames, and
  switching is choosing another one. Every root is visible, so no stack scanning is needed for Ruby code.
- A built-in method that calls Ruby (a block, `==`, `hash`, `to_s`) would nest the engine. So the iterating core
  methods (`Array#each`, `Hash#each`, `Enumerable`, sorting) are written in Ruby over a few primitives, as Rubinius did.
  Where nesting is unavoidable, a fiber cannot switch across it, the same rule as mruby.

## Control flow

- Exceptions, `break`, `throw` and non-local `return` unwind the engine's frames using the bytecode's catch tables.
- C to Ruby and back: `rb_raise` must not `longjmp` over Blood frames. Each Blood to C call enters a C shim that
  does `setjmp`; an exported Blood function returns a status and the shim jumps only over C frames.
- While C is running, its stack is scanned conservatively, and slots it was handed stay pinned until it returns.

## Calls

- Call sites keep an inline cache on (class, method epoch). Redefinition bumps the epoch.
- Core classes are Blood code plus Ruby, checked against ruby/spec.

## C extensions

- Compiled from source, unchanged, against **our** `ruby.h`. Macros that read struct fields in CRuby
  (`RSTRING_PTR`, `RARRAY_LEN`) become function calls, so our object layout stays ours.
- `RSTRING_PTR` must return a stable, writable, NUL-terminated pointer: string bytes live off-heap and are not moved.

## Threads

- First version: one Ruby-level lock per process, as CRuby has, and several processes, as Puma workers.
- Blocking calls (database, sockets) must let other Ruby threads run. Open: hand the call to a Blood task.

## Not possible, or not yet

- A C gem with no source, or one that uses CRuby internals outside the public headers: the build stops and names it.
- `ObjectSpace` walks, `TracePoint`, `RubyVM` and `binding.irb` in production: listed at build time if reachable.
- The bytecode format changes with every Ruby version, so each supported version needs its own reader.

## Proof

1. Three pure-Ruby gems pass their own test suites, with no special handling.
2. `bcrypt` compiles unchanged and passes its suite. Then `json`.
3. ruby/spec for the core classes, reported as counts.
4. One real endpoint of a large Rails 8 app on Postgres: identical responses, at least 2x CRuby with YJIT,
   and a build that takes minutes, not hours.
