#!/bin/bash
# lab.sh APP FILE [OUT]: the cases of FILE compiled and run, beside CRuby. APP is any Rails app with its bundle installed
# (test/apps/club). Needs `blood` on the PATH or in BLOOD. Prints the lines that differ and a count.
set -e
here=$(cd "$(dirname "$0")" && pwd); file=$(realpath "$2"); out=${3:-${TMPDIR:-/tmp}/bor-lab}; blood=${BLOOD:-blood}
[ -f "$file" ] || { echo "no such file: $2"; exit 1; }
app=$(realpath "$1"); mkdir -p "$out"; rm -f "$out/lab" "$out/got.txt" "$out/app.blood"
(cd "$1" && ruby -W0 -rbundler/setup "$here/lab.rb" "$file" "$out/app.blood" 2> "$out/refused.txt" | grep -v '^{' || true)
cd "$out"; grep -q front\. app.blood || rm -f front*.blood
[ -f package.lock ] && cmp -s package.blood .pb || "$blood" pkg lock | tail -1; cp package.blood .pb
"$blood" check --all-errors 2>&1 | grep -v '^ *hint' | head -${L:-40}
"$blood" build ${MODE:---release} -o lab 2>&1 | grep -v '^ok' | tail -20 || true
[ -x ./lab ] || { echo "the program was not built"; exit 1; }
./lab > got.txt
(cd "$app" && ruby -W0 -rbundler/setup -e 'require "active_support/all"; load ARGV.shift' "$here/lab_want.rb" "$file") > want.txt
n=$(wc -l < want.txt); r=$(grep -c ' refused$' got.txt || true)
d=$(paste -d'\n' want.txt got.txt | awk 'NR%2{w=$0;next} $0!=w && $0!~/ refused$/{print "want " w "\n got " $0; n++} END{exit n>250?250:n}' ; echo "rc=$?")
echo "$d" | grep -v '^rc=' | head -${SHOW:-40}
echo "$n cases, $r refused, $(echo "$d" | grep -c '^ got') different"
