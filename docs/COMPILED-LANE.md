# The compiled lane: experiment and design

28 December 2026, engine at commit a76537d, the generated Rails 8.1 blog, one connection, a busy 12-core machine.
The prototype, the scripts and the raw numbers are in `~/.local/share/bor/out-lane` (see its `README.md`). Nothing in the
engine was changed for this.

## The answer

**A compiled lane does not make real pages clearly faster than CRuby with YJIT. Not as measured, and not at its best.**

- Translating every method the page runs into Blood, the way the brief describes (same frames as the interpreter, guards,
  exits at instruction boundaries), gives pages that are byte for byte the same and **slower**: 234 requests a second
  against 308 interpreted and 535 for YJIT. Single hot methods run at 0.95 times the interpreter's speed on average.
- The reason is not the generator. The engine runs 8.2 million machine instructions for one `/posts` request, YJIT runs
  2.9 million for the whole request, and the compiled build still runs 8.0 million. The interpreter's time is not in
  picking the next instruction: it is in what every instruction does to the engine's state (frames, the value stack,
  call sites, checked vectors). Compiled code that does the same things costs the same, and its 7.6 MB of machine code
  for 1,982 methods misses the instruction cache where the 112 KB interpreter loop does not.
- A lean calling protocol changes that. A hand-written model of it (a one-word frame record, arguments in registers, the
  same guards and safepoints) runs `fib(30)` in 21 ms against 105 interpreted, 72 for the generated code and 12 for YJIT.
- Even so, the page does not get past YJIT. 47% of a request's time is outside Ruby-level execution altogether
  (allocation, built-ins, hashes, C extensions, the collector). That part alone is 1.36 ms of CPU; YJIT's whole request
  is 1.50 ms. A lane with the lean protocol brings `/posts` to about 430 to 480 requests a second; YJIT does 520 to 535.

**What would beat YJIT:** the lean protocol in the runtime first (it speeds the interpreter too), then the runtime's own
cost per request cut by about 45%, then the lane. The order of work below starts with steps that pay without any lane.

## What was measured

All of it on the same machine in the same hour, servers taking turns, medians of five rounds with the lowest and highest.
`base` is the unchanged engine. `noyjit` is CRuby 3.3.14 with YJIT kept off, `yjit` is CRuby with `--yjit`.

### 1. Where the steps are

Counted in a build with counters, 200 requests after warm-up (`results/census-*.summary.txt`).

| | /posts | /posts.json | /up |
|---|---:|---:|---:|
| Instructions of the engine per request | 51,398 | 41,292 | 25,181 |
| Methods and blocks that run | 1,775 | 1,540 | 980 |
| Methods holding 50% of the steps | 116 | 114 | 78 |
| holding 80% | 518 | 486 | 320 |
| holding 90% | 867 | 794 | 512 |
| holding 99% | 1,541 | 1,366 | 856 |
| Steps in the engine's own Ruby library | 34.9% | 36.6% | 38.3% |
| Steps in blocks | 14.1% | 12.5% | 13.3% |
| Steps in code that has a rescue or ensure | 16.5% | 15.7% | 15.9% |
| Calls from sites that see one class | 91.3% | 92.4% | 93.7% |
| two classes | 3.1% | 2.7% | 2.7% |
| five or more | 3.0% | 0.7% | 0 |

- **The profile is flat.** The hottest method has 3.6% of the steps, the hottest 15 have 20%. Compiling "the hot ones"
  means about a thousand methods for one page, not fifteen.
- By library on `/posts`: engine library 34.9%, Action Pack 14.4%, Active Support 13.2%, Action View 10.7%, Active
  Record 7.4%, Puma 5.9%, Rack 5.1%, the app itself 0.4%.
- The 50 hottest methods with their shares are in `results/census-posts.summary.txt`. The first ten: `Array#each` 3.6%,
  `Hash#each` 3.1%, a block in Puma's `str_headers` 1.4%, a block in `transform_keys!` 1.2%, `map` 1.2%, `dup` 1.2%,
  `Process.clock_gettime` 1.2%, its helper `__in_unit` 1.1%, `String#==` 1.0%, `__all` 1.0%.
- Instructions: 17.8% are sends, `super` and `yield`, 10.0% are `leave`, 13.6% read a local, 57% are already fused ones.
- Fused paths per request on `/posts`: of 4,683 plain sends 913 leave the inline path; operators miss their quick case
  633 times (`[]` 218 of 715, `<<` 102 of 221, `[]=` 53 of 229); 1,369 calls go through the general `apply`, 984 through
  the general call path; 553 environments and 488 late ones are made; 2,158 built-ins are called on the fast path.

### 2. What one request costs

Hardware counters, user mode, per `/posts` request (`pstat.sh`), and CPU time from the kernel's accounting (`cpu.sh`).

