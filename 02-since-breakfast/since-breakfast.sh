#!/bin/sh
# since-breakfast.sh - launcher for 02-since-breakfast/since-breakfast.ps1 on Linux (Raspberry Pi 5).
# runs since-breakfast.ps1 with pwsh, waits for a key, passes the exit code through. ASCII only.

DIR="$(cd "$(dirname "$0")" && pwd)"

if ! command -v pwsh >/dev/null 2>&1; then
  echo "x pwsh not found"
  echo "why ..... PowerShell 7 is not installed"
  echo "try ..... install pwsh, then run this again"
  printf 'press any key to close '
  stty -echo -icanon 2>/dev/null
  dd bs=1 count=1 >/dev/null 2>&1
  stty sane 2>/dev/null
  echo
  exit 3
fi

VER=""
if [ -f "$DIR/VERSION" ]; then
  VER="$(tr -d '\r\n' < "$DIR/VERSION")"
fi
if [ -n "$VER" ]; then
  printf '\033]0;since breakfast %s\007' "$VER"
else
  printf '\033]0;since breakfast\007'
fi
pwsh -NoProfile -File "$DIR/since-breakfast.ps1" "$@"
RC=$?

echo
printf 'press any key to close '
stty -echo -icanon 2>/dev/null
dd bs=1 count=1 >/dev/null 2>&1
stty sane 2>/dev/null
echo
exit "$RC"
