#!/usr/bin/env bash
# doctor.sh: check that this machine has what the kit needs, and say how to fix what's missing.
# Read-only: it runs version commands and changes nothing.
#
# Usage: tools/doctor.sh
# Exit status: 0 when everything required is present, 1 otherwise.

missing=0
ok()   { printf '  ok       %-11s %s\n' "$1" "$2"; }
warn() { printf '  optional %-11s %s\n' "$1" "$2"; }
bad()  { printf '  MISSING  %-11s %s\n' "$1" "$2"; missing=1; }

ver_ge() { # ver_ge HAVE WANT: true when version HAVE >= WANT (dotted numbers)
  [ "$(printf '%s\n%s\n' "$2" "$1" | sort -t. -k1,1n -k2,2n -k3,3n | head -1)" = "$2" ]
}

echo "Required:"

for cmd in bash curl perl; do
  if command -v "$cmd" >/dev/null 2>&1; then ok "$cmd" "$(command -v "$cmd")"; else bad "$cmd" "install it with your package manager"; fi
done

if command -v jq >/dev/null 2>&1; then ok jq "$(jq --version 2>/dev/null)"; else bad jq "brew install jq (or apt install jq)"; fi

if command -v python3 >/dev/null 2>&1; then
  pv=$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')
  if ver_ge "$pv" 3.9; then ok python3 "$pv ($(command -v python3))"; else bad python3 "$pv found; need 3.9+"; fi
else
  bad python3 "xcode-select --install on macOS, or your package manager"
fi

# OpenSSL: the same search tlsprobe.sh uses.
found=""
for o in "${OPENSSL:-}" "$(command -v openssl 2>/dev/null)" /opt/homebrew/bin/openssl /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/bin/openssl /usr/local/opt/openssl@3/bin/openssl; do
  [ -n "$o" ] && [ -x "$o" ] || continue
  v=$("$o" version 2>/dev/null)
  case "$v" in
    OpenSSL\ *)
      n=$(awk '{print $2}' <<<"$v" | sed 's/[^0-9.].*//')
      if ver_ge "$n" 3.5; then found="$o ($n)"; break; fi ;;
  esac
done
if [ -n "$found" ]; then ok openssl "$found"; else bad openssl "need OpenSSL 3.5+ (LibreSSL can't offer hybrid groups): brew install openssl, or set OPENSSL=/path/to/openssl"; fi

echo "Optional:"
if command -v shellcheck >/dev/null 2>&1; then ok shellcheck "$(shellcheck --version | sed -n 's/^version: //p')"; else warn shellcheck "needed only for tools/tests/run.sh: brew install shellcheck"; fi
if command -v ssh >/dev/null 2>&1; then ok ssh "$(ssh -V 2>&1)"; else warn ssh "used to read the SSH key exchange with the code host"; fi

if [ "$missing" = 0 ]; then echo "Ready."; else echo "Install what's MISSING (on macOS: brew bundle in the kit's folder), then run this again."; fi
exit "$missing"
