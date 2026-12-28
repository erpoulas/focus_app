#!/bin/zsh
# Builds Blocker, installs it to /Applications, and runs it from a launchd agent that
# starts it at login and restarts it if it's killed (but not after a normal Quit).
set -euo pipefail
cd "${0:A:h}/.."
./scripts/build.sh

LABEL=local.blocker
DOMAIN="gui/$(id -u)"
PLIST=~/Library/LaunchAgents/$LABEL.plist

# Stop the running copy (the agent first, so it isn't restarted).
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
pkill -x Blocker 2>/dev/null && sleep 1 || true

rm -rf /Applications/Blocker.app ~/Applications/Blocker.app
cp -R build/Build/Products/Release/Blocker.app /Applications/

mkdir -p ~/Library/LaunchAgents
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$LABEL</string>
	<key>ProgramArguments</key>
	<array><string>/Applications/Blocker.app/Contents/MacOS/Blocker</string></array>
	<key>AssociatedBundleIdentifiers</key><string>$LABEL</string>
	<key>RunAtLoad</key><true/>
	<!-- Restart only after a crash or kill; a normal Quit exits 0 and stays quit. -->
	<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
	<key>ThrottleInterval</key><integer>5</integer>
	<key>ProcessType</key><string>Interactive</string>
	<key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PL

# bootout can take a moment to finish; retry bootstrap briefly.
for i in {1..10}; do
  launchctl bootstrap "$DOMAIN" "$PLIST" 2>/dev/null && break
  sleep 0.5
done
launchctl print "$DOMAIN/$LABEL" >/dev/null && echo "Installed /Applications/Blocker.app and started it (opens at login)."