| | instructions | cycles | instruction-cache misses | iTLB misses | user CPU | requests/s |
|---|---:|---:|---:|---:|---:|---:|
| CRuby, YJIT off | 4.2 M | 9.2 M | 41,800 | 1,600 | 2.6 to 3.2 ms | 309 |
| CRuby with YJIT | 2.9 M | 5.5 M | 31,300 | 3,000 | 1.50 ms | 535 |
| engine, interpreter | 8.2 M | 13.0 M | 59,700 | 3,400 | 2.75 to 3.05 ms | 308 |
| engine, all 1,982 methods compiled | 8.0 M | 15.0 M | 96,100 | 11,700 | 3.57 ms | 234 |

The compiled row's counters are from version 1 of the prototype, its CPU time and requests from version 2; the two serve pages at the same speed.

The interpreter's time by kind of work, from `perf` (`results/shares.txt`):

| | share of time | share of instructions |
|---|---:|---:|
| The instruction loop | 38.0% | 44.6% |
| Calls, method lookup, frames, environments | 15.2% | 13.9% |
| Memory: allocator, buffers, drops, libc | 12.6% | 12.4% |
| Other built-ins | 11.1% | 9.3% |
| Hashes and maps | 7.9% | 6.3% |
| C extensions and the C API | 5.4% | |
| The collector | 3.9% | |
| Strings | 3.4% | 4.0% |
| Regexp | 2.4% | |

The loop runs 3.6 million instructions for 51,398 steps: **71 machine instructions for each engine instruction**. On
`fib` it is about 50, and one `fib` call costs 516 instructions against 318 in CRuby's interpreter and about 100 in YJIT.

### 3. Single methods

26 real hot methods of the page, called alone in a loop (`t/methods.rb`, nanoseconds per call less the empty loop).
Compiled means the method and everything it calls from the page's set. Full table: `results/final-methods.md`.

| | interpreter | compiled | CRuby | YJIT | interpreter ÷ compiled | interpreter ÷ YJIT |
|---|---:|---:|---:|---:|---:|---:|
| `Array#each`, 8 elements, block | 710 | 775 | 359 | 250 | 0.92 | 2.85 |
| `Hash#each`, 4 pairs | 752 | 724 | 238 | 174 | 1.04 | 4.31 |
| `Object#dup` | 460 | 442 | 148 | 128 | 1.04 | 3.58 |
| `Process.clock_gettime` | 1,376 | 1,266 | 53 | 37 | 1.09 | 37.1 |
| `String#blank?` (has a rescue) | 312 | 286 | 194 | 146 | 1.09 | 2.13 |
| `ERB::Util.html_escape` | 1,108 | 1,068 | 667 | 507 | 1.04 | 2.19 |
| `HashWithIndifferentAccess#[]=` (keywords) | 332 | 342 | 213 | 75 | 0.97 | 4.43 |
| `run_callbacks`, 2 callbacks (blocks, ensure) | 3,745 | 3,873 | 1,665 | 1,059 | 0.97 | 3.54 |
| `Notifications.instrument` (rescue, ensure, yield) | 8,630 | 8,294 | 3,161 | 2,063 | 1.04 | 4.18 |
| `Rack::Request#get_header` | 185 | 187 | 114 | 96 | 0.99 | 1.93 |
| `Rack::Headers#[]=` | 410 | 472 | 250 | 208 | 0.87 | 1.97 |
| `xor_byte_strings`, 32 bytes | 3,398 | 8,117 | 2,712 | 817 | 0.42 | 4.16 |
| `ActionDispatch::Request.new` (instance variables) | 903 | 783 | 703 | 416 | 1.15 | 2.17 |
| `content_tag` with 3 options (string building) | 12,133 | 11,055 | 6,588 | 4,566 | 1.10 | 2.66 |
| `OutputBuffer#<<` | 4,235 | 4,245 | 1,109 | 686 | 1.00 | 6.17 |
| Attribute read `post.title` | 303 | 290 | 174 | 52 | 1.04 | 5.79 |
| `Post.all.to_a` | 174,840 | 206,299 | 94,136 | 40,585 | 0.85 | 4.31 |
| **Geometric mean of all 25** | | | | | **0.95** | **3.68** |

- Compiled is between 0.42 and 1.15 times the interpreter. `xor_byte_strings` is slower because one of the
  interpreter's inline paths (`Integer#^`) was not carried over.
- **Called alone, these methods are 2.15 times slower on the engine's interpreter than on CRuby's, and 3.7 times slower
  than with YJIT.** The page ties with CRuby's interpreter all the same (2.9 ms of CPU a request on both); I did not find
  where CRuby loses the difference.
- `fib(30)`, six runs each: interpreter 103 to 111 ms, generated code 72 to 75, CRuby 71 to 73, YJIT 11.9 to 12.2, the
  lean model 20.8 to 23.8. Hand-written Blood without frames or guards was 4.7 to 6.4.

### 4. Whole pages, every method of the page compiled

