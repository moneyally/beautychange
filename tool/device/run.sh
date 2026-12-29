#!/usr/bin/env bash
# 켜져 있는 기기에서 앱을 통째로 돌리고, 시험이 'SHOT:<이름>' 을 찍을 때마다 기기 화면을 그대로 찍는다.
#   tool/device/run.sh <기기 id> <android|ios> <결과 폴더>
set -uo pipefail
device=$1 os=$2 out=$(mkdir -p "$3" && cd "$3" && pwd)
app=com.beautychange.app
cd "$(dirname "$0")/../../apps/mobile" || exit 2

# 맥에는 timeout 명령이 없다. 화면 찍기가 멈춰도 시험 전체가 멈추지 않게 초를 정해 끊는다.
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }

shot() {
  if [ "$os" = android ]; then adb -s "$device" exec-out screencap -p >"$out/$1.png"
  else limit 30 xcrun simctl io "$device" screenshot "$out/$1.png" >/dev/null 2>&1; fi
  # 다 찍었다고 앱에 알린다. 글이 늦게 도착해도(아이폰은 1분도 늦는다) 앱이 그 화면에서 기다린다.
  if [ "$os" = android ]; then adb -s "$device" shell run-as $app touch "cache/shot_$1"
  else touch "$(limit 30 xcrun simctl get_app_container "$device" $app data)/Library/Caches/shot_$1"; fi
}

# 흉내 폰이 느려 다른 프로그램(홈 화면)이 '응답 없음' 창을 우리 화면 위에 띄운다 → 창만 끈다.
[ "$os" = android ] && adb -s "$device" shell settings put global hide_error_dialogs 1

# 아이폰은 미리 구운 앱을 그대로 쓴다. 'flutter test' 는 앱을 처음부터 다시 구워(15분) 켜져 있는 흉내 폰과 겹치고,
# 빌린 맥이 두 번 연달아 연락이 끊겼다 (2026-12-25, 'starves it for CPU/Memory').
start() {
  if [ "$os" = ios ]; then
    # 앱이 찍은 글은 drive 로는 안 나온다 (2026-12-25 실제) → 앱이 파일에 남긴 것을 따라 읽는다.
    flutter drive -d "$device" --driver=test_driver/device_test.dart \
      --use-application-binary=build/ios/iphonesimulator/Runner.app >"$out/drive.txt" 2>&1 &
    local run=$! say='' tail_pid='' code
    while kill -0 $run 2>/dev/null && [ ! -f "$say" ]; do
      sleep 3
      say="$(limit 30 xcrun simctl get_app_container "$device" $app data 2>/dev/null)/Library/Caches/device_say.txt"
    done
    if [ -f "$say" ]; then tail -n +1 -F "$say" 2>/dev/null & tail_pid=$!; fi
    # 멈춤 감시: 앱이 STALL_SEC(10분 — 증명사진 사람 가르기는 8분까지 말없이 기다린다) 동안 한 줄도 안 남기면 그 순간 화면·앱 기록·스레드 모습을 남기고 끊는다.
    # 예전엔 멈추면 단계 시간(60분)을 다 써서 기록이 하나도 안 남았다 (2026-12-28 두 번).
    local size=-1 still=0 now
    while kill -0 $run 2>/dev/null; do
      sleep 10
      now=$(wc -c <"$say" 2>/dev/null || echo 0)
      # 1분마다 앱 메모리·CPU 와 맥 전체 남은 메모리 (멈춤이 메모리 부족 때문인지 보려고).
      if [ $((SECONDS % 60)) -lt 10 ]; then
        pid=$(pgrep -f 'Runner.app/Runner' | head -1)
        printf '%s 앱 %s · 맥 %s\n' "$(date +%T)" \
          "$([ -n "$pid" ] && ps -o rss=,%cpu= -p "$pid" | awk '{printf "%dMB CPU %s%%", $1/1024, $2}')" \
          "$(vm_stat | awk '/page size of/ {p=$8} /Pages free/ {f=$3} /Pages inactive/ {i=$3} END {printf "빈 메모리 %dMB", (f+i)*p/1048576}')" \
          >>"$out/mem.txt"
      fi
      if [ "$now" = "$size" ]; then still=$((still + 10)); else size=$now still=0; fi
      if [ "$still" -ge "${STALL_SEC:-600}" ]; then
        echo "STALL: ${still}초 동안 앱이 아무 말도 안 함 — 기록 남기고 끊음"
        limit 30 xcrun simctl io "$device" screenshot "$out/stall.png" >/dev/null 2>&1
        pid=$(pgrep -f 'Runner.app/Runner' | head -1)
        [ -n "$pid" ] && limit 60 sample "$pid" 5 -file "$out/stall_sample.txt" >/dev/null 2>&1
        top -l 1 -o mem -n 15 >"$out/stall_top.txt" 2>/dev/null
        limit 60 xcrun simctl spawn "$device" log show --last 10m --style compact \
          --predicate 'process == "Runner"' 2>/dev/null | tail -600 >"$out/stall_log.txt"
        kill $run 2>/dev/null
        break
      fi
    done
    wait $run; code=$?
    [ "$still" -ge "${STALL_SEC:-600}" ] && code=1
    sleep 5
    [ -n "$tail_pid" ] && kill $tail_pid 2>/dev/null
    cat "$out/drive.txt"
    return $code
  # DEVICE_TEST·DEVICE_DEFINES 로 다른 시험을 돌린다 (ai_live.yml: 진짜 서버 주소를 넣은 소담 시험).
  else flutter test "${DEVICE_TEST:-integration_test/device_test.dart}" -d "$device" --reporter expanded ${DEVICE_DEFINES:-}; fi
}

