#!/bin/zsh
# Removes the weekly check. Your style sheet in ~/Documents/quiet-youtube stays.
launchctl bootout "gui/$(id -u)/local.quiet-youtube" 2>/dev/null
rm -f ~/Library/LaunchAgents/local.quiet-youtube.plist
rm -rf ~/Library/Application\ Support/QuietYouTube
echo "Removed the weekly YouTube check. quiet.css is still in ~/Documents/quiet-youtube."
