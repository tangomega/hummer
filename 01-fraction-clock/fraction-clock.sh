#!/bin/sh
# fraction-clock.sh - launcher for 01-fraction-clock/fraction-clock.ps1 on Linux (Raspberry Pi 5).
# runs fraction-clock.ps1 with pwsh, waits for a key, passes the exit code through. ASCII only.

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
  printf '\033]0;fraction clock %s\007' "$VER"
else
  printf '\033]0;fraction clock\007'
fi
pwsh -NoProfile -File "$DIR/fraction-clock.ps1" "$@"
RC=$?

echo
printf 'press any key to close '
stty -echo -icanon 2>/dev/null
dd bs=1 count=1 >/dev/null 2>&1
stty sane 2>/dev/null
echo
exit "$RC"
