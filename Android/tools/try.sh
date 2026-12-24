#!/bin/bash
# In the emulator, with stand-in files: walks through the menus by key and takes pictures.
id=com.oliververnoum.undertaleport
shot() { sleep 2; adb exec-out screencap -p > "out/$1.png"; }
key() { for k in "$@"; do adb shell input keyevent "$k"; sleep 0.4; done; }
adb install -r test.apk && adb logcat -c
adb shell am start -W -n $id/.MainActivity; sleep 6; shot chooser
key DPAD_DOWN DPAD_UP DPAD_CENTER; shot home
key DPAD_DOWN DPAD_CENTER; shot spoilers
key DPAD_UP DPAD_CENTER; sleep 1; shot dojo
key BACK; shot back
i=1
for page in awards wardrobe extras settings saves; do
  key DPAD_DOWN; for n in $(seq 1 8); do key DPAD_UP; done; for n in $(seq 1 $((++i))); do key DPAD_DOWN; done
  key DPAD_CENTER; shot $page; key BACK; sleep 1
done
for n in $(seq 1 9); do key DPAD_UP; done
key DPAD_CENTER; sleep 5; shot play
adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 1; sleep 3; shot landscape
adb shell pidof $id || echo "NOT RUNNING"
adb logcat -d > out/logcat.txt; grep -E "FATAL|AndroidRuntime|Butterscotch|DEBUG  " out/logcat.txt | head -60
