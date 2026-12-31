#!/bin/bash
# Fills a simulated iPhone with a pretend camera roll, then opens every screen and makes two films. screens.sh <device id> <app> <output folder>
ID=$1; APP=$2; O=$3; A=uk.co.jzmxl.blink; M="$PWD/test/media"; mkdir -p "$O"
xcrun simctl install "$ID" "$APP"; xcrun simctl status_bar "$ID" override --time 9:41 --batteryState charged --batteryLevel 100 || true
show() { xcrun simctl launch --terminate-running-process "$ID" $A -year 2026 "$@" > /dev/null; }
shot() { xcrun simctl io "$ID" screenshot "$O/$1.png" 2> /dev/null; }
xcrun simctl privacy "$ID" reset photos $A; show; sleep 12; shot 00welcome
xcrun simctl privacy "$ID" grant photos $A; xcrun simctl privacy "$ID" grant photos-add $A
D=$(xcrun simctl get_app_container "$ID" $A data)
show -seed "$M"; for i in $(seq 60); do sleep 3; [ -f "$D/Documents/seeded.txt" ] && break; done; cp "$D/Documents/seeded.txt" "$O/" || echo "never seeded"
show -look wall; sleep 6; shot 01looking; S=$(date +%s)
for i in $(seq 120); do sleep 5; n=$(python3 -c "import json,sys;print(len(json.load(open(sys.argv[1]))['found']))" "$D/Library/Application Support/Blink/diary.json" 2> /dev/null || echo 0); [ "$n" -ge 165 ] && break; done
echo "measured $n days in $(($(date +%s) - S)) seconds" | tee "$O/measured.txt"; cp "$D/Library/Application Support/Blink/diary.json" "$O/"
for l in wall strip tear; do
  show -look $l; sleep 7; shot $l-days; show -look $l -day 2026-12-12; sleep 7; shot $l-choices; show -look $l -day 2026-12-03; sleep 5; shot $l-nothing
  show -look $l -screen play -day 2026-12-06; sleep 5; for k in 1 2 3; do shot $l-play$k; done
  show -look $l -screen films; sleep 5; shot $l-films; show -look $l -screen settings; sleep 5; shot $l-settings; show -look $l -screen settings -end yes; sleep 5; shot $l-private
done
show -look wall -screen edit -day 2026-12-08; sleep 8; shot wall-edit; show -look tear -screen edit -day 2026-12-10; sleep 8; shot tear-live
show -look strip -day 2026-12-13; sleep 7; shot strip-photo; show -look wall -year 2024; sleep 5; shot wall-emptyyear
xcrun simctl ui "$ID" content_size accessibility-large; for s in films settings days; do show -look wall -screen $s; sleep 6; shot big-$s; done; show -look strip; sleep 6; shot big-strip; xcrun simctl ui "$ID" content_size large
film() { # film <name> <extra arguments>: makes December and waits for it
  local n=$1; shift; rm -f "$D/Library/Application Support/Blink/Films/"*; show -screen make -whole NO "$@"; sleep 6; shot making-$n
  [ "$n" = upright ] && { lsof -nP -i -a -p "$(pgrep -x Blink | head -1)" > "$O/connections.txt" 2>&1; xcrun simctl launch "$ID" com.apple.Preferences > /dev/null; sleep 8; xcrun simctl launch "$ID" $A > /dev/null; }
  for i in $(seq 90); do sleep 4; ls "$D/Library/Application Support/Blink/Films/"*.mp4 > /dev/null 2>&1 && break; done; sleep 3; shot made-$n; cp "$D/Library/Application Support/Blink/Films/"*.mp4 "$O/$n.mp4" || echo "no $n film"
}
film upright -look tear -fill NO -date YES; film wide -look strip -upright NO -fill YES -date YES -music "$M/tune.m4a"; film sound -look wall -fill YES
find "$D/Library" "$D/Documents" "$D/tmp" -type f | sed "s|$D||" | grep -v Caches/com.apple > "$O/files.txt"; for f in "$D/Library/Application Support/Blink" "$D/Library/Application Support/Blink/diary.json"; do xattr -p com.apple.metadata:com_apple_backup_excludeItem "$f" > /dev/null 2>&1 && echo "not backed up: $f" >> "$O/files.txt"; done
for f in $(ls ~/Library/Logs/DiagnosticReports 2> /dev/null | grep -i blink | head -3); do cp ~/Library/Logs/DiagnosticReports/$f "$O/crash-$f.txt"; done
cd "$O" && for f in *.png; do sips -Z 1100 "$f" > /dev/null; done; ls
