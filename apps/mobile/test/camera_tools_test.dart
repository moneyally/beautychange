import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/camera_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 오너 질문 '셀카 전환·왼쪽 도구·필름이 다 먹히나'를 버튼을 눌러 하나씩 확인한다.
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

final Finder preview = find.byKey(const ValueKey('camera.preview'));
final Finder shutter = find.bySemanticsLabel(en.cameraShutter);

void main() {
  group('셀카 전환', () {
    testWidgets('전환 버튼을 두 번 누르면 셀카 → 뒤 → 다시 셀카', (tester) async {
      final app = await openCamera(tester);
      expect(app.camera.lens, CameraLens.front);
      await tester.tap(find.byTooltip(en.cameraFlip));
      await settle(tester);
      expect(app.camera.lens, CameraLens.rear);
      await tester.tap(find.byTooltip(en.cameraFlip));
      await settle(tester);
      expect(app.camera.lens, CameraLens.front);
      expect(app.analytics.named('camera_switch_lens').map((e) => e['lens']), ['rear', 'front']);
    });

    testWidgets('미리보기를 두 번 빠르게 누르면 전환된다', (tester) async {
      final app = await openCamera(tester);
      await tester.tap(preview);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(preview);
      await settle(tester);
      expect(app.camera.lens, CameraLens.rear);
    });

    testWidgets('셀카로 바꾸면 그 필터의 전면용 색표를 건다', (tester) async {
      final app = await openCamera(tester);
      final order = app.container.read(cameraControllerProvider).order;
      final i = order.slots.indexWhere((s) => s.filter?.frontLut != null);
      expect(i, greaterThan(0));
      await app.container.read(cameraControllerProvider.notifier).selectIndex(i);
      await settle(tester);
      final f = order.slots[i].filter!;
      expect(app.camera.left?.lutAsset, f.lutAsset(CameraLens.front));
      await tester.tap(find.byTooltip(en.cameraFlip));
      await settle(tester);
      expect(app.camera.left?.lutAsset, f.lutAsset(CameraLens.rear));
      expect(f.lutAsset(CameraLens.rear), isNot(f.lutAsset(CameraLens.front)));
    });
  });

  group('왼쪽 도구', () {
    testWidgets('닫기를 누르면 카메라가 닫힌다', (tester) async {
      await openCamera(tester);
      expect(find.byType(CameraPage), findsOneWidget);
      await tester.tap(find.byTooltip(en.commonClose));
      await settle(tester);
      expect(find.byType(CameraPage), findsNothing);
    });

    testWidgets('얼굴 효과: 판에서 고르면 카메라에 걸리고, 없음을 고르면 꺼진다', (tester) async {
      final app = await openCamera(tester);
      await tester.tap(find.byTooltip(en.faceEffectTray));
      await settle(tester);
      final pick = builtInFaceEffects.firstWhere(
        (e) =>
            e.tier == ToolTier.free &&
            !e.isGlasses &&
            find
                .bySemanticsLabel(RegExp('^${RegExp.escape(faceEffectLabel(en, e.id))}\$'))
                .evaluate()
                .isNotEmpty,
      );
      await tester.tap(
        find.bySemanticsLabel(RegExp('^${RegExp.escape(faceEffectLabel(en, pick.id))}\$')),
      );
      await settle(tester);
      expect(app.camera.faceEffect?.id, pick.id);
      expect(app.container.read(cameraControllerProvider).faceEffect?.id, pick.id);

      await tester.tap(find.byTooltip(en.faceEffectTray));
      await settle(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^${RegExp.escape(en.faceEffectNone)}\$')));
      await settle(tester);
      expect(app.camera.faceEffect, isNull);
    });

    testWidgets('타이머: 누를 때마다 3초 → 10초 → 꺼짐', (tester) async {
      await openCamera(tester);
      final timer = find.byTooltip(en.cameraTimer);
      await tester.tap(timer);
      await tester.pump();
      expect(find.descendant(of: timer, matching: find.text('3s')), findsOneWidget);
      await tester.tap(timer);
      await tester.pump();
      expect(find.descendant(of: timer, matching: find.text('10s')), findsOneWidget);
      await tester.tap(timer);
      await tester.pump();
      expect(
        find.descendant(of: timer, matching: find.byIcon(Icons.timer_outlined)),
        findsOneWidget,
      );
    });

    testWidgets('타이머 3초: 셔터를 누르면 3·2·1 세고 나서 찍는다', (tester) async {
      final app = await openCamera(tester);
      await tester.tap(find.byTooltip(en.cameraTimer));
      await tester.pump();
      await tester.tap(shutter);
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
      expect(app.camera.captures, 0, reason: '세는 동안은 안 찍는다');
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('2'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('1'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(app.camera.captures, 1);
      expect(find.text(en.captureReviewEdit), findsOneWidget);
    });

    testWidgets('비율: 누를 때마다 3:4 → 9:16 → 1:1 → 3:4, 표시도 같이 바뀐다', (tester) async {
      final app = await openCamera(tester);
      await tester.tap(find.byKey(const ValueKey('camera.more')));
      await tester.pump();
      final ratio = find.byTooltip(en.cameraRatio);
      double now() => app.container.read(cameraControllerProvider).aspectRatio;
      expect(find.descendant(of: ratio, matching: find.text('3:4')), findsOneWidget);
      for (final (value, label) in [(9 / 16, '9:16'), (1.0, '1:1'), (3 / 4, '3:4')]) {
        await tester.tap(ratio);
        await settle(tester);
        expect(now(), value);
        expect(find.descendant(of: ratio, matching: find.text(label)), findsOneWidget);
      }
    });
  });

  group('필름 필터', () {
    testWidgets('필름 필터로 넘기면 색표와 알갱이·먼지 효과를 카메라에 걸고, 찍은 사진에도 그 필터가 남는다', (tester) async {
      final app = await openCamera(tester);
      final order = app.container.read(cameraControllerProvider).order;
      final i = order.slots.indexWhere((s) => s.filter?.id == 'film_expired');
      expect(i, greaterThan(0));
      await app.container.read(cameraControllerProvider.notifier).selectIndex(i);
      await settle(tester);
      final f = order.slots[i].filter!;
      expect(f.category, 'film');
      expect(app.camera.left?.lutAsset, f.lutAsset(CameraLens.front));
      expect(app.camera.left?.effects, containsPair('grain', f.effects['grain']));
      expect(app.camera.left?.effects, containsPair('dust', f.effects['dust']));
      expect(find.byKey(const ValueKey('camera.filterName')), findsOneWidget);

      await tester.tap(shutter);
      await settle(tester);
      final shot = app.container.read(cameraControllerProvider).lastCapture!;
      expect(shot.filterId, 'film_expired');
      expect(shot.filterAmount, greaterThan(0));
    });
  });
}
