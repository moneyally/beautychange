#!/usr/bin/env bash
# 켜진 기기에서 작은 앱을 돌리고 구운 영상을 꺼내 온다.  run.sh <기기 id> <android|ios> <앱 폴더> <결과 폴더>
set -uo pipefail
device=$1 os=$2 out=$(mkdir -p "$4" && cd "$4" && pwd)
cd "$3" || exit 2
flutter test integration_test/video_probe_test.dart -d "$device" --reporter expanded 2>&1 |
  while IFS= read -r line; do
    printf '%s %s\n' "$(date +%T)" "$line" | tee -a "$out/log.txt"
    case $line in
      *'PROBE_FILE:'*)
        f=$(printf '%s' "${line##*PROBE_FILE:}" | tr -d '\r') name=${f%%=*} path=${f#*=}
        if [ "$os" = android ]; then
          adb -s "$device" exec-out run-as com.beautychange.video_probe cat "$path" >"$out/$name.mp4" </dev/null
          adb -s "$device" shell run-as com.beautychange.video_probe touch "$path.copied" </dev/null
        else cp "$path" "$out/$name.mp4" && touch "$path.copied"; fi ;;
    esac
  done
code=${PIPESTATUS[0]}
[ "$os" = android ] && perl -e 'alarm shift; exec @ARGV' 60 adb -s "$device" logcat -d >"$out/logcat.txt" 2>/dev/null
grep -q PROBE_DONE "$out/log.txt" || code=1
exit "$code"
