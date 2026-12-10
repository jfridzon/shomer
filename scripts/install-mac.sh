#!/bin/sh
# Install Shomer on a Mac.            sudo sh scripts/install-mac.sh
#   --node PATH   use this Node (22 or newer) instead of the one on PATH
#   --no-open     don't open the window at the end (CI)
# Running it again updates Shomer in place and keeps your settings.
set -eu

[ "$(id -u)" = 0 ] || exec sudo /bin/sh "$0" "$@"
cd "$(dirname "$0")/.."
REPO=$(pwd)
CODE=/usr/local/lib/shomer-app
DATA="/Library/Application Support/Shomer"
APP=/Applications/Shomer.app
DAEMON=/Library/LaunchDaemons/app.shomer.service.plist
AGENT=/Library/LaunchAgents/app.shomer.agent.plist
PORT=47321
NODE_ARG="" OPEN=1
while [ $# -gt 0 ]; do
  case "$1" in
    --node) NODE_ARG="$2"; shift 2 ;;
    --no-open) OPEN=0; shift ;;
    *) echo "Unknown option $1"; exit 2 ;;
  esac
done

say() { printf '\033[1m%s\033[0m\n' "$*"; }
die() { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }
USER_NAME=${SUDO_USER:-$(stat -f %Su /dev/console)}
USER_ID=$(id -u "$USER_NAME")

# ---- checks
[ "$(uname)" = Darwin ] || die "This installer is for macOS. On Windows use scripts/install-windows.ps1."
MAJOR=$(sw_vers -productVersion | cut -d. -f1)
[ "$MAJOR" -ge 13 ] || die "Shomer needs macOS 13 or newer."
# a different program that is also called Shomer: never touch it
if [ -e /usr/local/shomer ] || launchctl print system/com.shomer.enforcer >/dev/null 2>&1; then
  die "Another program named Shomer is installed on this Mac (/usr/local/shomer). This installer won't touch it."
fi
if [ -e /usr/local/bin/shomer ] && ! grep -q shomer-app /usr/local/bin/shomer 2>/dev/null; then
  die "/usr/local/bin/shomer belongs to another program. This installer won't replace it."
fi

find_node() {
  for n in "$NODE_ARG" "$(command -v node 2>/dev/null || true)" /usr/local/bin/node /opt/homebrew/bin/node \
           "$(sudo -u "$USER_NAME" -i sh -c 'command -v node' 2>/dev/null || true)"; do
    [ -n "$n" ] && [ -x "$n" ] && "$n" -e 'process.exit(+process.versions.node.split(".")[0] >= 22 ? 0 : 1)' 2>/dev/null && { echo "$n"; return; }
  done
}
SRC_NODE=$(find_node)
[ -n "$SRC_NODE" ] || die "Shomer needs Node.js 22 or newer. Get it from https://nodejs.org (or: brew install node), then run this again."
say "Installing Shomer (Node $("$SRC_NODE" -v))"

# ---- stop a running copy (update)
launchctl bootout system/app.shomer.service 2>/dev/null || true
launchctl bootout "gui/$USER_ID/app.shomer.agent" 2>/dev/null || true
pkill -f "$APP/Contents/MacOS/Shomer" 2>/dev/null || true

# ---- code, owned by root so it can't be edited without admin rights
rm -rf "$CODE.new"
mkdir -p "$CODE.new"
cp -R src bin scripts package.json "$CODE.new/"
[ -f LICENSE ] && cp LICENSE "$CODE.new/"
# keep a private copy of Node when it is self-contained (the nodejs.org build is), so the service
# doesn't depend on a Node in a folder you can change without admin rights
SHARED=$("$SRC_NODE" -p 'Object.entries(process.config.variables).some(([k, v]) => /^node_shared/.test(k) && v === true)')
if [ "$SHARED" = false ]; then
  cp "$SRC_NODE" "$CODE.new/node"
  NODE="$CODE/node"
else
  NODE=$SRC_NODE
  echo "Note: $SRC_NODE uses libraries outside the system, so Shomer runs it in place."
fi
echo "$NODE" > "$CODE.new/node-path"
chown -R root:wheel "$CODE.new"
chmod -R go-w "$CODE.new"
rm -rf "$CODE"
mv "$CODE.new" "$CODE"
mkdir -p /usr/local/bin
cat > /usr/local/bin/shomer <<EOF
#!/bin/sh
# shomer-app command line
exec "\$(cat $CODE/node-path)" $CODE/bin/shomer.js "\$@"
EOF
chmod 755 /usr/local/bin/shomer

# ---- the app (native SwiftUI window, menu bar item, browser helper)
BUILT=""
if [ -d apple/Shomer.xcodeproj ] && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -version >/dev/null 2>&1; then
  say "Building native SwiftUI Shomer.app"
  if sudo -u "$USER_NAME" sh apple/scripts/build-mac.sh >/dev/null 2>&1 || sh apple/scripts/build-mac.sh >/dev/null 2>&1; then
    BUILT="$REPO/dist/Shomer.app"
  fi
fi
if [ -z "$BUILT" ] && command -v swiftc >/dev/null 2>&1 && swiftc --version >/dev/null 2>&1; then
  say "Building Shomer.app"
  if sudo -u "$USER_NAME" sh mac/build.sh >/dev/null 2>&1 || sh mac/build.sh >/dev/null; then BUILT="$REPO/dist/Shomer.app"; fi
elif [ -z "$BUILT" ] && [ -d dist/Shomer.app ]; then
  BUILT="$REPO/dist/Shomer.app"
fi
if [ -n "$BUILT" ]; then
  rm -rf "$APP"
  ditto "$BUILT" "$APP"
  chown -R root:wheel "$APP"
  AGENT_ARGS="<string>$APP/Contents/MacOS/Shomer</string><string>--background</string>"
else
  echo "Note: no Swift compiler (install with: xcode-select --install), so there's no Shomer.app."
  echo "      Shomer still works; open it with: shomer open"
  AGENT_ARGS="<string>$NODE</string><string>$CODE/src/agent/main.js</string>"
fi

# ---- data folder: only root can change settings directly
mkdir -p "$DATA"
chown root:wheel "$DATA"
chmod 755 "$DATA"

# ---- the service (root) and the per-user agent
cat > "$DAEMON" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>app.shomer.service</string>
  <key>ProgramArguments</key><array><string>$NODE</string><string>$CODE/src/service/main.js</string></array>
  <key>WorkingDirectory</key><string>$CODE</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>5</integer>
  <key>StandardErrorPath</key><string>$DATA/service-error.log</string>
</dict></plist>
EOF
cat > "$AGENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>app.shomer.agent</string>
  <key>ProgramArguments</key><array>$AGENT_ARGS</array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
EOF
chown root:wheel "$DAEMON" "$AGENT"
chmod 644 "$DAEMON" "$AGENT"
launchctl bootstrap system "$DAEMON"

say "Starting the service"
i=0
until curl -sf -o /dev/null "http://127.0.0.1:$PORT/app/"; do
  i=$((i + 1)); [ $i -lt 40 ] || die "The service didn't start. See $DATA/shomer.log"
  sleep 0.5
done
launchctl bootstrap "gui/$USER_ID" "$AGENT" 2>/dev/null || echo "Note: the menu bar item starts at your next login."

if [ "$OPEN" = 1 ] && [ -d "$APP" ]; then launchctl asuser "$USER_ID" sudo -u "$USER_NAME" open "$APP" || true; fi
say "Shomer is installed."
echo "  Open it:     Shomer in Applications (or: shomer open)"
echo "  Check it:    shomer doctor"
echo "  Remove it:   shomer uninstall"
