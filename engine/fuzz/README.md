# Differential Fuzzer for the New Instruction Loop (`BOR_GO=1`)

Adversarial differential tester comparing CRuby 3.3.14, the engine's old loop (`BOR_GO=0`), and the new loop (`BOR_GO=1`) on both checked (`RAW_CHECK=true`) and release (`JUMPS=true`) builds.

## Files

- `gen.rb` — deterministic seeded generator of terminating Ruby programs covering parameters/arguments, blocks/procs/lambdas/numbered params, non-local jumps (`break`/`next`/`redo`/`return`/`throw`), `rescue`/`ensure`/`retry`, `while`/`until`, `case`/`when` (including jump tables) and pattern matching, multiple assignment/splats/op-assign/`&.`, vars/constants/ivars/freeze/`remove_instance_variable`, `define_method`/`method_missing`/`super`/`prepend`/`refine`/singleton classes, `TracePoint`, Fixnum overflow, core subclasses, mid-run BOP redefinition, `binding`/`eval` local mutation, `Fiber`/`Enumerator`/`Thread`/`callcc`, collections, deep recursion (`SystemStackError`), and `GC.start`.
- `seeds.rb` — harvests self-contained snippets from `ruby/spec/language/` and CRuby's `test/ruby/test_{syntax,parse,eval,proc,method,super,assignment,case,pattern_matching,whileuntil,refinement,exception,fiber,enumerator,beginendblock}.rb` and mutates them (operator/literal swaps, cache-warming loops, blocks/binding/fibers/threads/recursion/ensure/TracePoint, mid-loop redefinition).
- `gen_batch.rb` — generates length-prefixed batches mixing `FuzzGen` and `SeedPool` programs in a single Ruby start.
- `batch_worker.rb` — runs hundreds of programs per process start inside isolated `Module.new` scopes (`mod.extend(mod)`), capturing stdout, exceptions, normalized backtraces, and process RSS.
- `run.py` — orchestrator: generates batches + solo destructive tests, runs them across all targets (with periodic `BOR_GC_LIMIT=500` / `BOR_GC_VERIFY=1`), watches crashes, >10 s hangs, and RSS growth, confirms every diff standalone, and automatically delta-debug shrinks failures to minimal reproducers.
- `soak.rb` — per-feature memory soak running 27 language/runtime categories alone in a loop (default `N=2000`, `GC.start` + RSS every 500) on both CRuby and Blood-on-Rails, printing a comparison table.

## Usage

Differential fuzzer:

```sh
python3 engine/fuzz/run.py \
  --cruby ~/.local/share/mise/installs/ruby/3.3.14/bin/ruby \
  --checked ~/.local/share/bor/out-neon/fuzz_checked/bin/ruby \
  --release ~/.local/share/bor/out-neon/fuzz_release/bin/ruby \
  --out-dir ~/.local/share/bor/out-neon/fuzz_runs \
  --target 200000 \
  --batch-size 200
```

Per-feature memory soak:

```sh
ruby engine/fuzz/soak.rb \
  --cruby ~/.local/share/mise/installs/ruby/3.3.14/bin/ruby \
  --engine ~/.local/share/bor/out-neon/fuzz_release/bin/ruby \
  --n 2000
```
