// 안드로이드 그래픽(OpenGLES)에서 화장 그리기가 폰을 멈추지 않는지 (.github/workflows/android_draw.yml).
//   flutter test integration_test/android_draw_test.dart -d <기기> --dart-define=CASE=looks
// 2026-12-25: 눈썹에 쓴 그리기가 안드로이드 흉내 폰을 통째로 멈춰 세웠다. 맥·리눅스 그래픽에서는 멀쩡했다.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/face_fixture.dart';

// 결과는 기기 로그로만 나간다 (시험 전용 파일).
// ignore: avoid_print
void _say(String s) => print('DRAW: $s');

const _case = String.fromEnvironment('CASE', defaultValue: 'looks');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('그리기: $_case', (tester) async {
    await tester.runAsync(() async {
      final data = await rootBundle.load('assets/ai_covers/studio_profile.webp');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final photo = (await codec.getNextFrame()).image;
      final size = Size(photo.width.toDouble(), photo.height.toDouble());

      Future<void> draw(String name, void Function(Canvas c) paint) async {
        _say('시작 $name');
        final rec = ui.PictureRecorder();
        final c = Canvas(rec)..drawImage(photo, Offset.zero, Paint());
        paint(c);
        final pic = rec.endRecording();
        final im = await pic.toImage(photo.width, photo.height);
        final px = (await im.toByteData())!.buffer.asUint8List();
        var holes = 0;
        for (var i = 3; i < px.length; i += 4) {
          if (px[i] < 128) holes++;
        }
        _say('끝 $name 빈 점 $holes');
        expect(holes, 0, reason: name);
        im.dispose();
        pic.dispose();
      }

      void face(Canvas c, MakeupRecipe m) => paintMakeup(
        c,
        size,
        m,
        [testFace()],
        baseW: photo.width,
        baseH: photo.height,
        toOut: (x, y) => Offset(x * size.width, y * size.height),
      );

      const box = Rect.fromLTWH(200, 300, 300, 80);
      final shape = Path()..addOval(box);
      const brown = Color(0xFF4A3A32);
      Paint gradient() => Paint()
        ..shader = ui.Gradient.linear(
          box.centerLeft,
          box.centerRight,
          [brown.withValues(alpha: 0.1), brown.withValues(alpha: 0.5), brown],
          [0, 0.4, 1],
        );
      void layered(Canvas c, BlendMode mode, Paint p) => c
        ..saveLayer(box.inflate(40), Paint()..blendMode = mode)
        ..drawPath(shape, p)
        ..restore();
      const blur = MaskFilter.blur(BlurStyle.normal, 6);

      switch (_case) {
        case 'gradient':
          await draw('세 색', (c) => c.drawPath(shape, gradient()));
        case 'gradient_blur':
          await draw('세 색 + 번짐', (c) => c.drawPath(shape, gradient()..maskFilter = blur));
        case 'radial':
          // 빛 샘·비네트·얼굴 효과가 쓰는 둥근 그라데이션.
          Paint radial(List<Color> colors, List<double> stops) =>
              Paint()..shader = ui.Gradient.radial(box.center, 200, colors, stops);
          const clear = Color(0x00FFC080);
          await draw(
            '둥근 두 색',
            (c) => c.drawRect(Offset.zero & size, radial([brown, clear], [0, 1])),
          );
          await draw(
            '둥근 세 색',
            (c) => c.drawRect(Offset.zero & size, radial([brown, clear, brown], [0, 0.55, 1])),
          );
        case 'overlay':
          final p = Paint()..color = brown;
          await draw('오버레이', (c) => layered(c, BlendMode.overlay, p));
          await draw('오버레이 + 번짐', (c) => layered(c, BlendMode.overlay, p..maskFilter = blur));
        case 'lashes':
          for (final style in ['natural', 'volume', 'lower']) {
            await draw(style, (c) => face(c, MakeupRecipe(lashes: MakeupStyle(style, 1))));
          }
        case 'brow':
          await draw('눈썹', (c) => face(c, const MakeupRecipe(brow: MakeupPart(brown, 0.7))));
        case 'lip':
          for (final f in LipFinish.values) {
            await draw(
              f.name,
              (c) => face(
                c,
                MakeupRecipe(lip: const MakeupPart(Color(0xFFB0233F), 0.8), lipFinish: f),
              ),
            );
          }
        case 'aegyo':
          await draw('애교살', (c) => face(c, const MakeupRecipe(aegyo: 1)));
        default:
          for (final MapEntry(:key, :value) in makeupLooks.entries) {
            await draw(key, (c) => face(c, value));
          }
          // 여러 장을 이어 그려도 (룩 카드를 여는 것처럼).
          final t = Stopwatch()..start();
          for (var i = 0; i < 5; i++) {
            await draw('이어서 $i', (c) => face(c, makeupLooks['glam']!));
          }
          _say('한 장 ${math.max(1, t.elapsedMilliseconds) ~/ 5}ms');
      }
      _say('다 그림');
    });
  }, timeout: const Timeout(Duration(minutes: 4)));
}
