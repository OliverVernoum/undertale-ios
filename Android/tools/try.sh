#!/bin/bash
# In the emulator, with stand-in files: walks through the menus by key and takes pictures.
id=com.oliververnoum.undertaleport
shot() { sleep 2; adb exec-out screencap -p > "out/$1.png"; }
key() { for k in "$@"; do adb shell input keyevent "$k"; sleep 0.4; done; }
adb install -r test.apk && adb logcat -c
adb shell am start -W -n $id/.MainActivity; sleep 6
adb shell settings put secure immersive_mode_confirmations confirmed
key BACK; adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity; sleep 5; shot chooser
key DPAD_DOWN DPAD_UP DPAD_CENTER; shot home
key DPAD_DOWN DPAD_CENTER; shot spoilers
key DPAD_UP DPAD_CENTER; sleep 1; shot dojo
open 1; shot dojo-start; key BACK; sleep 1; shot back
adb shell cmd window set-ignore-orientation-request false 2>/dev/null
open() { for n in 1 2 3 4 5 6 7 8 9; do key DPAD_UP; done; for n in $(seq 1 $1); do key DPAD_DOWN; done; key DPAD_CENTER; }
i=2
for page in awards wardrobe extras settings saves; do open $i; shot $page; key BACK; sleep 1; i=$((i + 1)); done
# Z goes down and to the left, the D-pad grows, and both are still there after a restart
edit() { open 5; key DPAD_CENTER; shot $1; }
edit edit
adb shell input swipe 933 1497 560 1900 900; shot edit-moved
adb shell input tap 250 1500; for n in 1 2 3; do adb shell input tap 386 360; done; shot edit-larger
key BACK; sleep 1; shot edit-done
adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity; sleep 5; key DPAD_DOWN DPAD_UP DPAD_CENTER; sleep 1
edit edit-kept; adb shell input tap 583 360; shot edit-reset; key BACK BACK; sleep 1
for n in $(seq 1 9); do key DPAD_UP; done
key DPAD_CENTER; sleep 5; shot play
adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 1; sleep 3; shot landscape
adb logcat -d -s VideoTest:I | tail -2 | tee out/video.log
adb shell pidof $id || echo "NOT RUNNING"
adb logcat -d > out/logcat.txt; grep -E "FATAL|AndroidRuntime|Butterscotch|DEBUG  " out/logcat.txt | head -60
# A small update without games: they are still there
adb shell settings put system user_rotation 0
adb install -r update.apk; adb shell am start -W -n $id/.MainActivity; sleep 5; shot updated
