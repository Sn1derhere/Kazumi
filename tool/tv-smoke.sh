#!/usr/bin/env bash
# Android 11's Google APIs x86 emulator translates armeabi-v7a libraries.
# Exercise the actual APK on a fresh disposable emulator, with no user data.
set -euo pipefail
out=build/tv-smoke
mkdir -p "$out"
app=com.sn1derhere.kazumi.tv
test "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" = 1
adb shell getprop ro.product.cpu.abilist
adb shell wm density 213
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb install build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk
adb logcat -c
trap 'adb logcat -d -s AndroidRuntime:E flutter:I libc:F DEBUG:E linker:E > "$out/errors.txt"' EXIT
# A launcher queries MAIN activities and starts the resulting component.
# am start with only a package restricts implicit matching to DEFAULT.
component="$app/com.example.kazumi.MainActivity"
for category in LEANBACK_LAUNCHER LAUNCHER; do
  adb shell cmd package query-activities --components --user 0 \
    -a android.intent.action.MAIN -c "android.intent.category.$category" \
    -p "$app" | tee "$out/$category.txt"
done
launch() {
  adb shell am start -W -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER -n "$component" | tee "$out/start.txt"
  grep -F 'Status: ok' "$out/start.txt"
}
launch
capture() {
  sleep "$1"
  adb exec-out screencap -p > "$out/$2.png"
  adb shell pidof "$app"
  adb shell dumpsys activity activities | grep -E '(mResumedActivity|ResumedActivity:)' > "$out/$2.activity"
  grep -F "$app/" "$out/$2.activity"
}
capture 14 welcome
# The first D-pad event can leave Android touch mode without reaching Flutter.
adb shell input keyevent KEYCODE_DPAD_DOWN
sleep 1
adb shell input keyevent KEYCODE_DPAD_DOWN
capture 1 terms
adb shell input keyevent KEYCODE_DPAD_CENTER
capture 3 settings
adb shell input keyevent KEYCODE_DPAD_UP
capture 2 focus
adb shell input keyevent KEYCODE_DPAD_RIGHT
adb shell input keyevent KEYCODE_DPAD_CENTER
capture 5 rules
adb shell input keyevent KEYCODE_DPAD_UP
adb shell input keyevent KEYCODE_DPAD_DOWN
capture 2 list
adb shell input keyevent KEYCODE_BACK
capture 2 back
# Move back through the wizard and explicitly choose to continue with no
# external rule installed. The fixture tests rule installation independently.
adb shell input keyevent KEYCODE_DPAD_CENTER
sleep 2
adb shell input keyevent KEYCODE_DPAD_CENTER
capture 2 skip
adb shell input keyevent KEYCODE_DPAD_LEFT
sleep 1
adb shell input keyevent KEYCODE_DPAD_CENTER
capture 9 home
# Check the visible mint outline before sending OK. This avoids accidentally
# opening History if the home page finished loading between key presses.
on_search_button() {
  python3 - <<'PY'
import subprocess
import struct
import sys

screen = subprocess.check_output(["adb", "exec-out", "screencap"])
width, height, fmt = struct.unpack_from("<III", screen)
assert (width, height) == (1280, 720) and fmt in (1, 2)
pixels = screen[-width * height * 4:]
ring = bytes.fromhex("55ffdc")
count = sum(pixels[i:i+3] == ring for y in range(65, 173)
            for i in range(y * width * 4, (y * width + 105) * 4, 4))
print("Search button outline pixels:", count)
sys.exit(0 if count > 180 else 1)
PY
}
for move in LEFT LEFT UP DOWN DOWN LEFT LEFT UP UP UP UP; do
  if on_search_button; then break; fi
  adb shell input keyevent "KEYCODE_DPAD_$move"
  step=$((${step:-0}+1))
  capture 1 "rail-$step-$move"
done
on_search_button
adb shell input keyevent KEYCODE_DPAD_CENTER
capture 3 search
adb shell input text Doraemon
capture 2 typed
adb shell input keyevent KEYCODE_ENTER
capture 10 results
for category in LEANBACK_LAUNCHER LAUNCHER; do
  grep -F "$component" "$out/$category.txt"
done
for pair in 'welcome terms' 'terms settings' 'list back' 'home search' 'search typed' 'typed results'; do
  read -r before after <<< "$pair"
  if cmp -s "$out/$before.png" "$out/$after.png"; then
    echo "Screen did not change from $before to $after"
    exit 1
  fi
done
