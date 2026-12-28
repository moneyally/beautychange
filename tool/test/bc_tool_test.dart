import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:bc_tool/bc_tool.dart';
import 'package:bc_tool/src/gen/app_gen.dart';
import 'package:bc_tool/src/gen/platform_gen.dart';
import 'package:bc_tool/src/lut/color.dart';
import 'package:bc_tool/src/yaml_util.dart';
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

    test('색역 밖 색은 밝기·색상을 지키고 채도만 줄여 넣는다', () {
      const wild = (l: 0.6, c: 0.4, h: 250.0); // sRGB 로는 못 내는 진한 파랑
      final out = okLchToSrgbGamut(wild);
      for (final v in [out.r, out.g, out.b]) {
        expect(v, inInclusiveRange(0, 1));
      }
      final back = srgbToOkLch(out);
      expect((back.l - wild.l).abs(), lessThan(0.01));
      expect(hueDelta(wild.h, back.h).abs(), lessThan(1));
      expect(back.c, lessThan(wild.c));
    });

    test('색역 안 색은 그대로 둔다', () {
      const c = (r: 0.2, g: 0.5, b: 0.8);
      expect(gamutClip(c), c);
    });

    test('채도를 크게 올려도 진한 색의 색상이 틀어지지 않는다', () {
      final r = Recipe.parse('x', {
        'ops': [
          {'saturation': 0.8},
        ],
      });
      const sky = (r: 0.15, g: 0.45, b: 0.95);
      final out = r.apply(sky);
      expect(hueDelta(srgbToOkLch(sky).h, srgbToOkLch(out).h).abs(), lessThan(3));
      expect(srgbToOkLch(out).c, greaterThan(srgbToOkLch(sky).c));
    });

    test('하이라이트 보호: 이미 밝은 곳은 더 밝아지지 않는다', () {
      const white = (r: 0.96, g: 0.96, b: 0.96);
      final out = toneGuard(white, (r: 1.0, g: 1.0, b: 1.0), const ToneGuard());
      expect(srgbToOkLch(out).l, closeTo(srgbToOkLch(white).l, 0.005));
      // 중간 밝기는 필터가 올린 만큼 그대로 올라간다.
      const mid = (r: 0.5, g: 0.5, b: 0.5);
      const up = (r: 0.56, g: 0.56, b: 0.56);
      expect(toneGuard(mid, up, const ToneGuard()), up);
    });

    test('검정 보호: 검정이 회색으로 뜨는 양에 상한이 있다', () {
      const black = (r: 0.0, g: 0.0, b: 0.0);
      final out = toneGuard(black, (r: 0.3, g: 0.3, b: 0.3), const ToneGuard());
      expect(out.r * 255, lessThan(18));
    });

    test('자연 필터 검사는 흰 옷이 하얗게 날아간 LUT 와 검정이 뜬 LUT 를 실패로 본다', () {
      final gates = FilterGates(
        skinHueRange: (15, 45),
        skinHueShiftMax: 5,
        skinSatChangePctMax: 15,
        skinHighlightLMax: 97,
        grayRampDeltaEMax: 2,
        blackLiftMax: 40,
      );
      // 밝은 곳을 1.0 으로 날려 버리는 LUT
      final blown = Lut3D.generate(
        33,
        (c) =>
            (r: (c.r * 1.15).clamp(0, 1), g: (c.g * 1.15).clamp(0, 1), b: (c.b * 1.15).clamp(0, 1)),
      );
      final r = verifyLut(blown, gates, intensity: 1, natural: true);
      expect(r.failures.any((f) => f.contains('흰 옷')), isTrue);
      final lifted = Lut3D.generate(
        33,
        (c) => (r: 0.1 + c.r * 0.9, g: 0.1 + c.g * 0.9, b: 0.1 + c.b * 0.9),
      );
      expect(verifyLut(lifted, gates, intensity: 1).ok, isTrue);
      expect(
        verifyLut(lifted, gates, intensity: 1, natural: true).failures.any((f) => f.contains('검정')),
        isTrue,
      );
    });

    group('피부·예외 검사 강화', () {
      final gates = FilterGates(
        skinHueRange: (15, 45),
        skinHueShiftMax: 5,
        skinSatChangePctMax: 15,
        skinHighlightLMax: 97,
        grayRampDeltaEMax: 2,
        blackLiftMax: 40,
      );
      // 피부를 푸르게 돌리는 LUT. 피부 보호를 다 걸면 얼굴 가운데는 상한(4°) 안에 묶인다.
      final cold = Lut3D.generate(
        33,
        (c) => (r: c.r * 0.7, g: c.g * 0.95, b: (c.b * 1.35).clamp(0, 1)),
      );

      test('피부 보호를 다 걸어도 얼굴 가장자리에서 틀어지면 실패 (얼굴이 주인공인 분류만)', () {
        final center = verifyLut(cold, gates, intensity: 1, grayExempt: true, skinProtect: 1);
        expect(center.worstHueShift, lessThanOrEqualTo(gates.skinHueShiftMax));
        expect(center.edgeHueShift, greaterThan(gates.skinEdgeHueShiftMax));
        expect(
          center.bareHueShift,
          greaterThan(center.edgeHueShift),
          reason: '몸 피부(보호 없음)는 더 틀어진다',
        );
        expect(center.failures.any((f) => f.contains('가장자리')), isFalse, reason: '개성 필터는 숫자만 보인다');
        final natural = verifyLut(
          cold,
          gates,
          intensity: 1,
          grayExempt: true,
          skinProtect: 1,
          naturalSkin: true,
        );
        expect(natural.failures.any((f) => f.contains('가장자리')), isTrue);
      });

      test('얼굴이 주인공인 분류는 강도 100% 에서도 피부 기준을 본다', () {
        // 색상만 12° 돌리는 LUT: 기본 강도 30% 면 기준 안, 사용자가 100 까지 올리면 기준 밖.
        final turn = Lut3D.generate(33, (c) {
          final x = srgbToOkLch(c);
          return okLchToSrgbGamut((l: x.l, c: x.c, h: x.h + 12));
        });
        final r = verifyLut(turn, gates, intensity: 0.3);
        expect(r.failures.where((f) => f.contains('피부')), isEmpty);
        final natural = verifyLut(turn, gates, intensity: 0.3, naturalSkin: true);
        expect(natural.failures.any((f) => f.contains('피부 색상')), isTrue);
      });

      test('필요 없는 회색 예외는 실패로 본다', () {
        final r = verifyLut(Lut3D.identity(33), gates, intensity: 1, grayExempt: true);
        expect(r.failures.any((f) => f.contains('필요 없어요')), isTrue);
      });

      test('회색 예외여도 상한을 넘으면 실패', () {
        final r = verifyLut(cold, gates, intensity: 1, grayExempt: true);
        expect(r.worstGrayDeltaE, greaterThan(gates.grayRampExemptDeltaEMax));
        expect(r.failures.any((f) => f.contains('예외 상한')), isTrue);
        final mild = verifyLut(cold, gates, intensity: 0.15, grayExempt: true);
        expect(
          mild.worstGrayDeltaE,
          inExclusiveRange(gates.grayRampDeltaEMax, gates.grayRampExemptDeltaEMax),
        );
        expect(mild.failures.any((f) => f.contains('회색')), isFalse);
      });
    });

    test('피부 보호는 어두운 피부도 색상이 크게 돌지 않게 막는다', () {
      const dark = (r: 41 / 255, g: 36 / 255, b: 32 / 255);
      const teal = (r: 36 / 255, g: 40 / 255, b: 42 / 255);
      final out = protectSkin(dark, teal, 1);
      expect(
        hueDelta(srgbToOkLch(dark).h, srgbToOkLch(out).h).abs(),
        lessThan(skinHueCapDeg + 0.01),
      );
    });

    test('베이지 벽의 색 잡음을 키우지 않는다 (오너 갤럭시에서 벽이 얼룩덜룩했다)', () {
      final repo = Repo.find();
      final ice = Recipe.parse(
        'digicam_ice',
        loadYamlMap(repo.read('design/filters/digicam_ice.yaml')),
      );
      const wall = (r: 0.74, g: 0.72, b: 0.675);
      final a = srgbToOkLab(wall);
      final got = <OkLab>[];
      // 카메라 색 잡음: 밝기는 같고 색만 둘레로 조금씩.
      for (var i = 0; i < 72; i++) {
        for (final far in [0.003, 0.006]) {
          final t = i * math.pi / 36;
          final c = clampRgb(
            okLabToSrgb((l: a.l, a: a.a + far * math.cos(t), b: a.b + far * math.sin(t))),
          );
          got.add(srgbToOkLab(protectSkin(c, ice.apply(c), 0.9)));
        }
      }
      double mean(double Function(OkLab) of) => got.map(of).reduce((x, y) => x + y) / got.length;
      final (ma, mb) = (mean((c) => c.a), mean((c) => c.b));
      final spread = math.sqrt(mean((c) => (c.a - ma) * (c.a - ma) + (c.b - mb) * (c.b - mb)));
      final put = math.sqrt((0.003 * 0.003 + 0.006 * 0.006) / 2);
      expect(spread / put, lessThan(1.1), reason: '들어온 잡음의 ${(spread / put).toStringAsFixed(2)}배');
    });

    test('어두운 곳이 남색·자주색으로 물들지 않는다 (어두운 방에서 갈색 머리 옆만 물들어 색이 갈라졌다)', () {
      final repo = Repo.find();
      var strongest = 0.0;
      for (final f in Directory('${repo.root}/design/filters').listSync().whereType<File>()) {
        final id = f.uri.pathSegments.last.split('.').first;
        final recipe = Recipe.parse(id, loadYamlMap(f.readAsStringSync()));
        if (recipe.ops.any((o) => o.name == 'mono')) continue;
        double tint(double v) => srgbToOkLch(recipe.apply((r: v, g: v, b: v))).c;
        for (final (v, most) in const [(8, 0.010), (16, 0.010), (24, 0.012), (40, 0.025)]) {
          expect(tint(v / 255), lessThan(most), reason: '$id, 회색 $v');
        }
        strongest = math.max(strongest, tint(150 / 255));
      }
      // 밝은 곳의 색 연출은 살아 있다.
      expect(strongest, greaterThan(0.015));
    });

    test('어두운 곳 물을 덜어 내도 원래 색(갈색 머리)과 밝기는 필터 뜻대로', () {
      final cool = Recipe.parse('t', const {
        'ops': [
          {
            'split_tone': {'shadow_hue': 215, 'shadow_sat': 0.1},
          },
        ],
      });
      const hair = (r: 0.16, g: 0.10, b: 0.07);
      final out = cool.apply(hair);
      expect(out.r, greaterThan(out.b));
      expect(srgbToOkLab(out).l, closeTo(srgbToOkLab(hair).l, 0.03));
    });

    test('피부 보호는 작은 변화는 거의 그대로 두고(얼굴도 따라감) 큰 변화만 상한에서 멈춘다', () {
      const skin = (r: 0.86, g: 0.68, b: 0.58);
      final a = srgbToOkLch(skin);
      // 색상을 1° 만 돌린 결과 → 거의 그대로 따라간다.
      final small = protectSkin(skin, okLchToSrgb((l: a.l, c: a.c, h: a.h + 1)), 1);
      expect(hueDelta(a.h, srgbToOkLch(small).h), closeTo(1, 0.15));
      // 30° 돌린 결과 → 상한(4°) 근처에서 멈춘다. 예전 식이면 0° (원래 색으로 되돌림).
      final big = protectSkin(skin, okLchToSrgb((l: a.l, c: a.c, h: a.h + 30)), 1);
      final dh = hueDelta(a.h, srgbToOkLch(big).h);
      expect(dh, greaterThan(3));
      expect(dh, lessThan(skinHueCapDeg + 0.01));
      // 밝기는 필터 결과 그대로.
      final brighter = okLchToSrgb((l: a.l + 0.05, c: a.c, h: a.h));
      expect(srgbToOkLch(protectSkin(skin, brighter, 1)).l, closeTo(a.l + 0.05, 0.005));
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

    test('작은 탭(part)은 목록에 있는 것만, 한 묶음에서 쓰면 그 묶음 모두에', () {
      List<String> parse(String? a, String? b) {
        final errors = <String>[];
        ToolsSpec.parse({
          'policy': {'minor_reshape_cap': 50, 'glasses_eye_cap': 40},
          'categories': [
            for (final c in toolCategories) {'id': c, 'label': 'category$c'},
          ],
          'parts': [
            {'id': 'eyes', 'label': 'toolPartEyes'},
          ],
          'stages': ['warp'],
          'tools': [
            for (final (id, part) in [('face.a', a), ('face.b', b)])
              {
                'id': id,
                'category': 'reshape',
                'part': ?part,
                'stage': 'warp',
                'engine': 'warp',
                'tier': 'free',
                'scope': 'face',
                'presetable': true,
                'label': 'toolX',
                'params': <String, Object?>{},
              },
          ],
        }, errors);
        return [
          for (final e in errors)
            if (e.contains('part')) e,
        ];
      }

      expect(parse('eyes', 'eyes'), isEmpty);
      expect(parse(null, null), isEmpty);
      expect(parse('eyes', null).single, contains('face.b'));
      expect(parse('eyes', 'ears'), isNotEmpty);
    });

    test('화장 색 동그라미(values)는 #RRGGBB 만, 겹치지 않게, 기본색이 들어 있어야 한다', () {
      List<String> errorsOf(List<String> values, String def) {
        final errors = <String>[];
        ToolsSpec.parse({
          'policy': {'minor_reshape_cap': 50, 'glasses_eye_cap': 40},
          'categories': [
            for (final c in toolCategories) {'id': c, 'label': 'category$c'},
          ],
          'stages': ['makeup'],
          'tools': [
            {
              'id': 'makeup.x',
              'category': 'makeup',
              'stage': 'makeup',
              'engine': 'mask',
              'tier': 'free',
              'scope': 'face',
              'presetable': true,
              'label': 'toolX',
              'params': {
                'color': {'type': 'color', 'default': def, 'values': values},
              },
            },
          ],
        }, errors);
        return errors;
      }

      expect(errorsOf(['#C8506A', '#B0233F'], '#C8506A'), isEmpty);
      expect(errorsOf(['#C8506A', 'pink'], '#C8506A').join(), contains('#RRGGBB'));
      expect(errorsOf(['#C8506A', '#c8506a'], '#C8506A').join(), contains('두 번'));
      expect(errorsOf(['#B0233F'], '#C8506A').join(), contains('default 가 values'));
      final lip = Ssot.load(Repo.find()).tools.tools.firstWhere((t) => t.id == 'makeup.lip');
      expect(
        lip.params.firstWhere((p) => p.name == 'color').values,
        hasLength(greaterThanOrEqualTo(6)),
      );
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

    test('Google 로그인 ID 는 모양을 검사하고, iOS 돌아올 주소는 ID 를 뒤집어 Info.plist 에 넣는다 (ADR 0026)', () {
      Map<String, Object?> base(Map<String, Object?> login) => {
        'display_name': {'ko': '가', 'en': 'A'},
        'default_locale': 'ko',
        'fallback_locale': 'en',
        'locales': ['ko', 'en'],
        'links': {'terms': '', 'privacy': '', 'support': ''},
        'login': login,
      };
      final errors = <String>[];
      AppSpec.parse(base({'google_server_client_id': 'not-an-id', 'oops': ''}), errors);
      expect(errors.join('\n'), allOf(contains('클라이언트 ID'), contains('oops')));

      final app = AppSpec.parse(
        base({
          'google_server_client_id': '111-web.apps.googleusercontent.com',
          'google_ios_client_id': '111-ios9.apps.googleusercontent.com',
        }),
        <String>[],
      );
      expect(app.googleIosUrlScheme, 'com.googleusercontent.apps.111-ios9');
      final region = plistRegion(Ssot.load(Repo.find()).permissions, app);
      expect(region, contains('<string>com.googleusercontent.apps.111-ios9</string>'));
      expect(region, contains('<key>GIDServerClientID</key>'));
      expect(
        appLinksDart(app),
        contains("static const googleServerClientId = '111-web.apps.googleusercontent.com';"),
      );

      final none = AppSpec.parse(base({}), <String>[]);
      expect(
        plistRegion(Ssot.load(Repo.find()).permissions, none),
        isNot(contains('CFBundleURLTypes')),
      );
      expect(none.login['google_ios_client_id'], '');
      expect(loginManifestRegion(none), isNot(contains('<activity')));
    });

    test('카카오 앱 키는 모양을 검사하고, 돌아올 주소 kakao{키}를 Android·iOS 에 넣는다 (ADR 0027)', () {
      Map<String, Object?> base(Map<String, Object?> login) => {
        'display_name': {'ko': '가', 'en': 'A'},
        'default_locale': 'ko',
        'fallback_locale': 'en',
        'locales': ['ko', 'en'],
        'links': {'terms': '', 'privacy': '', 'support': ''},
        'login': login,
      };
      final errors = <String>[];
      AppSpec.parse(base({'kakao_native_app_key': 'Not-A-Key'}), errors);
      expect(errors.join('\n'), contains('카카오'));

      const key = '0123456789abcdef0123456789abcdef';
      final app = AppSpec.parse(
        base({
          'google_ios_client_id': '111-ios9.apps.googleusercontent.com',
          'kakao_native_app_key': key,
        }),
        <String>[],
      );
      expect(app.kakaoUrlScheme, 'kakao$key');
      final plist = plistRegion(Ssot.load(Repo.find()).permissions, app);
      expect(plist, contains('<string>kakao$key</string>'));
      expect(
        plist,
        contains('<string>com.googleusercontent.apps.111-ios9</string>'),
        reason: '둘 다 한 목록에',
      );
      expect('CFBundleURLTypes'.allMatches(plist), hasLength(1), reason: '같은 키를 두 번 쓰면 뒤 것만 남는다');
      expect(plist, contains('<string>kakaokompassauth</string>'));
      final manifest = loginManifestRegion(app);
      expect(manifest, contains('com.kakao.sdk.flutter.auth.AuthCodeHandlerActivity'));
      expect(manifest, contains('android:exported="true"'));
      expect(manifest, contains('android:scheme="kakao$key" android:host="oauth"'));
      expect(appLinksDart(app), contains("static const kakaoNativeAppKey = '$key';"));
    });
  });

  group('얼굴 효과 값 (ADR 0062)', () {
    List<String> errorsOf(String recipe) {
      final errors = <String>[];
      FaceEffectsSpec.parse(
        {
          'words': {'model': 'small', 'max_chars': 100, 'daily': 30},
          'groups': [
            {'id': 'glitter', 'label': 'faceEffectGroupGlitter'},
          ],
          'effects': [
            {
              'id': 'dew',
              'group': 'glitter',
              'glitter': 70,
              'tier': 'free',
              'label': 'faceEffectDew',
            },
          ],
        },
        errors,
        (_) => recipe,
      );
      return errors;
    }

    test('서버가 읽는 조각 목록 (ADR 0068): 자리마다 이름과 함께, 혼자서 티가 안 나는 조각은 없다', () {
      final j = jsonDecode(serverEffectWordsJson(Ssot.load(Repo.find()))) as Map<String, Object?>;
      final slots = j['slots']! as Map<String, Object?>;
      expect(slots.length, 6);
      for (final MapEntry(key: slot, value: list) in slots.entries) {
        expect(list! as List, isNotEmpty, reason: slot);
        for (final p in list as List<Object?>) {
          expect((p! as Map)['name'], isA<String>(), reason: '$slot $p');
        }
      }
      List<Object?> ids(String slot) => [for (final p in slots[slot]! as List) (p as Map)['id']];
      expect(ids('falling'), ['heart_rain', 'snow_night']);
      expect(ids('glitter'), isNot(contains('bear')), reason: '곁들인 몇 알은 고르나 마나다');
    });

    test('아는 재료와 부드러운 피부 값이면 통과', () {
      expect(
        errorsOf('{"skin":{"smooth":45,"texture":45},"layers":[{"scatter":{}},{"glasses":{}}]}'),
        isEmpty,
      );
    });

    test('빈 효과·모르는 재료·깨진 글·너무 센 피부는 막는다', () {
      expect(errorsOf('{"layers":[]}').single, contains('비었어요'));
      expect(errorsOf('{"layers":[{"hologlasses":{}}]}').single, contains('모르는 재료'));
      expect(errorsOf('{"layers":').single, contains('읽을 수 없어요'));
      expect(
        errorsOf('{"skin":{"smooth":90},"layers":[{"scatter":{}}]}').single,
        contains('도자기 피부'),
      );
    });
  });

  group('사용자에게 한 약속 (ADR 0038)', () {
    const now = {
      'tools': {'a': 'free', 'b': 'pro', 'hidden': 'pro'},
      'filters': {'f': 'free'},
      'face_effects': {'e': 'free'},
      'id_photos': {'p': 'free'},
    };
    Map<String, Object?> kept({
      List<String> free = const ['a'],
      List<String> pro = const ['b'],
      List<String> filters = const ['f'],
    }) => {
      'tools': {'free': free, 'pro': pro},
      'filters': {'free': filters},
      'face_effects': {
        'free': ['e'],
      },
      'id_photos': {
        'free': ['p'],
      },
    };

    test('지금 그대로면 깨진 약속이 없다 (숨겨 둔 도구는 안 적어도 된다)', () {
      expect(brokenPromises(kept(), now), isEmpty);
    });

    test('무료였던 것을 유료로 바꾸면 막는다', () {
      for (final tier in ['pro', 'credit']) {
        final changed = {
          ...now,
          'tools': {...now['tools']!, 'a': tier},
        };
        expect(brokenPromises(kept(), changed).single, contains('a 는 무료로 약속'));
      }
    });

    test('쓰던 것을 없애면 막는다 (무료·PRO 모두)', () {
      final gone = {
        ...now,
        'tools': {'hidden': 'pro'},
      };
      final broken = brokenPromises(kept(), gone);
      expect(broken, hasLength(2));
      expect(broken, everyElement(contains('없어졌어요')));
    });

    test('PRO 를 크레딧으로 바꾸면 막고, 무료로 풀면 목록을 옮기게 한다', () {
      Map<String, TierTable> b(String tier) => {
        ...now,
        'tools': {...now['tools']!, 'b': tier},
      };
      expect(brokenPromises(kept(), b('credit')).single, contains('크레딧이 됐어요'));
      expect(brokenPromises(kept(), b('free')).single, contains('free 목록으로'));
      expect(brokenPromises(kept(free: ['a', 'b'], pro: []), b('free')), isEmpty);
    });

    test('새 필터를 안 적거나 두 번 적으면 알려 준다', () {
      expect(brokenPromises(kept(filters: []), now).single, contains('새로 내보낸 f'));
      expect(brokenPromises(kept(filters: ['f', 'f']), now).single, contains('두 번'));
    });

    test('저장소의 약속은 지금 지켜지고 있다', () {
      final s = Ssot.load(Repo.find());
      expect(brokenPromises(s.promises, tiersNow(s)), isEmpty);
      expect((s.promises['id_photos']! as Map)['free'], hasLength(s.idPhotos.specs.length));
    });
  });

  group('서버 상품표 (ADR 0025)', () {
    test('스토어 상품 id 마다 한 상품, Play 구독은 상품:요금제만, 등급은 SSOT 그대로 (ADR 0077)', () {
      final s = Ssot.load(Repo.find());
      final json = jsonDecode(serverProductsJson(s.entitlements)) as Map<String, Object?>;
      final products = (json['products']! as List).cast<Map<String, Object?>>();
      final byStoreId = <String, String>{};
      for (final p in products) {
        for (final id in (p['store_ids']! as List).cast<String>()) {
          expect(byStoreId.containsKey(id), isFalse, reason: '$id 가 두 상품에 겹침');
          byStoreId[id] = p['id']! as String;
        }
      }
      expect(byStoreId['pro:yearly'], 'pro_yearly');
      expect(byStoreId['pro:plus-monthly'], 'pro_plus_monthly');
      expect(byStoreId['com.beautychange.app.proplus.yearly'], 'pro_plus_yearly');
      expect(byStoreId.containsKey('pro'), isFalse);
      expect(byStoreId.keys.where((k) => k.contains('credits')), isEmpty, reason: '그림 묶음은 팔지 않음');
      String? tier(String id) => products.firstWhere((p) => p['id'] == id)['tier'] as String?;
      expect((tier('pro_monthly'), tier('pro_lifetime'), tier('pro_plus_yearly')), ('pro', 'pro', 'plus'));
    });
  });

  group('사진이 폰 밖으로 나가는 길 (ADR 0069)', () {
    const main = 'apps/mobile/android/app/src/main';
    const manifest = '$main/AndroidManifest.xml';
    const rules = '$main/res/xml/data_extraction_rules.xml';
    const ios = 'apps/mobile/ios/Runner/AppDelegate.swift';
    late Directory tmp;
    late Repo copy;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('bc_backup');
      copy = Repo(tmp.path);
      final real = Repo.find();
      for (final f in [manifest, rules, ios]) {
        copy.write(f, real.read(f));
      }
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    void edit(String path, String from, String to) {
      final text = copy.read(path);
      expect(text, contains(from));
      copy.write(path, text.replaceFirst(from, to));
    }

    test('지금 앱은 백업·기기 이동에서 다 빠져 있고, 하나라도 되돌리면 걸린다', () {
      expect(backupErrors(copy), isEmpty);
      for (final (path, from) in [
        (manifest, 'android:allowBackup="false"'),
        (manifest, 'android:dataExtractionRules="@xml/data_extraction_rules"'),
        (rules, '<exclude domain="file" path="." />'),
        (rules, '<device-transfer>'),
        (ios, 'isExcludedFromBackup = true'),
        (ios, 'Self.keepOutOfBackup()'),
      ]) {
        final before = copy.read(path);
        edit(path, from, '');
        expect(backupErrors(copy), isNotEmpty, reason: from);
        copy.write(path, before);
      }
    });

    test('받는 코드 없이 다른 앱의 공유를 받겠다고 적으면 걸린다', () {
      expect(shareInErrors(copy), isEmpty);
      edit(
        manifest,
        '        </activity>',
        '<intent-filter><action android:name="android.intent.action.SEND" /></intent-filter></activity>',
      );
      expect(shareInErrors(copy), hasLength(1));
      copy.write(
        '$main/kotlin/com/beautychange/app/MainActivity.kt',
        'intent.getParcelableExtra(Intent.EXTRA_STREAM)',
      );
      expect(shareInErrors(copy), isEmpty);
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

  group('증명사진 규격', () {
    List<String> errorsOf(String row) {
      final errors = <String>[];
      IdPhotosSpec.parse(loadYamlMap('dpis: [300]\nfile_kb: [0]\nspecs:\n  - {$row}\n'), errors);
      return errors;
    }

    const ok =
        'id: passport, section: official, label: idPhotoPassport, size_mm: [35, 45], '
        'head_mm: [32, 36], edit: crop_only, source: "https://www.passport.go.kr/"';

    test('제출용은 자르기만 되고 공식 문서 주소가 있어야 한다', () {
      expect(errorsOf(ok), isEmpty);
      expect(errorsOf(ok.replaceAll('crop_only', 'full')).join(), contains('crop_only'));
      expect(
        errorsOf(ok.replaceAll('https://www.passport.go.kr/', '어느 블로그')).join(),
        contains('공식 문서'),
      );
      expect(errorsOf(ok.replaceAll('[32, 36]', '[36, 32]')).join(), contains('head_mm'));
      expect(errorsOf(ok.replaceAll('[32, 36]', '[32, 50]')).join(), contains('head_mm'));
    });
  });

  group('AI 템플릿', () {
    final s = Ssot.load(Repo.find());
    final spec = s.aiTemplates;

    AiTemplatesSpec parse(String yaml) {
      final errors = <String>[];
      final y = loadYamlMap(yaml);
      final spec = AiTemplatesSpec.parse(y, errors);
      if (errors.isNotEmpty) throw StateError(errors.join('\n'));
      return spec;
    }

    const base = '''
defaults: {model: m, quality: medium, rules: [Keep faces.]}
limits: {prompt_max_chars: 100, max_variants: 4, max_input_bytes: 1000000}
costs: {cache_write_mult: 1.25, daily_usd: 10, user_daily_usd: 1, prices: {m: [8, 2, 30], m1: [0.1, 0.01, 0.5], m2: [0.1, 0.01, 0.5]}}
sizes: {portrait: 1024x1536, square: 1024x1024, landscape: 1536x1024}
categories: [{id: profile, label: aiTplCatProfile}]
templates:
''';

    test('저장소 템플릿은 스키마 오류가 없고 프롬프트에 얼굴 규칙이 붙는다', () {
      expect(s.schemaErrors, isEmpty);
      expect(spec.templates, isNotEmpty);
      for (final t in spec.templates) {
        final p = spec.promptOf(t);
        for (final r in spec.rules) {
          expect(p, contains(r), reason: t.id);
        }
      }
    });

    test('고르기 단추: 앱 목록·말 표·서버 표시가 같이 나오고, 잘못 적으면 막는다', () {
      String tpl(String options, {bool custom = true}) =>
          '''
$base  - id: idp
    category: profile
    label: aiTplIdp
    desc: aiTplIdpDesc
    inputs: [{slot: me, label: aiTplSlotMe}]
    credits: 1
    size: portrait
    custom_prompt: $custom
    options: $options
    scene: {subject: the person in image 1}
''';
      const good = '[{id: outfit, label: aiOptOutfit, choices: [aiOptA, aiOptB]}]';
      final sp = parse(tpl(good));
      final files = {for (final f in aiTemplateFiles(sp)) f.path: f.content};
      expect(
        files['packages/edit_core/lib/src/gen/ai_templates.g.dart'],
        contains("AiOptionDef(id: 'outfit', label: 'aiOptOutfit', choices: ['aiOptA', 'aiOptB'])"),
      );
      expect(files['apps/mobile/lib/core/l10n/ai_labels.g.dart'], contains("'aiOptB' => l.aiOptB"));
      final server = jsonDecode(serverJson(sp)) as Map<String, Object?>;
      expect(((server['templates']! as Map)['idp'] as Map)['options'], isTrue);

      expect(
        () => parse(tpl(good, custom: false)),
        throwsStateError,
        reason: '글 칸이 없으면 단추가 갈 곳이 없다',
      );
      for (final bad in [
        '[{id: outfit, label: aiOptOutfit, choices: [aiOptA]}]',
        '[{id: outfit, label: aiOptOutfit, choices: [aiOptA, aiOptA]}]',
        '[{id: outfit, label: aiOptOutfit, choices: [navy suit, aiOptA]}]',
        '[{id: x, label: aiOptX, choices: [aiOptA, aiOptB]}, {id: x, label: aiOptX, choices: [aiOptC, aiOptD]}]',
      ]) {
        expect(() => parse(tpl(bad)), throwsStateError, reason: bad);
      }
    });

    test('말로 고치기: 목록 밖·말 필수·사진 비율 크기가 앱·서버 목록에 그대로', () {
      final sp = parse('''
$base  - id: edit
    category: profile
    label: aiTplEdit
    desc: aiTplEditDesc
    inputs: [{slot: me, label: aiTplSlotMe}]
    credits: 1
    size: match
    custom_prompt: true
    prompt_required: true
    listed: false
    scene: {subject: the same photo as image 1}
''');
      final t = sp.templates.single;
      expect((t.listed, t.promptRequired, t.size), (false, true, 'match'));
      final server = jsonDecode(serverJson(sp)) as Map<String, Object?>;
      final st = (server['templates']! as Map)['edit'] as Map;
      expect(st['size'], 'match', reason: '서버가 첫 사진 비율로 크기를 정한다');
      expect(st['prompt_required'], isTrue);
    });

    test('소담(agent): 앱·서버 목록에 실리고, 묶음이 없거나 말 필수가 아니면 막는다', () {
      const tpl = '''
  - id: chat
    category: profile
    label: aiTplChat
    desc: aiTplChatDesc
    inputs: [{slot: me, label: aiTplSlotMe}]
    credits: 1
    size: match
    custom_prompt: true
    prompt_required: true
    listed: false
    agent: true
    scene: {subject: the same photo as image 1}
''';
      const block =
          'agent: {model: m1, helper: m2, max_photos: 4, memory_max: 12, memory_days: 60}\n';
      final sp = parse('$block$base$tpl');
      expect(sp.templates.single.agent, isTrue);
      final server = jsonDecode(serverJson(sp)) as Map<String, Object?>;
      expect(server['agent'], containsPair('max_photos', 4));
      expect(server['agent'], containsPair('helper', 'm2'));
      expect(server['agent'], containsPair('memory_max', 12));
      expect((server['agent']! as Map)['rules'], isNotEmpty, reason: '그림 모델에 붙일 얼굴 규칙');
      expect(((server['templates']! as Map)['chat'] as Map)['agent'], isTrue);
      final errors = <String>[];
      AiTemplatesSpec.parse(loadYamlMap('$base$tpl'), errors);
      expect(errors.join(), contains('agent 묶음'));
      errors.clear();
      AiTemplatesSpec.parse(
        loadYamlMap(
          '$block$base${tpl.replaceFirst('prompt_required: true', 'prompt_required: false')}',
        ),
        errors,
      );
      expect(errors.join(), contains('소담 템플릿은'));
    });

    test('요금(costs): 서버 목록에 실리고, 쓰는 모델 요금이 없거나 한도가 거꾸로면 막는다', () {
      final server = jsonDecode(serverJson(spec)) as Map<String, Object?>;
      final costs = server['costs']! as Map;
      expect(costs['prices'], containsPair(spec.model, hasLength(3)), reason: '저장소 그림 모델 요금');
      expect(costs['user_daily_usd'], spec.userDailyUsd);
      final errors = <String>[];
      AiTemplatesSpec.parse(loadYamlMap(base.replaceFirst('m: [8, 2, 30], ', '')), errors);
      expect(errors.join(), contains('쓰는 모델 m 의 요금'));
      errors.clear();
      AiTemplatesSpec.parse(
        loadYamlMap(base.replaceFirst('user_daily_usd: 1', 'user_daily_usd: 99')),
        errors,
      );
      expect(errors.join(), contains('하루 한도'));
      errors.clear();
      AiTemplatesSpec.parse(
        loadYamlMap(base.replaceFirst('m: [8, 2, 30]', 'm: [1, 2, 3]')),
        errors,
      );
      expect(errors.join(), contains('캐시 입력이 입력보다'));
    });

    test('지우기(mask): 앱·서버 목록에 mask 가 실리고, 사진 칸 둘·더 적기와 같이 쓰면 막는다', () {
      final sp = parse('''
$base  - id: erase
    category: profile
    label: aiTplErase
    desc: aiTplEraseDesc
    inputs: [{slot: me, label: aiTplSlotMe}]
    credits: 1
    size: match
    listed: false
    mask: true
    scene: {subject: the same photo as image 1 with the masked area removed}
''');
      expect(sp.templates.single.mask, isTrue);
      final server = jsonDecode(serverJson(sp)) as Map<String, Object?>;
      expect(((server['templates']! as Map)['erase'] as Map)['mask'], isTrue);
      expect(
        () => parse('''
$base  - id: erase
    category: profile
    label: aiTplErase
    desc: aiTplEraseDesc
    inputs: [{slot: me, label: aiTplSlotMe}, {slot: friend, label: aiTplSlotFriend, other_person: true}]
    credits: 1
    size: match
    mask: true
    scene: {subject: image 1 and image 2}
'''),
        throwsA(isA<StateError>().having((e) => e.message, 'm', contains('사진 칸이 하나'))),
      );
      expect(
        () => parse('''
$base  - id: erase
    category: profile
    label: aiTplErase
    desc: aiTplEraseDesc
    inputs: [{slot: me, label: aiTplSlotMe}]
    credits: 1
    size: match
    custom_prompt: true
    mask: true
    scene: {subject: the same photo as image 1}
'''),
        throwsA(isA<StateError>().having((e) => e.message, 'm', contains('더 적는 말'))),
      );
    });

    test('말 필수인데 더 적기 칸이 없으면 막는다', () {
      expect(
        () => parse('''
$base  - id: edit
    category: profile
    label: aiTplEdit
    desc: aiTplEditDesc
    inputs: [{slot: me, label: aiTplSlotMe}]
    credits: 1
    size: portrait
    prompt_required: true
    scene: {subject: the same photo as image 1}
'''),
        throwsA(isA<StateError>().having((e) => e.message, 'm', contains('custom_prompt'))),
      );
    });

    test('사진 칸을 프롬프트에서 가리키지 않으면 막는다', () {
      expect(
        () => parse('''
$base  - id: two
    category: profile
    label: aiTplTwo
    desc: aiTplTwoDesc
    inputs: [{slot: me, label: aiTplSlotMe}, {slot: friend, label: aiTplSlotFriend, other_person: true}]
    credits: 2
    size: portrait
    scene: {subject: the person in image 1 alone}
'''),
        throwsA(isA<StateError>().having((e) => e.message, 'm', contains('image 2'))),
      );
    });

    test('첫 칸이 다른 사람 사진이면 막는다', () {
      expect(
        () => parse('''
$base  - id: x
    category: profile
    label: aiTplX
    desc: aiTplXDesc
    inputs: [{slot: friend, label: aiTplSlotFriend, other_person: true}]
    credits: 1
    size: portrait
    scene: {subject: the person in image 1}
'''),
        throwsA(isA<StateError>()),
      );
    });

    test('표지는 그 템플릿 id 의 webp 한 곳만 받는다 (다른 템플릿 사진을 잘못 붙이지 않게)', () {
      const one = '''
    category: profile
    label: aiTplA
    desc: aiTplADesc
    inputs: [{slot: me, label: aiTplSlotMe}]
    credits: 1
    size: portrait
    scene: {subject: the person in image 1}
''';
      final ok = parse('$base  - id: a\n    cover: assets/ai_covers/a.webp\n$one').templates.single;
      expect(ok.cover, 'assets/ai_covers/a.webp');
      expect(parse('$base  - id: a\n$one').templates.single.cover, isNull);
      for (final bad in ['assets/ai_covers/b.webp', 'assets/ai_covers/a.png', '../a.webp']) {
        expect(
          () => parse('$base  - id: a\n    cover: $bad\n$one'),
          throwsA(isA<StateError>().having((e) => e.message, 'm', contains('cover'))),
          reason: bad,
        );
      }
    });

    test('저장소 표지는 모두 있고, 표지 없는 템플릿은 출시 검사에서 막힌다', () {
      final dev = Issues();
      runChecks(s, dev, release: false, generated: allGenerated(s));
      expect(dev.errors.where((e) => e.contains('.cover') || e.contains('ai_covers')), isEmpty);
      final missing = [
        for (final t in spec.templates)
          if (t.cover == null && t.listed) t.id,
      ];
      expect(spec.templates.where((t) => t.cover != null), isNotEmpty);
      // 목록에 안 보이는 템플릿(말로 고치기)은 표지 카드가 없어 표지를 묻지 않는다.
      final hidden = [
        for (final t in spec.templates)
          if (!t.listed) t.id,
      ];
      expect(hidden, isNotEmpty);
      final release = Issues();
      runChecks(s, release, release: true, generated: allGenerated(s));
      for (final id in missing) {
        expect(release.errors.any((e) => e.contains('[$id].cover')), isTrue, reason: id);
      }
      for (final id in hidden) {
        expect(release.errors.any((e) => e.contains('[$id].cover')), isFalse, reason: id);
      }
    });

    test('서버 목록에는 프롬프트가, 앱 목록에는 프롬프트가 없다', () {
      final files = {for (final f in aiTemplateFiles(spec)) f.path: f.content};
      final json = files['server/crates/bc_api/src/ai/templates.g.json']!;
      final dart = files['packages/edit_core/lib/src/gen/ai_templates.g.dart']!;
      expect(json, contains('"prompt"'));
      expect(dart, isNot(contains('Keep every person')));
      expect(dart, isNot(contains('Setting:')));
    });
  });

  group('플랫폼 파일', () {
    test('안 쓰는 권한은 선언하지 않고, 라이브러리가 넣는 것도 뺀다', () {
      final region = manifestRegion(Ssot.load(Repo.find()).permissions);
      final storage = region
          .split('\n')
          .where((l) => l.contains('android.permission.WRITE_EXTERNAL_STORAGE"'))
          .toList();
      expect(storage, hasLength(1));
      expect(storage.single, contains('tools:node="remove"'));
      // 동영상 소리 (ADR 0048): 선언은 하고, 처음 찍을 때 한 번만 묻는다.
      expect(
        region,
        contains('<uses-permission android:name="android.permission.RECORD_AUDIO" />'),
      );
      for (final n in ['POST_NOTIFICATIONS', 'READ_MEDIA_VIDEO', 'FOREGROUND_SERVICE']) {
        expect(region, isNot(contains(n)));
      }
      expect(region, contains('<uses-permission android:name="android.permission.CAMERA" />'));
    });

    test('켤 때 첫 화면 바탕색은 앱 바탕색(canvas)과 같다', () {
      final tokens = Ssot.load(Repo.find()).tokens;
      final files = {for (final f in launchColors(tokens)) f.path.split('/res/').last: f.content};
      expect(files['values/launch_colors.xml'], contains(tokens.colors('light')['canvas']));
      expect(files['values-night/launch_colors.xml'], contains(tokens.colors('dark')['canvas']));
      final ios = files.entries.singleWhere((e) => e.key.endsWith('Contents.json')).value;
      final colors = (jsonDecode(ios) as Map)['colors'] as List;
      expect(colors, hasLength(2));
      expect(((colors.last as Map)['appearances'] as List).single, containsPair('value', 'dark'));
    });
  });

  group('콜라주 틀 (collages.yaml)', () {
    Map<String, Object?> good() => {
      'max_photos': 3,
      'ratios': [
        [4, 5],
      ],
      'papers': ['#FFFFFF'],
      'grids': [
        {'id': 'two', 'tree': 'h(o,o)'},
        {'id': 'three', 'tree': 'v(2o,h(o,1.5o))'},
      ],
      'strips': [
        {
          'id': 'strip',
          'label': 'collageStripThree',
          'tree': 'v(o,o,o)',
          'aspect': [1, 3],
          'footer': 0.1,
          'margin': 0.05,
          'gap': 0.03,
        },
      ],
    };
    List<String> errorsOf(void Function(Map<String, Object?> y) change) {
      final errors = <String>[];
      final y = good();
      change(y);
      CollagesSpec.parse(y, errors);
      return errors;
    }

    test('칸 수를 글에서 세고, 틀린 글은 null', () {
      expect(collageCells('h(o,v(2o,o))'), 3);
      for (final bad in ['', 'o(', 'h(o)', 'h(o,o', 'h(o,,o)', 'x(o,o)']) {
        expect(collageCells(bad), isNull, reason: bad);
      }
    });

    test('맞는 목록은 통과하고, 못 읽는 글·겹친 이름·빠진 장수·틀린 색은 알려 준다', () {
      expect(errorsOf((_) {}), isEmpty);
      Map<String, Object?> grid(Map<String, Object?> y, int i) =>
          (y['grids']! as List)[i] as Map<String, Object?>;
      expect(errorsOf((y) => grid(y, 0)['tree'] = 'h(o').first, contains('읽을 수 없어요'));
      expect(errorsOf((y) => grid(y, 0)['id'] = 'three').single, contains('겹쳐요'));
      expect(errorsOf((y) => (y['grids']! as List).removeLast()).single, contains('3장 틀이 없어요'));
      expect(errorsOf((y) => grid(y, 0)['tree'] = 'h(o,o,o,o)').first, contains('2~3장'));
      expect(errorsOf((y) => y['papers'] = ['#fff']).single, contains('#fff'));
      expect(errorsOf((y) => y['ratios'] = <Object?>[]).single, contains('ratios'));
    });
  });

  group('꾸미기 재료 (decor.yaml)', () {
    Map<String, Object?> good() => {
      'fonts': [
        {
          'id': 'basic',
          'family': 'Pretendard',
          'file': 'Pretendard-Bold.otf',
          'weight': 700,
          'scale': 1.0,
          'label': 'decorFontBasic',
        },
      ],
      'looks': [
        {
          'id': 'caption',
          'label': 'decorLookCaption',
          'font': 'basic',
          'style': 'shadow',
          'color': '#FFFFFF',
          'align': 'center',
          'size': 0.05,
          'x': 0.5,
          'y': 1,
        },
      ],
      'colors': ['#FFFFFF'],
      'groups': [
        {'id': 'heart', 'label': 'stickerGroupHeart', 'tint': false},
      ],
      'stickers': <String, Object?>{
        'heart': [
          ['red_heart', 300, 280],
        ],
      },
    };
    List<String> errorsOf(void Function(Map<String, Object?> y) change) {
      final errors = <String>[];
      final y = good();
      change(y);
      DecorSpec.parse(y, errors);
      return errors;
    }

    test('맞는 목록은 통과하고, 겹친 이름·모르는 묶음·틀린 색은 알려 준다', () {
      expect(errorsOf((_) {}), isEmpty);
      expect(errorsOf((y) => y['colors'] = ['#fff']).single, contains('#fff'));
      expect(errorsOf((y) => (y['colors']! as List).add('#FFFFFF')).single, contains('두 번'));
      expect(
        errorsOf((y) => (y['stickers']! as Map)['cat'] = <Object?>[]).single,
        contains('모르는 묶음 cat'),
      );
      expect(errorsOf((y) => (y['stickers']! as Map)['heart'] = <Object?>[]), isNotEmpty);
      expect(
        errorsOf(
          (y) => (y['stickers']! as Map)['heart'] = [
            ['red_heart', 300],
          ],
        ),
        isNotEmpty,
      );
    });

    test('글자 느낌: 없는 글꼴·모르는 모양·사진 밖 자리는 알려 준다', () {
      String wrong(String k, Object v) =>
          errorsOf((y) => ((y['looks']! as List).single as Map)[k] = v).single;
      expect(wrong('font', 'gone'), contains('모르는 글꼴 gone'));
      expect(wrong('style', 'neon'), contains('style'));
      expect(wrong('y', 1.2), contains('0~1'));
      expect(wrong('size', 0.9), contains('0.02~0.4'));
      expect(wrong('turn', 90), contains('turn'));
    });

    test('저장소의 글꼴·스티커 파일이 목록과 맞고, 어긋나면 잡는다', () {
      final repo = Repo.find();
      final errors = <String>[];
      final s = Ssot.load(repo).decor;
      expect(decorAssetErrors(s, repo), isEmpty);
      final k = s.stickers.first;
      final wrong = DecorSpec(
        fonts: s.fonts,
        looks: s.looks,
        colors: s.colors,
        groups: s.groups,
        stickers: [
          (id: k.id, group: k.group, width: k.width + 1, height: k.height),
          (id: 'no_such_sticker', group: k.group, width: 10, height: 10),
        ],
      );
      errors.addAll(decorAssetErrors(wrong, repo));
      expect(errors, hasLength(2));
      expect(errors.first, contains('크기가 달라요'));
      expect(errors.last, contains('no_such_sticker'));
    });

    test('WebP 가 아니거나 짧은 파일은 크기를 지어내지 않는다', () {
      expect(webpSize(List.filled(40, 0)), isNull);
      expect(webpSize('RIFF'.codeUnits), isNull);
    });
  });
}
