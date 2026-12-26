#!/usr/bin/env bash
set -euo pipefail
# Round-trip test for manifest_escape() as defined in install.sh (algorithm copy).
# Does not source install.sh (install.sh has top-level side effects).

manifest_escape() {
  local v="${1-}"
  v=${v//\\/\\\\}
  v=${v//$'\t'/\\t}
  v=${v//$'\n'/\\n}
  v=${v//$'\r'/\\r}
  printf '%s' "$v"
}

manifest_unescape() {
  # Decode the escape scheme using python for exactness.
  python3 - "$1" <<'PY'
import sys
v = sys.argv[1]
out=[]; i=0
while i < len(v):
    c=v[i]
    if c=='\\' and i+1 < len(v):
        n=v[i+1]
        if n=='t': out.append('\t'); i+=2; continue
        if n=='n': out.append('\n'); i+=2; continue
        if n=='r': out.append('\r'); i+=2; continue
        if n=='\\': out.append('\\'); i+=2; continue
        out.append(c); out.append(n); i+=2; continue
    out.append(c); i+=1
print(''.join(out), end='')
PY
}

fail=0
check() {
  local name="$1" input="$2"
  local enc dec
  enc="$(manifest_escape "$input")"
  dec="$(manifest_unescape "$enc")"
  if [[ "$dec" == "$input" ]]; then
    printf 'OK  %s\n' "$name"
  else
    printf 'FAIL %s\n' "$name" >&2
    fail=1
  fi
}

check "tab" $'a\tb'
check "newline" $'a\nb'
check "cr" $'a\rb'
check "backslash" $'a\\b'
check "combo" $'a\tb\nc\rd\\e'
check "plain" "simple/path value"

echo "fail=$fail"
exit $fail
