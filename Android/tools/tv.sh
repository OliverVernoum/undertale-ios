#!/bin/bash
# On a television without a touch screen: the same walk with the keys of a remote only.
id=com.oliververnoum.undertaleport
shot() { sleep 2; adb exec-out screencap -p > "out/tv-$1.png"; }
key() { for k in "$@"; do adb shell input keyevent "$k"; sleep 0.4; done; }
open() { for n in $(seq 1 14); do key DPAD_UP; done; for n in $(seq 1 $1); do key DPAD_DOWN; done; key DPAD_CENTER; }
adb install -r test.apk; adb shell svc wifi disable
adb shell cmd package query-activities -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER | grep -m1 "$id" | tee out/tv.log
adb shell getprop ro.product.cpu.abi | tee -a out/tv.log
adb shell am start -W -n $id/.MainActivity; sleep 15; shot games
key DPAD_CENTER; shot home
open 6; shot settings
open 1; shot controls; key BACK; key BACK; sleep 1
open 7; shot saves; key BACK; sleep 1
open 8; key DPAD_RIGHT DPAD_CENTER; shot phone; key BACK; sleep 1
open 1; sleep 5; shot play
adb logcat -d -s VideoTest:I | tail -2 | tee -a out/tv.log
adb shell pidof $id >> out/tv.log || echo "NOT RUNNING" | tee -a out/tv.log
adb logcat -d > out/tv-logcat.txt; grep -E "FATAL|AndroidRuntime|DEBUG  " out/tv-logcat.txt | head -40
