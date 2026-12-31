#!/bin/bash
# In the emulator, with the real fight: through the menus by key, then the app's own button on the screen
id=com.oliververnoum.undertaleport
shot() { adb exec-out screencap -p > "out/android-$1.png"; }
key() { for k in "$@"; do adb shell input keyevent "$k"; sleep 0.5; done; }
adb install -r test.apk; adb shell svc wifi disable; adb shell svc data disable; adb logcat -c # it must work offline
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell am start -W -n $id/.MainActivity; sleep 12; key BACK; adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity; sleep 8; shot start; key DPAD_DOWN DPAD_UP DPAD_CENTER; sleep 4; shot home
for n in $(seq 1 14); do key DPAD_UP; done; for n in 1 2 3 4 5; do key DPAD_DOWN; done; key DPAD_CENTER; sleep 2; shot list
key DPAD_UP DPAD_UP DPAD_UP DPAD_UP DPAD_DOWN DPAD_CENTER; sleep 2; shot asks; key DPAD_CENTER; sleep 6; shot loading
z() { adb shell input swipe 933 1497 933 1497 120; }
for n in $(seq -w 1 24); do sleep 6; z; shot "$n"; [ "$n" = 12 ] && { adb shell input keyevent BACK; sleep 3; shot paused; sleep 8; adb shell input tap 540 1132; sleep 4; shot resumed; }; done
adb shell dumpsys media.audio_flinger 2>/dev/null | grep -iE 'standby|frames written' | head -12 > out/audio.log
adb logcat -d | grep -vE "GPU PROFILE|cronet|push_pull" | grep -E "WebFight|chromium|FATAL|AndroidRuntime|OpenGLRenderer|EGL" | cut -c1-260 | tail -120 | tee out/android.log
