# Sourced by dev.sh and spec.sh. With BOR_MINE set (files or globs under engine/), work from the last commit plus those
# files only, in BOR_OUT/tree, so that people sharing one checkout do not break each other's builds.
if [ -n "$BOR_MINE" ]; then
  tree="${BOR_OUT:?set BOR_OUT too}/tree"; fresh="$BOR_OUT/fresh"
  rm -rf "$fresh"; mkdir -p "$fresh" "$tree"
  git -C .. archive "${BOR_TREE:-HEAD}:engine" | tar x -C "$fresh" || exit 1
  # Unquoted on purpose: the globs open here.
  for mine in $BOR_MINE; do
    [ "$mine" = - ] && continue
    if [ -e "$mine" ]; then mkdir -p "$fresh/$(dirname "$mine")"; cp -r "$mine" "$fresh/$(dirname "$mine")/"; else rm -f "$fresh/$mine"; fi
  done
  rsync -rc --delete --exclude .blood --exclude build --exclude src/natives.blood --exclude src/loop.blood --exclude src/raw_mode.blood "$fresh/" "$tree/" || exit 1
  export BOR_MINE= BOR_TREE=
  exec sh "$tree/$(basename "$0")" "$@"
fi
