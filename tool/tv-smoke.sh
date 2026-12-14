#!/usr/bin/env bash
# Android 11's Google APIs x86 emulator translates armeabi-v7a libraries.
# Exercise the actual APK on a fresh disposable emulator, with no user data.
set -euo pipefail
out=build/tv-smoke
mkdir -p "$out"
app=com.sn1derhere.kazumi.tv
adb shell getprop ro.product.cpu.abilist
adb shell wm density 213
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb install build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk
adb logcat -c
trap 'adb logcat -d -s AndroidRuntime:E flutter:E libc:F > "$out/errors.txt"' EXIT
adb shell am start -W -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER -p "$app"
capture() {
  sleep "$1"
  adb exec-out screencap -p > "$out/$2.png"
  adb shell pidof "$app"
}
capture 14 welcome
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
if cmp -s "$out/welcome.png" "$out/settings.png"; then
  echo 'D-pad did not change the screen'
  exit 1
fi
