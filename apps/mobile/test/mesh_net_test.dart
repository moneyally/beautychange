// 얼굴 점 478개를 진짜 모델로 찾아 본다 (ADR 0062). 부품 파일 자리를 알려 줄 때만 (.github/workflows/check.yml):
// 견본 얼굴의 점은 MediaPipe 공식 도구로 잰 값이라, 우리가 돌린 것이 그 값과 겹쳐야 한다.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/camera/live/mesh_net.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const _side = 560;

/// 견본 얼굴(560×560)들을 회색 판에 붙인 화면. at = 붙일 왼쪽 위 자리들.
typedef _Scene = (int, int, (int, int, int) Function(int x, int y));

_Scene _scene(Uint8List rgba, int w, int h, List<(int, int)> at) => (
  w,
  h,
  (x, y) {
    for (final (l, t) in at) {
      final (u, v) = (x - l, y - t);
      if (u < 0 || v < 0 || u >= _side || v >= _side) continue;
      final i = (v * _side + u) * 4;
      return (rgba[i], rgba[i + 1], rgba[i + 2]);
    }
    return (128, 128, 128);
  },
);

CameraFrame _bgra(_Scene s) {
  final (w, h, at) = s;
  final px = Uint8List(w * h * 4);
  var i = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (r, g, b) = at(x, y);
      px[i++] = b;
      px[i++] = g;
      px[i++] = r;
      px[i++] = 255;
    }
  }
  return CameraFrame(
    width: w,
    height: h,
    format: FrameFormat.bgra8888,
    planes: [FramePlane(px, bytesPerRow: w * 4, bytesPerPixel: 4)],
  );
}

