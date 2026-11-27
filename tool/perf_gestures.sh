#!/usr/bin/env bash
# Drives the map on a connected Android phone with repeatable gestures and
# prints the app's PERF lines (build with --dart-define=PERF_LOG=true).
# Usage: tool/perf_gestures.sh [label]
set -u
ADB="${ANDROID_HOME:-$LOCALAPPDATA/Android/Sdk}/platform-tools/adb"
label="${1:-run}"
"$ADB" logcat -c
# pans across the map area (screen 1080x2340; map is roughly y 450..1500)
for i in 1 2 3 4; do
  "$ADB" shell input swipe 300 1300 800 600 300
  "$ADB" shell input swipe 800 600 300 1300 300
  "$ADB" shell input swipe 900 1000 150 900 250
done
# double-tap zoom in / quick pans while zoomed
for i in 1 2; do
  "$ADB" shell "input tap 540 1000; sleep 0.08; input tap 540 1000"
  sleep 0.6
  "$ADB" shell input swipe 200 1200 900 700 300
done
# drag the bottom sheet up and down
"$ADB" shell input swipe 540 1700 540 600 400
"$ADB" shell input swipe 540 600 540 1750 400
sleep 2.5
echo "== $label"
"$ADB" logcat -d -s flutter:* | grep PERF
