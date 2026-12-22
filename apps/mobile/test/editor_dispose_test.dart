import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_app.dart';

/// 미리보기를 여는 동안 기다리게 하고, 닫은 텍스처를 적어 둔다.
class _SlowEngine extends FakeRenderEngine {
  final gate = Completer<void>();
  var opened = 0;
  final closed = <int>[];

  @override
  Future<RenderPreview> openPreview(String sourcePath, {int maxLongEdge = 2048}) async {
    opened++;
    await gate.future;
    return const RenderPreview(textureId: 7, width: 1080, height: 1440);
  }

  @override
  Future<void> closePreview(int textureId) async => closed.add(textureId);
}

/// 편집기를 불러오는 중에 닫으면(뒤로 가기) 닫힌 곳에 쓰지 않고, 늦게 열린 미리보기도 닫는다.
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
  }

  testWidgets('미리보기를 여는 사이에 편집기를 닫으면 늦게 열린 미리보기를 닫고 오류가 없다', (tester) async {
    final engine = _SlowEngine();
    final app = TestApp(render: engine);
    await app.pump(tester);
    const args = EditorArgs(sourcePath: '/fake/a.jpg');
    final sub = app.container.listen(editorControllerProvider(args), (_, _) {});
    await settle(tester);
    expect(engine.opened, 1);
    sub.close(); // 화면을 떠남 → 정리
    await settle(tester);
    engine.gate.complete();
    await settle(tester);
    expect(engine.closed, [7]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('계속 보고 있으면 미리보기를 닫지 않는다', (tester) async {
    final engine = _SlowEngine();
    final app = TestApp(render: engine);
    await app.pump(tester);
    const args = EditorArgs(sourcePath: '/fake/a.jpg');
    final sub = app.container.listen(editorControllerProvider(args), (_, _) {});
    addTearDown(sub.close);
    await settle(tester);
    engine.gate.complete();
    await settle(tester);
    expect(sub.read().preview?.textureId, 7);
    expect(engine.closed, isEmpty);
  });
}
