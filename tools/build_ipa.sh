#!/bin/bash
# Builds Undertale.ipa on a Mac with Xcode. It is unsigned: install it with a sideloading tool that signs it with your Apple account.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -project Undertale.xcodeproj -target Undertale -configuration Release -sdk iphoneos \
    SYMROOT="$PWD/build" CODE_SIGNING_ALLOWED=NO ${GITHUB_RUN_NUMBER:+MARKETING_VERSION=0.$GITHUB_RUN_NUMBER CURRENT_PROJECT_VERSION=$GITHUB_RUN_NUMBER} build
stage="$(mktemp -d)"
mkdir "$stage/Payload"
cp -R build/Release-iphoneos/Undertale.app "$stage/Payload/"
(cd "$stage" && zip -qry Undertale.ipa Payload)
mv -f "$stage/Undertale.ipa" Undertale.ipa
ls -lh Undertale.ipa