| | /posts | /posts.json | /up |
|---|---:|---:|---:|
| engine, interpreter | 308 (286 to 316) | 382 (360 to 391) | 629 (609 to 636) |
| engine, compiled, direct calls (version 2) | 234 (219 to 251) | 301 (272 to 307) | 488 (486 to 493) |
| CRuby, YJIT off | 309 (292 to 325) | 395 (381 to 420) | 650 (639 to 673) |
| CRuby with YJIT | 535 (477 to 590) | 662 (648 to 736) | 1,224 (1,206 to 1,325) |

- 1,982 of 1,989 methods and blocks were translated by the generator (the other 7 are rescue and ensure bodies).
- Per request (counted on version 1): 588 entries from the interpreter, 4,166 calls from compiled code into compiled
  code, 373 nested interpreter runs, no exits.
- `/up`, `/posts`, `/posts.json`, `/posts/new` and the 404 of `/posts/1` (an exception through compiled frames) are
  byte for byte the same as on the interpreter.
- Version 1 (results pushed on the stack, every call through the general helper) gave 236 to 238 on `/posts`. Direct
  calls and results in registers changed nothing: the call path was not the loss.
- The engine's 67 test files with the lane on: 66 the same as CRuby, one line differs (`test/dispatch.rb`, a missing
  `eql?` call in `uniq`). Without the lane all 67 are the same.

### 5. Build time and size

| | time | compiler memory | machine code |
|---|---:|---:|---:|
| The engine alone | 113 to 170 s | 1.6 GB | |
| With 1,982 generated methods (181,000 lines of Blood) | 272 to 313 s | 3.1 to 5.1 GB | 7.6 MB, 3.8 KB a method |

Those methods are 379 KB of bytecode, so the machine code is 20 times its size. Moving the helpers out of line took
off 2%.

## What a fully compiled page reaches

From the measured shares on `/posts`, with 2.9 ms of user CPU, 0.17 ms of system time and 0.25 ms for the client per
request:

| | Ruby-level work (loop and calls) | the rest | requests/s |
|---|---:|---:|---:|
| Today, interpreter | 1.54 ms | 1.36 ms | 308 |
| Compiled on today's frames (measured) | 2.2 ms | 1.36 ms | 234 |
| Lean protocol, 3 times cheaper | 0.51 ms | 1.36 ms | about 435 |
| Lean protocol, 5 times cheaper (what `fib` gets) | 0.31 ms | 1.36 ms | about 480 |
| Ruby-level work free | 0 | 1.36 ms | about 560 |
| CRuby with YJIT (measured) | | | 520 to 535 |
| To be 20% above YJIT | 0.45 ms | 0.75 ms | 620 |

- Three to five times is the range to expect: five is the model on code that is nothing but calls and integers; real
  methods spend part of their Ruby-level time in polymorphic sites, keyword binding, blocks and procs.
- What is left when everything is compiled is the rest: memory 0.37 ms, built-ins 0.32, hashes and maps 0.23,
  C extensions 0.16, the collector 0.11, strings 0.10, regexp 0.07.
- On large apps the lane counts for less, not more. Shopify reports YJIT 15% faster than the interpreter on its
  storefront code, where the same YJIT is 65% faster on railsbench: big apps spend more of their time in the runtime.

## The ways compared

**A. Bytecode to Blood, compiled by `blood`.** Built and measured here. It is correct by construction and gains nothing
while it shares the interpreter's frames. With a lean protocol it reaches about 0.6 of YJIT's speed on calls (the
model). Its cost is the limit: 0.09 s, and 3.8 KB of code, for each method. 10,000 methods are 15 minutes and 38 MB;
150,000 methods are four hours and 570 MB, in units of about 2,000 because one unit of that size already needs 5 GB.
So A is for a chosen set, never for everything.

**B. Our own back end from templates.** Fast enough to compile everything (copy-and-patch compiles two orders of
magnitude faster than LLVM at -O0), and no gain by itself: the templates would be the interpreter's instruction bodies,
which is what version 1 runs. CPython's copy-and-patch JIT is "about as fast as the existing specializing interpreter".
A template compiler pays only with templates for the lean protocol, and then it must write machine code that reads
Blood's vectors directly, for x86-64 and arm64: two back ends of a few thousand lines each, plus a way to get
position-independent templates out of `blood`, which it does not offer today. That is the largest risk of all the ways.

**C. B for everything and A for the hot part.** Right in shape, wrong as a first step, for the two reasons above.

What the others measured:

