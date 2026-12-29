#!/bin/zsh
# Run by launchd. Silent when all is well; notifies if YouTube broke something, or if the
# check itself can't run (for example after an Xcode update replaces Python).
cd "${0:A:h}"
export PLAYWRIGHT_BROWSERS_PATH="$PWD/browsers"
./venv/bin/python check.py --css quiet.css --weekly >> check.log 2>&1
code=$?
if (( code > 1 )) || { (( code == 1 )) && ! tail -30 check.log | grep -q "  BROKEN  "; }; then
  osascript -e 'display notification "The weekly check could not run. Run quiet-youtube/install.sh again." with title "Quiet YouTube"'
fi
tail -300 check.log > check.log.new && mv check.log.new check.log
exit 0
