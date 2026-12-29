# C extensions

Gems written in C are compiled unchanged, against our copy of Ruby's headers, and `require "x.so"` loads them.

```
x.so ──► bor_capi.so (c/capi_*.c) ──► bor_api, one function ──► src/capi.blood
  ▲                                                                 │
  └────────────── c/capi_host.c ◄── Vm.into_c ◄─────────────────────┘
```

| Part | What it is |
|---|---|
| `engine/include/` | The public headers of CRuby 3.3.14, with its notices, `COPYING` and `BSDL`. Changed only where a macro looks into CRuby's memory. `config.h` stays CRuby's own. |
| `engine/c/capi_*.c` | The C API, built into `bor_capi.so` by `capi_build.sh`. It lies beside the engine, or where `BOR_CAPI` says. It is a library of its own because our linker flags cannot make an executable offer functions to what it loads. |
| `engine/c/capi_host.c` | The executable's side: loading, going into C, finding values on C stacks. |
| `engine/src/capi.blood` | What the C API asks of the engine. `capi.rb` numbers each function under a `/// c: NAME` line. |
| `engine/c/capi_missing.c` | Every function that the headers declare and we do not have. Calling one raises `NotImplementedError` with its name. Written by `capi_missing.rb`. |

`extensions.rb` compiles Ruby's own extensions and those of gems.

A file built for CRuby is refused with `LoadError: incompatible library version`: our `ruby.h` leaves a symbol, `bor_abi_1`, in every file, and only files with it may run.

## Values

A `VALUE` is the engine's own value: a number, an inline float, or a kind and a slot. **It is not an address.** `nil`, `true` and `false` have other bits than in CRuby, and the headers know them. An `ID` is the engine's symbol number plus 256, and a one-character operator is its character.

| Macro | What it gives |
|---|---|
| `RSTRING_PTR`, `RSTRING_LEN` | The engine's own buffer, not a copy. A NUL follows it. |
| `RARRAY_CONST_PTR`, `RARRAY_LEN`, `RARRAY_AREF` | The same for an array. |
| `RTYPEDDATA`, `RDATA`, `DATA_PTR` | The record C made. It keeps its address for life. |
| `RBASIC(v)`, `RSTRING(v)` and the like | For a C object its record, else a copy of what CRuby would show, good until 64 more are asked for. Changes to `flags` take effect when C returns. Other changes are lost. |

**Strings.** The buffer stays where it is until the string grows, as in CRuby. Writing needs `rb_str_modify` first, and `rb_str_set_len` after writing past the end.

**Direct reads.** Lengths, addresses, classes and array slots are read from the engine's memory without a call. The compiler decides what a record looks like, so the library finds out at the start: `Vm.capi_learn` sets one field at a time and C looks where the bytes changed. If any answer is not the only one, C asks the engine each time. `BOR_CAPI_ASK=1` forces that, to compare.

## Going in and out

The engine's state never moves while C runs. `Vm.into_c` is the one way in and passes C an address inside the state. `bor_api` is the one way back and works on the same state.

**Errors.** An error in the engine comes back as a special number. The library then jumps (`longjmp`) to the innermost entry into C, over C frames only, never over the engine's. `rb_protect`, `rb_rescue2`, `rb_ensure`, `break` and `throw` all work that way. C++ destructors between the two are skipped, as in CRuby.

**Methods from C** have their own kind (`How.Ext`). They run as built-ins do and count as the program's own, so `method_missing`, `==` or `each` from C are not mistaken for the engine's.

**Threads.** Ruby threads are green. Each has its own machine stack, so C may be in the middle of something on several.

| `rb_thread_call_without_gvl` | What happens |
|---|---|
| Other Ruby threads exist | The function runs on a helper, a machine thread. The Ruby thread waits and the others go on. |
| No others | It runs in place. After a signal, a watcher calls its unblock function. |
| No others, no unblock function | It runs in place. A signal waits until it is done. |

API calls from a helper are passed to the engine's thread, since some extensions read a string's length without the lock.

## Garbage

The collector marks and sweeps, and **no value ever changes**, so `dcompact` is never called and `rb_gc_location` returns what it was given.

What C holds is found by looking at the C stacks and registers for anything that could be a value, for every live strand. `RB_GC_GUARD` works as usual. Values in memory from `malloc` are not seen, as in CRuby: they need a mark function, `rb_gc_register_address` or `rb_gc_register_mark_object`.

A collection may start at any API call, but never while a mark function runs. Mark functions may ask things and must not make objects. Free functions run after the sweep, and at the end of the program for what is left. Write barriers do nothing.

## Where a gem's assumptions can break

- It treats a `VALUE` as an address: `(struct RString *)v`, or a test of its own bits.
- It keeps the result of `RBASIC`, `RSTRING` or `RARRAY` and writes to it, or changes `RFILE(io)->fptr`.
- It includes CRuby's internal headers (`internal.h`, `vm_core.h`).
- It keeps something per machine thread between a function without the lock and the code after it: that function may have run on another machine thread. The errors OpenSSL queues are such a thing.
- It defines encodings of its own (`rb_define_dummy_encoding`, `rb_enc_alias`): not supported.
- It uses `rb_big_new` and fills the digits itself: not supported.
- It wants a hidden object (`rb_obj_hide`, `rb_str_tmp_new`): the object works but is not hidden from `ObjectSpace`.
- `rb_debug_inspector_frame_iseq_get` returns nil.

## Tests

| Command | What it compares with CRuby |
|---|---|
| `test/capi/run.sh [NAME]` | Our own extensions, also with a collection at every chance. `lifetime` holds pointers and values over collections, locks strings, chains data objects, and sleeps in C while the process forks and takes signals |
| `test/capi/spec.sh [-v] [NAME]` | ruby-spec's `optional/capi` |
| `test/capi/gems.sh [NAME]` | Programs on real gems. `pg` starts a server of its own, on a socket |

`BOR_CAPI_FLAGS=-DBOR_COUNT capi_build.sh OUT` makes a library that prints how often each operation was asked for.

The C side can be run under the address sanitizer: build the library with `BOR_CAPI_FLAGS="-fsanitize=address
-fno-omit-frame-pointer"`, the extension with the same flags, and start the engine with `LD_PRELOAD` of `libasan.so`
and `ASAN_OPTIONS=detect_leaks=0`. It holds for one thread only: the sanitizer cannot follow the engine's switch
between its own stacks and reports the first one as an overflow.