| | What they did | Result |
|---|---|---|
| YJIT 3.3 | Lazy, per-block machine code | railsbench 65% over the interpreter; Shopify's storefront 15% |
| ZJIT | Method compiler with SSA | "faster than the interpreter, but not yet as fast as YJIT" |
| Sorbet compiler | Typed Ruby through LLVM to shared objects, calls the VM for the rest | 22 to 170% over the interpreter on Stripe's API traffic |
| CPython's JIT (PEP 744) | Copy-and-patch from the interpreter's own bodies | about equal to the interpreter; 10 to 20% more memory |
| Copy-and-patch (Xu, Kjolstad) | Templates made by Clang | 100 times faster to compile than LLVM -O0, code 14% faster than -O0's |
| HHVM | Whole program known ahead; JIT profile carried between servers | warm-up loss down 54.9%, steady state up 5.4% |
| Android baseline profiles | Ahead-of-time code for a recorded profile | about 30% from first launch |
| GraalVM native image | Ahead of time with a profile | Oracle: up to 15% above the JIT with a profile, below it without |

Every one of them that beats its interpreter by much does it by type-specialised code that keeps values in registers and
calls directly. None gains from removing dispatch alone. And the ahead-of-time ones that match a JIT need a profile.

## The design

The prototype settles how compiled code and the interpreter live together. This part worked on real pages at the first
build and should be kept whatever generates the code.

**What is compiled when.**
- When the engine is built: its own Ruby library (`lib/*.rb`), 35 to 38% of the steps of every page, the same for
  every app. Compiled with `blood`, with the engine.
- At deploy (`bor build`): the methods a recorded profile shows, from the app, Rails and gems. The profile comes from
  the app's own tests or from a short run of recorded requests in the build.
- Never: code made while running (`eval` strings that were not seen at build, `define_method` bodies are blocks and are
  compiled like any block). It stays in the interpreter, as does everything the profile did not show.

**Where the code is kept.** In the engine's binary for the library, and in one shared object beside the app's Bootsnap
cache for deploy-time code. A method is found by a digest of its bytecode with its name, path and line (the prototype
hashes name, path, line and instructions). The lookup happens once, when the method's code is first loaded, and costs
one hash. A method that was redefined, reloaded or patched by a gem has another digest and simply is not found.

**Bootsnap.** The digest is of the bytecode, which is what Bootsnap caches, so its cache and the compiled code agree by
content, not by file time. A cache miss compiles the source as now and then looks the digest up in the same way.

**Frames.** One invariant: *at every call, and at every instruction that can raise or run Ruby, the frame is a complete
interpreter frame*: its pc is stored, its locals and operand stack are in `vm.st` or its environment. Between such
points compiled code keeps values in registers. Everything below follows from this.

**Guards.** A call site keeps (method epoch, class). Compiled code checks both, as the interpreter's inline cache does,
and calls the target directly when they hold. Operators check the engine's "not redefined" flags. Instance variables and
constants use the caches the interpreter uses. A failed guard is not an exit: it takes the general call path and
goes on.

**Exits.** Compiled code leaves by writing its registers to the stack, storing the pc and calling the interpreter for the
rest of this frame. This is possible at every instruction boundary because compiled methods keep the plain instructions
in memory, unfused. The prototype exits for instructions it has no code for; in the three pages none was needed.

**Exceptions, `break`, `return` from a block, `throw`.** Compiled code does not catch. A failure passes up through
compiled activations, each leaving its frame as it is, to the nearest interpreter run, which unwinds by the catch
tables as today and goes on with the handler **in the interpreter**. Backtraces are right because every frame has its
pc. The cost is that frames an exception passes through stay interpreted until they return. Step 6 below takes `break`
and `return` aimed at a compiled frame back in place.

**Bindings and `eval`.** `binding`, `eval` and a block that captures move a frame's locals to the heap, as today.
Compiled code reads the frame's environment again after every call and uses the heap copy from then on.

**Collections.** They happen where the interpreter has them: at the entry of a compiled method and at each loop's back
edge, never inside a built-in. Before each, and before every call, live values are on `vm.st`. No stack maps and no
scanning of the machine stack are needed.

**Redefinition.** Defining a method, including a module, or redefining an operator moves the epoch; every site's guard
fails once and resolves again, to compiled code if the new target has any. Activations already running go on with the
code they started, exactly as in the interpreter.

**TracePoint, coverage, refinements.** Compiled code is not entered while a trace is on, for frames whose scope uses
refinements, or under coverage. Switching a trace on must also stop frames that are running compiled: they check one
flag after each call and exit (not in the prototype).

**Fibers and threads.** They have machine stacks of their own, so compiled code calling compiled code needs nothing new.
The depth limit must count compiled activations against the stack's size.

**Continuations.** Going back to a continuation already unwinds to the innermost shared interpreter run and puts the
saved frames in place. Saved frames of compiled activations are complete interpreter frames with a pc after a call, so
they go on in the interpreter.

**C extensions.** Unchanged: they are called as built-ins are.

**The lean protocol** (what the model measures, and the part that is not built):
- A frame record of one or two words (which code, pc; base) in place of the 104-byte `Frame`; the rest is filled in
  only when something asks (a block, a binding, an exception, a backtrace).
- Arguments stay where the caller put them on `vm.st`; the callee reads them once into registers and writes back
  what it changes.
