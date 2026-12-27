#!/bin/sh
# Builds the C API library, which extensions find their functions in, next to the engine. Usage: capi_build.sh OUT_DIR
cd "$(dirname "$0")" || exit 1
arch=${BOR_ARCHHDR:-$HOME/.local/share/mise/installs/ruby/3.3.14/include/ruby-3.3.0/x86_64-linux}
o="$1/capi"; mkdir -p "$o"
flags="-std=gnu11 -O2 -g -fPIC -Wall -Wno-unused-parameter -Wno-unused-function -Wno-nonnull-compare -Wno-misleading-indentation ${BOR_CAPI_FLAGS}"
pids=
for f in c/capi_core.c c/capi_text.c c/capi_values.c c/capi_system.c c/capi_mode.c c/ruby_memory_view.c c/capi_missing.c; do
  [ -f "$f" ] || continue
  ${CC:-gcc} $flags -Iinclude -I"$arch" -c "$f" -o "$o/$(basename "$f" .c).o" & pids="$pids $!"
done
for f in c/ruby_st.c vendor/ruby/regenc.c vendor/ruby/enc/ascii.c; do
  ${CC:-gcc} -O2 -fPIC -w -DRUBY -Ic/include -Ivendor/ruby/include -Ivendor/ruby -Ic -c "$f" -o "$o/$(basename "$f" .c).o" & pids="$pids $!"
done
for p in $pids; do wait "$p" || bad=1; done
[ -z "$bad" ] || exit 1
${CC:-gcc} -shared -o "$1/bor_capi.so.new" "$o"/*.o -lm -ldl -lpthread -lpthread && mv "$1/bor_capi.so.new" "$1/bor_capi.so"
