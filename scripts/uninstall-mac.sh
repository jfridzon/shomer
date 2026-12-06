#!/bin/sh
# Remove Shomer from a Mac.            shomer uninstall   (or: sudo sh scripts/uninstall-mac.sh)
#   --keep-data   keep settings and history in /Library/Application Support/Shomer
# With a commitment on, ask for it first in Settings → Uninstall. It waits like any other loosening.
set -eu

[ "$(id -u)" = 0 ] || exec sudo /bin/sh "$0" "$@"
CODE=/usr/local/lib/shomer-app
DATA="/Library/Application Support/Shomer"
APP=/Applications/Shomer.app
PORT=47321
KEEP=0
[ "${1:-}" = --keep-data ] && KEEP=1
die() { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

[ -d "$CODE" ] || [ -f /Library/LaunchDaemons/app.shomer.service.plist ] || die "Shomer isn't installed."
NODE=$(cat "$CODE/node-path" 2>/dev/null || command -v node || true)
NOT_YET="Not yet. Your commitment is on, so removing Shomer waits like any other loosening.
Open Shomer → Settings → Uninstall → Allow, then run this again when it says Allowed."

# ---- ask the service; if it's down, apply the same rule to the saved settings
TOKEN=$(cat "$DATA/token" 2>/dev/null || true)
if [ -n "$TOKEN" ] && R=$(curl -sf -m 5 -H "Authorization: Bearer $TOKEN" "http://127.0.0.1:$PORT/api/uninstall"); then
  case "$R" in *'"allowed":true'*) ;; *) die "$NOT_YET" ;; esac
elif [ -f "$DATA/config.json" ] && [ -n "$NODE" ]; then
  "$NODE" -e '
    const c = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    const level = (c.commitment && c.commitment.level) || "off";
    process.exit(level === "off" || (c.uninstallUntil || 0) > Date.now() ? 0 : 1);
  ' "$DATA/config.json" || die "$NOT_YET"
fi

echo "Removing Shomer"
launchctl bootout system/app.shomer.service 2>/dev/null || true
for uid in $(ps -axo uid=,comm= | awk '/loginwindow/ {print $1}' | sort -u); do
  launchctl bootout "gui/$uid/app.shomer.agent" 2>/dev/null || true
done
pkill -f "$APP/Contents/MacOS/Shomer" 2>/dev/null || true
pkill -f "$CODE/src/" 2>/dev/null || true

# hosts lines and browser policies go back to how they were
[ -n "$NODE" ] && [ -f "$CODE/src/service/clear.js" ] && "$NODE" "$CODE/src/service/clear.js" || true

rm -f /Library/LaunchDaemons/app.shomer.service.plist /Library/LaunchAgents/app.shomer.agent.plist
rm -rf "$APP" "$CODE"
grep -q shomer-app /usr/local/bin/shomer 2>/dev/null && rm -f /usr/local/bin/shomer
if [ $KEEP = 1 ]; then echo "Kept your settings in $DATA"; else rm -rf "$DATA"; fi
echo "Shomer is removed."
