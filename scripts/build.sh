#!/bin/zsh
# Builds and signs Blocker.app (Release) into build/Build/Products/Release.
set -euo pipefail
cd "${0:A:h}/.."
# Every build is signed with the same local certificate, so macOS remembers the
# Automation permission across builds. Create it on first use.
if ! security find-identity -p codesigning | grep -q "Blocker Local Signing"; then
  ./scripts/make-cert.sh
fi
xcodebuild -project Blocker.xcodeproj -scheme Blocker -configuration Release -derivedDataPath build -quiet build "$@"
echo "Built: $PWD/build/Build/Products/Release/Blocker.app"
