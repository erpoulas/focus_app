#!/bin/zsh
# Builds and signs Blocker.app (Release) into build/Build/Products/Release.
set -euo pipefail
cd "${0:A:h}/.."
if ! security find-identity -p codesigning | grep -q "Blocker Local Signing"; then
  echo "Signing certificate missing. Run scripts/make-cert.sh first." >&2; exit 1
fi
xcodebuild -project Blocker.xcodeproj -scheme Blocker -configuration Release -derivedDataPath build -quiet build "$@"
echo "Built: $PWD/build/Build/Products/Release/Blocker.app"
