#!/usr/bin/env bash
# Runs on GitHub's Macs: checks the hand maths against the Android app, builds the iPhone app and makes the .ipa.
set -eo pipefail
cd "$(dirname "$0")"
swiftc -O D3X/Geo.swift D3X/Motion.swift D3X/HandModel.swift Test/main.swift -o /tmp/check
/tmp/check Test/golden.txt
M=D3X/hand_landmarker.task
curl -fsSL --retry 3 -o $M https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task || curl -fsSL --retry 3 -o $M https://huggingface.co/litert-community/MediaPipe-HandLandmarker-Full/resolve/main/hand_landmarker.task
test "$(stat -f%z $M)" -gt 1000000
if [ -d ../rooms/out ]; then cp ../rooms/out/*.jpg D3X/; test "$(ls D3X/*.jpg | wc -l)" -eq 52; else echo "error: no room pictures yet"; fi      # the painted rooms
which xcodegen >/dev/null || brew install xcodegen >/dev/null
xcodegen -q
pod install --silent
xcodebuild -workspace D3X.xcworkspace -scheme D3X -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath /tmp/dd CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build > /tmp/log.txt 2>&1 || { grep -E "error:" /tmp/log.txt | sort -u | head -60; tail -5 /tmp/log.txt; exit 1; }
rm -rf /tmp/ipa && mkdir -p /tmp/ipa/Payload && cp -R /tmp/dd/Build/Products/Release-iphoneos/D3X.app /tmp/ipa/Payload/ && (cd /tmp/ipa && zip -qry /tmp/D3X.ipa Payload)
ls -la /tmp/D3X.ipa /tmp/ipa/Payload/D3X.app; /usr/libexec/PlistBuddy -c Print /tmp/ipa/Payload/D3X.app/Info.plist | head -40
