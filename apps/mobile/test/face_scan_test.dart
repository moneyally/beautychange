// 앨범 영상에서 얼굴 미리 찾기 (ADR 0065).
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/video/face_scan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/face_fixture.dart';

/// 부를 때마다 [at] 이 주는 얼굴.
class ScriptedFaces implements FrameFaceFinder {
  new(this.at);

  final List<FaceGeometry> Function(int call) at;
  int calls = 0;
  bool closed = false;
  CameraFrame? last;

  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) async {
    last = frame;
    return at(calls++);
  }

  @override
  Future<List<FaceGeometry>> still(ui.Image upright) async => const [];

  @override
  Future<void> close() async => closed = true;
}

/// [failAt] 부터는 장면을 못 꺼낸다.
class _Flaky extends FakeVideoScanner {
  new({this.failAt});

  Duration? failAt;

  @override
  Future<int> scan(
    String path, {
    required Duration start,
    required Duration end,
    required int fps,
    required int longEdge,
    required Future<bool> Function(VideoScene scene) onScene,
  }) {
    failWith = failAt != null && start >= failAt! ? EngineErrorCode.decode : null;
    return super.scan(path, start: start, end: end, fps: fps, longEdge: longEdge, onScene: onScene);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const s = Duration(seconds: 1);

  test('고른 구간만 2초씩 앞에서부터 보고, 늘리면 그만큼만 더 본다', () async {
    final scanner = FakeVideoScanner();
    final scan = FaceScan(
      path: 'a',
      length: s * 9,
      scanner: scanner,
      finder: ScriptedFaces((_) => [testFace()]),
    )..want(s * 3, s * 6);
    final steps = <double>[];
    scan.addListener(() => steps.add(scan.progress));
    await scan.settled();
    expect(steps.length, greaterThan(8), reason: '퍼센트가 조금씩 오른다');
    for (var i = 1; i < steps.length; i++) {
      expect(steps[i], greaterThanOrEqualTo(steps[i - 1]));
    }
    expect(scanner.asked, [(s * 2, s * 4), (s * 4, s * 6)]);
    expect((scan.done, scan.progress, scan.sawFace), (true, 1.0, true));
    scan.want(Duration.zero, s * 9);
    expect(scan.progress, closeTo(2 / 5, 1e-9));
    await scan.settled();
    expect(scanner.asked.skip(2), [
      (Duration.zero, s * 2),
      (s * 6, s * 8),
      (s * 8, s * 9), // 영상 끝까지만
    ]);
    // 안 본 데와 본 데 모두 그 시각의 얼굴이 있다.
    for (var t = 0; t < 9; t++) {
      expect(scan.track.facesAt(s * t, s * 9), hasLength(1), reason: '$t초');
    }
    scan.dispose();
  });

  test('떨림은 거르고, 움직임은 늦지 않는다 (칸 이음매에서도 안 튄다)', () async {
    final noise = math.Random(3);
    double real(int i) => 0.3 + 0.4 * i / 90; // 6초 동안 오른쪽으로.
    final faces = ScriptedFaces(
      (i) => [testFace(cx: real(i) + (noise.nextDouble() - 0.5) * 0.004)],
    );
    final scan = FaceScan(path: 'a', length: s * 6, scanner: FakeVideoScanner(), finder: faces)
      ..want(Duration.zero, s * 6);
    await scan.settled();
    expect(faces.calls, 90);
    final base = testFace(cx: 0).center.dx;
    double at(int i) =>
        scan.track.facesAt(Duration(microseconds: i * 1000000 ~/ 15), s * 6).single.center.dx -
        base;
    var late = 0.0;
    var jitter = 0.0;
    for (var i = 2; i < 88; i++) {
      late += at(i) - real(i);
      jitter = math.max(jitter, (at(i + 1) - 2 * at(i) + at(i - 1)).abs());
    }
    expect((late / 86).abs(), lessThan(0.0015), reason: '한쪽으로 밀리지 않는다');
    expect(jitter, lessThan(0.006), reason: '갑자기 튀는 데가 없다');
    scan.dispose();
  });

  test('돌려 담긴 장면은 바로 세워 찾고, 처음 본 얼굴을 칸 그림으로 남긴다', () async {
    final faces = ScriptedFaces((_) => [testFace()]);
    final scan = FaceScan(
      path: 'a',
      length: s,
      scanner: FakeVideoScanner(
        scene: (at) => VideoScene(
          at: at,
          width: 16,
          height: 12,
          bytesPerRow: 64,
          rotation: 90,
          bgra: true,
          bytes: Uint8List(64 * 12),
        ),
      ),
      finder: faces,
    )..want(Duration.zero, s);
    await scan.settled();
    expect((faces.last!.uprightWidth, faces.last!.uprightHeight), (12, 16));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(scan.me!.image.width, 330);
    scan.dispose();
    expect(faces.closed, isTrue);
  });

  test('중간에 멈추면 실패로 남고, 다시 하면 못 본 데부터 이어 찾는다', () async {
    final scanner = _Flaky(failAt: s * 2);
    final scan = FaceScan(
      path: 'a',
      length: s * 6,
      scanner: scanner,
      finder: ScriptedFaces((_) => [testFace()]),
    )..want(Duration.zero, s * 6);
    await scan.settled();
    expect((scan.failed, scan.sawFace), (true, true));
    expect(scan.track.facesAt(s * 5, s * 6), isEmpty);
    scanner.failAt = null;
    scan.again();
    expect(scan.done, isFalse);
    await scan.settled();
    expect((scan.failed, scan.done), (false, true));
    expect(scan.track.facesAt(s * 5, s * 6), hasLength(1));
    expect(scanner.asked.map((a) => a.$1), [Duration.zero, s * 2, s * 2, s * 4]);
    scan.dispose();
  });

  test('못 여는 영상이면 실패로 끝나고, 닫으면 기다리던 쪽도 풀린다', () async {
    final bad = FaceScan(
      path: 'a',
      length: s,
      scanner: FakeVideoScanner(failWith: EngineErrorCode.decode),
      finder: ScriptedFaces((_) => const []),
    )..want(Duration.zero, s);
    await bad.settled();
    expect((bad.failed, bad.done, bad.sawFace), (true, true, false));
    expect(bad.track.facesAt(Duration.zero, s), isEmpty);
    bad.dispose();

    final gate = Completer<void>();
    final slow = FaceScan(
      path: 'a',
      length: s * 4,
      scanner: _Stuck(gate),
      finder: ScriptedFaces((_) => const []),
    )..want(Duration.zero, s * 4);
    final waiting = slow.settled();
    await Future<void>.delayed(Duration.zero);
    slow.dispose();
    await waiting.timeout(s);
    gate.complete();
    await Future<void>.delayed(Duration.zero);
  });
}

class _Stuck extends FakeVideoScanner {
  new(this.gate);

  final Completer<void> gate;

  @override
  Future<int> scan(
    String path, {
    required Duration start,
    required Duration end,
    required int fps,
    required int longEdge,
    required Future<bool> Function(VideoScene scene) onScene,
  }) async {
    await gate.future;
    return 0;
  }
}
