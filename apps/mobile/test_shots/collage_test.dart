// 콜라주 눈 확인 (전체 시험에 안 들어감) — 진짜 만들기 길로 화면과 저장 결과를 찍는다.
//   OUT=<폴더> flutter test --no-pub test_shots/collage_test.dart --update-goldens
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/collage/collage_maker.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

String sample(String name) => File('assets/samples/$name.webp').absolute.path;

void main() {
  final out = Platform.environment['OUT'];

  /// 그림이 다 구워질 때까지 진짜 시간을 흘린다.
  Future<void> bake(WidgetTester tester, [int turns = 12]) async {
    for (var i = 0; i < turns; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('화면', skip: out == null, (tester) async {
    await shotFonts();
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(390, 844) * 2;
    addTearDown(tester.view.reset);
    final dark = Platform.environment['DARK'] == '1';
    final app = TestApp(
      settings: AppSettings(
        onboardingDone: true,
        birthYear: 2008,
        language: 'ko',
        themeMode: dark ? AppThemeMode.dark : AppThemeMode.light,
      ),
    );
    Future<void> shot(String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$out/collage_${dark ? 'dark_' : ''}$name.png'),
    );
    Future<void> tap(String key) async {
      final f = find.byKey(ValueKey(key));
      await tester.ensureVisible(f);
      await tester.tap(f);
      await bake(tester);
    }

    await app.pump(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpAndSettle();
    await shot('home');
    app.router.go(
      Routes.collageWith([
        for (final n in ['people_02', 'people_05', 'bouquet_face', 'people_09']) sample(n),
      ]),
    );
    await bake(tester);
    await shot('1_layout');
    await tap('collage.tab.paper');
    await shot('2_paper');
    await tap('collage.tab.filter');
    await tap('editor.filter.${builtInFilters.first.id}');
    await shot('3_filter');
    await tap('collage.cell.1');
    await shot('4_cell');
    await tap('collage.cell.done');
    await tap('collage.tab.layout');
    await tap('collage.group.0');
    await tap('collage.layout.strip_four');
    await shot('5_strip');
    await tester.drag(find.byKey(const ValueKey('collage.groups')), const Offset(-400, 0));
    await tester.pumpAndSettle();
    await tap('collage.group.9');
    await tap('collage.layout.nine_big');
    await shot('6_nine_empty');
  });

  testWidgets('저장', skip: out == null, (tester) async {
    await shotFonts();
    await tester.runAsync(() => _save(out!));
  });
}

Future<void> _save(String out) async {
  final root = Directory(out);
  final maker = CollageMaker(
    exporter: DartExporter(),
    faces: FaceStore(const NoFaceLocator()),
    dirs: () async => AppDirs(root),
  );
  final photos = [
    for (final n in ['people_02', 'people_05', 'bouquet_face', 'people_09'])
      CollagePhoto(path: sample(n), filter: 'film_instant', amount: 80, cy: 0.42),
  ];
  for (final (id, paper, radius) in [('strip_four', '#FFD9E4', 0), ('four_brick', '#111114', 30)]) {
    final c = Collage.start(
      builtInCollages.firstWhere((l) => l.id == id),
      photos: photos,
      aspect: 4 / 5,
      paper: paper,
      footer: '2026.12.25',
    ).copyWith(radius: radius);
    final watch = Stopwatch()..start();
    final path = await maker.render(c, longEdge: 2048);
    final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
    final image = (await codec.getNextFrame()).image;
    debugPrint('$id ${image.width}×${image.height} ${watch.elapsedMilliseconds}ms → $path');
  }
}
