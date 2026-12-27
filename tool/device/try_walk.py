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


def nodes_with(word, wait=60):
    """[word] 가 보일 때까지 다시 읽는다. 느린 흉내 폰은 화면이 움직이는 동안 빈 목록이나 옛 화면을 돌려주곤 한다."""
    end = time.time() + wait
    seen = nodes()
    while time.time() < end and not any(word in n[0] for n in seen):
        time.sleep(2)
        seen = nodes()
    return seen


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


def show_face(turn):
    """카메라에 비칠 그림을 바꿔 끼운다. 흉내 폰은 웹캠 그림의 왼쪽 360칸만 세로 화면에 보여 준다."""
    from PIL import Image
    im = Image.new('RGB', (640, 480), (150, 140, 135))
    im.paste(Image.open(FACE).convert('RGB').resize((330, 330)).rotate(90 * turn), (15, 75))
    im.save('/tmp/face_new.jpg', quality=95)
    os.replace('/tmp/face_new.jpg', '/tmp/face.jpg')


def turned(name):
    """찍은 화면 속 얼굴이 바로 선 것에서 몇 번(90도) 돌아가 있나, 얼마나 닮았나."""
    from PIL import Image, ImageOps
    # 미리보기는 화면 폭 꽉 찬 3:4 칸이다 (위에서 425). 그림은 그 안에서 (45, 225)~(1035, 1215).
    seen = Image.open(f'{OUT}/{name}.png').convert('L').crop((200, 650, 1035, 1640)).resize((40, 40))
    face = Image.open(FACE).convert('L').resize((990, 990))
    def like(a, b):
        a, b = list(a.getdata()), list(b.getdata())
        ma, mb = sum(a) / len(a), sum(b) / len(b)
        up = sum((x - ma) * (y - mb) for x, y in zip(a, b))
        return up / max((sum((x - ma) ** 2 for x in a) * sum((y - mb) ** 2 for y in b)) ** .5, 1e-9)
    # 왼쪽 단추 줄(200칸까지)은 뺀다.
    best = max((like(seen, f.rotate(90 * t).crop((155, 0, 990, 990)).resize((40, 40))), t)
               for f in (face, ImageOps.mirror(face)) for t in range(4))
    print('방향', name, best, flush=True)
    return best[1], best[0]


def sheet_open(name):
    """아래에서 올라온 흰 판이 떠 있나 (판이 없으면 그 자리는 카메라에 비친 바탕이다)."""
    from PIL import Image
    return min(Image.open(f'{OUT}/{name}.png').convert('RGB').getpixel((1060, 1300))) > 235


def face_effect():
    """셀카 카메라에 비친 얼굴에 효과가 제자리에 그려지나 (카메라에 얼굴 사진을 물렸을 때만).

    글리터는 쉬지 않고 반짝여서 화면 글자를 읽는 도구(uiautomator)가 '화면이 안 멈춘다'며 옛 화면을 돌려준다.
    → 누를 자리는 효과를 켜기 전에 다 읽어 두고, 켠 뒤로는 찍어서 눈으로 본다.
    흉내 폰은 한 장 그리는 데 2초가 걸려 효과가 몇 초 늦게 붙는다 → 얼굴은 바로 세워 가만히 둔다.
    """
    for turn in range(4):
        show_face(turn)
        time.sleep(9)
        shot('5_turn')
        t, like = turned('5_turn')
        if t == 0 and like > 0.5:
            break
    else:
        raise AssertionError('카메라에 얼굴이 바로 서지 않음')
    seen = ''
    end = time.time() + 60
    while time.time() < end and not re.search(r'얼굴 [1-9]', seen):
        time.sleep(1)
        seen = next((n[0] for n in nodes() if '카메라' in n[0] and '얼굴' in n[0] and '화면' in n[0]), seen)
    print('숫자:', seen.replace('&#10;', ' | '), flush=True)
    assert re.search(r'얼굴 [1-9]', seen), '카메라에 비친 얼굴을 못 찾음'
    assert '윤곽' not in seen, '얼굴 점 모델이 이 폰에서 안 켜짐'

    def place(names, word):
        hit = [n for n in names if n[0].split('&#10;')[0].strip() == word] or [n for n in names if word in n[0]]
        assert hit, f'{word} 자리를 못 찾음: {[n[0][:16] for n in names][:30]}'
        return hit[0][1], hit[0][2]

    names = nodes_with('효과')
    button = place(names, '효과')
    shutter = next(((n[1], n[2]) for n in names if '촬영' in n[0]), (540, 2016))
    # 판을 열면 카드 그림을 그리느라 화면이 안 쉬어 글자를 못 읽는다 → 판 안은 늘 같은 자리다 (pixel_7 1080×2400, 5_sheet 로 확인).
    cell = (411, 1755)
    picks = [(tab, (x, 1519), cell) for tab, x in (('글리터', 119), ('안경', 281), ('동물', 428), ('보석·볼', 595))]
    for k, (tab, at, cell) in enumerate(picks):
        print('효과', k, tab, flush=True)
        for x, y in (button, at):
            adb('shell', 'input', 'tap', str(x), str(y))
            time.sleep(12)
        shot(f'5_sheet_{k}')
        for _ in range(3):
            adb('shell', 'input', 'tap', str(cell[0]), str(cell[1]))
            time.sleep(20)
            shot(f'5_face_{k}')
            if not sheet_open(f'5_face_{k}'):
                break
        else:
            raise AssertionError(f'{tab} 칸을 눌러도 판이 안 닫힘')
        time.sleep(5)
        shot(f'5_face_{k}b')
    adb('shell', 'input', 'tap', str(shutter[0]), str(shutter[1]))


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


def pull_saved():
    """방금 보관함에 넣은 사진을 꺼내 몇 화소로 저장됐는지 적는다 (ADR 0073 — 고화질이 기본)."""
    found = adb('shell', 'ls -t /sdcard/Pictures/*/*.jpg /sdcard/DCIM/*/*.jpg 2>/dev/null').split()
    if not found:
        print('저장한 사진: 못 찾음')
        return
    raw = adb('exec-out', 'cat', found[0], raw=True)
    open(f'{OUT}/saved.jpg', 'wb').write(raw)
    size = jpeg_size(raw)
    if size is None:
        print('저장한 사진: 크기 못 읽음', found[0], len(raw))
        return
    w, h = size
    print(f'저장한 사진: {found[0]} {w}x{h} ({w * h / 1e6:.1f}백만 화소, {len(raw) // 1024}KB)')


def jpeg_size(b):
    """JPEG 머리(SOF)에서 가로·세로. 아니면 None."""
    if b[:2] != b'\xff\xd8':
        return None
    i = 2
    while i + 9 < len(b):
        if b[i] != 0xFF:
            return None
        m = b[i + 1]
        if m in (0xD8, 0x01) or 0xD0 <= m <= 0xD7:
            i += 2
            continue
        n = int.from_bytes(b[i + 2:i + 4], 'big')
        if m in (0xC0, 0xC1, 0xC2):
            return int.from_bytes(b[i + 7:i + 9], 'big'), int.from_bytes(b[i + 5:i + 7], 'big')
        i += 2 + n
    return None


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
    # 카메라 화면에도 [저장](내 효과)이 있다 → 확인 화면이 뜬 다음에 누른다.
    assert any('다시 찍기' in n[0] for n in nodes_with('다시 찍기')), '찍은 뒤 확인 화면이 안 뜸'
    shot('6_review')
    tap('저장')
    time.sleep(6)
    shot('7_saved')
    pull_saved()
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
