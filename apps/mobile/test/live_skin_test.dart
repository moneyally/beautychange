import 'dart:io';
import 'dart:math' as math;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_color.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 피부 보정 (오너 2026-12-21: 메이투 피부 화면처럼, 엔진 없이 실시간). 얼굴 마스크 대신 피부색 가중치.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('live_skin'));
  tearDown(() => dir.deleteSync(recursive: true));

  RenderPlan plan(List<(String, Map<String, Object?>)> ops) {
    var stack = EditStack.empty;
    for (final (i, (type, params)) in ops.indexed) {
      stack = stack.apply(
        EditOp(id: 'o$i', type: type, params: params, createdAt: DateTime(2026, 12, 21)),
      );
    }
    return RenderPlan.build(stack);
  }

  Future<img.Image> export(WidgetTester tester, img.Image src, RenderPlan p) async {
    final path = '${dir.path}/src.png';
    File(path).writeAsBytesSync(img.encodePng(src));
    final out = '${dir.path}/out.png';
    await tester.runAsync(
      () => DartExporter().export(
        ExportRequest(sourcePath: path, plan: p, outPath: out, format: ImageFormat.png),
      ),
    );
    return img.decodePng(File(out).readAsBytesSync())!;
  }

  img.Image flat(int w, int h, (int, int, int) c) =>
      img.Image(width: w, height: h)..clear(img.ColorRgb8(c.$1, c.$2, c.$3));

  const skinColor = (220, 170, 140);

  test('피부색 가중치: 살구빛은 피부, 파랑·회색·아주 어두운 색은 아님', () {
    (double, double, double) u((int, int, int) c) => (c.$1 / 255, c.$2 / 255, c.$3 / 255);
    double w((int, int, int) c) {
      final (r, g, b) = u(c);
      return skinColorWeight((r: r, g: g, b: b));
    }

    expect(w(skinColor), greaterThan(0.9));
    expect(w((40, 80, 200)), 0);
    expect(w((128, 128, 128)), 0);
    expect(w((4, 3, 2)), lessThan(0.1));
  });

  testWidgets('피부톤은 셰이더 그림과 계산(skinOf)이 같다', (tester) async {
    final p = plan([
      ('skin.tone', {'warmth': 50, 'brightness': 30}),
    ]);
    final o = await export(tester, flat(8, 8, skinColor), p);
    final px = o.getPixel(4, 4);
    final c = (r: skinColor.$1 / 255, g: skinColor.$2 / 255, b: skinColor.$3 / 255);
    final want = skinOf(c.r, c.g, c.b, c, LiveRecipe.from(p).skin);
    expect((px.r - want.r * 255).abs(), lessThanOrEqualTo(2));
    expect((px.g - want.g * 255).abs(), lessThanOrEqualTo(2));
    expect((px.b - want.b * 255).abs(), lessThanOrEqualTo(2));
    expect(px.r, greaterThan(skinColor.$1), reason: '따뜻하게·밝게');
    expect(px.b, lessThan(skinColor.$3 + 10), reason: '파랑은 따뜻함만큼 덜 오름');
  });

  testWidgets('번들거림도 셰이더 그림과 계산(skinOf)이 같다', (tester) async {
    const bright = (252, 222, 205);
    final p = plan([
      ('skin.shine', {'amount': 100}),
    ]);
    final o = await export(tester, flat(8, 8, bright), p);
    final px = o.getPixel(4, 4);
    final c = (r: bright.$1 / 255, g: bright.$2 / 255, b: bright.$3 / 255);
    final want = skinOf(c.r, c.g, c.b, c, LiveRecipe.from(p).skin);
    expect((px.r - want.r * 255).abs(), lessThanOrEqualTo(2));
    expect((px.g - want.g * 255).abs(), lessThanOrEqualTo(2));
    expect((px.b - want.b * 255).abs(), lessThanOrEqualTo(2));
  });

  testWidgets('피부가 아닌 색(파란 옷)은 피부톤을 올려도 그대로', (tester) async {
    final o = await export(
      tester,
      flat(8, 8, (40, 80, 200)),
      plan([
        ('skin.tone', {'warmth': 50, 'brightness': 50}),
      ]),
    );
    final px = o.getPixel(4, 4);
    expect((px.r - 40).abs() <= 1 && (px.g - 80).abs() <= 1 && (px.b - 200).abs() <= 1, isTrue);
  });

  /// 피부 바탕에 잔결(±6) + 가운데 진한 머리카락 띠(큰 경계).
  img.Image textured() {
    final im = img.Image(width: 400, height: 40);
    for (final p in im) {
      final hair = p.x >= 300;
      final n = (p.x + p.y).isEven ? 6 : -6;
      if (hair) {
        p
          ..r = 40
          ..g = 30
          ..b = 25;
      } else {
        p
          ..r = skinColor.$1 + n
          ..g = skinColor.$2 + n
          ..b = skinColor.$3 + n;
      }
    }
    return im;
  }

  double ripple(img.Image o) {
    var sum = 0.0;
    for (var x = 100; x < 200; x++) {
      sum += (o.getPixel(x, 20).r - o.getPixel(x + 1, 20).r).abs();
    }
    return sum / 100;
  }

  testWidgets('매끈: 피부 잔결은 줄고, 결 남기기를 올리면 결이 남는다', (tester) async {
    final src = textured();
    final before = ripple(src);
    final smooth = await export(
      tester,
      src,
      plan([
        ('skin.smooth', {'amount': 100, 'texture': 0}),
      ]),
    );
    final keep = await export(
      tester,
      src,
      plan([
        ('skin.smooth', {'amount': 100, 'texture': 100}),
      ]),
    );
    expect(ripple(smooth), lessThan(before * 0.5), reason: '잔결이 반 이하로');
    expect(ripple(keep), greaterThan(before * 0.8), reason: '결 남기기 100 = 결 그대로');
  });

  testWidgets('선명하게: 피부 잔결이 또렷해지고, 매끈과 같이 써도 결이 남는다', (tester) async {
    final src = textured();
    final before = ripple(src);
    final sharp = await export(
      tester,
      src,
      plan([
        ('skin.detail', {'amount': 100}),
      ]),
    );
    final both = await export(
      tester,
      src,
      plan([
        ('skin.smooth', {'amount': 100, 'texture': 0}),
        ('skin.detail', {'amount': 100}),
      ]),
    );
    final smoothOnly = await export(
      tester,
      src,
      plan([
        ('skin.smooth', {'amount': 100, 'texture': 0}),
      ]),
    );
    expect(ripple(sharp), greaterThan(before * 1.3), reason: '잔결이 또렷하게');
    expect(ripple(both), greaterThan(ripple(smoothOnly) * 2), reason: '매끈을 올려도 결이 남는다');
    final px = sharp.getPixel(150, 20);
    expect(px.r, greaterThan(src.getPixel(150, 20).r - 1), reason: '밝은 칸은 더 밝게(또는 그대로)');
    expect(sharp.getPixel(302, 20).r, lessThan(60), reason: '머리카락은 그대로');
    var halo = 0;
    for (var x = 288; x < 300; x++) {
      halo = math.max(halo, (sharp.getPixel(x, 20).r - src.getPixel(x, 20).r).toInt());
    }
    expect(halo, lessThan(20), reason: '머리카락 경계 앞 피부가 번쩍이지 않는다 (경계는 덜 넣는다)');
  });

  testWidgets('매끈: 피부와 머리카락 경계는 무너지지 않는다', (tester) async {
    final o = await export(
      tester,
      textured(),
      plan([
        ('skin.smooth', {'amount': 100, 'texture': 0}),
      ]),
    );
    expect(o.getPixel(302, 20).r, lessThan(60), reason: '머리카락 쪽은 그대로 어둡다');
    expect(o.getPixel(296, 20).r, greaterThan(170), reason: '경계 바로 앞 피부도 어두워지지 않는다');
  });

  testWidgets('분홍빛 피부에서도 얼룩이 안 생긴다 (피부 판단은 주변 평균 색으로)', (tester) async {
    // 피부색 경계(색상 18~28° 차이)에 걸친 두 색을 한 칸씩 번갈아: 픽셀마다 판단하면 한 칸은 피부, 한 칸은 아님.
    final im = img.Image(width: 400, height: 40);
    for (final p in im) {
      final a = (p.x + p.y).isEven;
      p
        ..r = 225
        ..g = a ? 165 : 170
        ..b = a ? 160 : 150;
    }
    double spread(img.Image o) {
      var sum = 0.0;
      for (var x = 100; x < 200; x++) {
        sum += (o.getPixel(x, 20).g - o.getPixel(x + 1, 20).g).abs();
      }
      return sum / 100;
    }

    final o = await export(
      tester,
      im,
      plan([
        ('skin.tone', {'warmth': 0, 'brightness': 50}),
      ]),
    );
    expect(spread(o), lessThanOrEqualTo(spread(im) + 1.5), reason: '이웃 칸 차이가 밝기 보정으로 커지면 얼룩');
  });

  testWidgets('번들거림: 피부의 밝은 반사만 낮추고 주변 피부는 그대로', (tester) async {
    final im = flat(400, 40, skinColor);
    for (final p in im) {
      if (p.x >= 190 && p.x < 210) {
        p
          ..r = 252
          ..g = 222
          ..b = 205;
      }
    }
    final o = await export(
      tester,
      im,
      plan([
        ('skin.shine', {'amount': 100}),
      ]),
    );
    expect(o.getPixel(200, 20).r, lessThan(250), reason: '반짝이는 곳은 낮아진다');
    expect((o.getPixel(50, 20).r - skinColor.$1).abs(), lessThanOrEqualTo(2), reason: '보통 피부는 그대로');
  });

  test('피부 값은 계획에서 읽는다 (0~100 → 0~1, -50~50 → -1~1)', () {
    final r = LiveRecipe.from(
      plan([
        ('skin.smooth', {'amount': 60, 'texture': 30}),
        ('skin.tone', {'warmth': -25, 'brightness': 50}),
        ('skin.shine', {'amount': 40}),
        ('skin.detail', {'amount': 25}),
      ]),
    );
    expect(r.skin, (
      smooth: 0.6,
      texture: 0.3,
      warmth: -0.5,
      brightness: 1.0,
      shine: 0.4,
      detail: 0.25,
    ));
    expect(r.hasTone, isTrue);
    expect(r.needsBlur, isTrue);
    expect(
      LiveRecipe.from(
        plan([
          ('skin.tone', {'warmth': 10, 'brightness': 0}),
        ]),
      ).needsBlur,
      isTrue,
      reason: '피부 판단을 흐린 그림으로 하므로 피부톤만 있어도 흐린 그림을 만든다',
    );
  });

  testWidgets('엔진 없는 빌드에서도 뷰티 묶음에 피부 매끈·피부톤이 보인다 (번들거림은 PRO)', (tester) async {
    final t = DateTime(2026, 12, 21);
    final app = TestApp(
      fullEngine: false,
      projects: [
        Project(
          id: 'p1',
          sourcePath: '/fake/p1.jpg',
          stack: EditStack.empty,
          createdAt: t,
          updatedAt: t,
        ),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.beauty),
    );
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.beauty);
    final c = app.container.read(editorControllerProvider(args).notifier);
    final ids = c.toolsIn(ToolCategory.beauty).map((t) => t.id).toList();
    expect(ids, containsAll(['skin.smooth', 'skin.tone']));
    expect(ids, isNot(contains('skin.darkcircle')), reason: '눈 위치가 필요한 도구는 아직');
    expect(find.byKey(const ValueKey('editor.tool.skin.smooth')), findsOneWidget);
  });
}
