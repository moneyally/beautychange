import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/native_camera_source.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_live_source.dart';

class _FakeNative implements NativeCamera {
  Exception? openError;
  int opens = 0;
  int closes = 0;
  double? aspect;
  bool? photo;
  bool? sound;
  final List<int> edges = [];
  FutureOr<void> Function(NativeFrame frame)? onFrame;
  NativeCameraInfo? reshaped;
  ({String path, double aspect, bool flip})? grabbed;
  String? videoPath;
  bool? videoSound;
  final faultsOut = StreamController<EngineErrorCode>.broadcast();

  static const info = NativeCameraInfo(
    textureId: 7,
    width: 1080,
    height: 1440,
    lens: CameraLens.front,
    maxZoom: 5,
    hasFlash: false,
  );

  @override
  Future<NativeCameraInfo> open(
    CameraLens lens, {
    required double aspectRatio,
    bool sound = false,
    bool photo = false,
  }) async {
    if (openError case final e?) throw e;
    opens++;
    aspect = aspectRatio;
    this.photo = photo;
    this.sound = sound;
    return info;
  }

  @override
  Future<NativeCameraInfo?> setAspectRatio(double ratio) async => reshaped;

  @override
  Future<void> frames(int longEdge, FutureOr<void> Function(NativeFrame frame)? onFrame) async {
    edges.add(longEdge);
    this.onFrame = onFrame;
  }

  @override
  Future<NativeShot> grab(String path, {required double aspectRatio, required bool flip}) async {
    grabbed = (path: path, aspect: aspectRatio, flip: flip);
    return (path: path, width: 1080, height: 1440);
  }

  @override
  Future<String> takePicture(String path) async => path;

  @override
  Future<void> startVideo(String path, {required bool sound}) async {
    videoPath = path;
    videoSound = sound;
  }

  @override
  Future<NativeClip> stopVideo() async => (path: videoPath!, mirrored: false);

  @override
  Future<void> setZoom(double ratio) async {}

  @override
  Future<void> setFocusPoint(double x, double y) async =>
      throw const EngineException(EngineErrorCode.unsupported);

  @override
  Future<void> close() async => closes++;

  @override
  Stream<EngineErrorCode> get faults => faultsOut.stream;
}

void main() {
  group('폰 카메라 (ADR 0072)', () {
    test('열면 비율·소리·고화질 여부를 넘기고, 폰이 바로 세운 미리보기 크기를 그대로 준다', () async {
      final native = _FakeNative();
      final source = NativeCameraSource(camera: native);
      final info = await source.open(CameraLens.front, sound: true, aspect: 9 / 16, photo: true);
      expect((native.aspect, native.sound, native.photo), (9 / 16, true, true));
      expect((info.width, info.height, info.lens, info.maxZoom), (1080, 1440, CameraLens.front, 5.0));
    });

    testWidgets('미리보기는 폰 텍스처이고, 닫으면 먼저 빠진다', (tester) async {
      final native = _FakeNative();
      final source = NativeCameraSource(camera: native);
      await source.open(CameraLens.rear);
      await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: source.preview()));
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 7);
      await source.close();
      await tester.pump();
      expect(find.byType(Texture), findsNothing, reason: '꺼진 텍스처를 그리지 않는다');
      expect(native.closes, 1);
    });

    test('장면은 바로 선 NV21 로 오고(회전 0·거울 없음), 그만 받으면 0 을 부탁한다', () async {
      final native = _FakeNative();
      final source = NativeCameraSource(camera: native);
      await source.open(CameraLens.front);
      CameraFrame? got;
      await source.startFrames((f) => got = f);
      expect(native.edges.last, NativeCameraSource.analysisEdge);
      final bytes = Uint8List(8 * 4 * 3 ~/ 2)..[0] = 77;
      await native.onFrame!(NativeFrame(width: 8, height: 4, at: Duration.zero, nv21: bytes));
      expect((got!.width, got!.height, got!.format), (8, 4, FrameFormat.nv21));
      expect((got!.rotation, got!.mirror), (0, false));
      expect(got!.lumaAt(0, 0), 77);
      await source.stopFrames();
      expect(native.edges.last, 0);
    });

    test('받는 중에 장면 크기를 바꾸면 바로 다시 부탁한다', () async {
      final native = _FakeNative();
      final source = NativeCameraSource(camera: native);
      await source.open(CameraLens.rear);
      source.setFrameEdge(1280);
      expect(native.edges, isEmpty, reason: '받는 중이 아니면 부탁만 기억한다');
      await source.startFrames((_) {});
      expect(native.edges.last, 1280);
      source.setFrameEdge(0);
      await pumpEventQueue();
      expect(native.edges.last, NativeCameraSource.analysisEdge);
    });

    test('원래 크기로 찍기를 폰에 그대로 맡긴다', () async {
      final native = _FakeNative();
      final source = NativeCameraSource(camera: native);
      await source.open(CameraLens.front);
      final shot = await source.grab('/x/frame.bmp', aspect: 1, flip: true);
      expect(native.grabbed, (path: '/x/frame.bmp', aspect: 1.0, flip: true));
      expect((shot!.width, shot.height), (1080, 1440));
    });

    test('동영상은 열 때 정한 소리로 찍고, 효과가 없으면 장면을 쉰다', () async {
      final native = _FakeNative();
      final source = NativeCameraSource(camera: native, tempDir: () async => Directory('/tmp'));
      await source.open(CameraLens.rear, sound: true);
      await source.startFrames((_) {});
      await source.startVideo();
      expect(native.videoSound, isTrue);
      expect(native.edges.last, 0);
      final clip = await source.stopVideo();
      expect(clip.path, native.videoPath);
    });

    test('초점을 못 맞추는 렌즈는 조용히 넘어간다', () async {
      final source = NativeCameraSource(camera: _FakeNative());
      await source.open(CameraLens.front);
      await source.setFocusPoint(0.5, 0.5);
    });
  });

  group('폰 카메라가 안 되면 플러그인으로', () {
    test('못 여는 폰(unsupported)이면 이번 실행 동안 플러그인으로 연다', () async {
      final native = NativeCameraSource(
        camera: _FakeNative()..openError = const EngineException(EngineErrorCode.unsupported),
      );
      final plugin = FakeCameraSource();
      final source = PreferredCameraSource(native, plugin);
      await source.open(CameraLens.rear, aspect: 1);
      expect(source.fellBack, isTrue);
      expect((plugin.opens, plugin.aspect), (1, 1.0));
      await source.open(CameraLens.front);
      expect(plugin.opens, 2, reason: '한 번 물러서면 다시 시도하지 않는다');
      expect(source.preview().key, const ValueKey('fake.preview'));
    });

    test('다른 앱이 카메라를 쓰는 중이면 물러서지 않고 그대로 알린다', () async {
      final native = NativeCameraSource(
        camera: _FakeNative()..openError = const EngineException(EngineErrorCode.cameraInUse),
      );
      final plugin = FakeCameraSource();
      final source = PreferredCameraSource(native, plugin);
      await expectLater(
        source.open(CameraLens.rear),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', EngineErrorCode.cameraInUse)),
      );
      expect((source.fellBack, plugin.opens), (false, 0));
    });

    test('폰 카메라가 열리면 끊김 알림도 폰 카메라에서 온다', () async {
      final fake = _FakeNative();
      final source = PreferredCameraSource(NativeCameraSource(camera: fake), FakeCameraSource());
      await source.open(CameraLens.rear);
      final got = source.faults.first;
      fake.faultsOut.add(EngineErrorCode.gpuLost);
      expect(await got, EngineErrorCode.gpuLost);
    });
  });
}
