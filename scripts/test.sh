#!/bin/zsh
# Runs the BlockerCore unit tests (matcher, schedule, config).
set -uo pipefail
cd "${0:A:h}/../BlockerCore"
xcodebuild test -scheme BlockerCore -destination 'platform=macOS' "$@" 2>&1 \
  | grep -E "✘|error:|Test run with|\*\* TEST (SUCCEEDED|FAILED)"
exit ${pipestatus[1]}
