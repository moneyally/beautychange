"""로고 글자(뷰티체인지 / Beautychange)를 글꼴에서 모양으로 뽑아 Dart 숫자 목록으로 만든다.

글꼴: 고운바탕 Bold (Gowun Batang, OFL-1.1, 같은 폴더 OFL.txt). 글꼴 파일은 앱에 넣지 않는다 —
글자 다섯 개를 쓰려고 8MB 를 싣지 않게, 글자 모양만 로고 그림으로 남긴다 (OFL FAQ: 글꼴로 만든 그림은 자유롭게 쓴다).

쓰는 법 (글꼴 파일은 저장소에 없다, fonts.google.com 에서 받는다):
  python3 design/wordmark/make_wordmark.py GowunBatang-Bold.ttf > apps/mobile/lib/core/design/wordmark_shapes.dart
"""
import sys
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import DecomposingRecordingPen

WORDS = {'ko': '뷰티체인지', 'en': 'Beautychange'}


def shapes(font, text):
    gs = font.getGlyphSet()
    cmap = font.getBestCmap()
    hmtx = font['hmtx']
    upm = font['head'].unitsPerEm
    asc = font['hhea'].ascent
    desc = font['hhea'].descent
    out, x = [], 0.0
    for ch in text:
        name = cmap[ord(ch)]
        pen = DecomposingRecordingPen(gs)
        gs[name].draw(pen)
        for op, args in pen.value:
            pts = [((px + x) / upm, (asc - py) / upm) for px, py in args]
            if op == 'moveTo':
                out += [0, *pts[0]]
            elif op == 'lineTo':
                out += [1, *pts[0]]
            elif op == 'qCurveTo':
                # TrueType 이차 곡선: 가운데 점들 사이에 숨은 끝점을 만든다
                ctrl, end = pts[:-1], pts[-1]
                for i, c in enumerate(ctrl):
                    if i + 1 < len(ctrl):
                        n = ctrl[i + 1]
                        mid = ((c[0] + n[0]) / 2, (c[1] + n[1]) / 2)
                        out += [2, *c, *mid]
                    else:
                        out += [2, *c, *end]
            elif op == 'curveTo':
                out += [3, *pts[0], *pts[1], *pts[2]]
            elif op in ('closePath', 'endPath'):
                out += [4]
        x += hmtx[name][0]
    return out, x / upm, (asc - desc) / upm


def main():
    font = TTFont(sys.argv[1])
    print('// 만든 것: design/wordmark/make_wordmark.py (고운바탕 Bold, OFL-1.1). 손으로 고치지 않는다.')
    print('// 띄어 쓴 숫자 = 글자 크기 1 기준. 0 이동 x y · 1 선 x y · 2 이차 곡선 cx cy x y · 3 삼차 곡선 · 4 닫기.')
    print()
    for key, text in WORDS.items():
        data, w, h = shapes(font, text)
        nums = ' '.join(('%d' % v) if isinstance(v, int) else ('%.4f' % v).rstrip('0').rstrip('.') for v in data)
        print(f'/// 「{text}」 너비 {w:.4f} · 높이 {h:.4f} (글자 크기 1 기준).')
        print(f'const wordmark{key.capitalize()}Width = {w:.4f};')
        print(f'const wordmark{key.capitalize()}Height = {h:.4f};')
        print(f"const wordmark{key.capitalize()} = '{nums}';")
        if key != list(WORDS)[-1]:
            print()


if __name__ == '__main__':
    main()
