# The engine

Runs Ruby bytecode on Blood. `pack.rb` turns Ruby files into one image; the engine loads the image and runs it.

    ./dev.sh build                 # build, then compare every test/*.rb with CRuby
    ./dev.sh test/calls.rb         # compare one file, without building
    BOR_GC=1 ./dev.sh              # collect garbage at every chance
    BOR_DEBUG=1 ./dev.sh FILE      # show the engine's own Ruby in backtraces

    ./spec.sh core/array core/hash # run ruby/spec files, and count what passes on CRuby and passes here
    ./spec.sh -v core/array/push   # show why each example fails

Switches read from the environment when the engine starts. In every build, and they only slow it down or print:
`BOR_DEBUG` (the engine's own Ruby in backtraces), `BOR_GC` (collect at every chance), `BOR_GC_LIMIT=N` (collect after N
allocations), `BOR_GC_VERIFY` (check the collector's books at every collection, and stop at the first fault),
`BOR_MEMSTAT` (sizes of the engine's tables at exit), `BOR_GO_LOG` (what the call paths do, to stderr). `BOR_CAPI` names
the C API library to load and is set by `bin/ruby`. In test builds only, not in a package (`package.sh` builds with
`BOR_PACKAGE=1`): `BOR_GO` (the second instruction loop) and `BOR_COMPILE` (compile every `eval` afresh).

Sharing a checkout: set `BOR_OUT` to a directory of your own and `BOR_MINE` to the files you are changing, such as
`BOR_MINE="src/string.blood lib/16_*.rb"`. Builds and tests then use the last commit plus those files.

## Where things are

| File | What it holds |
|---|---|
| `pack.rb` | Ruby to bytecode image. `lib/*.rb` goes in first, in name order |
| `natives.rb` | Writes `src/natives.blood`, the table of built-ins, from `/// rb:` lines |
| `lib/*.rb` | The core library that is written in Ruby |
| `src/value.blood` | How a value is encoded |
| `src/vm.blood` | Engine state, classes, method lookup, raising |
| `src/run.blood` | The instruction loop, calls, arguments, unwinding |
| `loop.rb` `src/lean.blood` `src/raw.blood` | A second instruction loop, one function per instruction, with unchecked access to the stack and the code. Off: it runs only when `BOR_GO` is set, is slower than the first on Rails pages, and is kept for the compiler work (docs/COMPILED-LANE.md). Do not set `BOR_GO` in production |
| `src/heap.blood` | Allocation and garbage collection |
| `src/object.blood` | Kernel, Module, Class, Proc, Method |
| `src/number.blood` `string.blood` `array.blood` `hash.blood` `format.blood` | The rest of the core |

## Adding a core method

Write it in Ruby in `lib/` when it calls a block, calls back into other Ruby methods, or is rarely used. Write it in
Blood when it works on bytes or numbers, or runs all the time. Behaviour, results and error messages match Ruby
3.3 exactly: read the C source and ruby/spec, and compare with CRuby.

In Blood:

    /// rb: Array#push/-1 Array#append/-1
    fn arr_push(mut vm: Vm, a: Args) -> u64 needs { Os } fails { Rb } {

- `Class#name/arity`, `Class.name/arity` for a class method, a leading `-` for private. Arity is exact from 0; -1 is any
  number, -2 is one or more.
- The receiver is `vm.st[a.at]`, arguments are `vm.st[a.at + 1]` up to `a.n` of them, and the block is `a.blk` or `NIL`.
  Keywords arrive as a last hash with `kw` set.
- Leave out `needs` and `fails` when the body does not use them.
- `vm.raise("TypeError", "message")?` raises. `vm.call(receiver, name_id, [args], blk)?` calls Ruby.
- `vm.want_int`, `want_str`, `want_float` and `want_array` convert arguments with Ruby's rules and messages.
- Collection runs only between instructions, and what a built-in makes or is handed stays alive until it returns. Call
  `vm.hold_on(v)` for a value read out of an array, hash or object that Ruby code could change during a call.
- Check `frozen` before changing anything.

In Ruby:

- Helper methods and variables start with two underscores (`__at`, `@__message`). They are hidden from reflection.
- Do not call a public method that an app may override when CRuby would not: use `__size` and `__at`, not `size` and `[]`.
  `x.__name` is the method `name` as the core library has it, whatever a program defined over it in a subclass, on the
  object or by reopening the class (`Vm.find_twin`), unless a built-in already has that private name. Write it wherever C
  calls its own function (`rb_ary_push`, `RSTRING_LEN`), and the plain name wherever C calls by name (`rb_funcall`,
  `rb_equal`, `rb_inspect`). `__maybe`, `__answers?`, `__responds?` and `__range_values` (src/plain.blood) ask as
  `rb_check_funcall`, `rb_respond_to` and `rb_range_values` do.
- `class`, `is_a?`, `kind_of?`, `instance_of?`, `equal?`, `nil?`, `frozen?`, `freeze`, `singleton_class`, `!` and `===` mean
  the core library's own without being written so (pack.rb), since C never asks an object for them; write
  `x.__send__(:===, y)` where C does call `===`. Operators on numbers, texts and lists stay the built-in ones when a
  program redefines them. A file that is Ruby's own Ruby (lib/22_set.rb) starts with `# calls: as written`.
- `test/dispatch.rb` and `test/dispatch_core.rb` hold what is asked and what is not.
- Regexp literals, `eval` and gems are not available here.

Every change comes with lines in `test/` whose output is the same on CRuby and the engine.
