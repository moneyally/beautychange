import 'dart:io';

import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 톤 막대(하이라이트·그림자·생동감·선명도)를 끄는 동안 끊기지 않게 (오너 2026-12-21: 실시간·딜레이 없이).
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('tone_speed'));
  tearDown(() => dir.deleteSync(recursive: true));

  RenderPlan plan(Map<String, Object?> params) => RenderPlan.build(
    EditStack.empty.apply(
      EditOp(id: 'a', type: 'adjust.basic', params: params, createdAt: DateTime(2026, 12, 21)),
    ),
  );

  Future<void> show(WidgetTester tester, String path, RenderPlan p, {int waitMs = 1000}) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 300,
            height: 300,
            child: LivePhoto(sourcePath: path, plan: p, luts: LutCache()),
          ),
        ),
      );
      for (var i = 0; i < waitMs ~/ 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
    });
    await tester.pump();
  }

  /// 지금 셰이더가 받는 그림 폭.
  int toneWidth(WidgetTester tester) {
    final painter = tester.widget<CustomPaint>(find.byKey(const ValueKey('editor.live'))).painter;
    expect(painter.runtimeType.toString(), '_TonePainter');
    // 비공개 그리기 객체의 입력 그림 크기만 본다.
    return ((painter! as dynamic).mid as dynamic).width as int;
  }

  testWidgets('톤 막대를 움직이는 동안은 작은 그림, 멈추면 선명한 그림으로 다시 그린다', (tester) async {
    final path = '${dir.path}/p.png';
    File(path).writeAsBytesSync(
      img.encodePng(img.Image(width: 1000, height: 800)..clear(img.ColorRgb8(120, 90, 60))),
    );
    await show(tester, path, plan({'highlights': 10}));
    expect(toneWidth(tester), 1000, reason: '처음엔 선명한 그림');

    // 막대를 움직임 = 톤 값만 바뀐 계획이 연달아 온다.
    await show(tester, path, plan({'highlights': 20}), waitMs: 0);
    expect(toneWidth(tester), LivePhoto.quickLongEdge, reason: '움직이는 동안은 작은 그림');
    await show(tester, path, plan({'highlights': 30}), waitMs: 0);
    expect(toneWidth(tester), LivePhoto.quickLongEdge);

    // 멈추고 기다리면 선명하게.
    await tester.runAsync(() => Future<void>.delayed(LivePhoto.toneSettle * 2));
    await tester.pump();
    expect(toneWidth(tester), 1000, reason: '손을 떼면 선명한 그림');
  });

  testWidgets('톤 값만 바뀌면 밑그림을 다시 만들지 않는다 (같은 그림 재사용)', (tester) async {
    final path = '${dir.path}/q.png';
    File(path).writeAsBytesSync(
      img.encodePng(img.Image(width: 400, height: 300)..clear(img.ColorRgb8(120, 90, 60))),
    );
    await show(tester, path, plan({'shadows': 10}));
    Object mid() =>
        (tester.widget<CustomPaint>(find.byKey(const ValueKey('editor.live'))).painter! as dynamic)
                .mid
            as Object;
    // 작은 그림(480)보다 작은 사진이라 움직여도 같은 크기 — 그림 객체가 그대로인지 본다.
    await show(tester, path, plan({'shadows': 20}), waitMs: 0);
    final first = mid();
    await show(tester, path, plan({'shadows': 30}), waitMs: 0);
    expect(identical(mid(), first), isTrue);
  });
}
