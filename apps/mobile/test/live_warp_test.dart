import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';

/// 얼굴형 휘기 셰이더 (shaders/live_warp.frag) = Dart 식 (face_warp.dart). ADR 0018.
void main() {
  const n = 256;

  // 픽셀 색에 자기 좌표를 넣은 그림: r = x, g = y. 휜 결과의 색 = 셰이더가 가져온 원본 자리.
  Future<ui.Image> coordImage() async {
    final px = Uint8List(n * n * 4);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final i = (y * n + x) * 4;
        px[i] = x;
        px[i + 1] = y;
        px[i + 2] = 0;
        px[i + 3] = 255;
      }
    }
    final buf = await ui.ImmutableBuffer.fromUint8List(px);
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: n,
      height: n,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await desc.instantiateCodec();
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  FaceGeometry face() => FaceGeometry(
    oval: [
      for (var i = 0; i < 36; i++)
        Offset(0.5 + 0.25 * math.sin(i * math.pi / 18), 0.5 + 0.3 * math.cos(i * math.pi / 18)),
    ],
    leftEye: const [Offset(0.38, 0.42), Offset(0.42, 0.41), Offset(0.46, 0.42), Offset(0.42, 0.43)],
    rightEye: const [
      Offset(0.54, 0.42),
      Offset(0.58, 0.41),
      Offset(0.62, 0.42),
      Offset(0.58, 0.43),
    ],
  );

  Reshape all() => const Reshape({
    'face.shape.slim': 1,
    'face.shape.small': 0.6,
    'face.chin.length': 0.8,
    'face.jaw.vline': 1,
    'face.width': -0.5,
    'face.eyes.size': 1,
  });

  Future<Uint8List> warped(WidgetTester tester, List<FaceGeometry> faces, Reshape v) async {
    late Uint8List out;
    await tester.runAsync(() async {
      final program = await liveWarpProgram();
      expect(program, isNotNull, reason: '셰이더를 읽었다');
      final src = await coordImage();
      final img = await warpImage(program!, src, faces, v);
      out = (await img.toByteData())!.buffer.asUint8List();
    });
    return out;
  }

  testWidgets('셰이더가 가져온 자리 = Dart 식이 구한 자리 (모든 도구를 한꺼번에)', (tester) async {
    final f = face();
    final out = await warped(tester, [f], all());
    final ws = orderedWarps(faceWarps(f, all(), const Size(256, 256)));
    var moved = 0;
    for (var y = 8; y < n - 8; y += 6) {
      for (var x = 8; x < n - 8; x += 6) {
        final want = warpSource(Offset(x + 0.5, y + 0.5), ws);
        final i = (y * n + x) * 4;
        final got = Offset(out[i] + 0.5, out[i + 1] + 0.5);
        expect((got - want).distance, lessThan(1.6), reason: '($x, $y)');
        if ((want - Offset(x + 0.5, y + 0.5)).distance > 2) moved++;
      }
    }
    expect(moved, greaterThan(50), reason: '실제로 휜 곳이 꽤 있다 (아무것도 안 하는 셰이더가 아님)');
  });

  Future<void> sameAsDart(WidgetTester tester, FaceWarps w) async {
    late Uint8List out;
    await tester.runAsync(() async {
      final program = (await liveWarpProgram())!;
      final img = await warpPassForTest(program, await coordImage(), w);
      out = (await img.toByteData())!.buffer.asUint8List();
    });
    final ws = orderedWarps(w);
    for (var y = 40; y < 220; y += 5) {
      for (var x = 20; x < 236; x += 5) {
        final want = warpSource(Offset(x + 0.5, y + 0.5), ws);
        final i = (y * n + x) * 4;
        final got = Offset(out[i] + 0.5, out[i + 1] + 0.5);
        expect((got - want).distance, lessThan(1.6), reason: '($x, $y)');
      }
    }
  }

  // 옮기기 12개를 한 줄로 겹치게, 키우기·줄이기 3개를 겹치게 — 칸이 빠지거나 순서가 바뀌면 자리가 크게 달라진다.
  List<TranslateWarp> bigMoves({OvalMask? mask}) => [
    for (var i = 0; i < maxTranslateWarps; i++)
      TranslateWarp(
        Offset(60.0 + i * 12, 128),
        Offset(i.isEven ? 9 : -6, i * 1.5 - 6),
        34.0 + i * 4,
        mask: mask,
      ),
  ];
  const bigScales = [
    ScaleWarp(Offset(110, 128), 0.8, 70),
    ScaleWarp(Offset(140, 120), -0.7, 70),
    ScaleWarp(Offset(125, 140), 0.6, 60),
  ];

  testWidgets('셰이더 칸 19개가 모두 쓰이고 순서도 Dart 와 같다 (크게 겹친 휘기)', (tester) async {
    await sameAsDart(tester, FaceWarps(moves: bigMoves(), scales: bigScales));
  });

  testWidgets('윤곽 감쇠·턱 띠도 셰이더 = Dart (기울어진 얼굴 축)', (tester) async {
    const t = 0.3;
    final ax = Offset(math.cos(t), math.sin(t));
    final down = Offset(-math.sin(t), math.cos(t));
    final mask = OvalMask(FaceFrame(const Offset(128, 120), ax, down), 55, 70, 0.4);
    final chin = BandWarp(
      FaceFrame(const Offset(130, 125), ax, down),
      from: 20,
      to: 70,
      d: 9,
      x0: 18,
      x1: 40,
      tail0: 80,
      tail1: 110,
    );
    await sameAsDart(
      tester,
      FaceWarps(
        moves: bigMoves(mask: mask),
        bands: [chin],
        scales: bigScales,
      ),
    );
  });

  testWidgets('부위 14칸·세로 띠 4칸이 모두 쓰이고 순서도 Dart 와 같다 (기울어진 축, 뒤집은 띠)', (tester) async {
    const t = -0.35;
    final ax = Offset(math.cos(t), math.sin(t));
    final down = Offset(-math.sin(t), math.cos(t));
    final patches = [
      for (var i = 0; i < maxPatchWarps; i++)
        PatchWarp(
          FaceFrame(Offset(70.0 + (i % 5) * 28, 90.0 + (i ~/ 5) * 34), ax, down),
          rx: 30.0 + i,
          ry: 44.0 - i,
          d: Offset(i.isEven ? 5 : -4, i % 3 - 1.0),
          sx: i.isEven ? 0.4 : -0.3,
          sy: i % 3 == 0 ? -0.35 : 0.25,
          turn: i.isEven ? 0.2 : -0.15,
        ),
    ];
    final bands = [
      for (var i = 0; i < maxBandWarps; i++)
        BandWarp(
          FaceFrame(Offset(120.0 + i * 4, 120), ax, i == 3 ? -down : down),
          from: -10.0 + i * 6,
          to: 30.0 + i * 6,
          d: i.isEven ? 7 : -8,
          x0: 40.0 + i * 5,
          x1: 80.0 + i * 5,
          tail0: 45.0 + i * 6,
          tail1: 90.0 + i * 6,
        ),
    ];
    await sameAsDart(
      tester,
      FaceWarps(patches: patches, moves: bigMoves(), bands: bands, scales: bigScales),
    );
  });

  testWidgets('얼굴 도구 전부를 진짜 얼굴에 걸어도 셰이더 = Dart', (tester) async {
    final f = testFace();
    final v = Reshape({for (final id in reshapeTools) id: 0.6});
    final out = await warped(tester, [f], v);
    final ws = orderedWarps(faceWarps(f, v, const Size(256, 256)));
    for (var y = 8; y < n - 8; y += 4) {
      for (var x = 8; x < n - 8; x += 4) {
        final want = warpSource(Offset(x + 0.5, y + 0.5), ws);
        final i = (y * n + x) * 4;
        expect(
          (Offset(out[i] + 0.5, out[i + 1] + 0.5) - want).distance,
          lessThan(1.6),
          reason: '($x, $y)',
        );
      }
    }
  });

  testWidgets('값이 모두 0 이면 그림을 새로 만들지 않는다', (tester) async {
    await tester.runAsync(() async {
      final program = (await liveWarpProgram())!;
      final src = await coordImage();
      expect(identical(await warpImage(program, src, [face()], noReshape), src), isTrue);
      expect(identical(await warpImage(program, src, const [], all()), src), isTrue);
    });
  });

  test('셰이더 값 칸 수 = 셰이더 선언 (크기 2 + 옮기기 64 + 반경 16 + 키우기 12 + 윤곽 12 + 세로 띠 64 + 부위 168)', () {
    final u = warpUniforms(const Size(10, 10), FaceWarps.none);
    expect(u.length, 338);
  });

  test('큰 얼굴부터 상한(maxWarpFaces)까지만 휜다', () {
    FaceGeometry at(double cx, double s) => FaceGeometry(
      oval: [
        for (var i = 0; i < 12; i++)
          Offset(cx + s * math.sin(i * math.pi / 6), 0.5 + s * math.cos(i * math.pi / 6)),
      ],
      leftEye: [Offset(cx - s / 3, 0.45), Offset(cx - s / 4, 0.44), Offset(cx - s / 5, 0.45)],
      rightEye: [Offset(cx + s / 5, 0.45), Offset(cx + s / 4, 0.44), Offset(cx + s / 3, 0.45)],
    );
    final faces = [
      at(0.1, 0.02),
      at(0.3, 0.08),
      at(0.5, 0.05),
      at(0.7, 0.1),
      for (var i = 0; i < maxWarpFaces; i++) at(0.9, 0.03 + i * 0.001),
    ];
    final picked = warpFaces(faces);
    expect(picked.length, maxWarpFaces);
    expect(picked.first, faces[3]);
    expect(picked, isNot(contains(faces[0])));
  });
}