- The result comes back in a register.
- One direct call per guarded site.

**Build time and size.**

| Methods | A, through `blood` | Templates (B), an estimate from the literature |
|---:|---|---|
| 1,982 (measured) | 3 minutes more than the engine, 5 GB, 7.6 MB of code | |
| 10,000 | 15 minutes in five units, 38 MB | seconds, about the same size |
| 150,000 | 4 hours, 570 MB: not acceptable | under a minute, 570 MB unless most is left to the interpreter |

For a large app the set has to be the profile's, about 10,000 methods, whichever way the code is made.

## Order of work

Each step makes pages faster by itself and has a test. The first three need no compiler.

1. **Make a call cheap in the runtime.** Slim frame record, results in registers inside the loop, no copy of the frame
   at each switch. Target: `fib(30)` under 60 ms interpreted (CRuby 72), 71 instructions a step down to 40.
   Test: all of `test/`, ruby/spec, `fib` and `/posts` before and after.
2. **Move the hottest library Ruby into Blood where it calls no block.** `Process.clock_gettime` and its helper are 2.2%
   of all steps of a page and 26 times slower than CRuby's; `dup`, `String#==`, `include?`, `end_with?` are next.
   Test: the specs of each, and the single-method table.
3. **Cut the rest of a request.** One allocation less per object (the vector inside each string, array and object),
   procs and environments for blocks that do not escape, the map probes in lookup. Target: 1.36 ms to 1.0 ms.
   Test: `/posts` and the counters per request.
4. **Compile the engine's library with the lean protocol**, when the engine is built: `each`, `map`, `all?` and the rest,
   with their blocks called directly. 35% of the steps, no deploy-time cost, the generator and runtime of the prototype
   with the new call sequence. Test: `test/` and ruby/spec with the lane on must be as with it off; the single-method table.
5. **Compile the profile's methods at deploy** (`bor build --profile`): the same generator, about a thousand methods a
   page, in units of 2,000. Test: the apps' own suites with the lane on; pages byte for byte; `/posts` against YJIT.
6. **Keep frames compiled across `break`, `return` and rescued exceptions**, and inline small callees and literal blocks
   where the profile shows one target. Test: counters of exits per request; the callbacks and notifications rows.

After step 3 the engine should pass CRuby's interpreter clearly; after step 5 it should be near YJIT. Decide before
step 4 on the numbers of steps 1 to 3: compiled code makes the same calls and uses the same runtime, so if those
targets are missed the lane will not pay either.

## Step 1, tried: a call cannot be made cheap by trimming the loop

28 December, 03:15, engine at 344a50a. Tools and builds are in `~/.local/share/bor/out-call` (`micro.sh`, `trace.sh`,
`trsum.py`, `trasm.py`, `pline.sh`, `plsum.py`). **Nothing was committed to the engine: nothing tried showed a gain.**

Machine instructions for one iteration of a loop inside a method, less the empty loop (`micro.sh`; the first column is
the empty loop itself):

| | loop | local copy | call, 2 args | `yield` | block that captures | `each`, 3 | keyword call | optional arg | `new` | `x + i` | `a[1]` | instance variable |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| engine | 213 | 77 | 464 | 788 | 987 | 2,899 | 644 | 517 | 1,352 | 74 | 142 | 159 |
| CRuby, YJIT off | 133 | 29 | 204 | 480 | 509 | 1,599 | 406 | 262 | 1,328 | 67 | 79 | 205 |
| YJIT | 27 | 4 | 59 | 105 | 110 | 1,260 | 60 | 60 | 1,014 | 12 | 36 | 58 |

What the instructions are, from an exact trace of the machine code that runs (`trace.sh` steps the engine in a debugger
and names the source line of every instruction):

- **Fetching and dispatching one engine instruction is 16 machine instructions**: 6 check that the code offset is inside
  the code vector, 2 load, 2 check the opcode's range, 6 decode and jump. On `/posts` this alone is 7.4% of all the
  instructions the process runs, 18% of the loop's.
- **Reading a local is 36**: the 16, a test whether the locals are on the stack or the heap, and a checked read and a
  checked push, each of which loads the vector's length and its pointer from memory again.
- **A call of plain Ruby code and its return are about 320**: the send 197 and the `leave` 129, dispatch included. The
  send: decode 7, refinements 2, the receiver from the stack 9, its class 12, the site's epoch and class 12, the jump on
  the kind of target 11, depth 5, extra locals 8, the frame's serial 5, the caller's pc 10, the site's fields 10, writing
  the 104-byte frame 35, the safepoint tests 10, the loop's own state for the new frame 25, dispatch 16. No piece is
  large. `fib` is 504 a call, five engine instructions of about 100 each.
- On `/posts` the loop is 41% of the process's instructions: dispatch 7.4, plain sends 4.2, the receiver's class 3.2,
  `leave` 2.0, instance variable reads 1.7, sends to self 1.6, sends with a block 1.3, constants 1.3, the rest under 1 each.

