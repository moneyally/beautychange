import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/auto_tone_sampler.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'support/test_app.dart';

/// 자동 보정 (adjust.auto, macro): 사진을 분석해 둔 값으로 기본 조정 한 줄을 만든다 (ADR 0033).
void main() {
  final t = DateTime(2026, 12, 23);
  const args = EditorArgs(projectId: 'p1', category: ToolCategory.adjust);
  const auto = {
    'exposure': 20,
    'contrast': 10,
    'highlights': 0,
    'shadows': 6,
    'temperature': 8,
    'tint': -4,
  };

  Project project(EditStack stack) =>
      Project(id: 'p1', sourcePath: '/fake/p1.jpg', stack: stack, createdAt: t, updatedAt: t);

  Future<TestApp> open(WidgetTester tester, {Map<String, int>? result, EditStack? stack}) async {
    final app = TestApp(
      projects: [project(stack ?? EditStack.empty)],
      fullEngine: false,
      extraOverrides: [autoToneProvider.overrideWithValue(_FixedSampler(result))],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.adjust),
    );
    await _settle(tester);
    return app;
  }

  test('자동 보정은 편집기가 여는 macro 도구이고, 원탭 보정·메이크업 룩은 값 묶음으로 바로 그린다', () {
    expect(editorSupports(ToolRegistry.builtIn['adjust.auto']!), isTrue);
    expect(liveSupportsTool(ToolRegistry.builtIn['adjust.auto']!), isTrue);
    // 원탭 보정도 macro 를 빼고 피부 값 묶음으로 바로 그린다 (ADR 0035 보탬 3).
    expect(ToolRegistry.builtIn['beauty.auto']!.macro, isFalse);
    expect(editorSupports(ToolRegistry.builtIn['beauty.auto']!), isTrue);
    // 메이크업 룩은 macro 를 빼고 부위 묶음으로 바로 그린다 (ADR 0035 보탬 1).
    expect(ToolRegistry.builtIn['makeup.look']!.macro, isFalse);
    expect(editorSupports(ToolRegistry.builtIn['makeup.look']!), isTrue);
  });

  testWidgets('분석 값이 있으면 조정 묶음 맨 앞에 보인다', (tester) async {
    final app = await open(tester, result: auto);
    final c = app.container.read(editorControllerProvider(args).notifier);
    expect(c.toolsIn(ToolCategory.adjust).first.id, 'adjust.auto');
  });

  testWidgets('분석을 못 한 사진엔 자동 보정이 숨는다', (tester) async {
    final app = await open(tester);
    final c = app.container.read(editorControllerProvider(args).notifier);
    expect(c.toolsIn(ToolCategory.adjust).map((x) => x.id), isNot(contains('adjust.auto')));
  });

  testWidgets('적용하면 기본 조정 한 줄로 남고, 세기만큼 줄이며 사용자가 둔 다른 값은 그대로 둔다', (tester) async {
    final before = EditStack.empty.apply(
      EditOp(
        id: 'b',
        type: 'adjust.basic',
        params: const {'saturation': 12, 'exposure': -30},
        createdAt: t,
      ),
    );
    final app = await open(tester, result: auto, stack: before);
    final c = app.container.read(editorControllerProvider(args).notifier)
      ..openTool(ToolRegistry.builtIn['adjust.auto']!)
      ..setParam('amount', 50);
    await _settle(tester);
    // 고치는 동안 미리보기도 기본 조정 한 줄만 (앞 줄과 겹쳐 두 번 그리지 않는다).
    final steps = c.previewPlan.steps.where((s) => s.tool.id == 'adjust.basic').toList();
    expect(steps, hasLength(1));
    expect(steps.single.params['exposure'], 10);

    await c.applyTool();
    await _settle(tester);
    final ops = app.container.read(editorControllerProvider(args)).stack.active;
    expect(ops.where((o) => o.type == 'adjust.auto'), isEmpty, reason: '자동 보정 자체는 기록에 안 남는다');
    final last = ops.last;
    expect(last.type, 'adjust.basic');
    expect(last.params['exposure'], 10);
    expect(last.params['contrast'], 5);
    expect(last.params['shadows'], 3);
    expect(last.params['temperature'], 4);
    expect(last.params['tint'], -2);
    expect(last.params['saturation'], 12);
  });

  testWidgets('실제 분석: 어두운 사진 파일을 풀어 노출을 올리는 값을 만든다', (tester) async {
    final dir = Directory.systemTemp.createTempSync('auto_tone');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/dark.png');
    final image = img.Image(width: 400, height: 300);
    for (final p in image) {
      final v = 10 + (p.x / 399 * 80).round();
      p
        ..r = v
        ..g = v
        ..b = v;
    }
    file.writeAsBytesSync(img.encodePng(image));
    final sampler = AutoToneSampler(FaceStore(const NoFaceLocator()));
    final result = await tester.runAsync(() => sampler.analyze(file.path));
    expect(result, isNotNull);
    expect(result!['exposure'], greaterThan(10));
    expect(await tester.runAsync(() => sampler.analyze('${dir.path}/none.jpg')), isNull);
  });
}

/// 여기 사진은 없는 파일이라 끝까지 안 열려 도는 표시가 계속 돈다 → 멈추길 기다리지 않고 움직임이 끝날 만큼만 넘긴다.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

class _FixedSampler extends AutoToneSampler {
  new(this.result) : super(FaceStore(const NoFaceLocator()));

  final Map<String, int>? result;

  @override
  Future<Map<String, int>?> analyze(String path) async => result;
}
