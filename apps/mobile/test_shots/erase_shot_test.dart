// AI 지우기 붓 화면 눈 확인 (전체 시험에 안 들어감).
//   OUT=<폴더> flutter test --no-pub test_shots/erase_shot_test.dart --update-goldens
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/ai/ai_erase_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_ai_api.dart';
import '../test/support/test_app.dart';
import 'shot_kit.dart';

void main() {
  final out = Platform.environment['OUT'];
  testWidgets('지우기', skip: out == null, (tester) async {
    await shotFonts();
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(390, 844) * 2;
    addTearDown(tester.view.reset);
    final png = img.encodePng(
      img.decodeWebP(File('assets/samples/bouquet_face.webp').readAsBytesSync())!,
    );
    final app = TestApp(
      aiApi: FakeAiApi(),
      settings: const AppSettings(onboardingDone: true, birthYear: 2008, language: 'ko'),
      extraOverrides: [aiErasePhotoLoaderProvider.overrideWithValue((_) async => png)],
    );
    await app.pump(tester, location: Routes.aiEraseWith('/fake/p.jpg'));
    Future<void> bake() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    await bake();
    final c = tester.getCenter(find.byKey(const ValueKey('ai.erase.canvas')));
    await tester.dragFrom(c - const Offset(120, 60), const Offset(200, 20));
    await tester.tap(find.byKey(const ValueKey('ai.erase.rubber')));
    await tester.pump();
    await tester.dragFrom(c - const Offset(40, 90), const Offset(0, 90));
    final a = await tester.startGesture(c - const Offset(30, 0));
    final b = await tester.startGesture(c + const Offset(30, 0), pointer: 9);
    await a.moveBy(const Offset(-20, 0));
    await b.moveBy(const Offset(20, 0));
    await a.up();
    await b.up();
    final hold = await tester.startGesture(c + const Offset(60, 80));
    await bake();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$out/erase.png'));
    await hold.up();
    await tester.pump(const Duration(seconds: 1));
  });
}
