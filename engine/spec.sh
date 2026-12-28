#!/bin/sh
# Run ruby/spec files on the engine and on CRuby. Usage: spec.sh [-v] core/array/push core/integer ...
# Prints what passes on CRuby and fails here. -v adds the reason for each. BOR_JOBS files run at once.
# BOR_COMMAND=1: with the engine as the ruby command, RubyGems and all, just as CRuby is run (needs cmd.img, made by pack.rb --command).
cd "$(dirname "$0")" || exit 1
. ./snapshot.sh
export BOR_OUT="${BOR_OUT:-$HOME/.local/share/bor/out}"
export BOR_SPECS="${BOR_SPECS:-$HOME/.local/share/bor/ref/ruby-spec}"
export BOR_RUBY="${BOR_RUBY:-$HOME/.local/share/mise/installs/ruby/3.3.14/bin/ruby}"

export BOR_EXE="$PWD/spec/exe"
# CRuby finds the gems it comes with through RubyGems, which the engine is run without here.
if [ -z "$BOR_GEMS" ]; then
  export BOR_GEMS=$("$BOR_RUBY" --disable-gems -rrbconfig -e 'd = "#{RbConfig::CONFIG["rubylibprefix"]}/gems/#{RbConfig::CONFIG["ruby_version"]}/gems"
    puts %w[rexml rss net-ftp net-imap net-pop net-smtp net-protocol matrix prime racc test-unit].filter_map { |g| Dir["#{d}/#{g}-[0-9]*/lib"].max_by { |p| p[/-([\d.]+)\/lib/, 1].split(".").map(&:to_i) } }.join(":")')
fi

if [ "$1" = --one ]; then
  f=$2; short=${f#"$BOR_SPECS"/}; t=$(mktemp -d "$BOR_OUT/spec.XXXXXX"); trap 'rm -rf "$t"' EXIT; export BOR_TMP="$t"
  [ -n "$BOR_COMMAND" ] || "$BOR_RUBY" -W0 spec/pack.rb "$t/img" "$f" 2> "$t/pack" || { echo "!! $short: cannot pack: $(head -1 "$t/pack")"; echo "#0 0 0"; exit; }
  (cd "$t" && timeout -k 1 20 "$BOR_RUBY" -W0 -r "$OLDPWD/spec/ruby.rb" "$f" 2> /dev/null | grep -a '^ok ' | LC_ALL=C sort -u > want)
  if [ -n "$BOR_COMMAND" ]; then (cd "$t" && timeout -k 1 "${BOR_LIMIT:-60}" "$BOR_OUT/rb" "$BOR_OUT/cmd.img" ruby -W0 -r "$OLDPWD/spec/ruby.rb" "$f" 2> err > all; echo $? > code)
  else (cd "$t" && RUBYLIB="$BOR_GEMS" timeout -k 1 "${BOR_LIMIT:-20}" "$BOR_OUT/rb" img "$f" 2> err > all; echo $? > code); fi
  grep -a '^ok ' "$t/all" | LC_ALL=C sort -u > "$t/got"
  want=$(wc -l < "$t/want"); both=$(LC_ALL=C comm -12 "$t/want" "$t/got" 2> /dev/null | wc -l)
  if [ "$want" = "$both" ]; then echo "#$both $want 1"; exit; fi
  # Written in one go, so that files running side by side do not mix their lines.
  text="$short: $both of $want$([ "$(cat "$t/code")" -gt 1 ] && echo " (exit $(cat "$t/code"))")"
  if [ -n "$BOR_VERBOSE" ]; then
    text="$text
$(LC_ALL=C comm -23 "$t/want" "$t/got" 2> /dev/null | cut -c1-200 | head -20)
$(head -"${LINES_MAX:-30}" "$t/err" | cut -c1-300)"
  fi
  printf '%s\n#%s %s 0\n' "$text" "$both" "$want"
  exit
fi

export LC_ALL=C.UTF-8
[ "$1" = -v ] && { export BOR_VERBOSE=1; shift; }
for name; do
  if [ -d "$BOR_SPECS/$name" ]; then ls "$BOR_SPECS/$name"/*_spec.rb; else echo "$BOR_SPECS/${name%_spec.rb}_spec.rb"; fi
done | xargs -P "${BOR_JOBS:-4}" -n 1 ./spec.sh --one |
  awk '/^#[0-9]+ [0-9]+ [01]$/ { sub("#", "", $1); good += $1; all += $2; whole += $3; n++; next } { print }
       END { print good + 0 " of " all + 0 " examples, " whole + 0 " of " n + 0 " files complete" }'