/// 안드로이드 카메라가 주는 모양: 눕고 뒤집힌 NV21.
CameraFrame _nv21(_Scene s, {required int rotation, required bool mirror}) {
  final (w, h, at) = s;
  final swap = rotation % 180 == 90;
  final (sw, sh) = swap ? (h, w) : (w, h);
  final bytes = Uint8List(sw * sh * 3 ~/ 2);
  final frame = CameraFrame(
    width: sw,
    height: sh,
    format: FrameFormat.nv21,
    planes: [FramePlane(bytes, bytesPerRow: sw)],
    rotation: rotation,
    mirror: mirror,
  );
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (r, g, b) = at(x, y);
      final (sx, sy) = frame.sensorAt(x, y);
      final l = 0.299 * r + 0.587 * g + 0.114 * b;
      bytes[sy * sw + sx] = l.round();
      final c = sw * sh + (sy ~/ 2) * sw + (sx ~/ 2) * 2;
      bytes[c] = ((r - l) * 0.713 + 128).round().clamp(0, 255);
      bytes[c + 1] = ((b - l) * 0.564 + 128).round().clamp(0, 255);
    }
  }
  return frame;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final off = Platform.environment['TFLITE_LIB_PATH'] == null;

  late Uint8List rgba;
  late Float32List truth;
  Uint8List file(String asset) => File(asset).readAsBytesSync();
  MeshNet open() =>
      MeshNet(file(MeshFrameFaceFinder.finderAsset), file(MeshFrameFaceFinder.meshAsset));

  setUpAll(() async {
    final on = await ProviderContainer().read(faceModelProvider.future);
    expect((on.image.width, on.image.height), (_side, _side));
    rgba = (await on.image.toByteData())!.buffer.asUint8List();
    truth = on.face.mesh!;
  });

  /// 견본 점과 어긋난 정도 (얼굴 폭에 견줘). [l],[t] = 견본을 붙인 자리.
  double miss(Float32List m, int w, int h, int l, int t) {
    final wide = (truth[454 * 3] - truth[234 * 3]) * _side;
    var sum = 0.0;
    for (var i = 0; i < 468; i++) {
      final dx = m[i * 3] * w - (truth[i * 3] * _side + l);
      final dy = m[i * 3 + 1] * h - (truth[i * 3 + 1] * _side + t);
      sum += math.sqrt(dx * dx + dy * dy);
    }
    return sum / 468 / wide;
  }

  test('사진: 공식 도구가 잰 점과 겹친다 (깊이도)', skip: off, () {
    final net = open();
    addTearDown(net.close);
    final faces = net.find(_bgra(_scene(rgba, _side, _side, const [(0, 0)])), fresh: true);
    expect(faces, hasLength(1));
    expect(miss(faces.single, _side, _side, 0, 0), lessThan(0.015));
    for (final id in const [1, 33, 263, 234]) {
      expect(faces.single[id * 3 + 2], closeTo(truth[id * 3 + 2], 0.03));
    }
  });

  for (final (rotation, mirror) in const [(270, true), (90, false)]) {
    test('폰 카메라처럼 $rotation도 누운 화면${mirror ? '·거울' : ''}에서도 같은 자리', skip: off, () {
      final net = open();
      addTearDown(net.close);
      final s = _scene(rgba, 720, 1280, const [(80, 300)]);
      final faces = net.find(_nv21(s, rotation: rotation, mirror: mirror));
      expect(faces, hasLength(1));
      expect(miss(faces.single, 720, 1280, 80, 300), lessThan(0.02));
    });
  }

  test('움직이는 얼굴을 따라가고, 나갔다 다시 들어오면 다시 찾는다', skip: off, () {
    final net = open();
    addTearDown(net.close);
    for (var k = 0; k < 12; k++) {
      final (l, t) = (k * 14, 200 + k * 20);
      final faces = net.find(_bgra(_scene(rgba, 720, 1280, [(l, t)])));
      expect(faces, hasLength(1), reason: '$k번째 장면');
      expect(miss(faces.single, 720, 1280, l, t), lessThan(0.03), reason: '$k번째 장면');
    }
    final empty = _bgra(_scene(rgba, 720, 1280, const []));
    expect(net.find(empty), isEmpty);
    final back = net.find(_bgra(_scene(rgba, 720, 1280, const [(80, 500)])));
    expect(back, hasLength(1));
    expect(miss(back.single, 720, 1280, 80, 500), lessThan(0.02));
  });

  test('얼굴이 화면 밖으로 반쯤 잘려도 찾고, 얼굴이 없는 사진에서는 헛것을 잡지 않는다', skip: off, () {
    final net = open();
    addTearDown(net.close);
    // 셀카는 얼굴 한쪽이 화면 밖인 일이 흔하다 (오너 갤럭시, 2026-12-26).
    final cut = net.find(_bgra(_scene(rgba, 720, 960, const [(-235, 200)])), fresh: true);
    expect(cut, hasLength(1));
    expect(miss(cut.single, 720, 960, -235, 200), lessThan(0.06));
    // 이어서 볼 때도 몇 장 안에 붙는다.
    var seen = 0;
    for (var k = 0; k < 6; k++) {
      seen += net.find(_bgra(_scene(rgba, 720, 960, const [(-235, 200)]))).length;
    }
    expect(seen, greaterThanOrEqualTo(4));
    // 얼굴처럼 보이는 무늬가 있는 음식·손 사진 (점수만 낮추면 여기서 얼굴이 나온다).
    for (final name in const [
      'food_night',
      'rose_hands',
      'tea_marble',
      'watermelon',
      'iced_coffee',
    ]) {
      final im = img.decodeWebP(File('assets/samples/$name.webp').readAsBytesSync())!;
      final scene = (
        im.width,
        im.height,
        (int x, int y) {
          final p = im.getPixel(x, y);
          return (p.r.toInt(), p.g.toInt(), p.b.toInt());
        },
      );
      expect(net.find(_bgra(scene), fresh: true), isEmpty, reason: name);
    }
  });

  test('친구가 옆에 들어오면 곧 둘 다 찾는다 · 한 얼굴을 둘로 세지 않는다', skip: off, () {
    final net = open();
    addTearDown(net.close);
    final alone = _bgra(_scene(rgba, 1200, 800, const [(20, 100)]));
    for (var k = 0; k < 20; k++) {
      expect(net.find(alone), hasLength(1), reason: '$k번째 장면');
    }
    final both = _bgra(_scene(rgba, 1200, 800, const [(20, 100), (600, 160)]));
    var faces = <Float32List>[];
    for (var k = 0; k < 16 && faces.length < 2; k++) {
      faces = net.find(both);
    }
    expect(faces, hasLength(2));
    expect(miss(faces[0], 1200, 800, 20, 100), lessThan(0.02));
    expect(miss(faces[1], 1200, 800, 600, 160), lessThan(0.02));
  });

  test('딴 일꾼: 여러 장을 한꺼번에 부탁해도 차례대로, 닫으면 기다리던 답은 오류로 끝난다', skip: off, () async {
    final w = await MeshWorker.start(
      file(MeshFrameFaceFinder.finderAsset),
      file(MeshFrameFaceFinder.meshAsset),
    );
    final f = _bgra(_scene(rgba, _side, _side, const [(0, 0)]));
    final got = await Future.wait([w.find(f), w.find(f)]);
    for (final faces in got) {
      expect(faces.single.$1, hasLength(MeshNet.count * 3));
    }
    final late = w.find(f);
    final checked = expectLater(late, throwsStateError);
    w.close();
    await checked;
    await expectLater(w.find(f), throwsStateError);
  });

  test('모델이 깨졌으면 일꾼을 못 연다고 알린다', skip: off, () async {
    await expectLater(MeshWorker.start(Uint8List(8), Uint8List(8)), throwsStateError);
  });
}
