// 카메라 눈 크기 (ADR 0064): 셰이더에 넣는 눈 자리와 동영상 저장 일.
import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/camera/video/video_look_bake.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/face_fixture.dart';

void main() {
  test('눈마다 가운데·반지름·세기 — 화면을 가운데 자르면 자리도 옮긴다', () {
    final face = testFace();
    const whole = Size(300, 400);
    final all = eyeUniforms([face], 0.5, whole: whole, box: whole);
    expect(all, hasLength(24));
    expect(all[0], closeTo(face.leftEyeCenter.dx, 0.01));
    expect(all[1], closeTo(face.leftEyeCenter.dy, 0.01));
    expect(all[4], closeTo(face.rightEyeCenter.dx, 0.01));
    expect(all[2], inInclusiveRange(0.03, 0.2));
    expect(all[3], closeTo(0.125, 1e-6));
    expect(all.sublist(8), everyElement(0), reason: '없는 얼굴 칸은 비운다');
    // 위아래 50 씩 잘려 정사각이 된 칸.
    final cut = eyeUniforms([face], 0.5, whole: whole, box: const Size(300, 300));
    expect(cut[0], closeTo(all[0], 1e-6));
    expect(cut[1], closeTo((all[1] * 400 - 50) / 300, 1e-6));
    expect(cut[2], closeTo(all[2], 1e-6));
  });

  test('얼굴 넷이어도 셋까지만, 세기 0 이면 전부 0', () {
    final four = [
      for (final x in const [0.2, 0.4, 0.6, 0.8]) testFace(cx: x, size: 0.3),
    ];
    const size = Size(400, 400);
    expect(eyeUniforms(four, 1, whole: size, box: size), hasLength(24));
    expect(eyeUniforms(four, 0, whole: size, box: size), everyElement(0));
  });

  test('동영상 저장: 영상 시각마다 그때 얼굴의 눈 자리, 자르고 빠르게 해도 나가는 시각 기준', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final from = DateTime.utc(2026);
    final track = OverlayTrack();
    for (var i = 0; i <= 20; i++) {
      track.addFaces(from.add(Duration(milliseconds: 100 * i)), [testFace(cx: 0.3 + 0.02 * i)]);
    }
    track.close(from.add(const Duration(seconds: 2)));
    VideoShot shot(int amount) => VideoShot(
      path: 'a.mp4',
      lens: CameraLens.front,
      flip: false,
      frame: const Size(90, 160),
      aspectRatio: 9 / 16,
      layer: FilterLayer.original,
      beauty: RenderPlan.build(
        EditStack.empty.apply(
          EditOp(id: 'e', type: eyeTool, params: {'amount': amount}, createdAt: from),
        ),
      ).steps,
      track: track,
      takenAt: from,
      hasSound: false,
    );
    Future<VideoRenderJob> job(int amount, {double speed = 1}) => videoJobOf(
      shot(amount),
      file: const Size(90, 160),
      length: const Duration(seconds: 2),
      outPath: 'b.mp4',
      withFilter: true,
      sound: false,
      speed: speed,
    );
    final eyes = (await job(40)).eyes!;
    expect(eyes, hasLength(61 * 24));
    double left(int cell) => eyes[cell * 24];
    expect(left(30) - left(0), closeTo(0.2, 0.01), reason: '1초 뒤엔 얼굴이 0.2 옮겨 갔다');
    expect((await job(0)).eyes, isNull);
    expect((await job(40, speed: 2)).eyes, hasLength(31 * 24));
    expect((await job(40)).overlay, isNull, reason: '효과가 없으면 겹쳐 그릴 그림도 없다');
  });
}
