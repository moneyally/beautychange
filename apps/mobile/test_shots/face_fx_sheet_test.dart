// 얼굴 효과 고르는 판 눈 확인용 (전체 시험에 안 들어감): flutter test test_shots/face_fx_sheet_test.dart
// 결과: test_shots/out/face_fx_sheet_{light,dark}.png — 묶음마다 한 장씩 이어 붙임.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/features/camera/face_effect_sheet.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('효과 판 ${dark ? '다크' : '라이트'}', (tester) async {
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final model = await tester.runAsync(() async {
        await FxLight.load();
        return await c.read(faceModelProvider.future);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [faceModelProvider.overrideWith((_) => model!)],
          child: MaterialApp(
            theme: buildTheme(dark ? Brightness.dark : Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ko'),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showFaceEffectSheet(
                      context,
                      catalog: FaceEffectCatalog(builtInFaceEffectGroups, builtInFaceEffects),
                      selected: null,
                      wearsGlasses: false,
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final shots = <ui.Image>[];
      final chips = find.byType(ChoiceChip);
      for (var i = 0; i < tester.widgetList(chips).length; i++) {
        await tester.tap(chips.at(i));
        await tester.pumpAndSettle();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.ancestor(of: find.byType(GridView), matching: find.byType(RepaintBoundary)).last,
        );
        shots.add((await tester.runAsync(() => boundary.toImage(pixelRatio: 2)))!);
      }
      await tester.runAsync(() async {
        final w = shots.first.width.toDouble();
        final h = shots.fold<double>(0, (a, s) => a + s.height);
        final rec = ui.PictureRecorder();
        final c = ui.Canvas(rec);
        var y = 0.0;
        for (final s in shots) {
          c.drawImage(s, Offset(0, y), ui.Paint());
          y += s.height;
        }
        final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory('test_shots/out').createSync(recursive: true);
        File('test_shots/out/face_fx_sheet_${dark ? 'dark' : 'light'}.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
      });
    });
  }
}
