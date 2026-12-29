#!/bin/zsh
# Installs the weekly YouTube check (Mondays at 11:00, or when the Mac next wakes).
# Safe to run again. Everything goes in ~/Library/Application Support/QuietYouTube.
set -euo pipefail
cd "${0:A:h}"
LABEL=local.quiet-youtube
DOMAIN="gui/$(id -u)"
APP=~/Library/Application\ Support/QuietYouTube
PLIST=~/Library/LaunchAgents/$LABEL.plist

mkdir -p "$APP" ~/Library/LaunchAgents
/usr/bin/python3 -m venv --clear "$APP/venv"
"$APP/venv/bin/pip" install --quiet --disable-pip-version-check -r requirements.txt
PLAYWRIGHT_BROWSERS_PATH="$APP/browsers" "$APP/venv/bin/playwright" install webkit
cp ~/Documents/quiet-youtube/quiet.css check.py weekly.sh "$APP/"

cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$LABEL</string>
	<key>ProgramArguments</key>
	<array><string>/bin/zsh</string><string>$APP/weekly.sh</string></array>
	<key>StartCalendarInterval</key>
	<dict><key>Weekday</key><integer>1</integer><key>Hour</key><integer>11</integer><key>Minute</key><integer>0</integer></dict>
</dict>
</plist>
PL
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
for i in {1..10}; do
  launchctl bootstrap "$DOMAIN" "$PLIST" 2>/dev/null && break
  sleep 0.5
done
launchctl print "$DOMAIN/$LABEL" >/dev/null && echo "Weekly YouTube check installed. Run it now with quiet-youtube/check.sh"
