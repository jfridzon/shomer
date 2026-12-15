#!/bin/zsh
# Builds ShomeriOS and installs it on your paired iPhone with an Xcode Apple ID (free 7-day or paid).
#
#   apple/scripts/install-ios.sh           install if needed (new commit or 7-day profile <= 6d left)
#   apple/scripts/install-ios.sh --force   build and install now
[ -n "${ZSH_VERSION:-}" ] || exec /bin/zsh "$0" "$@"
set -uo pipefail
cd "$(dirname "$0")/.."
REPO=$PWD
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
STATE="$REPO/.renew"
mkdir -p "$STATE"
FORCE=0; [[ "${1:-}" == "--force" ]] && FORCE=1
RENEW_BELOW=$(( 6 * 86400 ))

log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
notify() { osascript -e "display notification \"$1\" with title \"Shomer\"" 2>/dev/null || true; }

[[ "${SHOMER_PULL:-0}" == 1 ]] && git -C "$REPO/.." pull --quiet --ff-only 2>/dev/null

# Ensure Xcode project matches project.yml
if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate --spec "$REPO/project.yml" >/dev/null 2>&1 || true
fi

# 1. Team ID from Xcode settings
if ! grep -q '^DEVELOPMENT_TEAM *= *[A-Z0-9]' Config/Local.xcconfig 2>/dev/null; then
  TEAM=$(defaults export com.apple.dt.Xcode - 2>/dev/null | python3 -c '
import plistlib, sys
data = plistlib.loads(sys.stdin.buffer.read())
found = []
def walk(x):
    if isinstance(x, dict):
        if "teamID" in x:
            found.append((0 if x.get("isFreeProvisioningTeam") or "Personal" in str(x.get("teamType", "")) else 1, x["teamID"]))
        for v in x.values(): walk(v)
    elif isinstance(x, list):
        for v in x: walk(v)
walk(data)
print(sorted(found)[0][1] if found else "")
')
  if [[ -z "$TEAM" ]]; then
    log "No Apple ID team in Xcode yet. Open Xcode > Settings > Accounts and sign in."
    exit 0
  fi
  { grep -v '^DEVELOPMENT_TEAM' Config/Local.xcconfig 2>/dev/null || true; print "DEVELOPMENT_TEAM = $TEAM"; } > Config/Local.xcconfig.tmp
  mv Config/Local.xcconfig.tmp Config/Local.xcconfig
  log "Using team $TEAM"
fi

# Verify Xcode actually has an active Apple ID session before attempting provisioning updates
HAS_ACCOUNTS=$(defaults read com.apple.dt.Xcode DVTDeveloperAccountManagerAppleIDLists 2>/dev/null | grep -c 'identifier\|username\|account' || true)
if [[ "${HAS_ACCOUNTS:-0}" -eq 0 ]]; then
  log "Xcode has no active Apple ID session (DVTDeveloperAccountManagerAppleIDLists empty). Open Xcode > Settings > Accounts and sign in."
fi

# 2. Find paired reachable physical iPhone
DEVICES=$(mktemp)
xcrun devicectl list devices --json-output "$DEVICES" >/dev/null 2>&1
read -r DEVICE_ID DEVICE_UDID <<<"$(python3 - "$DEVICES" <<'PY'
import json, sys
try:
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception:
    devices = []
for d in devices:
    hw, conn = d.get("hardwareProperties", {}), d.get("connectionProperties", {})
    if hw.get("platform") == "iOS" and hw.get("reality") == "physical" \
       and conn.get("pairingState") == "paired" and conn.get("tunnelState") != "unavailable":
        print(d["identifier"], hw.get("udid", ""))
        break
PY
)"
rm -f "$DEVICES"
if [[ -z "${DEVICE_ID:-}" ]]; then
  log "iPhone not reachable. Keep it on the same Wi-Fi, or plugged in."
  EXPIRES=$(cat "$STATE/expires" 2>/dev/null || echo 0)
  LEFT=$(( EXPIRES - $(date +%s) ))
  if (( EXPIRES > 0 && LEFT < 2 * 86400 )) && [[ "$(cat "$STATE/warned" 2>/dev/null)" != "$(date +%F)" ]]; then
    notify "Shomer iOS needs to renew. Bring your iPhone onto the same Wi-Fi."
    date +%F > "$STATE/warned"
  fi
  exit 0
