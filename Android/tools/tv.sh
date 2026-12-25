#!/bin/bash
# On a television without a touch screen: the same walk with the keys of a remote only.
# FIRETV=1 (firetv.yml) walks further, and first without any game (bare.apk).
id=com.oliververnoum.undertaleport
shot() { sleep 2; adb exec-out screencap -p > "out/tv-$1.png"; }
key() { for k in "$@"; do adb shell input keyevent "$k"; sleep 0.4; done; }
dump() { rm -f ui.xml; adb shell rm -f /sdcard/ui.xml; adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull -q /sdcard/ui.xml ui.xml >/dev/null 2>&1; }
# Moves the focus with the arrows to what is called so. That this works is part of the test.
to() {
  for n in $(seq 1 60); do
    dump
    k=$(python3 -I -c '
import re,sys
name,n=sys.argv[1],int(sys.argv[2])
try: s=open("ui.xml",encoding="utf-8").read()
except OSError: print("DPAD_DOWN"); sys.exit()
focus=target=None
for node in re.findall(r"<node [^>]*>",s):
    a=dict(re.findall(r"([\w-]+)=\"([^\"]*)\"",node)); b=list(map(int,re.findall(r"-?\d+",a["bounds"])))
    d=a["content-desc"]; wanted=d==name or d.startswith(name+",")
    if a["focused"]=="true": focus=b
    if wanted and a["focused"]=="true": print("HERE"); sys.exit()
    if wanted and target is None: target=b
if target is None: print("DPAD_DOWN" if n<35 else "DPAD_UP")
elif focus is None: print("DPAD_DOWN")
elif target[1]>=focus[3]: print("DPAD_DOWN")
elif target[3]<=focus[1]: print("DPAD_UP")
else: print("DPAD_RIGHT" if target[0]>focus[0] else "DPAD_LEFT")' "$1" $n)
    [ "$k" = HERE ] && return 0
    key $k
  done
  echo "NOT REACHED: $1" | tee -a out/tv.log
  return 1
}
open() { to "$1" && key DPAD_CENTER; sleep 1; }
start() { adb shell am force-stop $id; adb shell am start -W -n $id/.MainActivity >/dev/null; sleep 6; }

if [ -n "$FIRETV" ]; then
  adb install -r bare.apk; adb shell svc wifi disable
  adb shell settings put secure immersive_mode_confirmations confirmed
  start; shot bare-games
  open "Add UNDERTALE"; shot bare-send
  # Over the network, as a computer would
  adb forward tcp:8123 tcp:8123; dump
  code=$(grep -oE 'text="[0-9]{6}"' ui.xml | grep -oE '[0-9]{6}')
  echo "code $code" >> out/tv.log
  say() { echo "$1: $(curl -s -m 60 -w ' %{http_code}' "${@:2}")" | tee -a out/tv.log; }
  head -c 3000 /dev/urandom > data.win; python3 -I -c 'import zipfile; zipfile.ZipFile("standin.zip","w").write("data.win")'
  printf 'Chara\n' > file0
  say page -o /dev/null http://127.0.0.1:8123/
  say "wrong code" -H "X-Code: no" -T standin.zip http://127.0.0.1:8123/put/undertale
  say "unreadable game" -H "X-Code: $code" -H "X-Name: standin.zip" -T standin.zip http://127.0.0.1:8123/put/undertale
  say "not a kind" -H "X-Code: $code" -T file0 http://127.0.0.1:8123/put/other
  say "save" -H "X-Code: $code" -H "X-Name: file0" -T file0 http://127.0.0.1:8123/put/saves-undertale
  say "save back" -H "X-Code: $code" -o saves.zip http://127.0.0.1:8123/get/undertale.zip
  unzip -l saves.zip | tee -a out/tv.log
  say report -H "X-Code: $code" -o report.txt http://127.0.0.1:8123/get/report.txt; head -1 report.txt >> out/tv.log
  shot bare-sent
  key BACK; sleep 1; say "after leaving (000 = closed)" http://127.0.0.1:8123/
  shot bare-back
  adb logcat -d > out/tv-bare-logcat.txt
  adb uninstall $id >/dev/null
fi

adb install -r test.apk; adb shell svc wifi disable; adb shell settings put secure immersive_mode_confirmations confirmed
adb shell cmd package query-activities -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER | grep -m1 "$id" | tee -a out/tv.log
adb shell getprop ro.product.cpu.abi | tee -a out/tv.log
start; shot games
open UNDERTALE; shot home
open Settings; shot settings
open Controls; shot controls; key BACK; shot settings-back; key BACK; sleep 1
open Saves; shot saves; key BACK; sleep 1
if [ -n "$FIRETV" ]; then
  open Settings; to "Effects"; shot settings-sliders; to "About and licences"; shot settings-end; key DPAD_CENTER; shot about; key BACK; sleep 1; key BACK; sleep 1
  open "Battle Dojo"; open "Show battles"; shot dojo; to "Main boss rush"; key DPAD_CENTER; shot dojo-picked; key DPAD_DOWN DPAD_DOWN; shot dojo-down; key BACK; sleep 1
  open Achievements; shot awards; key DPAD_DOWN DPAD_DOWN DPAD_DOWN DPAD_DOWN DPAD_DOWN DPAD_DOWN; shot awards-down; key BACK; sleep 1
  open Wardrobe; shot wardrobe; key BACK; sleep 1
  open "Mods and extras"; shot extras; key BACK; sleep 1
  shot home-back # the focus is on the button that was left
  open Saves; open "Import PC saves"; shot saves-send; key BACK; sleep 1; shot saves-closed; key BACK; sleep 1
  open Play; shot remote
  # Home and sleep while a page is open: it is still there
  key HOME; sleep 2; adb shell am start -W -n $id/.MainActivity >/dev/null; shot after-home
  key SLEEP; sleep 2; key WAKEUP; sleep 2; shot after-sleep
  open Play; sleep 3; shot played
else
  open Play; sleep 5; shot play
fi
adb logcat -d -s VideoTest:I | tail -2 | tee -a out/tv.log
adb shell pidof $id >> out/tv.log || echo "NOT RUNNING" | tee -a out/tv.log
adb logcat -d > out/tv-logcat.txt; grep -E "FATAL|AndroidRuntime|DEBUG  " out/tv-logcat.txt | head -40
