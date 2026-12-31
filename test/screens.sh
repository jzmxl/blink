#!/bin/bash
# Fills a simulated iPhone with a pretend camera roll, then opens every screen, or makes three films from December.
# screens.sh <device id> <app> <output folder> <screens or films>
ID=$1; APP=$2; O=$3; JOB=$4; A=uk.co.jzmxl.blink; M="$PWD/test/media"; mkdir -p "$O"
xcrun simctl install "$ID" "$APP"; xcrun simctl status_bar "$ID" override --time 9:41 --batteryState charged --batteryLevel 100 || true
show() { xcrun simctl launch --terminate-running-process "$ID" $A -AppleLanguages "(en-GB)" -AppleLocale en_GB -year 2026 "$@" > /dev/null; }
shot() { xcrun simctl io "$ID" screenshot "$O/$1.png" 2> /dev/null; }
show; sleep 12; shot 00welcome; xcrun simctl terminate "$ID" $A
# Newer simulators don't always listen to the usual command for allowing photos, so check it worked and try other ways if not.
D=$(xcrun simctl get_app_container "$ID" $A data); T=~/Library/Developer/CoreSimulator/Devices/$ID/data/Library/TCC/TCC.db
allowed() { rm -f "$D/Documents/access.txt"; show; for i in 1 2 3 4 5 6 7 8; do sleep 2; [ -f "$D/Documents/access.txt" ] && break; done; echo "$1: $(cat "$D/Documents/access.txt" 2>&1)" | tee -a "$O/access.txt"; grep -q all "$D/Documents/access.txt"; }
xcrun simctl privacy "$ID" grant photos $A; allowed "usual way" || {
  sqlite3 "$T" ".schema access" "select * from access" >> "$O/access.txt" 2>&1
  xcrun simctl shutdown "$ID"; sqlite3 "$T" "delete from access where client='$A' and service like 'kTCCServicePhotos%'; insert into access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier,flags) values ('kTCCServicePhotos','$A',0,2,2,2,'UNUSED',0),('kTCCServicePhotosAdd','$A',0,2,2,2,'UNUSED',0);" >> "$O/access.txt" 2>&1
  xcrun simctl boot "$ID"; xcrun simctl bootstatus "$ID" -b > /dev/null; allowed "in the settings file"; } || {
  brew tap wix/brew > /dev/null 2>&1; brew install applesimutils > /dev/null 2>&1; applesimutils --byId "$ID" --bundle $A --setPermissions "photos=YES" >> "$O/access.txt" 2>&1; allowed "with applesimutils"; } || { shot 01stuck; echo "photos weren't allowed"; cat "$O/access.txt"; exit 1; }