What was tried, on `fib` (504 instructions a call before):

| Change | Instructions a call | |
|---|---:|---|
| Four fields of the running frame in locals instead of a copy of all 16; the rest read from the frame | 518 | worse, undone |
| The call site read once into a local instead of field by field | 506 | the compiler had merged the reads already, undone |
| Profile-guided build (`blood build --pgo`), trained on `fib`, the micro kinds, the 26 methods and the three pages | 488 | `fib(30)` 113 to 100 ms; `/posts` 290 to 309 (median of five, busy machine) |

Why trimming does not work: the loop is one 112 KB function with about 30 values alive across every instruction, so
they live in memory, and every access to the stack, the frames or a site is a checked vector access that must load
the length and pointer again because any store may have changed them. The cost is in the form, spread evenly.
The targets of step 1 (`fib(30)` under 60 ms, 40 machine instructions a step) are **not reachable this way**.

What would lower it:

- **The profile-guided build**: 7 to 11% now, for a build flag and a recorded profile. It is the only gain found.
- **Fewer engine instructions.** Each pair fused saves about 28 (one dispatch, one push and pop). Worth about 1% of a
  request for each 5% of the steps removed.
- **Unchecked access to the stack and the code** inside the loop, with the stack top and code base held in registers.
  That is what makes the difference to CRuby's 204 and it is a decision about the language rule, not a trim.

What this changes for steps 4 to 6: the lean model's 21 ms came from a small function whose state is in registers,
and only compiled code has that form. So the cheap call arrives with step 4, not before it. But compiled code then
cannot share the interpreter's 104-byte frame at every call, as "The design" above says: it needs its own one-word
record, and interpreter frames made from it on demand (at an exit, an unwind, a backtrace, a binding, a collection).
That is more work and more risk than this document first said. Steps 2 and 3 keep their place and their value.

## Unchecked access, proof of concept: a quarter off `fib`, the page not shown

28 December, 04:10, engine at dce445a. Scripts and builds in `~/.local/share/bor/out-call` (`poc2.py` to `poc4.py` apply
the change to `run.blood`; `raw.blood` is the accessor file). **Nothing was committed to the engine**: the proof did not
pass the bar set for it (a quarter off `fib(30)` and 10% on `/posts`).

What was built: `std.ffi.load` and `std.ffi.store` in our fork of the standard library (a plain machine load and store;
the library's own `Ptr.read` is a call with a null test, 10 instructions); in the loop a stack base, stack pointer and
code pointer held in locals; every arm first makes the stack vector agree with the loop's stack pointer, and 25 arms have
an unchecked path before that. The tests that cannot change while only such paths run (refinements, the collector's
limit, the thread beat, the epoch) are made once after each call out instead of at every call and return.

| `fib`, machine instructions a call | |
|---|---:|
| Before | 504 |
| Stack and code unchecked for the six instructions `fib` uses | 440 |
| and the per-call tests made once after each call out | 383 |
| and 19 more arms converted (the page's most frequent) | 400 to 420 |

- `fib(30)` 91 to 100 ms against 104 to 115 on the same busy machine. The 72 test files of the engine give the same
  output as CRuby on the proof build.
- Frames and call sites were still checked vectors. Per call that leaves about 35 for writing the frame, 30 for copying
  it into the loop's locals on each switch, and 30 for the site.
- **`/posts` got worse, 9.2 million instructions a request against 7.9.** Every arm not yet converted pays for the
  hand-over (make the vector agree, read the pointers again), and the page spends most of its steps in such arms and
  in calls out. Doubling the hand-over on purpose added 0.45 million, so it does not explain all of the loss; the
  rest is the old arms compiling worse with nine more values alive in the function.
- The numbers move by 5 to 10% with changes that should not matter (383 became 420 by adding arms `fib` never
  runs). In one 112 KB function the compiler's choice of registers decides more than the source does.

What the proof says about the form of the loop:

- Unchecked access pays only when the whole loop is converted, so that no arm pays a hand-over, and when few values
  are alive. Both point away from one large function.
- **Blood does turn a call in tail position into a jump**, also for functions that can fail: a test of two functions
  calling each other three million deep runs in constant stack, and the machine code ends in `jmp`. So the loop can be
  written as one small function per instruction that ends by calling the next, with code pointer, stack pointer and
  locals base as arguments in registers. The language does not promise it; a test with a long straight-line method
  would guard it.
- That form, with the bases reserved once so they never move, is the one to build. It is a rewrite of the loop
  (about 150 arms, 2,000 lines), not a change to it, and should be proved on `fib` and `/posts` at about twenty
  instructions before the rest is moved.

## The loop as small functions: the proof passed, the conversion has begun

28 December, 06:30. Commits 935f687 and af8692b (engine), 49dda6c on the fork's `rails` branch (`std.ffi.load` and
`store`), 1e3fad5 (`ENGINE`). The new loop is in the engine, **off unless `BOR_GO` is set**; 44 of about 150
instructions have moved.

The form: `engine/loop.rb` writes `src/loop.blood`, one function for each instruction, each ending by calling the next.
A release build makes that call a jump, so code pointer, stack pointer, locals base, frame record and self are the
function's six arguments and stay in registers; the hot functions have no prologue and save nothing. A local read is
13 machine instructions with its dispatch (36 in the old loop). A call pushes a seven-word record and nothing else; the
interpreter's 104-byte frames are made from records only when something asks (a block that names its frame, a
safepoint, the old loop). Stack, code, call sites and literals are read through the accessors of `src/raw.blood`,
which test every address in builds that are not releases; those builds also use a loop-driven form, because without
optimisation the call is not a jump. `test/loop_jumps.rb` guards the jump form.

