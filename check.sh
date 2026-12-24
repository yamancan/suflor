#!/bin/sh
# Builds the checks and runs them side by side. Silent, no internet, no key, nothing on screen. Ends with 1 when anything is wrong.
cd "$(dirname "$0")"
O=$(mktemp -d); trap 'rm -r "${O:?}"' EXIT; trap 'kill $(jobs -p) 2>/dev/null; exit 1' INT TERM
xcrun swift-format lint --strict --recursive --parallel Sources 2> "$O/style" || { sort -u "$O/style" | head -20; echo "style: run  xcrun swift-format format -i -r -p Sources"; exit 1; }
./build.sh checks > "$O/build" 2>&1 || { cat "$O/build"; exit 1; }
if grep -E '(warning|error):' "$O/build"; then exit 1; fi
B=SuflorChecks.app/Contents/MacOS/Suflor; ALL=${*:-parts sources turns brief call meeting hear}
for c in $ALL; do $B --$c > "$O/$c" 2>"$O/$c.log" || { echo "FAIL $c ended before its time"; tail -3 "$O/$c.log" | sed "s/^/FAIL   /"; } >> "$O/$c" & done; wait
bad=0
for c in $ALL; do
    echo "$c: $(grep -c ^PASS "$O/$c") ok, $(grep -c ^FAIL "$O/$c") failed"
    grep -q ^PASS "$O/$c" || bad=1
    if grep ^FAIL "$O/$c"; then bad=1; fi
done
exit $bad