# 앱을 새로 굽지 않으니 시험이 앞 판의 앱으로 돌 수 없게, 없으면 바로 멈춘다.
if [ "$os" = ios ] && [ ! -d build/ios/iphonesimulator/Runner.app ]; then echo '구운 앱이 없음'; exit 2; fi

start 2>&1 |
  while IFS= read -r line; do
    printf '%s %s\n' "$(date +%T)" "$line" | tee -a "$out/log.txt"
    case $line in
      *SHOT:*) shot "$(printf '%s' "${line##*SHOT:}" | tr -cd 'a-z0-9_')" </dev/null ;;
      # 'RESULT_FILE:<경로>' 또는 'RESULT_FILE:<이름>=<경로>'
      *RESULT_FILE:*)
        file=$(printf '%s' "${line##*RESULT_FILE:}" | tr -d '\r') name=result
        case $file in *=*) name=$(printf '%s' "${file%%=*}" | tr -cd 'a-z0-9_') file=${file#*=} ;; esac
        if [ "$os" = android ]; then
          adb -s "$device" exec-out run-as $app cat "$file" >"$out/$name.${file##*.}" </dev/null
        else cp "$file" "$out/$name.${file##*.}"; fi ;;
      # 카메라 권한을 준다 (권한 창은 시험이 누를 수 없다). 줬다는 표시를 남긴다.
      # 사진 권한 (앱 안 사진 격자를 띄우려고, ai_live).
      *GRANT:photos*)
        adb -s "$device" shell pm grant $app android.permission.READ_MEDIA_IMAGES </dev/null &&
          adb -s "$device" shell run-as $app touch cache/granted_photos </dev/null ;;
      *GRANT:camera*)
        adb -s "$device" shell pm grant $app android.permission.CAMERA </dev/null &&
          adb -s "$device" shell run-as $app touch cache/granted_camera </dev/null ;;
    esac
  done
code=${PIPESTATUS[0]}
# 흉내 폰이 멈추면 adb 도 답이 없다 → 끊고 그때까지의 기록이라도 올린다 (2026-12-25 에 35분 매달려 있었다).
[ "$os" = android ] && limit 60 adb -s "$device" logcat -d >"$out/logcat.txt" 2>/dev/null
# 앱이 통째로 꺼졌으면(시험은 'did not complete' 만 남긴다) 꺼진 기록을 함께 남긴다.
if [ "$os" = ios ]; then
  cp ~/Library/Logs/DiagnosticReports/Runner*.ips "$out/" 2>/dev/null
  # 그래픽 오류만 따로 (덜 그린 그림·빠진 글자가 그래픽 메모리 부족 때문인지 보려고, 2026-12-29).
  # 흉내 폰은 맥의 그래픽을 빌려 쓴다 — 빌린 인텔 맥은 'Apple Paravirtualized Graphics Device, VRAM 64 MB'.
  system_profiler SPDisplaysDataType 2>/dev/null | grep -E 'Chipset|VRAM|Metal' >"$out/gpu.txt"
  limit 120 xcrun simctl spawn "$device" log show --last 40m --style compact \
    --predicate 'process == "Runner" AND (messageType == error OR messageType == fault OR eventMessage CONTAINS[c] "metal" OR eventMessage CONTAINS[c] "impeller" OR eventMessage CONTAINS[c] "texture" OR eventMessage CONTAINS[c] "allocat")' \
    2>/dev/null | grep -v MLKITx | tail -3000 >"$out/gpu_log.txt"
  xcrun simctl spawn "$device" log show --last 5m --style compact --predicate 'process == "Runner"' 2>/dev/null |
    grep -v 'UIKit:BackgroundTask' | tail -400 >"$out/device_log.txt"
fi
# 시험이 통과로 끝나도 마지막 줄까지 못 갔으면 실패다.
grep -q "${DEVICE_DONE:-DEVICE_TEST_DONE}" "$out/log.txt" || code=1
exit "$code"
