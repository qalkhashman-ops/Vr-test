#!/usr/bin/env bash
# Opens the app in Apple's simulator and takes pictures of it.
cd "$(dirname "$0")"; mkdir -p /tmp/shots
xcodebuild -workspace D3X.xcworkspace -scheme D3X -configuration Release -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/ds ARCHS=$(uname -m) CODE_SIGNING_ALLOWED=NO build > /tmp/simlog.txt 2>&1 || { grep -E "error:" /tmp/simlog.txt | sort -u | head; exit 0; }
ID=$(xcrun simctl list devices available | grep -E "iPhone 1[5-7]( Pro)? \(" | head -1 | grep -oE "[0-9A-F-]{36}"); xcrun simctl boot "$ID"; xcrun simctl bootstatus "$ID" -b >/dev/null
xcrun simctl install "$ID" /tmp/ds/Build/Products/Release-iphonesimulator/D3X.app; xcrun simctl privacy "$ID" grant camera com.qalkhashman.d3x
for d in ${DEMOS:-menu wheel keys video yt tiktok settings}; do
  SIMCTL_CHILD_D3X_DEMO=$d xcrun simctl launch --terminate-running-process --console-pty "$ID" com.qalkhashman.d3x > /tmp/shots/$d.txt 2>&1 &
  sleep $([ $d = menu ] && echo 8 || echo 40); xcrun simctl io "$ID" screenshot /tmp/shots/$d.png >/dev/null 2>&1; grep -E "D3X |Fatal|fatal" /tmp/shots/$d.txt | tail -6
done; ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep D3X; for f in $(ls ~/Library/Logs/DiagnosticReports/D3X* 2>/dev/null | head -1); do head -c 6000 "$f"; done; true
