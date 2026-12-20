import 'package:bc_tool/bc_tool.dart';
import 'package:bc_tool/src/gen/app_gen.dart';
import 'package:bc_tool/src/lut/color.dart';
import 'package:test/test.dart';

void main() {
  group('구간 치환', () {
    test('표시 줄과 들여쓰기는 두고 안쪽만 바꾼다', () {
      const text = 'a\n    <!-- x:start -->\n    old\n    <!-- x:end -->\nb';
      expect(
        replaceRegion(text, 'x', 'new1\nnew2'),
        'a\n    <!-- x:start -->\n    new1\n    new2\n    <!-- x:end -->\nb',
      );
      expect(replaceRegion(text, 'y', 'z'), isNull);
    });
  });

  group('ARB 도우미', () {
    test('자리 표시자와 보이는 글자', () {
      expect(placeholdersIn('{count}장 선택'), {'count'});
      expect(placeholdersIn('{n, plural, =1{1장} other{{n}장}}'), {'n'});
      expect(visibleText('{count}장 선택'), '장 선택');
      expect(visibleText('{n, plural, =1{1장} other{여러 장}}'), '1장');
    });
  });

  group('색', () {
    test('WCAG 대비', () {
      expect(contrastRatio('#FFFFFF', '#000000'), closeTo(21, 0.01));
      expect(contrastRatio('#FFFFFF', '#D63A62'), greaterThanOrEqualTo(4.5));
    });

    test('CIEDE2000 (Sharma 2005 표의 1번 쌍)', () {
      expect(
        deltaE2000((l: 50, a: 2.6772, b: -79.7751), (l: 50, a: 0, b: -82.7485)),
        closeTo(2.0425, 1e-3),
      );
    });

    test('OkLCh 왕복', () {
      const c = (r: 0.8, g: 0.6, b: 0.5);
      final back = okLchToSrgb(srgbToOkLch(c));
      expect(back.r, closeTo(c.r, 1e-6));
      expect(back.b, closeTo(c.b, 1e-6));
    });
  });

  group('LUT', () {
    test('항등 LUT 는 색을 바꾸지 않고 PNG 왕복도 같다', () {
      final lut = Lut3D.identity(17);
      final back = Lut3D.fromPng(lut.toPng());
      expect(back.size, 17);
      expect(back.bitsPerChannel, 16);
      const c = (r: 0.37, g: 0.81, b: 0.12);
      final o = back.sample(c);
      expect(o.r, closeTo(c.r, 1e-4));
      expect(o.g, closeTo(c.g, 1e-4));
      expect(o.b, closeTo(c.b, 1e-4));
    });

    test('.cube 읽기와 크기 바꾸기', () {
      final cube = StringBuffer('TITLE "t"\nLUT_3D_SIZE 2\n');
      for (final b in [0, 1]) {
        for (final g in [0, 1]) {
          for (final r in [0, 1]) {
            cube.writeln('$r $g $b');
          }
        }
      }
      final lut = parseCube(cube.toString()).resample(9);
      expect(lut.size, 9);
      expect(lut.sample((r: 0.5, g: 0.25, b: 0.75)).g, closeTo(0.25, 1e-9));
      expect(() => parseCube('LUT_3D_SIZE 2\n0 0 0\n'), throwsFormatException);
    });

    test('레시피 값 범위를 검사한다', () {
      expect(
        () => Recipe.parse('x', {
          'ops': [
            {'contrast': 2},
          ],
        }),
        throwsA(isA<RecipeError>()),
      );
      expect(
        () => Recipe.parse('x', {
          'ops': [
            {'skin_protect': 1},
          ],
        }),
        throwsA(isA<RecipeError>()),
      );
    });

    test('항등 LUT 는 모든 승인 기준을 통과한다', () {
      final gates = FilterGates(
        skinHueRange: (15, 45),
        skinHueShiftMax: 5,
        skinSatChangePctMax: 15,
        skinHighlightLMax: 97,
        grayRampDeltaEMax: 2,
        blackLiftMax: 40,
      );
      expect(verifyLut(Lut3D.identity(33), gates, intensity: 1).ok, isTrue);
      final washed = Lut3D.generate(
        33,
        (c) => (r: 0.3 + c.r * 0.7, g: 0.3 + c.g * 0.7, b: 0.3 + c.b * 0.7),
      );
      final r = verifyLut(washed, gates, intensity: 1);
      expect(r.failures.any((f) => f.contains('검정')), isTrue);
    });

    test('피부 보호는 어두운 피부도 원래 색상으로 되돌린다', () {
      const dark = (r: 41 / 255, g: 36 / 255, b: 32 / 255);
      const teal = (r: 36 / 255, g: 40 / 255, b: 42 / 255);
      final out = protectSkin(dark, teal, 1);
      expect(hueDelta(rgbToHsv(dark).h, rgbToHsv(out).h).abs(), lessThan(5));
    });
  });

  group('SSOT 스키마', () {
    test('도구 오류를 모은다', () {
      final errors = <String>[];
      ToolsSpec.parse({
        'policy': {'minor_reshape_cap': 50, 'glasses_eye_cap': 40},
        'categories': [
          for (final c in toolCategories) {'id': c, 'label': 'category$c'},
        ],
        'stages': ['color'],
        'tools': [
          {
            'id': 'ai.x',
            'category': 'ai',
            'stage': 'color',
            'engine': 'cloud',
            'tier': 'free',
            'scope': 'image',
            'presetable': true,
            'accumulate': true,
            'label': 'toolX',
            'params': {
              'v': {'type': 'int', 'min': -10, 'max': 50, 'default': 0},
            },
          },
        ],
      }, errors);
      expect(errors.join('\n'), allOf(contains('cloud 엔진'), contains('프리셋'), contains('양방향')));
    });

    test('실제 저장소 SSOT 는 오류가 없다', () {
      final s = Ssot.load(Repo.find());
      expect(s.schemaErrors, isEmpty);
      expect(s.filters.filters.length, greaterThanOrEqualTo(60));
      expect(s.tools.tools.map((t) => t.id), contains('effect.sparkle'));
    });

    test('값 이름 라벨은 모든 도구 값과 선택지를 덮는다', () {
      final s = Ssot.load(Repo.find());
      final dart = labelsDart(s);
      for (final t in s.tools.tools) {
        for (final p in t.params) {
          expect(dart, contains("'${p.name}' => l.${paramLabelKey(p.name)},"));
          for (final v in p.type == 'enum' ? p.values : const <String>[]) {
            expect(dart, contains("'$v' => l.${paramValueLabelKey(v)},"));
          }
        }
      }
      expect(paramLabelKey('lens_tint'), 'paramLensTint');
      expect(paramValueLabelKey('bottom_right'), 'paramValueBottomRight');
    });

    test('앱 주소는 https 만 받고 모르는 키를 막는다', () {
      final errors = <String>[];
      AppSpec.parse({
        'display_name': {'ko': '가', 'en': 'A'},
        'default_locale': 'ko',
        'fallback_locale': 'en',
        'locales': ['ko', 'en'],
        'links': {'terms': 'http://x', 'privacy': '', 'support': '', 'blog': ''},
      }, errors);
      expect(errors.join('\n'), allOf(contains('https'), contains('blog')));
      final app = AppSpec.parse({
        'display_name': {'ko': '가', 'en': 'A'},
        'default_locale': 'ko',
        'fallback_locale': 'en',
        'locales': ['ko', 'en'],
        'links': {'terms': 'https://example.com/terms', 'privacy': '', 'support': ''},
      }, <String>[]);
      expect(appLinksDart(app), contains("static const terms = 'https://example.com/terms';"));
    });
  });

  group('정책 페이지', () {
    final s = Ssot.load(Repo.find());
    final files = {for (final f in legalFiles(s)) f.path: f.content};

    test('세 문서와 목록 페이지를 만든다', () {
      expect(
        files.keys,
        containsAll([
          'site/legal/privacy.html',
          'site/legal/terms.html',
          'site/legal/ai-policy.html',
          'site/legal/index.html',
        ]),
      );
    });

    test('색은 디자인 토큰에서 오고 어두운 모드도 있다', () {
      final html = files['site/legal/privacy.html']!;
      expect(html, contains('--canvas: ${s.tokens.colors('light')['canvas']!.toLowerCase()};'));
      expect(html, contains('--canvas: ${s.tokens.colors('dark')['canvas']!.toLowerCase()};'));
      expect(html, contains('prefers-color-scheme: dark'));
      expect(html, isNot(contains('#B3')), reason: 'Flutter 의 #AARRGGBB 를 그대로 쓰면 CSS 가 다르게 읽는다');
    });

    test('작성 메모는 빼고 채울 칸은 눈에 띄게 둔다', () {
      final html = files['site/legal/terms.html']!;
      expect(html, isNot(contains('가격은 쓰지 않는다')), reason: '맨 위 HTML 주석(작성 메모)은 페이지에 나가지 않는다');
      expect(html, contains('<mark class="fill"'));
      expect(html, isNot(contains('{{')));
    });

    test('외부 글꼴·스크립트를 불러오지 않는다', () {
      for (final html in files.values) {
        expect(html, isNot(contains('<script')));
        expect(html, isNot(contains('<link')));
        expect(html, isNot(contains('@import')));
      }
    });

    test('출시 검사는 채우지 않은 칸을 오류로 막는다', () {
      final issues = Issues();
      runChecks(s, issues, release: true, generated: allGenerated(s));
      expect(issues.errors.any((e) => e.contains('채우지 않은 칸')), isTrue);
    });
  });
}
