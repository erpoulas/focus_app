#!/bin/zsh
# Double-click in Finder to build and install Blocker.
cd "${0:A:h}"
./scripts/install.sh && echo "\nDone — look for the hand icon in your menu bar. You can close this window."
