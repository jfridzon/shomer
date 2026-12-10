#!/bin/zsh
# Keeps ShomeriOS signed and updated over Wi-Fi on a free Apple account (every 30 minutes).
#
#   apple/scripts/auto-renew-ios.sh on
#   apple/scripts/auto-renew-ios.sh off
#   apple/scripts/auto-renew-ios.sh log
set -euo pipefail
cd "$(dirname "$0")/.."
APPLE_DIR=$PWD
ROOT_REPO=$(cd .. && pwd)
SUPPORT_REPO="$HOME/Library/Application Support/ShomeriOS/source"
PREFIX=$( (cat Config/Base.xcconfig Config/Local.xcconfig 2>/dev/null || true) | sed -nE 's/^SHOMER_ID_PREFIX *= *(.*)$/\1/p' | tail -1)
LABEL="$PREFIX.shomer.renew"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/ShomeriOS/renew.log"
mkdir -p "$(dirname "$LOG")" "$HOME/Library/LaunchAgents"

case "${1:-on}" in
  on)
    mkdir -p "$SUPPORT_REPO"
    rsync -a --delete --exclude 'apple/build' --exclude 'apple/.renew' --exclude '.dev' --exclude '_site' --exclude 'dist' "$ROOT_REPO/" "$SUPPORT_REPO/"
    [[ -f "$APPLE_DIR/Config/Local.xcconfig" ]] && cp "$APPLE_DIR/Config/Local.xcconfig" "$SUPPORT_REPO/apple/Config/Local.xcconfig"
    cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/zsh</string><string>$SUPPORT_REPO/apple/scripts/install-ios.sh</string></array>
  <key>StartInterval</key><integer>1800</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>SHOMER_PULL</key><string>0</string>
  </dict>
</dict>
</plist>
PLIST
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$PLIST"
    echo "Auto-renew enabled ($LABEL). Working from $SUPPORT_REPO. Log: $LOG"
    ;;
  off)
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "Auto-renew disabled."
    ;;
  log)
    tail -n 30 "$LOG" 2>/dev/null || echo "Nothing yet."
    ;;
  *)
    echo "Usage: apple/scripts/auto-renew-ios.sh on|off|log"; exit 2
    ;;
esac
