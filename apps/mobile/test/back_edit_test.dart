// 고치던 것이 있을 때의 뒤로 가기 (전 화면 기본 시험은 back_0~2_test.dart).
import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/back_sweep.dart';
import 'support/screen_sweep.dart';
import 'support/test_app.dart';

void main() {
  group('고치던 중이면', () {
    Future<TestApp> photo(WidgetTester tester, String location) async {
      final screen = screens.firstWhere((s) => s.location == location);
      final run = SweepRun(tester, screen, phone);
      await run.open();
      run.app.router.go(Routes.home);
      await settle(tester);
      unawaited(run.app.router.push(location));
      await settle(tester);
      return run.app;
    }

    Future<void> swipe(WidgetTester tester) async {
      await tester.timedDragFrom(
        const Offset(4, 420),
        const Offset(300, 0),
        const Duration(milliseconds: 250),
      );
      await settle(tester);
    }

    final collage = Routes.collageWith(['/fake/a.jpg', '/fake/b.jpg', '/fake/c.jpg']);
    testWidgets('콜라주: 아이폰에서 밀어도 묻고, [계속]이면 그대로, [나가기]면 앞 화면', (tester) async {
      final app = await photo(tester, collage);
      // 비율을 바꿔 고친 상태로.
      final ratio = tappables().hitTestable();
      for (var i = 0; i < ratio.evaluate().length; i++) {
        if (find.byKey(const ValueKey('back.edge')).evaluate().isNotEmpty) break;
        final e = ratio.evaluate().elementAt(i);
        final box = e.renderObject! as RenderBox;
        final c = box.localToGlobal(box.size.center(Offset.zero));
        if (c.dy < 500) continue;
        await tester.tapAt(c);
        await settle(tester);
      }
      expect(find.byKey(const ValueKey('back.edge')), findsOneWidget, reason: '고친 상태');
      await swipe(tester);
      expect(find.text(en.collageLeaveTitle), findsOneWidget);
      await tester.tap(find.text(en.collageLeaveStay));
      await settle(tester);
      expect(app.router.state.uri.toString(), collage);
      await swipe(tester);
      await tester.tap(find.text(en.collageLeaveGo));
      await settle(tester);
      expect(app.router.state.uri.toString(), Routes.home);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('찍은 사진을 보다가 뒤로 가면 홈이 아니라 카메라', (tester) async {
      final app = await photo(tester, Routes.camera);
      final c = app.container.read(cameraControllerProvider.notifier);
      await tester.runAsync(c.capture);
      await settle(tester);
      expect(app.container.read(cameraControllerProvider).lastCapture, isNotNull);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(app.router.state.uri.toString(), Routes.camera);
      expect(app.container.read(cameraControllerProvider).lastCapture, isNull);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(app.router.state.uri.toString(), Routes.home);
    });

    testWidgets('영상: 필터를 고른 뒤엔 묻고 나간다', (tester) async {
      final app = await photo(tester, Routes.video);
      await tester.tap(find.byKey(const ValueKey('video.filter.portrait_cream')));
      await settle(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text(en.editLeaveTitle), findsOneWidget);
      await tester.tap(find.text(en.collageLeaveGo));
      await settle(tester);
      expect(app.router.state.uri.toString(), Routes.home);
    });
  });
}
