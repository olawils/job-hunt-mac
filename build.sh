#!/bin/bash
# Rebuild Job Hunt and install it to /Applications.
# Signing: set DEVELOPMENT_TEAM in the environment or in a git-ignored Local.env file
# (one line: DEVELOPMENT_TEAM=XXXXXXXXXX).
set -euo pipefail
cd "$(dirname "$0")"
[ -f Local.env ] && source Local.env
: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM (your Apple team ID) or create Local.env}"
xcodegen generate -q
xcodebuild -project JobHunt.xcodeproj -scheme JobHunt -configuration Release \
  -derivedDataPath .build/dd -clonedSourcePackagesDirPath .build/spm -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" build | grep -E "error:|BUILD"
pkill -x "Job Hunt" || true
rm -rf "/Applications/Job Hunt.app"
ditto ".build/dd/Build/Products/Release/Job Hunt.app" "/Applications/Job Hunt.app"
codesign --verify --deep --strict "/Applications/Job Hunt.app" && echo "installed /Applications/Job Hunt.app"
open -g -a "/Applications/Job Hunt.app"