fi

# 3. Check commit or 7-day profile freshness
HEAD=$(git -C "$REPO/.." rev-parse HEAD 2>/dev/null || echo none)
NOW=$(date +%s)
EXPIRES=$(cat "$STATE/expires" 2>/dev/null || echo 0)
INSTALLED=$(cat "$STATE/commit" 2>/dev/null || echo "")
if (( FORCE == 0 )) && [[ "$INSTALLED" == "$HEAD" ]] && (( EXPIRES - NOW > RENEW_BELOW )); then
  exit 0
fi
log "Installing $HEAD on $DEVICE_ID"

if (( EXPIRES - NOW < RENEW_BELOW )); then
  BUNDLE=$( (cat Config/Base.xcconfig Config/Local.xcconfig 2>/dev/null || true) | sed -nE 's/^SHOMER_ID_PREFIX *= *(.*)$/\1/p' | tail -1).shomer
  for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do
    [[ -d "$dir" ]] || continue
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      if security cms -D -i "$p" 2>/dev/null | grep -q "\.$BUNDLE"; then rm -f "$p"; fi
    done <<EOF
$(find "$dir" -maxdepth 1 -name '*.mobileprovision' 2>/dev/null)
EOF
  done
fi

# 4. Build and install over Wi-Fi/USB
BUILD="$REPO/build/ios-device"
if ! xcodebuild -project Shomer.xcodeproj -scheme ShomeriOS -configuration Release \
     -destination "id=$DEVICE_UDID" -derivedDataPath "$BUILD" \
     -allowProvisioningUpdates -allowProvisioningDeviceRegistration build -quiet; then
  log "Build failed. Check Xcode > Settings > Accounts (Apple ID session) and free-account 3-app device limit."
  (( EXPIRES - NOW < 86400 )) && notify "Couldn't renew Shomer iOS. Open Xcode > Settings > Accounts or run apple/scripts/install-ios.sh --force."
  exit 1
fi

APP="$BUILD/Build/Products/Release-iphoneos/ShomeriOS.app"
if ! xcrun devicectl device install app --device "$DEVICE_ID" "$APP" >/dev/null; then
  log "Install failed. Unlock the iPhone and verify Trust / Developer Mode."
  exit 1
fi

NEW_EXPIRES=$(security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | python3 -c '
import plistlib, sys
print(int(plistlib.loads(sys.stdin.buffer.read())["ExpirationDate"].timestamp()))' 2>/dev/null || echo $(( NOW + 6 * 86400 )))
printf '%s\n' "$NEW_EXPIRES" > "$STATE/expires"
printf '%s\n' "$HEAD" > "$STATE/commit"
log "Installed. Signature good until $(date -r $NEW_EXPIRES '+%b %d %H:%M')."
[[ -z "$INSTALLED" ]] && notify "Shomer is now on your iPhone."

# The 30-minute auto-renew job builds from its own copy (launchd can't read ~/Desktop). After an install from the
# working repo, refresh that copy too, or the next renewal would put the older build back on the phone.
SUPPORT="$HOME/Library/Application Support/ShomeriOS/source"
if [[ -d "$SUPPORT/apple" && "$(cd "$REPO/.." && pwd -P)" != "$(cd "$SUPPORT" && pwd -P)" ]]; then
  rsync -a --delete --exclude 'apple/build' --exclude 'apple/.renew' --exclude '.dev' --exclude '_site' --exclude 'dist' "$REPO/../" "$SUPPORT/"
  [[ -f Config/Local.xcconfig ]] && cp Config/Local.xcconfig "$SUPPORT/apple/Config/Local.xcconfig"
  mkdir -p "$SUPPORT/apple/.renew" && cp "$STATE/commit" "$STATE/expires" "$SUPPORT/apple/.renew/"
  log "Auto-renew copy updated to $HEAD."
fi
exit 0
