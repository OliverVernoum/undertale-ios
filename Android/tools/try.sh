#!/bin/bash
# In the emulator, with stand-in files: walks through the menus by key and takes pictures.
id=com.oliververnoum.undertaleport
shot() { sleep 2; adb exec-out screencap -p > "out/$1.png"; }
key() { for k in "$@"; do adb shell input keyevent "$k"; sleep 0.4; done; }
open() { for n in $(seq 1 14); do key DPAD_UP; done; for n in $(seq 1 $1); do key DPAD_DOWN; done; key DPAD_CENTER; }
# The first pages without the question of the updater
adb install -r test.apk && adb logcat -c; adb shell svc wifi disable; adb shell svc data disable
adb shell am start -W -n $id/.MainActivity; sleep 6
adb shell settings put secure immersive_mode_confirmations confirmed
key BACK; adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity; sleep 5; shot chooser
key DPAD_DOWN DPAD_UP DPAD_CENTER; shot home
key DPAD_DOWN DPAD_CENTER; shot spoilers
key DPAD_CENTER; sleep 1; shot dojo
open 5; key DPAD_UP DPAD_UP DPAD_CENTER; shot dojo-rules; key BACK; sleep 1; shot back
adb shell cmd window set-ignore-orientation-request false 2>/dev/null
# The start page: Games, Play, then two beside each other
home() {
  case $1 in play) n=1;; dojo|saves) n=2;; awards|wardrobe) n=3;; extras|settings) n=4;; fans) n=5;; phone) n=6;; dog) n=7;; esac
  for k in $(seq 1 14); do key DPAD_UP; done; for k in $(seq 1 $n); do key DPAD_DOWN; done
  case $1 in saves|wardrobe|settings) key DPAD_RIGHT;; esac
  key DPAD_CENTER
}
for page in awards wardrobe extras settings saves fans phone; do home $page; shot $page; key BACK; sleep 1; done
# The stand-in of the fight that is a page: with its buttons, in the pause menu and back
home fans; open 1; shot cats-asks; key DPAD_CENTER; sleep 9; key Z X DPAD_LEFT; shot cats; adb shell input keyevent BACK; sleep 6; shot cats-paused; key DPAD_CENTER; shot cats-on; adb shell input keyevent BACK; sleep 1
for n in $(seq 1 9); do key DPAD_DOWN; done; key DPAD_CENTER; sleep 1; key DPAD_CENTER; shot cats-left; key BACK; sleep 1
home phone; for n in 1 2 3 4; do key DPAD_CENTER; done; key DPAD_DOWN DPAD_DOWN DPAD_DOWN DPAD_RIGHT DPAD_RIGHT DPAD_CENTER; shot call; key BACK; sleep 1
home dog; sleep 3; shot dog; key BACK; sleep 1
home extras; for n in $(seq 1 30); do key DPAD_DOWN; done; key DPAD_UP DPAD_CENTER; shot fun; key BACK; sleep 1
home settings; open 3; shot modfiles; key BACK; for n in $(seq 1 45); do key DPAD_DOWN; done; key DPAD_CENTER; shot about; key BACK BACK; sleep 1
# Any start after the first: it must not pause itself, see otherSound. The stand-in game cannot run, so the log tells
adb logcat -c; for n in 1 2 3; do home play; sleep 4; key DPAD_CENTER; sleep 1; done
adb logcat -d -s Sound:I | grep -c "focus -" | tee out/sound.log
home wardrobe; key DPAD_DOWN DPAD_CENTER; shot pin; key BACK; sleep 1; key BACK; sleep 1
# Z goes down and to the left, the D-pad grows, and both are still there after a restart
edit() { home settings; open 1; [ $1 = edit ] && shot controls; open 9; shot $1; }
edit edit
adb shell input swipe 933 1497 560 1900 900; shot edit-moved
adb shell input tap 250 1500; for n in 1 2 3; do adb shell input tap 386 360; done; shot edit-larger
key BACK; sleep 1; shot edit-done; key BACK
adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity; sleep 5; key DPAD_DOWN DPAD_UP DPAD_CENTER; sleep 1
edit edit-kept; adb shell input tap 583 360; shot edit-reset; key BACK BACK BACK; sleep 1
home play; sleep 5; shot play
adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 1; sleep 3; shot landscape
adb logcat -d -s VideoTest:I | tail -2 | tee out/video.log
adb shell pidof $id || echo "NOT RUNNING"
adb logcat -d > out/logcat.txt; grep -E "FATAL|AndroidRuntime|Butterscotch|DEBUG  " out/logcat.txt | head -60
adb shell settings put system user_rotation 0; adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity --ez photo true  --ez report true; sleep 5; shot photo
key DPAD_DOWN DPAD_CENTER; shot photo-saved; adb shell ls /sdcard/Pictures/UNDERTALE | tee out/photos.log
adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity --ez hosts true; sleep 1; adb exec-out screencap -p > out/hosts.png; sleep 5; shot hosts-typed; key DPAD_CENTER; sleep 4; shot hosts-next
# Whoever has a font of their own
for who in awards extras; do adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity --es hosts $who; sleep 7; shot font-$who; done
# The start of a battle, who walks by, and the seasons
adb shell settings put global animator_duration_scale 1 # the emulator is without, and then nothing moves
adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity --ez save true; sleep 4; shot save-box
adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity --ez garden true; sleep 5; shot garden; key DPAD_DOWN; for r in 1 2; do for n in 1 2 3 4; do key DPAD_CENTER DPAD_RIGHT; done; key DPAD_DOWN DPAD_LEFT DPAD_LEFT DPAD_LEFT DPAD_LEFT; done; shot garden-all; key BACK; key BACK; sleep 1; shot garden-home
for season in petals bats confetti; do adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity --es season $season; sleep 4; shot season-$season; done
key DPAD_DOWN DPAD_UP DPAD_CENTER; sleep 7; shot walker
home play & sleep 6; for n in $(seq 10 27); do adb exec-out screencap -p > out/battle$n.png; done; wait
# What Discord hears: the menus, and nothing once the app is in the background
adb install -r discord.apk; adb logcat -c; adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity --es discord 123456789012345678; sleep 6
key DPAD_DOWN DPAD_UP DPAD_CENTER; sleep 1
home settings; for n in $(seq 1 17); do key DPAD_DOWN; done; shot settings-discord; key BACK; sleep 1; home play; sleep 5; key DPAD_CENTER; sleep 4; key HOME; sleep 3
adb logcat -d -s Standin:I | cut -c30- | tee out/discord.log
for part in "open 123456789012345678 1" ready '"details":"In the menus"' '"activity":null' close; do grep -qF -- "$part" out/discord.log || echo "DISCORD DID NOT HEAR $part" | tee -a out/discord.log; done
# A long press on the icon goes straight into a game
adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity --es play undertale; sleep 6; shot quick
adb shell dumpsys shortcut $id | grep -oE "id=(undertale|deltarune|icon)" | sort -u | tee out/quick.log
# A small update without games: they are still there
adb shell settings put system user_rotation 0
adb install -r update.apk; adb shell am start -W -n $id/.MainActivity; sleep 5; shot updated
# The app updates itself
press() { # the button of Android with one of these words
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null; adb pull -q /sdcard/ui.xml ui.xml >/dev/null
  at=$(python3 -c "
import re,sys
for n in re.findall(r'<node [^>]*>', open('ui.xml').read()):
    t=re.search(r' text=\"([^\"]*)\"',n).group(1); b=list(map(int,re.findall(r'\d+',re.search(r'bounds=\"([^\"]*)\"',n).group(1))))
    if t.lower() in sys.argv[1:]: print((b[0]+b[2])//2,(b[1]+b[3])//2); break" "$@"); echo "press $* at $at"; [ -n "$at" ] && adb shell input tap $at
}
adb shell svc wifi enable; adb shell svc data enable; sleep 12
adb shell appops set $id REQUEST_INSTALL_PACKAGES allow
adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity; sleep 10; shot self-ask
key DPAD_DOWN DPAD_UP DPAD_CENTER; sleep 20; shot self-android
press update install; sleep 15
{ echo "had 0.$GITHUB_RUN_NUMBER"; adb shell dumpsys package $id | grep versionName; } | tee out/self.log
adb shell am start -W -n $id/.MainActivity; sleep 5; shot self-done
adb logcat -d > out/logcat.txt
