// 뒤로 가기 전수 시험 (오너 2026-12-26): 모든 화면에서
//  - 아이폰: 왼쪽 끝을 오른쪽으로 밀면 앞 화면
//  - 안드로이드: 폰의 뒤로 가기(버튼·밀기)면 앞 화면
//  - 둘 다: 왼쪽 위 버튼을 누르면 앞 화면
import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'screen_sweep.dart';

const SweepDevice phone = (name: '폰', size: Size(390, 844), text: 1.0);

/// 아래 탭의 첫 화면들은 돌아갈 데가 없다.
const Set<String> roots = {Routes.home, Routes.templates, Routes.ai, Routes.my};

/// 화면을 [parts] 조각으로 나눠 [part] 번째만 (파일 셋이 동시에 돈다).
void backSweep(int part, {int parts = 3}) {
  for (final (i, screen) in screens.indexed) {
    if (i % parts != part) continue;
    if (screen.onboarding || roots.contains(screen.location)) continue;
    Future<(SweepRun, String Function())> open(WidgetTester tester) async {
      final run = SweepRun(tester, screen, phone);
      await run.open();
      run.app.router.go(Routes.home);
      await settle(tester);
      unawaited(run.app.router.push(screen.location));
      await settle(tester);
      String at() => run.app.router.state.uri.toString();
      expect(at(), isNot(Routes.home), reason: '화면이 안 열림');
      return (run, at);
    }

    testWidgets('${screen.name}: 아이폰은 왼쪽 끝에서 밀면 앞 화면', (tester) async {
      final (_, at) = await open(tester);
      await tester.timedDragFrom(
        const Offset(4, 420),
        const Offset(330, 0),
        const Duration(milliseconds: 250),
      );
      await settle(tester);
      expect(at(), Routes.home);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('${screen.name}: 안드로이드는 폰 뒤로 가기로 앞 화면', (tester) async {
      final (_, at) = await open(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(at(), Routes.home);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('${screen.name}: 왼쪽 위 버튼으로 앞 화면', (tester) async {
      final (_, at) = await open(tester);
      final hits = tappables().evaluate().where((e) {
        final box = e.renderObject! as RenderBox;
        final c = box.localToGlobal(box.size.center(Offset.zero));
        return c.dx < 80 && c.dy < 80;
      });
      expect(hits, isNotEmpty, reason: '왼쪽 위에 버튼이 없음');
      final box = hits.first.renderObject! as RenderBox;
      await tester.tapAt(box.localToGlobal(box.size.center(Offset.zero)));
      await settle(tester);
      expect(at(), Routes.home);
    });
  }
}
