#!/usr/bin/env python3
"""써 보기용(출시 방식) 안드로이드 앱을 흉내 폰에 깔고 손가락으로 누르듯 걸어 본다.

  tool/device/try_walk.py <앱.apk> <그림 폴더> <얼굴 사진>

출시 방식은 안 쓰는 코드를 덜어 내서, 개발 방식에서 되던 것이 켜자마자 꺼질 수 있다. 화면의 글자만 보고 누른다.
"""
import os, re, subprocess, sys, time

APK, OUT, FACE = sys.argv[1:4]
APP = 'com.beautychange.app'


def adb(*a, t=90, raw=False):
    r = subprocess.run(['adb', *a], capture_output=True, timeout=t)
    return r.stdout if raw else (r.stdout + r.stderr).decode(errors='replace')


def alive():
    return adb('shell', 'pidof', APP).strip()


def shot(name):
    open(f'{OUT}/{name}.png', 'wb').write(adb('exec-out', 'screencap', '-p', raw=True))


def nodes():
    adb('shell', 'uiautomator', 'dump', '/sdcard/ui.xml')
    x = adb('shell', 'cat', '/sdcard/ui.xml')
    out = []
    for n in re.findall(r'<node [^>]*>', x):
        name = ' '.join(re.findall(r'(?:text|content-desc|hint)="([^"]*)"', n)).strip()
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
        if name and b:
            x0, y0, x1, y1 = map(int, b.groups())
            out.append((name, (x0 + x1) // 2, (y0 + y1) // 2))
    return out


def tap(word, wait=25):
    end = time.time() + wait
    seen = []
    while time.time() < end:
        assert alive(), f'앱이 꺼졌다 ({word} 앞)'
        seen = nodes()
        hit = [n for n in seen if n[0].split('&#10;')[0].strip() == word] or [n for n in seen if word in n[0]]
        if hit:
            print('누름', word, hit[0][1:], flush=True)
            adb('shell', 'input', 'tap', str(hit[0][1]), str(hit[0][2]))
            time.sleep(3)
            return
        time.sleep(1)
    print('못 찾음', word, '| 보이는 것:', [n[0][:24] for n in seen][:40], flush=True)
    raise AssertionError(f'{word} 를 못 찾음')


def face_effect():
    """셀카 카메라에 비친 얼굴에 효과가 그려지나 (카메라에 얼굴 사진을 물렸을 때만).

    글리터는 쉬지 않고 반짝여서 화면 글자를 읽는 도구(uiautomator)가 '화면이 안 멈춘다'며 옛 화면을 돌려준다.
    → 효과를 켠 뒤로는 글자를 읽지 않고, 얼굴 숫자·셔터 자리는 켜기 전에 읽어 두고, 그다음은 찍어서 눈으로 본다.
    """
    seen = ''
    end = time.time() + 60
    while time.time() < end and not re.search(r'얼굴 [1-9]', seen):
        time.sleep(1)
        seen = next((n[0] for n in nodes() if '카메라' in n[0] and '얼굴' in n[0] and '화면' in n[0]), seen)
    print('숫자:', seen.replace('&#10;', ' | '), flush=True)
    assert re.search(r'얼굴 [1-9]', seen), '카메라에 비친 얼굴을 못 찾음'
    assert '윤곽' not in seen, '얼굴 점 모델이 이 폰에서 안 켜짐'
    names = nodes()
    shutter = next((n for n in names if '촬영' in n[0]), None)
    if shutter is None:
        # 셔터 이름을 못 읽어도 화면은 찍는다 (찍는 화면 가운데 큰 단추, 4_camera.png 에서 잰 자리).
        print('셔터 못 읽음 | 보이는 것:', [n[0][:24] for n in names], flush=True)
        shutter = ('촬영', 540, 2016)
    tap('효과')
    time.sleep(8)
    tap('은빛 이슬')
    # 고르면 판이 저절로 닫힌다. 얼굴 사진은 6초마다 90도씩 돈다 → 바로 선 것도 찍히게.
    for k in range(10):
        time.sleep(4)
        shot(f'5_face_{k}')
    adb('shell', 'input', 'tap', str(shutter[1]), str(shutter[2]))


def edit_face():
    """얼굴 사진을 골라 얼굴 도구를 쓴다. 얼굴 찾기 부품이 죽어 있으면 못 찾았다는 말이 뜬다."""
    tap('사진 보정')
    time.sleep(3)
    # 방금 찍은 것이 맨 앞, 넣어 둔 얼굴 사진이 그다음이다.
    photos = [n for n in nodes() if re.search(r'\d+일 사진$', n[0])]
    assert len(photos) >= 2, f'사진 고르는 창에 {len(photos)}장'
    shot('8_grid')
    adb('shell', 'input', 'tap', str(photos[1][1]), str(photos[1][2]))
    time.sleep(8)
    shot('8_open')
    tap('얼굴형')
    tap('얼굴 갸름')
    seen = ' '.join(n[0] for n in nodes())
    shot('9_face_tool')
    assert '얼굴이 보이는 사진' not in seen, '얼굴 사진에서 얼굴을 못 찾음'


def main():
    print(adb('install', '-r', APK, t=300))
    adb('push', FACE, '/sdcard/Pictures/')
    adb('shell', 'content', 'call', '--uri', 'content://media', '--method', 'scan_volume', '--arg', 'external_primary')
    for p in ('CAMERA', 'RECORD_AUDIO', 'READ_MEDIA_IMAGES', 'READ_MEDIA_VISUAL_USER_SELECTED'):
        adb('shell', 'pm', 'grant', APP, f'android.permission.{p}')
    adb('shell', 'settings', 'put', 'global', 'hide_error_dialogs', '1')
    adb('shell', 'cmd', 'locale', 'set-app-locales', APP, '--locales', 'ko-KR')
    adb('logcat', '-c')
    adb('shell', 'monkey', '-p', APP, '-c', 'android.intent.category.LAUNCHER', '1')
    time.sleep(12)
    pid = alive()
    assert pid, '켜지지 않았다'
    shot('1_start')
    tap('시작하기')
    shot('2_age')
    tap('확인')
    time.sleep(3)
    shot('3_home')
    tap('카메라 열기')
    time.sleep(12)
    shot('4_camera')
    tap('효과')
    time.sleep(15)
    shot('5_effects')
    adb('shell', 'input', 'keyevent', 'BACK')
    time.sleep(2)
    if os.environ.get('FRONT') == 'webcam0':
        face_effect()
    else:
        tap('촬영')
    time.sleep(6)
    shot('6_review')
    tap('저장')
    time.sleep(6)
    shot('7_saved')
    adb('shell', 'input', 'keyevent', 'BACK')
    time.sleep(3)
    edit_face()
    broken = [l for l in adb('logcat', '-d').splitlines() if 'Could not instantiate com.google.mlkit' in l]
    assert not broken, f'덜어 내기에서 잘린 부품: {broken[0][-90:]}'
    assert alive() == pid, '중간에 꺼졌다 다시 켜졌다'
    print('끝: 됨')


try:
    main()
except Exception as e:
    print('끝: 안 됨 —', type(e).__name__, e)
    shot('fail')
    sys.exit(1)
finally:
    log = adb('logcat', '-d')
    open(f'{OUT}/logcat.txt', 'w').write(log)
    bad = [l for l in log.splitlines() if re.search(r'FATAL|E AndroidRuntime|E/flutter|E flutter|Could not instantiate|UnsatisfiedLink', l)]
    print('\n'.join(bad[:60]))
