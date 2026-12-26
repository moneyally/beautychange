// 내 효과 만들기의 조각 전부 × 색·크기·양 눈 확인용: flutter test test_shots/effect_mix_sheet_test.dart
// 결과: test_shots/out/mix_<자리>.png — 줄 = 조각, 칸 = 그대로·색 넷·작게·크게·적게·많이.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/features/camera/fx/fx_mix.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/rendering.dart' show Canvas, Offset, Paint, Rect, Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('조각 표', (tester) async {
    await tester.runAsync(() async {
      final c = ProviderContainer();
      await FxLight.load();
      final me = await c.read(faceModelProvider.future);
      const cell = 220.0;
      for (final slot in MixSlot.values) {
        final list = FxMix.choices(slot);
        final looks = <MixPiece Function(MixPiece)>[
          (p) => p,
          for (final x in ['#F0406E', '#F3CB66', '#8FCBFF', '#17161A'])
            (p) => p.copyWith(color: () => x, lens: () => slot == MixSlot.glasses ? x : null),
          (p) => p.copyWith(size: 0),
          (p) => p.copyWith(size: 100),
          (p) => p.copyWith(amount: 0),
          (p) => p.copyWith(amount: 100),
        ];
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec);
        for (final (y, e) in list.indexed) {
          for (final (x, look) in looks.indexed) {
            final def = c.read(_catalog).ofMix(EffectMix({slot: look(MixPiece(e.id))}))!;
            canvas
              ..save()
              ..translate(x * cell, y * cell)
              ..clipRect(const Rect.fromLTWH(0, 0, cell, cell));
            final up = slot == MixSlot.charm || slot == MixSlot.falling ? 1.0 : 1.5;
            final w = cell * up;
            final h = w * me.image.height / me.image.width;
            canvas
              ..translate(-(w - cell) / 2, -(h - cell) * (up == 1 ? 0.1 : 0.42))
              ..drawImageRect(
                me.image,
                Rect.fromLTWH(0, 0, me.image.width.toDouble(), me.image.height.toDouble()),
                Offset.zero & Size(w, h),
                Paint()..filterQuality = ui.FilterQuality.medium,
              );
            paintFaceFx(canvas, Size(w, h), [me.face], faceFxOf(def), t: 0.3);
            canvas.restore();
          }
        }
        final im = await rec.endRecording().toImage(
          (cell * looks.length).round(),
          (cell * list.length).round(),
        );
        final png = await im.toByteData(format: ui.ImageByteFormat.png);
        File('test_shots/out/mix_${slot.name}.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
        // 고른 조각 이름을 눈으로 맞춰 보려고 찍는다.
        // ignore: avoid_print
        print('${slot.name}: ${[for (final e in list) e.id]}');
      }
      // 주사위 열여섯 번.
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      final luck = math.Random(int.parse(Platform.environment['SEED'] ?? '1'));
      for (var i = 0; i < 16; i++) {
        final mix = FxMix.surprise(luck, slots: MixSlot.values, pro: true);
        const w = 360.0;
        final h = w * me.image.height / me.image.width;
        canvas
          ..save()
          ..translate(i % 8 * w, i ~/ 8 * w)
          ..clipRect(const Rect.fromLTWH(0, 0, w, w))
          ..drawImageRect(
            me.image,
            Rect.fromLTWH(0, 0, me.image.width.toDouble(), me.image.height.toDouble()),
            Offset.zero & Size(w, h),
            Paint()..filterQuality = ui.FilterQuality.medium,
          );
        paintFaceFx(canvas, Size(w, h), [me.face], faceFxOf(c.read(_catalog).ofMix(mix)!), t: 0.3);
        canvas.restore();
      }
      final im = await rec.endRecording().toImage(2880, 720);
      final png = await im.toByteData(format: ui.ImageByteFormat.png);
      File('test_shots/out/mix_dice.png').writeAsBytesSync(png!.buffer.asUint8List());
      c.dispose();
    });
  });
}

final Provider<FaceEffectCatalog> _catalog = Provider(
  (_) => FaceEffectCatalog(builtInFaceEffectGroups, builtInFaceEffects),
);
