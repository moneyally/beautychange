import 'dart:io';

import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 사용자에게 한 약속 (ADR 0038). 등급·사라짐은 `bc_tool check` 가 보고, 여기서는 앱이 내보내는 것을 본다.
void main() {
  final promised = RegExp(r'[a-z_]+(?:\.[a-z_]+)+')
      .allMatches(File('../../ssot/promises.yaml').readAsStringSync().split('\ntools:').last)
      .map((m) => m[0]!)
      .toSet();
  final shown = [
    for (final t in ToolRegistry.builtIn.all)
      if (editorSupports(t) && liveSupportsTool(t)) t,
  ];

  test('편집기에 내보낸 도구는 모두 약속 목록에 있다 (무료는 계속 무료, 안 사라짐)', () {
    expect(shown, isNotEmpty);
    expect(
      [
        for (final t in shown)
          if (!promised.contains(t.id)) t.id,
      ],
      isEmpty,
      reason: 'ssot/promises.yaml 에 적어요',
    );
  });

  test('얼굴에 거는 도구는 모두 고른 사람에게만 걸 수 있다', () {
    expect(
      [
        for (final t in shown)
          if (t.scope == ToolScope.face && !isPerFaceTool(t.id)) t.id,
      ],
      isEmpty,
      reason: 'per_face.dart perFaceTools 에 넣어요 (ADR 0037)',
    );
  });

  test('증명사진은 전부 무료: 이용권을 묻는 곳이 없다', () {
    final files = Directory('lib/features/id_photo')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    for (final f in files) {
      expect(
        f.readAsStringSync(),
        isNot(matches(RegExp('billing/|paywall|entitlement|isPro', caseSensitive: false))),
        reason: f.path,
      );
    }
  });
}
