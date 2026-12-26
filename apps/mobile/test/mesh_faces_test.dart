// 얼굴 표면 점 찾기 (ADR 0062): 못 켜는 폰에서 하는 일, 견본 얼굴, 살 지도.
// 진짜 모델은 mesh_net_test.dart, 흉내 폰에서는 integration_test/device_test.dart.
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Size;

import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/face_fixture.dart';

class _Other implements FrameFaceFinder {
  int found = 0;
  int stills = 0;
  bool closed = false;

  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) async {
    found++;
    return [testFace()];
  }

  @override
  Future<List<FaceGeometry>> still(ui.Image upright) async {
    stills++;
    return [testFace()];
  }

  @override
  Future<void> close() async => closed = true;
}

CameraFrame _frame() => CameraFrame(
  format: FrameFormat.nv21,
  width: 32,
  height: 32,
  planes: [FramePlane(Uint8List(32 * 48), bytesPerRow: 32)],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('얼굴 점 부품을 못 켜는 폰에서는 다른 얼굴 찾기로 바꾸고, 닫을 때 둘 다 닫는다', () async {
    final other = _Other();
    final f = MeshFrameFaceFinder(
      fallback: other,
      open: () => Future.error(StateError('no model')),
    );
    expect(await f.find(_frame()), hasLength(1));
    expect(await f.find(_frame()), hasLength(1));
    expect(other.found, 2);
    final model = await ProviderContainer().read(faceModelProvider.future);
    expect(await f.still(model.image), hasLength(1));
    expect(other.stills, 1);
    await f.close();
    expect(other.closed, isTrue);
  });

  test('견본 얼굴: 눈·코·입·턱 자리가 위에서 아래로, 왼쪽·오른쪽이 맞다', () async {
    final on = await ProviderContainer().read(faceModelProvider.future);
    final g = on.face;
    double y(List<Offset> l) => FaceGeometry.meanOf(l).dy;
    expect(y(g.leftBrow), lessThan(y(g.leftEye)));
    expect(y(g.leftEye), lessThan(y(g.noseBottom)));
    expect(y(g.noseBottom), lessThan(y(g.upperLip)));
    expect(y(g.upperLip), lessThan(y(g.mouth)));
    expect(FaceGeometry.meanOf(g.leftEye).dx, lessThan(FaceGeometry.meanOf(g.rightEye).dx));
    expect(g.mesh, hasLength(478 * 3));
  });

  test('살 지도: 볼은 살, 머리카락은 살이 아니다 · 눈썹 위는 물들인 머리도 걸러진다', () async {
    final on = await ProviderContainer().read(faceModelProvider.future);
    final m = on.face.mesh!;
    const size = Size(100, 100);
    double skin(FacePatch p, int id, [double dy = 0]) =>
        p.at(m[id * 3] * 100, (m[id * 3 + 1] + dy) * 100, size).$2;
    final real = on.face.patch!;
    expect(skin(real, 50), greaterThan(0.8), reason: '왼쪽 볼');
    expect(skin(real, 280), greaterThan(0.8), reason: '오른쪽 볼');
    // 밝은 갈색으로 물들인 앞머리가 이마를 덮은 얼굴.
    final browY = m[105 * 3 + 1];
    final bangs = FacePatch.of(m, (x, y) => y < browY - 0.03 ? (196, 140, 98) : (232, 196, 180));
    expect(skin(bangs, 151), lessThan(0.35), reason: '앞머리');
    expect(skin(bangs, 50), greaterThan(0.9));
  });
}