xcrun simctl status_bar "$ID" override --time 9:41 --batteryState charged --batteryLevel 100 || true
if [ "$JOB" = films ]; then S=$(mktemp -d); cp "$M"/* "$S/"; grep -E "^(2026-12|2026-01-0|2025-12)" "$M/plan.txt" > "$S/plan.txt"; M=$S; fi; DAYS=$(cut -c1-10 "$M/plan.txt" | grep ^2026 | sort -u | wc -l)
# Changes some days the way a person would.
edit() { xcrun simctl terminate "$ID" $A 2> /dev/null; python3 test/edits.py "$D/Library/Application Support/Blink/diary.json" "$D/Documents/old.blinkbackup"; cp "$D/Library/Application Support/Blink/diary.json" "$O/edited.json"; }
show -seed "$M"; for i in $(seq 150); do sleep 3; [ -f "$D/Documents/seeded.txt" ] && break; done; cp "$D/Documents/seeded.txt" "$O/" || echo "never seeded"
show -look wall; sleep 6; shot 01looking; S=$(date +%s)
for i in $(seq 260); do sleep 5; n=$(grep -c " done$" "$D/Documents/notes.txt"); [ "$n" -ge "$DAYS" ] && break; [ $i = 24 ] && [ "$n" = 0 ] && { shot 01stuck; cp "$D/Documents/notes.txt" "$O/"; echo "nothing was measured"; exit 1; }; done; sleep 3
echo "measured $n days in $(($(date +%s) - S)) seconds" | tee "$O/measured.txt"; cp "$D/Library/Application Support/Blink/diary.json" "$D/Documents/notes.txt" "$O/"
if [ "$JOB" = screens ]; then
for l in wall strip tear; do
  show -look $l; sleep 7; shot $l-days; show -look $l -day 2026-12-12; sleep 7; shot $l-choices; show -look $l -day 2026-12-03; sleep 5; shot $l-nothing
  show -look $l -screen play -day 2026-12-06; sleep 5; for k in 1 2 3; do shot $l-play$k; done
  show -look $l -screen films; sleep 5; shot $l-films; show -look $l -screen maker; sleep 7; shot $l-maker; show -look $l -screen maker -end yes; sleep 7; shot $l-maker2; show -look $l -screen settings; sleep 5; shot $l-settings; show -look $l -screen settings -end yes; sleep 5; shot $l-private
done
show -look wall -screen edit -day 2026-12-08; sleep 8; shot wall-edit; show -look tear -screen edit -day 2026-12-10; sleep 8; shot tear-live
show -look strip -day 2026-12-13; sleep 7; shot strip-photo; show -look wall -year 2019; sleep 5; shot wall-emptyyear
xcrun simctl ui "$ID" content_size accessibility-large; for s in films maker settings days edit; do show -look wall -screen $s; sleep 6; shot big-$s; done; show -look strip; sleep 6; shot big-strip; xcrun simctl ui "$ID" content_size large
edit; for t in clip add length frame light sound; do show -look strip -day 2026-12-02 -tool $t; sleep 7; shot tool-$t; done
show -look strip -day 2026-12-04 -tool clip; sleep 7; shot tool-two; show -look strip -day 2026-12-01 -tool frame; sleep 7; shot tool-turned; show -look strip -day 2026-12-06 -tool frame; sleep 7; shot tool-zoomed
show -look wall -screen edit -day 2026-12-04; sleep 7; shot wall-two; show -look tear -day 2026-12-02; sleep 7; shot tear-caption; show -look wall -day 2026-12-02; sleep 7; shot wall-caption; show -look tear -screen edit -day 2026-12-02 -tool light; sleep 7; shot tear-light
show -look strip -day 2026-12-02 -sheet caption; sleep 8; shot sheet-caption; show -look tear -screen edit -day 2026-12-02 -sheet elsewhere; sleep 9; shot sheet-elsewhere; show -look strip -day 2026-12-02 -sheet share; sleep 14; shot sheet-share
show -look tear -screen maker -film '{"shape":"wide","fill":false,"backdrop":"white","filter":"mono","places":true,"music":"beat.m4a","beat":true,"corner":"topRight"}' -music "$M/beat.m4a"; sleep 9; shot maker-choices
for l in wall strip tear; do show -look $l -screen rewind -rewind 2026-12-31; sleep 9; shot $l-rewind; show -look $l -screen project; sleep 8; shot $l-project; done
show -look strip -screen cinema -rewind 2026-12-31; sleep 6; shot cinema; show -look wall -screen rewind -rewind 2026-02-29; sleep 5; shot rewind-none; show -look tear -screen newproject; sleep 9; shot newproject; show -look strip -screen maker -preset trip; sleep 9; shot maker-trip; show -look wall -screen maker -preset best; sleep 9; shot maker-best
cp /tmp/blink-glance/glance.json "$O/" 2> /dev/null || echo "no widget data"
# Sends a project, then opens the file the way somebody else's iPhone would.
show -look tear -screen project -send yes; sleep 3; shot packing; for i in $(seq 40); do sleep 3; P=$(find "$D/tmp/Scratch" -name "*.blinkproject" 2> /dev/null | head -1); [ -n "$P" ] && sleep 4 && break; done; shot sending; cp "$P" "$O/sent.blinkproject"; cp "$P" "$D/Documents/Garden.blinkproject"
show -look tear -open "$D/Documents/Garden.blinkproject"; sleep 6; shot arrived; show -look tear -open "$D/Documents/Garden.blinkproject" -accept yes; sleep 12; shot accepted; xcrun simctl terminate "$ID" $A; cp "$D/Library/Application Support/Blink/diary.json" "$O/received.json"; ls "$D/Library/Application Support/Blink/Clips" > "$O/clips.txt"
show -look wall -open "$D/Documents/old.blinkbackup" -accept yes; sleep 9; shot restored; xcrun simctl terminate "$ID" $A; cp "$D/Library/Application Support/Blink/diary.json" "$O/restored.json"
fi
film() { # film <name> <extra arguments>: makes December and waits for it
  local n=$1; shift; echo "== $n" >> "$D/Documents/notes.txt"; rm -f "$D/Library/Application Support/Blink/Films/"*; show -screen make "$@"; sleep 6; shot making-$n
  [ "$n" = upright ] && { lsof -nP -i -a -p "$(pgrep -x Blink | head -1)" > "$O/connections.txt" 2>&1; xcrun simctl launch "$ID" com.apple.Preferences > /dev/null; sleep 8; xcrun simctl launch "$ID" $A > /dev/null; sleep 4; shot making-again; }
  for i in $(seq 75); do sleep 4; ls "$D/Library/Application Support/Blink/Films/"*.mp4 > /dev/null 2>&1 && break; done; sleep 3; shot made-$n; cp "$D/Library/Application Support/Blink/Films/"*.mp4 "$O/$n.mp4" || echo "no $n film"
}
if [ "$JOB" = films ]; then
  film upright -look tear -film '{"fill":false}'; film wide -look strip -film '{"shape":"wide","music":"tune.m4a"}' -music "$M/tune.m4a"; film sound -look wall
  edit; film edited -look wall -from 2026-12-01 -to 2026-12-10 -film '{"places":true}'
  film beat -look strip -from 2026-12-14 -to 2026-12-31 -film '{"shape":"wide","music":"beat.m4a","beat":true,"speed":1.5,"filter":"mono","corner":"topLeft"}' -music "$M/beat.m4a"
  film square -look tear -from 2026-12-20 -to 2026-12-22 -film '{"shape":"square","uhd":true,"fill":false,"backdrop":"white","places":true,"corner":"topRight"}'
  film stars -look wall -from 2026-12-01 -to 2026-12-31 -film '{"stars":true,"speed":2}'
  film years -look wall -from 2025-12-30 -to 2026-01-02
  film project -look tear -preset project; film best -look wall -preset best
fi; cp "$D/Documents/notes.txt" "$O/"
find "$D/Library" "$D/Documents" "$D/tmp" -type f | sed "s|$D||" | grep -v Caches/com.apple > "$O/files.txt"; for f in "$D/Library/Application Support/Blink" "$D/Library/Application Support/Blink/diary.json"; do xattr -p com.apple.metadata:com_apple_backup_excludeItem "$f" > /dev/null 2>&1 && echo "not backed up: $f" >> "$O/files.txt"; done
for f in $(ls ~/Library/Logs/DiagnosticReports 2> /dev/null | grep -i blink | head -3); do cp ~/Library/Logs/DiagnosticReports/$f "$O/crash-$f.txt"; done
cd "$O" && for f in *.png; do sips -Z 1100 "$f" > /dev/null; done; ls
