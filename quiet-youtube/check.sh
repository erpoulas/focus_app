#!/bin/zsh
# Runs the YouTube check now, on the style sheet Safari uses. Also refreshes the copy the
# weekly job reads: macOS doesn't let background jobs open ~/Documents.
set -euo pipefail
cd "${0:A:h}"
APP=~/Library/Application\ Support/QuietYouTube
[[ -x "$APP/venv/bin/python" ]] || { echo "Run quiet-youtube/install.sh first." >&2; exit 2; }
cp ~/Documents/quiet-youtube/quiet.css check.py weekly.sh "$APP/"
export PLAYWRIGHT_BROWSERS_PATH="$APP/browsers"
exec "$APP/venv/bin/python" "$APP/check.py" --css "$APP/quiet.css" "$@"
