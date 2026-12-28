#!/bin/zsh
# Removes Blocker: the launchd agent, the app, its saved state and its Automation
# permission. Refuses while a block is running; end it with Emergency Exit first.
set -uo pipefail
zmodload zsh/datetime
LABEL=local.blocker
SUPPORT=~/Library/Application\ Support/Blocker
SESSION="$SUPPORT/session.json"

if [[ -f "$SESSION" ]]; then
  until=$(plutil -extract activeUntil raw "$SESSION" 2>/dev/null || true)
  if [[ -n "$until" ]] && (( until > EPOCHREALTIME )); then
    echo "A block is running until $(date -r ${until%.*} '+%H:%M on %a %d %b')."
    echo "To end it early, open Blocker's menu and choose Emergency Exit, then run this again."
    exit 1
  fi
fi

read -q "?Uninstall Blocker? [y/N] " || { echo; echo "Cancelled."; exit 0; }
echo

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
rm -f ~/Library/LaunchAgents/$LABEL.plist
pkill -x Blocker 2>/dev/null
rm -rf /Applications/Blocker.app ~/Applications/Blocker.app
tccutil reset AppleEvents $LABEL >/dev/null 2>&1
rm -rf "$SUPPORT"
echo "Removed the app, its login agent, saved sessions and time-limit usage."

if read -q "?Also delete your block list (~/.config/blocker)? [y/N] "; then
  rm -rf ~/.config/blocker; echo; echo "Deleted the block list."
else
  echo; echo "Kept ~/.config/blocker/config.json."
fi

if read -q "?Also delete the signing certificate? You'd need it to build Blocker again. [y/N] "; then
  security delete-identity -c "Blocker Local Signing" >/dev/null 2>&1; echo; echo "Deleted the certificate."
else
  echo; echo "Kept the certificate."
fi
echo "Blocker is uninstalled."
