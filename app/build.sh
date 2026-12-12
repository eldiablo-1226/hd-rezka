#!/bin/sh
# usage: [PLATFORM=mac] [SIM_ID=<udid>] [ONLY=Class[/test]] ./build.sh <agent-tag> [test]
# Builds (or tests) into $BUILD_ROOT/dd-<tag> (default BUILD_ROOT: the repo's .build), log in $BUILD_ROOT/<tag>.log.
# PLATFORM=mac builds the HDrezkaMac scheme for this Mac into $BUILD_ROOT/dd-mac-<tag> (no simulator needed);
# without it the script builds the iOS app as before. Both write <tag>.log, so a Mac run uses its own tag (pNNN-mac).
# iOS tests without SIM_ID run on the simulator named hdrezka-tests, created on first use: never on a simulator that
# holds a real signed-in session. Each test may run 120 s at most.
# Works from a worktree or a private copy of app/ too: set BUILD_ROOT to the main checkout's .build ($REPO/.build).
cd "$(dirname "$0")" || exit 1
BUILD_ROOT=${BUILD_ROOT:-$(cd .. && pwd)/.build}
TAG=${1:?tag}; ACTION=${2:-build}
mkdir -p "$BUILD_ROOT" || exit 1
[ -d HDrezka.xcodeproj ] || ./regen.sh || exit 1
LOG="$BUILD_ROOT/$TAG.log"
if [ "${PLATFORM:-ios}" = mac ]; then
  DD="$BUILD_ROOT/dd-mac-$TAG"
  set -- -scheme HDrezkaMac -destination 'platform=macOS'
  if [ "$ACTION" = test ]; then
    set -- "$@" test -only-testing:"HDrezkaMacTests${ONLY:+/$ONLY}" -test-timeouts-enabled YES -default-test-execution-time-allowance 120
  else
    set -- "$@" build
  fi
  # Ad-hoc signed (project.yml): an unsigned app doesn't launch on Apple Silicon.
  xcodebuild -project HDrezka.xcodeproj "$@" -derivedDataPath "$DD" -clonedSourcePackagesDirPath "$BUILD_ROOT/spm" \
    -disableAutomaticPackageResolution -parallel-testing-enabled NO > "$LOG" 2>&1
  rc=$?
  grep -E 'error:|Test Case .*(passed|failed)|Executed [0-9]+ test|\*\* (BUILD|TEST) (SUCCEEDED|FAILED)' "$LOG" | grep -v '^ ' | sort -u | tail -60
  exit $rc
fi
[ -d "$BUILD_ROOT/dd-$TAG" ] || [ ! -d "$BUILD_ROOT/dd-main" ] || cp -R "$BUILD_ROOT/dd-main" "$BUILD_ROOT/dd-$TAG"
if [ "$ACTION" = test ]; then
  if [ -z "$SIM_ID" ]; then
    SIM_ID=$(xcrun simctl list devices available | awk -F'[()]' '/hdrezka-tests/ {print $2; exit}')
    [ -n "$SIM_ID" ] || SIM_ID=$(xcrun simctl create hdrezka-tests "iPhone 17") || exit 1
  fi
  echo "testing on simulator $SIM_ID"
  DEST="platform=iOS Simulator,id=$SIM_ID"
  set -- test -only-testing:"HDrezkaTests${ONLY:+/$ONLY}" -test-timeouts-enabled YES -default-test-execution-time-allowance 120
else
  DEST='generic/platform=iOS Simulator'; set -- build
fi
xcodebuild -project HDrezka.xcodeproj -scheme HDrezka -destination "$DEST" \
  -derivedDataPath "$BUILD_ROOT/dd-$TAG" -clonedSourcePackagesDirPath "$BUILD_ROOT/spm" \
  -disableAutomaticPackageResolution -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO "$@" > "$LOG" 2>&1
rc=$?
grep -E 'error:|Test Case .*(passed|failed)|Executed [0-9]+ test|\*\* (BUILD|TEST) (SUCCEEDED|FAILED)' "$LOG" | grep -v '^ ' | sort -u | tail -60
exit $rc