Machine instructions for one iteration (`micro.sh`), the programs of the proof never entering the old loop:

| | old loop | new loop | fewer by | CRuby | YJIT |
|---|---:|---:|---:|---:|---:|
| `fib`, one call | 510 | 247 | 2.1 | 281 | 67 |
| a method that yields 10 times to a block | 5,956 | 3,112 | 1.9 | 4,432 | 843 |
| attribute read and write | 458 | 233 | 2.0 | 258 | 138 |
| a method that reads an instance variable and adds | 513 | 259 | 2.0 | 238 | 66 |
| `while` over an array of 10, summing | 1,565 | 752 | 2.1 | 871 | 231 |
| string interpolation | 2,023 | 1,907 | 1.1 | 1,732 | 1,653 |

`fib(30)`: **53 ms** (51.7 to 53.6) against 108 to 137 in the old loop, 70 for CRuby and 12 for YJIT, same machine, same minute.

Checked: the engine's test files, also with `BOR_GC_LIMIT=500 BOR_GC_VERIFY=1`; ruby/spec language and core kernel,
proc, fiber, thread, exception and tracepoint (5,520 of 5,522); CRuby's test_proc, test_fiber, test_thread, test_call,
test_method, test_backtrace, test_settracefunc and test_iseq. Each gives the same result with the new loop on as with
it off, in the checked build and in the release build.

`/posts` today, with 44 instructions moved: **5,796 hand-overs to the old loop per request** out of about 51,000
steps. By instruction: plain sends to built-ins and to cached kinds not yet moved 775, `[]` on hashes 410, `nop` 347,
sends to self 315, the array loop's compare 285, a block's read of its parent's local 278, sends with a block 268,
qualified constants 248, `super` 160, and about thirty more under 150 each. The page is not faster yet and is not
expected to be until these have moved: each hand-over makes interpreter frames and enters the old loop.

Not done yet, in the order planned: calls of built-ins from the new loop (the largest class of hand-over); the
remaining instructions; blocks that capture and frames whose variables are on the heap; checking bytecode that comes
from outside before the loop trusts it (until then the loop stays behind `BOR_GO`); a mapping in place of the
fixed-capacity vectors for code and sites (the value stack stays a vector, since every built-in indexes it);
the old loop's removal; the profile-guided packaging.

## The conversion, part way: what the pages say

State on 28 December 2026, new loop on with `BOR_GO=1`, same build for both loops, per request after warm-up
(`count.sh`, 1,500 requests):

| Page | Old loop | New loop |
|---|---|---|
| /posts | 7.25 M instructions, 9.91 M cycles, 2.45 ms | 8.3 M, 11.2 M, 2.77 ms |
| /posts.json | 5.70 M, 7.57 M, 1.89 ms | 6.6 M, 8.7 M, 2.15 ms |
| /up | 3.54 M, 4.80 M, 1.19 ms | 4.1 M, 5.3 M, 1.30 ms |

`fib(30)` is 56 ms at 211 instructions a call (old loop 108 to 137 ms, about 500). So the new loop is twice as quick
where Ruby calls Ruby, and a seventh slower on a page. It stays off by default.

Where a request of /posts goes (profile by function, thousands of instructions):

- The old loop spends 3,040 in itself, out of 7,250. The other 4,200 are built-ins, the general call paths, hashes,
  strings and the collector, and are the same whichever loop runs. That part alone is more than all of YJIT's 2,940.
- The new loop spends 1,940 in its instruction functions (420 of them in the shared dispatcher, seven or eight
  instructions for each of about 55,000 bytecodes), 1,525 in the helpers around them, and 170 in the old loop for the
  625 instructions a request it still hands over.
- The helpers are the cost of having two kinds of frame. A request makes about 6,000 calls with the lean record alone,
  but 1,900 of those records get an interpreter frame after all because the method calls a built-in or does something
  the loop leaves out, 1,440 more frames are pushed by the slow paths and taken in, and 3,360 frames leave by the
  cold path. Making frames costs 226, taking them in and checking afterwards 225, the cold leave 143, bringing the
  stack vector's length up to date 73.

