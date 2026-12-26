import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';

/// 동영상도 찍는 가짜 카메라 엔진.
class FakeVideoCamera extends FakeCameraEngine implements VideoCameraEngine {
  int starts = 0;
  int stops = 0;
  bool recording = false;
  EngineException? startError;
  EngineException? stopError;

  /// 돌려줄 영상 모양.
  FilterLayer layer = FilterLayer.original;
  FaceEffectDef? effect;
  bool hasSound = true;

  @override
  bool get canRecord => true;

  @override
  Future<void> startVideo() async {
    if (startError case final e?) throw e;
    starts++;
    recording = true;
  }

  @override
  Future<VideoShot> stopVideo() async {
    recording = false;
    stops++;
    if (stopError case final e?) throw e;
    return VideoShot(
      path: '/fake/clip_$stops.mp4',
      lens: CameraLens.front,
      flip: false,
      frame: const Size(1080, 1920),
      aspectRatio: 3 / 4,
      layer: layer,
      beauty: const [],
      track: OverlayTrack(),
      takenAt: DateTime(2026, 12, 25),
      hasSound: hasSound,
      filterId: filterIdOfAsset(layer.lutAsset),
      faceEffect: effect,
    );
  }
}

class FakeVideoStage implements VideoStage {
  new(
    this.path, {
    this.fails = false,
    this.picture,
    this.size = const Size(1080, 1920),
    this.length = const Duration(seconds: 7),
  });

  final String path;
  final bool fails;
  final Widget? picture;
  bool playing = false;
  bool sound = true;
  bool disposed = false;

  @override
  Future<void> load() async {
    if (fails) throw Exception('no file');
  }

  @override
  final Size size;

  @override
  final Duration length;

  @override
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);

  @override
  Widget view() => picture ?? const ColoredBox(color: Color(0xFF446688));

  @override
  Future<void> setSound({required bool on}) async => sound = on;

  double speed = 1;

  @override
  Future<void> setSpeed(double speed) async => this.speed = speed;

  @override
  Future<void> play() async => playing = true;

  @override
  Future<void> pause() async => playing = false;

  final List<Duration> seeks = [];

  /// 자리를 옮기는 데 시간이 걸리는 진짜 폰처럼.
  Completer<void>? seekGate;

  @override
  Future<void> seek(Duration at) async {
    seeks.add(at);
    await seekGate?.future;
    position.value = at;
  }

  @override
  Future<void> dispose() async => disposed = true;
}
