// 폰이 위험하게 뜨거워서 작게 저장했으면 알린다 (ADR 0073, 오너 2026-12-27 '좋아야 쓴다').
// 앱을 켤 때 뜨거웠다고 그 뒤 내내 작게 저장하지 않는다 (저장 크기는 발열 빼고 정한다).
import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 저장할 때 DartExporter 가 '뜨거워서 작게' 한 것처럼 세는 엔진.
class _Hot extends FakeRenderEngine {
  new({required this.hot});

  final bool hot;

  @override
  Future<ExportResult> export(ExportRequest request) async {
    if (hot) DartExporter.cooledSaves++;
    return await super.export(request);
  }
}

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Project _project() {
  final t = DateTime(2026, 12, 20);
  return Project(
    id: 'p1',
    sourcePath: '/fake/p1.jpg',
    stack: EditStack.empty,
    createdAt: t,
    updatedAt: t,
  );
}

void main() {
  tearDown(() => DartExporter.maxLongEdge = DartExporter.safeLongEdge);

  testWidgets('넉넉한 폰은 켤 때 뜨거워도 2400만 화소로 저장하게 둔다', (tester) async {
    final app = TestApp(
      device: FakeDeviceInfo(
        const DeviceInfo(
          platform: 'android',
          mediaPerformanceClass: 34,
          totalMemoryMb: 8192,
          thermalLevel: 3,
        ),
      ),
    );
    await app.pump(tester, location: Routes.home);
    await settle(tester);
    expect(DartExporter.maxLongEdge, DartExporter.bigLongEdge);
  });

  for (final hot in [false, true]) {
    final said = hot ? en.saveHotSmallToast : en.captureSavedToast;
    testWidgets('카메라 저장: ${hot ? '뜨거워서 작게 저장하면 알린다' : '보통은 저장했어요'}', (tester) async {
      final app = TestApp(render: _Hot(hot: hot));
      await app.pump(tester, location: Routes.camera);
      await settle(tester);
      await tester.tap(find.bySemanticsLabel(en.cameraShutter));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('camera.review.save')));
      await settle(tester);
      expect(app.media.saved, hasLength(1));
      expect(find.text(said), findsOneWidget);
      expect(find.text(hot ? en.captureSavedToast : en.saveHotSmallToast), findsNothing);
    });

    testWidgets('편집기 저장: ${hot ? '뜨거워서 작게 저장하면 알린다' : '보통은 알림 없음'}', (tester) async {
      final app = TestApp(
        render: _Hot(hot: hot),
        projects: [_project()],
      );
      await app.pump(tester, location: Routes.editorWith(project: 'p1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor.save')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(app.media.saved, hasLength(1));
      expect(find.text(en.exportDoneTitle), findsOneWidget);
      expect(find.text(en.saveHotSmallToast), hot ? findsOneWidget : findsNothing);
    });
  }
}
