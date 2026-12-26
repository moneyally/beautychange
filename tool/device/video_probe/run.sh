#!/usr/bin/env bash
# 켜진 기기에서 작은 앱을 돌리고 구운 영상을 꺼내 온다.  run.sh <기기 id> <android|ios> <앱 폴더> <결과 폴더>
set -uo pipefail
device=$1 os=$2 out=$(mkdir -p "$4" && cd "$4" && pwd)
cd "$3" || exit 2
once() {
  perl -e 'alarm shift; exec @ARGV' 900 flutter test integration_test/video_probe_test.dart -d "$device" --reporter expanded 2>&1 |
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
  return "${PIPESTATUS[0]}"
}
once
code=$?
# 흉내 아이폰이 앱을 켜다 굳을 때가 있다 (시험 첫 줄도 안 나온다) → 껐다 켜고 한 번 더. 시험이 시작한 뒤에 진 것은 진 것이다.
if [ "$code" != 0 ] && [ "$os" = ios ] && ! grep -q 'PROBE' "$out/log.txt"; then
  echo '앱이 안 켜졌다 — 흉내 폰을 다시 켠다' | tee -a "$out/log.txt"
  xcrun simctl shutdown "$device"
  xcrun simctl boot "$device" && xcrun simctl bootstatus "$device" -b
  once
  code=$?
fi
[ "$os" = android ] && perl -e 'alarm shift; exec @ARGV' 60 adb -s "$device" logcat -d >"$out/logcat.txt" 2>/dev/null
grep -q PROBE_DONE "$out/log.txt" || code=1
exit "$code"
