// 인스타 카메라 배치: 왼쪽 세로 도구 줄, 셔터 둘레 필터 띠, 두 손가락 확대, 탭 초점, 구도 선.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/camera_labels.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/rounded_image.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/camera_page.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Future<TestApp> openCamera(WidgetTester tester) async {
  final app = TestApp();
  await app.pump(tester, location: Routes.camera);
  await settle(tester);
  return app;
}

/// 왼쪽 도구 줄 펼치기 (비율·돌리기·구도 선).
Future<void> moreTools(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('camera.more')));
  await tester.pump();
}

final Finder strip = find.byKey(const ValueKey('camera.filterStrip'));
final Finder preview = find.byKey(const ValueKey('camera.preview'));

void main() {
  group('배치', () {
    testWidgets('위: 닫기·타이머·더 보기, 왼쪽 가운데 세로로 효과·보정·찍는 방식, 최근 사진은 왼쪽 아래, 전환은 오른쪽 아래', (tester) async {
      await openCamera(tester);
      Offset at(String tip) => tester.getCenter(find.byTooltip(tip));
      final close = at(en.commonClose);
      final width = tester.getSize(find.byType(Scaffold).first).width;
      // 가끔 쓰는 셋은 펼쳤을 때만 (사진을 덮지 않게).
      for (final t in [en.cameraRatio, en.cameraRotate, en.cameraGridOff]) {
        expect(find.byTooltip(t), findsNothing);
      }
      expect(at(en.cameraTimer).dx, closeTo(width / 2, 1));
      expect(at(en.cameraMoreTools).dx, greaterThan(width * 3 / 4));
      for (final t in [en.cameraTimer, en.cameraMoreTools]) {
        expect(at(t).dy, closeTo(close.dy, 1), reason: '위 한 줄');
      }
      final tools = [en.faceEffectTray, en.cameraBeautyAdjust, en.shootFour].map(at).toList();
      for (final (i, t) in tools.indexed) {
        expect(t.dx, closeTo(close.dx, 1), reason: '세로 한 줄');
        expect(t.dy, greaterThan(i == 0 ? close.dy : tools[i - 1].dy));
      }
      final shutter = tester.getCenter(find.bySemanticsLabel(en.cameraShutter));
      final flip = tester.getCenter(find.byTooltip(en.cameraFlip));
      final gallery = tester.getCenter(find.byTooltip(en.cameraEditFromGallery));
      final pill = tester.getCenter(find.byKey(const ValueKey('camera.filterPill')));
      expect(gallery.dx, lessThan(pill.dx));
      expect(flip.dx, greaterThan(pill.dx));
      expect(shutter.dx, closeTo(width / 2, 2), reason: '셔터는 가운데');
      expect(pill.dx, closeTo(width / 2, 4), reason: '이름 알약도 가운데');
      // 인스타처럼: 필터 띠(셔터)가 위, 그 밑 한 줄에 [최근 사진][이름 알약][전환].
      expect((flip.dy - gallery.dy).abs(), lessThan(4), reason: '최근 사진·전환은 같은 줄');
      expect((pill.dy - gallery.dy).abs(), lessThan(4));
      expect(shutter.dy, lessThan(pill.dy - BcSize.touchTarget));
      // 필터 띠는 전체 너비 (양옆 버튼에 끼지 않는다).
      expect(tester.getSize(strip).width, closeTo(width, 1));
    });
  });

  group('이름 알약', () {
    testWidgets('원본이면 이름만, 필터를 고르면 ☆·이름·ⓧ — ⓧ 는 원본으로', (tester) async {
      final app = await openCamera(tester);
      String name() => tester.widget<Text>(find.byKey(const ValueKey('camera.filterName'))).data!;
      expect(name(), en.filterOriginal);
      expect(find.byTooltip(en.cameraFilterOriginal), findsNothing);
      await tester.drag(strip, const Offset(-FilterCarousel.item * 2, 0));
      await settle(tester);
      // 앞쪽 칸은 카메라 묶음: 이름은 카메라 이름, ☆ 는 없다 (즐겨찾기는 필터만).
      final cam = app.container.read(cameraControllerProvider).camera!;
      expect(name(), cameraLabel(en, cam.id));
      expect(find.byTooltip(en.filterFavoriteAdd), findsNothing);
      final order = app.container.read(cameraControllerProvider).order;
      unawaited(
        app.container
            .read(cameraControllerProvider.notifier)
            .selectIndex(order.firstIndexOfCategory('film')),
      );
      await settle(tester);
      final s = app.container.read(cameraControllerProvider);
      expect(name(), filterName(s.filter!.id));
      expect(find.byTooltip(en.filterFavoriteAdd), findsOneWidget);
      await tester.tap(find.byTooltip(en.cameraFilterOriginal));
      await settle(tester);
      expect(app.container.read(cameraControllerProvider).filter, isNull);
      expect(name(), en.filterOriginal);
    });

    testWidgets('☆ 를 누르면 지금 필터가 즐겨찾기에 들어간다', (tester) async {
      final app = await openCamera(tester);
      // 카메라 묶음엔 ☆ 가 없다 (필터만 즐겨찾기) → 그다음 첫 필터로.
      final order = app.container.read(cameraControllerProvider).order;
      unawaited(
        app.container
            .read(cameraControllerProvider.notifier)
            .selectIndex(order.slots.indexWhere((s) => s.camera == null && !s.isOriginal)),
      );
      await settle(tester);
      final id = app.container.read(cameraControllerProvider).filter!.id;
      await tester.tap(find.byTooltip(en.filterFavoriteAdd));
      await settle(tester);
      final s = app.container.read(cameraControllerProvider);
      expect(s.slot.favorite && s.filter!.id == id, isTrue);
      expect(find.byTooltip(en.filterFavoriteRemove), findsOneWidget);
    });
  });

  group('띠 동그라미 그림', () {
    testWidgets('실시간 미리보기가 없으면 동그라미는 카메라 카드와 같은 그림이고, 원본은 하얀 동그라미다', (tester) async {
      // 굽기는 진짜 시간에 끝난다 → 카메라를 열기 전에 미리 구워 둔다 (열면 구운 것을 바로 쓴다).
      final thumbs = FilterThumbs(luts: LutCache());
      final app = TestApp(extraOverrides: [filterThumbsProvider.overrideWithValue(thumbs)]);

      final cards = <ui.Image>[];
      await tester.runAsync(() async {
        for (var i = 1; i <= 3; i++) {
          cards.add((await thumbs.ofCamera(builtInCameras[i - 1]))!);
        }
      });
      await app.pump(tester, location: Routes.camera);
      await settle(tester);
      final shown = tester
          .widgetList<RoundedImage>(find.byType(RoundedImage))
          .map((r) => r.image)
          .toSet();
      for (final c in cards) {
        expect(shown, contains(c), reason: '1~3번 칸 = 그 카메라의 카드 그림');
      }
      // 원본(0번 칸)은 그림 없이 하얀 동그라미.
      final original = find.bySemanticsLabel(RegExp('^${RegExp.escape(en.filterOriginal)}\$'));
      final box = tester.widget<AnimatedContainer>(
        find.descendant(of: original.first, matching: find.byType(AnimatedContainer)).first,
      );
      expect((box.decoration! as BoxDecoration).color, Colors.white);
      expect(
        find.descendant(of: original.first, matching: find.byType(RoundedImage)),
        findsNothing,
      );
    });

    testWidgets('그림이 아직이면 이름 글자로 보인다', (tester) async {
      await openCamera(tester);
      expect(find.byType(RoundedImage), findsNothing);
      expect(find.text(en.filterOriginal), findsWidgets);
    });
  });

  group('돌리기', () {
    testWidgets('돌리기를 누를 때마다 미리보기가 90도씩 돌고 네 번이면 한 바퀴다', (tester) async {
      await openCamera(tester);
      double turns() =>
          tester.widget<AnimatedRotation>(find.byKey(const ValueKey('camera.rotation'))).turns;
      await moreTools(tester);
      final rotate = find.byKey(const ValueKey('camera.rotate'));
      expect(turns(), 0);
      for (var i = 1; i <= 4; i++) {
        await tester.tap(rotate);
        await settle(tester);
        expect(turns(), i / 4, reason: '앞으로만 돈다 (270→360 도 거꾸로 돌지 않음)');
      }
      expect(find.text('90°'), findsNothing, reason: '한 바퀴 돌면 처음 아이콘으로');
      await tester.tap(rotate);
      await settle(tester);
      expect(find.text('90°'), findsOneWidget);
    });

    testWidgets('돌려 찍은 사진은 확인 화면도 돌아가 있고 편집기에 회전 한 줄로 넘어간다', (tester) async {
      final app = await openCamera(tester);
      await moreTools(tester);
      final rotate = find.byKey(const ValueKey('camera.rotate'));
      await tester.tap(rotate);
      await tester.tap(rotate);
      await tester.tap(rotate);
      await settle(tester);
      await tester.tap(find.bySemanticsLabel(en.cameraShutter));
      await settle(tester);
      final review = tester.widget<RotatedBox>(
        find.byKey(const ValueKey('camera.review.rotation')),
      );
      expect(review.quarterTurns, 3);
      await tester.tap(find.text(en.captureReviewEdit));
      await settle(tester);
      final page = tester.widget<EditorPage>(find.byType(EditorPage));
      expect(page.rotateTurns, 3);
      final args = EditorArgs(sourcePath: page.sourcePath, rotateTurns: 3);
      final op = app.container.read(editorControllerProvider(args)).stack.active.single;
      expect(op.type, 'edit.rotate');
      expect(op.params['angle'], 270);
    });

    testWidgets('안 돌리고 찍으면 편집 기록이 비어 있다', (tester) async {
      final app = await openCamera(tester);
      await tester.tap(find.bySemanticsLabel(en.cameraShutter));
      await settle(tester);
      await tester.tap(find.text(en.captureReviewEdit));
      await settle(tester);
      final page = tester.widget<EditorPage>(find.byType(EditorPage));
      expect(page.rotateTurns, 0);
      final args = EditorArgs(sourcePath: page.sourcePath);
      expect(app.container.read(editorControllerProvider(args)).stack.active, isEmpty);
    });
  });

  group('확대·초점', () {
    testWidgets('두 손가락으로 벌리면 확대되고, 렌즈 최대 배율에서 멈추며, 배율 표시를 누르면 1배', (tester) async {
      final app = await openCamera(tester);
      final c = tester.getCenter(find.byType(Texture));
      final a = await tester.startGesture(c - const Offset(20, 0));
      final b = await tester.startGesture(c + const Offset(20, 0), pointer: 7);
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-10, 0));
        await b.moveBy(const Offset(10, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      final s = app.container.read(cameraControllerProvider);
      expect(s.zoom, greaterThan(1.5));
      expect(s.index, 0, reason: '확대하는 동안 필터는 안 넘어간다');
      expect(app.camera.zoom, s.zoom);
      expect(find.text('${s.zoom.toStringAsFixed(1)}×'), findsOneWidget);

      // 아주 크게 벌려도 최대 배율에서 멈춘다.
      final a2 = await tester.startGesture(c - const Offset(5, 0));
      final b2 = await tester.startGesture(c + const Offset(5, 0), pointer: 9);
      await tester.pump();
      await a2.moveBy(const Offset(-150, 0));
      await b2.moveBy(const Offset(150, 0));
      await tester.pump();
      await a2.up();
      await b2.up();
      await tester.pumpAndSettle();
      expect(app.container.read(cameraControllerProvider).zoom, app.camera.maxZoom);

      await tester.tap(find.bySemanticsLabel(en.cameraZoomReset));
      await tester.pumpAndSettle();
      expect(app.container.read(cameraControllerProvider).zoom, 1);
      expect(find.bySemanticsLabel(en.cameraZoomReset), findsNothing);
    });

    testWidgets('한 손가락으로 밀다가 두 번째 손가락이 닿으면 넘기기를 접고 확대한다', (tester) async {
      final app = await openCamera(tester);
      final c = tester.getCenter(find.byType(Texture));
      final a = await tester.startGesture(c);
      for (var i = 0; i < 4; i++) {
        await a.moveBy(const Offset(-15, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final b = await tester.startGesture(c + const Offset(40, 0), pointer: 7);
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-8, 0));
        await b.moveBy(const Offset(8, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await settle(tester);
      final s = app.container.read(cameraControllerProvider);
      expect(s.zoom, greaterThan(1.2));
      expect(s.index, 0, reason: '밀던 필터는 제자리');
      expect(app.camera.right, isNull, reason: '반쯤 나뉜 프리뷰가 남지 않는다');
    });

    testWidgets('확대한 뒤 한 손가락만 먼저 떼고 움직여도 배율이 그대로고 필터도 안 넘어간다', (tester) async {
      final app = await openCamera(tester);
      final c = tester.getCenter(find.byType(Texture));
      final a = await tester.startGesture(c - const Offset(20, 0));
      final b = await tester.startGesture(c + const Offset(20, 0), pointer: 7);
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        await a.moveBy(const Offset(-8, 0));
        await b.moveBy(const Offset(8, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final zoomed = app.container.read(cameraControllerProvider).zoom;
      expect(zoomed, greaterThan(1.5));
      await b.up();
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-25, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await settle(tester);
      final s = app.container.read(cameraControllerProvider);
      expect(s.zoom, zoomed);
      expect(s.index, 0);
    });

    testWidgets('미리보기 밖(까만 띠)을 누르면 초점을 옮기지 않는다', (tester) async {
      final app = await openCamera(tester);
      final outer = tester.getRect(preview);
      final shown = tester.getRect(find.byKey(const ValueKey('camera.rotation')));
      expect(outer.height, greaterThan(shown.height + 20), reason: '이 화면 크기에선 위아래 띠가 있다');
      await tester.tapAt(Offset(shown.center.dx, (outer.top + shown.top) / 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(app.camera.focusPoints, isEmpty);
    });

    testWidgets('돌려 둔 미리보기를 누르면 돌린 만큼 되돌린 자리에 초점을 맞춘다', (tester) async {
      final app = await openCamera(tester);
      await moreTools(tester);
      await tester.tap(find.byKey(const ValueKey('camera.rotate')));
      await settle(tester);
      final shown = tester.getRect(find.byKey(const ValueKey('camera.rotation')));
      // 화면 가운데에서 오른쪽으로 폭의 1/4 → 시계 방향으로 돈 그림에선 가운데 위쪽.
      await tester.tapAt(shown.center + Offset(shown.width / 4, 0));
      await tester.pump(const Duration(milliseconds: 400));
      final (x, y) = app.camera.focusPoints.single;
      expect(x, closeTo(0.5, 0.02));
      expect(y, closeTo(0.5 - shown.width / 4 / shown.height, 0.02));
    });

    testWidgets('렌즈를 바꾸면 1배로 돌아온다', (tester) async {
      final app = await openCamera(tester);
      await app.container.read(cameraControllerProvider.notifier).setZoom(3);
      await tester.tap(find.byTooltip(en.cameraFlip));
      await settle(tester);
      expect(app.container.read(cameraControllerProvider).zoom, 1);
    });

    testWidgets('프리뷰를 한 번 누르면 그 자리에 초점을 맞추고 링이 잠깐 뜬다', (tester) async {
      final app = await openCamera(tester);
      // 초점 자리는 바깥 칸이 아니라 실제 미리보기 그림 기준 (위아래 까만 띠만큼 어긋나지 않게).
      final box = tester.getRect(find.byKey(const ValueKey('camera.rotation')));
      await tester.tapAt(box.topLeft + Offset(box.width * 0.75, box.height * 0.25));
      await tester.pump(const Duration(milliseconds: 400));
      expect(app.camera.focusPoints, hasLength(1));
      expect(app.camera.focusPoints.single.$1, closeTo(0.75, 0.02));
      expect(app.camera.focusPoints.single.$2, closeTo(0.25, 0.02));
      expect(find.byKey(const ValueKey('camera.focusRing')), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('camera.focusRing')), findsNothing);
    });
  });

  group('구도 선', () {
    testWidgets('구도 선을 켜면 프리뷰 위에 선이 보이고, 다시 열어도 기억한다', (tester) async {
      final app = await openCamera(tester);
      expect(find.byKey(const ValueKey('camera.grid')), findsNothing);
      await moreTools(tester);
      await tester.tap(find.byTooltip(en.cameraGridOff));
      await settle(tester);
      expect(find.byKey(const ValueKey('camera.grid')), findsOneWidget);
      expect(find.byTooltip(en.cameraGridOn), findsOneWidget);
      expect(app.container.read(appSettingsProvider).cameraGrid, isTrue);
    });

    test('설정 저장·읽기에 구도 선이 들어간다', () {
      const s = AppSettings(cameraGrid: true);
      expect(AppSettings.fromJson(s.toJson()).cameraGrid, isTrue);
      expect(AppSettings.fromJson(const AppSettings().toJson()).cameraGrid, isFalse);
    });
  });
}

String filterName(String id) => filterLabel(en, id);
