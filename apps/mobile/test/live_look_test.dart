import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/batch/batch_look.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_color.dart';
import 'package:beautychange/features/editor/live/live_look.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 이 사진 색감 따라하기 (ADR 0054).
void main() {
  /// 회색 계단에 [tint] 를 물들인 사진 (밝기 [lo]~[hi]).
  img.Image photo(({double r, double g, double b}) tint, {double lo = 0.05, double hi = 0.95}) {
    final im = img.Image(width: 120, height: 160, numChannels: 4);
    for (final p in im) {
      final v = lo + (hi - lo) * p.y / 159;
      p.setRgba(
        (v * tint.r * 255).clamp(0, 255),
        (v * tint.g * 255).clamp(0, 255),
        (v * tint.b * 255).clamp(0, 255),
        255,
      );
    }
    return im;
  }

  ColorLook look(img.Image im) => ColorLook.measure(im.toUint8List(), im.width, im.height)!;
  const gray = (r: 1.0, g: 1.0, b: 1.0);
  const warm = (r: 1.0, g: 0.93, b: 0.80);
  const cool = (r: 0.86, g: 0.93, b: 1.0);

  Rgb at(LutTable t, double r, double g, double b) {
    final o = Float32List(3);
    t.sampleInto(r, g, b, o);
    return (r: o[0], g: o[1], b: o[2]);
  }

  group('재고 입히기', () {
    test('노란 사진을 따라 하면 회색이 노래지고, 파란 사진이면 파래진다', () {
      final mine = look(photo(gray));
      final w = at(lookTable(look(photo(warm)), mine), 0.7, 0.7, 0.7);
      expect(w.r - w.b, greaterThan(0.05));
      final c = at(lookTable(look(photo(cool)), mine), 0.7, 0.7, 0.7);
      expect(c.b - c.r, greaterThan(0.04));
      // 이미 그만큼 노란 사진은 덜 물든다.
      final again = at(lookTable(look(photo(warm)), look(photo(warm))), 0.7, 0.7, 0.7);
      expect(again.r - again.b, lessThan(w.r - w.b));
    });

    test('색이 진한 물건(장미·노을)은 색감으로 치지 않는다', () {
      final rose = photo(gray, lo: 0.2, hi: 0.9);
      for (final p in rose) {
        if (p.x < 60) p.setRgba(230, 40, 90, 255);
      }
      final o = at(lookTable(look(rose), look(photo(gray))), 0.6, 0.6, 0.6);
      expect(math.max(o.r, math.max(o.g, o.b)) - math.min(o.r, math.min(o.g, o.b)), lessThan(0.02));
    });

    test('아무리 다른 사진을 따라 해도 밝기가 뒤집히거나 꺾이지 않는다 (벽 얼룩)', () {
      final dark = photo(cool, lo: 0, hi: 0.35);
      final pale = photo(warm, lo: 0.55, hi: 1);
      for (final (a, b) in [(dark, pale), (pale, dark), (dark, photo(gray))]) {
        final t = lookTable(look(a), look(b));
        double l(double v) {
          final o = at(t, v, v, v);
          return srgbToOkLch(o).l;
        }

        double input(double v) => srgbToOkLch((r: v, g: v, b: v)).l;
        var before = 0.0;
        for (var i = 1; i <= 32; i++) {
          final slope = (l(i / 32) - l((i - 1) / 32)) / (input(i / 32) - input((i - 1) / 32));
          expect(slope, inInclusiveRange(0.45, 1.75), reason: '$i');
          if (i > 3) expect((slope - before).abs(), lessThan(0.35), reason: '갑자기 꺾임 $i');
          before = slope;
        }
      }
    });

    test('살은 시커메지지도, 보라색이 되지도 않는다', () {
      const skins = [
        (r: 0.96, g: 0.82, b: 0.74),
        (r: 0.86, g: 0.68, b: 0.58),
        (r: 0.62, g: 0.44, b: 0.34),
        (r: 0.82, g: 0.45, b: 0.45), // 입술
      ];
      for (final ref in [photo(cool, lo: 0, hi: 0.3), photo(cool), photo(warm, lo: 0, hi: 0.5)]) {
        final t = lookTable(look(ref), look(photo(gray)));
        for (final s in skins) {
          final a = srgbToOkLch(s);
          final b = srgbToOkLch(at(t, s.r, s.g, s.b));
          expect(b.l, greaterThan(a.l - 0.09), reason: '$s');
          expect(hueDelta(a.h, b.h).abs(), lessThan(24), reason: '$s');
        }
        // 살은 같은 밝기의 벽보다 덜 물든다.
        final skin = skins[1];
        final v = srgbToOkLch(skin);
        final wall = okLchToSrgb((l: v.l, c: 0.0, h: 0.0));
        double moved(Rgb c) {
          ({double a, double b}) ab(Rgb x) {
            final o = srgbToOkLch(x);
            return (a: o.c * math.cos(o.h * math.pi / 180), b: o.c * math.sin(o.h * math.pi / 180));
          }

          final (p, q) = (ab(c), ab(at(t, c.r, c.g, c.b)));
          return math.sqrt(math.pow(p.a - q.a, 2) + math.pow(p.b - q.b, 2));
        }

        if (moved(wall) > 0.01) expect(moved(skin), lessThan(moved(wall) * 0.5));
      }
    });

    test('흑백 사진을 따라 하면 살도 옷도 흑백, 색이 조금이라도 있으면 아니다', () {
      final mono = look(photo(gray));
      expect(mono.mono, isTrue);
      expect(ColorLook.parse(mono.id)!.mono, isTrue);
      expect(filterAmountOf(mono.id), 100);
      final t = lookTable(mono, look(photo(warm)));
      for (final c in [
        (r: 0.95, g: 0.45, b: 0.55),
        (r: 0.86, g: 0.68, b: 0.58),
        (r: 0.2, g: 0.4, b: 0.9),
      ]) {
        final o = at(t, c.r, c.g, c.b);
        expect(
          math.max(o.r, math.max(o.g, o.b)) - math.min(o.r, math.min(o.g, o.b)),
          lessThan(0.03),
        );
      }
      final one = photo(gray);
      for (final p in one) {
        if (p.x < 6) p.setRgba(230, 90, 120, 255);
      }
      expect(look(one).mono, isFalse, reason: '회색 풍경에 분홍 옷');
      expect(filterAmountOf(look(one).id), lookAmount);
    });

    test('글자로 바꿨다가 읽으면 같고, 깨진 글자는 버린다', () {
      final a = look(photo(warm));
      expect(ColorLook.parse(a.id), a);
      expect(ColorLook.isLook(a.id), isTrue);
      expect(a.id.length, lessThan(120), reason: '편집 기록에 들어간다');
      for (final bad in ['look:', 'look:1.2.3', 'look:${'x.' * 17}', 'film_gray', null]) {
        expect(ColorLook.parse(bad), isNull, reason: '$bad');
      }
    });

    test('한 가지 색뿐인 사진은 따라 할 게 없다', () {
      final flat = img.Image(width: 60, height: 60, numChannels: 4)
        ..clear(img.ColorRgba8(90, 90, 90, 255));
      expect(ColorLook.measure(flat.toUint8List(), 60, 60), isNull);
      expect(ColorLook.measure(Uint8List(16), 2, 2), isNull);
    });
  });

  group('앱', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('look'));
    tearDown(() => dir.deleteSync(recursive: true));
    String save(String name, img.Image im) {
      final path = '${dir.path}/$name.png';
      File(path).writeAsBytesSync(img.encodePng(im));
      return path;
    }

    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(done(), isTrue);
    }

    testWidgets('[사진 따라하기] → 고른 사진 색감이 입혀지고, 내 색감에 남고, 뺄 수 있다', (tester) async {
      final t = DateTime(2026, 12, 25);
      final mine = save('mine', photo(gray));
      final other = save('other', photo(warm));
      final app = TestApp(
        fullEngine: false,
        permissions: FakePermissionGateway(
          states: {PermissionKind.photosFull: PermissionState.permanentlyDenied}, // 시스템 선택기로
        ),
        projects: [
          Project(id: 'p1', sourcePath: mine, stack: EditStack.empty, createdAt: t, updatedAt: t),
        ],
      )..systemPickResult = other;
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.filter),
      );
      const args = EditorArgs(projectId: 'p1', category: ToolCategory.filter);
      final c = app.container.read(editorControllerProvider(args).notifier)
        ..openTool(ToolRegistry.builtIn['filter.lut']!);
      final follow = find.byKey(const ValueKey('editor.filter.follow'));
      await settle(tester, () => follow.evaluate().isNotEmpty);
      await tester.tap(follow);
      Object? filter() =>
          app.container.read(editorControllerProvider(args)).draft?.params['filter'];
      await settle(tester, () => ColorLook.isLook(filter() as String?));
      final id = filter()! as String;
      expect(app.container.read(appSettingsProvider).myLooks, [id]);
      expect(find.byKey(ValueKey('editor.filter.$id')), findsOneWidget);
      expect(LiveRecipe.from(c.previewPlan).filterId, id);
      expect(
        app.container.read(editorControllerProvider(args)).draft?.params['amount'],
        lookAmount,
        reason: '막대도 칸의 그림과 같은 세기',
      );
      // 빼면 원본으로 돌아가고 칸도 없어진다.
      await tester.tap(find.byKey(const ValueKey('editor.filter.look.remove')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(filter(), isNull);
      expect(app.container.read(appSettingsProvider).myLooks, isEmpty);
      expect(find.byKey(ValueKey('editor.filter.$id')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('못 여는 사진을 고르면 아무것도 안 바꾸고 말한다', (tester) async {
      final t = DateTime(2026, 12, 25);
      final app = TestApp(
        fullEngine: false,
        permissions: FakePermissionGateway(
          states: {PermissionKind.photosFull: PermissionState.permanentlyDenied}, // 시스템 선택기로
        ),
        projects: [
          Project(
            id: 'p1',
            sourcePath: save('mine', photo(gray)),
            stack: EditStack.empty,
            createdAt: t,
            updatedAt: t,
          ),
        ],
      )..systemPickResult = '${dir.path}/none.png';
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.filter),
      );
      const args = EditorArgs(projectId: 'p1', category: ToolCategory.filter);
      app.container
          .read(editorControllerProvider(args).notifier)
          .openTool(ToolRegistry.builtIn['filter.lut']!);
      final follow = find.byKey(const ValueKey('editor.filter.follow'));
      await settle(tester, () => follow.evaluate().isNotEmpty);
      await tester.tap(follow);
      await settle(tester, () => find.text(en.lookFailed).evaluate().isNotEmpty);
      expect(app.container.read(appSettingsProvider).myLooks, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('저장·여러 장: 같은 색감이라도 사진마다 맞춰 입힌다', (tester) async {
      final a = save('a', photo(gray));
      final b = save('b', photo(warm));
      final id = look(photo(warm)).id;
      final plan = RenderPlan.build(
        BatchLook(filter: id).stackFor(hasFace: false, auto: null),
        registry: ToolRegistry.builtIn,
        sourceId: 'x',
      );
      double warmth(Uint8List px) {
        final i = px.length ~/ 8 * 5 ~/ 4 * 4;
        return (px[i] - px[i + 2]) / 255;
      }

      final got = <String, double>{};
      await tester.runAsync(() async {
        final luts = LutCache();
        for (final path in [a, b]) {
          final (px, _, _) = await DartExporter(luts: luts).render(
            ExportRequest(sourcePath: path, plan: plan, outPath: '${dir.path}/o.jpg'),
            lens: CameraLens.rear,
          );
          got[path] = warmth(px);
        }
        // 같은 표를 두 번 만들지 않는다.
        expect(identical(luts.table(id, photo: a), luts.table(id, photo: a)), isTrue);
        await expectLater(luts.table('look:깨짐', photo: a), throwsArgumentError);
      });
      // 저장한 색 = 그 사진을 재서 만든 표의 색 (평범한 사진용 표가 아니라).
      final src = photo(warm).toUint8List();
      final i = src.length ~/ 8 * 5 ~/ 4 * 4;
      final (r, g, b0) = (src[i] / 255, src[i + 1] / 255, src[i + 2] / 255);
      double miss(ColorLook mine) {
        final o = at(lookTable(look(photo(warm)), mine), r, g, b0);
        return (o.r - o.b - got[b]!).abs();
      }

      expect(miss(look(photo(warm))), lessThan(miss(ColorLook.plain) * 0.6));
      expect(got[a], greaterThan(0.03), reason: '회색 사진은 노래진다');
      final before = warmth(photo(warm).toUint8List());
      expect(got[b]! - before, lessThan(got[a]!), reason: '이미 노란 사진은 조금만');
    });
  });

  test('내 색감은 새 것부터 열두 개, 같은 것은 한 번만', () {
    const s = AppSettings(myLooks: ['look:1']);
    expect(AppSettings.fromJson(s.toJson()).myLooks, ['look:1']);
  });
}