What this means: the lean record wins where frames are never looked at, and a page looks at more than half of them.
A loop of this form that kept one kind of frame would be the old loop again in other clothes. What is left to gain on a
page from the loop alone is the dispatch and the frame traffic, a few per cent at best once every helper is trimmed;
the larger part of a request is outside the loop.

Found by measuring, and fixed: the quick send gave up whenever any refinement existed anywhere in the process (the
blog has one), so every method call took the cold path; an instance variable's second cached class was not looked at;
sends to nil, symbols, true and false and the small built-in kinds took the general call. A function of the loop
that needs more than the three registers the calling convention leaves free saves and restores up to seven on every
instruction; the language has no function pointers that can be jumped through, so the dispatch stays a table in one
shared function or a copy in each.

## Where this ended (29 December 2026)

- **One kind of frame was tried too.** With the interpreter's own frame as the loop's only record (no second record,
  no making of frames, built-ins called on the frame as it is) /posts took 8.00 M instructions on the new loop against
  8.32 M before and 7.25 M on the old loop, and `fib(30)` went from 56 to 60 ms. The estimate for the finished form was
  about 7.6 M: level with the old loop at best. The work is kept as a patch outside the repository, not in it.
- **The second loop stays in the source, off.** It exists in test builds only: `BOR_GO` is not read in a package
  (`engine/package.sh` builds with `BOR_PACKAGE=1`), and its code is left out there. It is kept because the compiler
  prototype builds on its form.
- **The measure became cycles.** YJIT takes 1.3 M instructions off CRuby's page but 4.4 M cycles, by fewer data and
  branch misses. From the profile of /posts in cycles: the loop itself 37%, built-ins 17%, the general call path
  11%, the collector 6%. Calling a known built-in directly from an operator or a plain `super` took 1.2 to 1.7% of
  cycles off the three pages; my estimate for everything in the calls' part was 6 to 8%, about 9.3 M cycles on /posts
  from 10.0 M, with 7.5 M out of reach without compiled code. The chase after YJIT was ended on that.
- **A release is built with a profile** of the repository's own benchmarks (`engine/package.sh`): 3.5% fewer cycles
  on /posts and 6% on /posts.json against a plain build of the same source.

## What would make it fail

- **The runtime share does not come down.** Then the best case is level with YJIT and the lane is not worth its build
  time. This is the main risk, and it is outside the lane.
- **The lean protocol is slower in real methods than in the model.** The model has no polymorphic sites, no keywords,
  no blocks. If real methods gain 2 times instead of 3 to 5, `/posts` ends near 400.
- **Code size.** 3.8 KB a method cost 60% more instruction-cache misses and 3.4 times the iTLB misses on a page that
  touches a thousand methods once or twice each. Code must be about a quarter of that, or only the methods that
  repeat within a request should be compiled.
- **Build memory and time** on the user's machine or in Docker: 5 GB for 2,000 methods today.
- **Exactness.** One difference in 67 test files already, in a path nobody would have guessed. The lane needs the whole
  of ruby/spec and the apps' suites run with it on, before every commit, from step 4.
- **Exits that loop.** A frame that exits at an entry point must not be handed back to compiled code at once; the
  prototype marks it. Every new kind of exit needs the same care.
- **Two back ends**, if templates are ever wanted: x86-64 and arm64 machine code that depends on Blood's layout of
  vectors, which the language does not promise.

## Found on the way

- `Process.clock_gettime` in the library takes 1.4 µs a call (CRuby 53 ns); with its helper it is 1,150 steps of a
  `/posts` request.
- `Hash#each`, `Object#dup`, `OutputBuffer#<<` and `Mime::Type` lookups are 3 to 4 times slower than on CRuby's interpreter.
- The engine runs twice the machine instructions of CRuby's interpreter for the same request (8.2 against 4.2 million).

## Sources

- YJIT 3.3: railsatscale.com/2023-12-04-ruby-3-3-s-yjit-faster-while-using-less-memory, and
  railsatscale.com/2023-09-18-ruby-3-3-s-yjit-runs-shopify-s-production-code-15-faster
- ZJIT: railsatscale.com/2025-12-24-launch-zjit
- Sorbet compiler: sorbet.org/blog/2021/07/30/open-sourcing-sorbet-compiler
- CPython's JIT: peps.python.org/pep-0744
- Copy-and-patch: arxiv.org/abs/2011.13127
- HHVM: docs.hhvm.com/hhvm/advanced-usage/repo-authoritative; Ottoni and Liu, "HHVM Jump-Start", CGO 2021
- Android baseline profiles: developer.android.com/topic/performance/baselineprofiles/overview
- GraalVM native image with profiles: Oracle's GraalVM comparison (2021) and the GraalVM blog on profile-guided optimisation
- Not found in what I read: a production figure for Cinder's Static Python, and Dart's AOT against its JIT.
