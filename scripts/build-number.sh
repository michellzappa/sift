#!/usr/bin/env bash
# Prints the build number of this checkout (the commit count) and writes
# Config/Version.xcconfig: MARKETING_VERSION from VERSION and
# CURRENT_PROJECT_VERSION = the build. Config/Sift.xcconfig includes that file
# for every target of both apps. Run this before every xcodegen and xcodebuild.
# The HouseKit release workflow runs it as its build-number-command, before the
# archive. version.mjs refuses a shallow clone.
set -euo pipefail
cd "$(dirname "$0")/.."
node vendor/factory/version.mjs --xcconfig Config/Version.xcconfig >/dev/null
node vendor/factory/version.mjs --json | sed -E 's/.*"build":([0-9]+).*/\1/'
