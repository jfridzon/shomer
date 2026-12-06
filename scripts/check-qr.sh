#!/bin/sh
# Encode strings with Shomer's QR encoder and read them back with macOS's own QR detector.
set -eu
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
LONG=$(node -e 'console.log("https://example.github.io/shomer/phone/#p=" + "A".repeat(400))')
i=0; fails=0
for s in "hi" "https://example.com" "Shomer 1.0 ✓ שומר" "$LONG"; do
  for ecl in M L; do
    i=$((i + 1))
    node scripts/qr-png.mjs "$s" "$TMP/$i.png" "$ecl" >/dev/null
    got=$(swift scripts/qr-decode.swift "$TMP/$i.png")
    if [ "$got" = "$s" ]; then echo "ok: ${#s} chars, $ecl"; else echo "FAIL: ${#s} chars, $ecl -> $got"; fails=$((fails + 1)); fi
  done
done
rm -rf "$TMP"
[ $fails = 0 ]
