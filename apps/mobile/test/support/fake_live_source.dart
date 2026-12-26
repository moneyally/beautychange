import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart' show EngineErrorCode;

import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;

class FakeCameraSource implements CameraSource {
  new({this.width = 30, this.height = 40, this.picture});

  /// 미리보기 자리에 보일 그림 (화면 찍기용). 없으면 회색.
  final Widget? picture;

  final int width;
  final int height;
  CameraLens? opened;
  void Function(CameraFrame frame)? onFrame;
  int pictures = 0;

  /// 마지막으로 연 카메라가 소리를 담나.
  bool sound = false;

  /// 찍는 중인가, 찍기 시작·끝 횟수, 돌려줄 파일.
  bool recording = false;
  int videos = 0;
  int stops = 0;
  bool framesWhileRecording = false;
  VideoClip clip = (path: '/fake/clip.mp4', mirrored: false);
  Exception? videoError;
  bool closed = false;

  /// 연 횟수 (껐다 켰는지 보려고).
  int opens = 0;
  String picturePath = '';
  Exception? openError;

  /// 마지막으로 열 때 받은 비율·고화질 여부.
  double aspect = 3 / 4;
  bool photo = false;

  /// 원래 크기로 찍어 줄 그림 (없으면 받은 장면으로 찍는다 — 플러그인처럼). 있으면 부탁받은 자리에 BMP 로 쓴다.
  img.Image? grabbed;
  int grabs = 0;
  bool? grabFlip;

  /// 받을 장면 크기를 부탁받은 차례.
  final List<int> edges = [];

  /// 비율을 바꾸면 돌려줄 새 정보 (null = 장면 모양 그대로).
  CameraSourceInfo? reshaped;
  final faultsOut = StreamController<EngineErrorCode>.broadcast();

  @override
  Future<CameraSourceInfo> open(
    CameraLens lens, {
    bool sound = false,
    double aspect = 3 / 4,
    bool photo = false,
  }) async {
    this.sound = sound;
    this.aspect = aspect;
    this.photo = photo;
    if (openError case final e?) throw e;
    opened = lens;
    opens++;
    closed = false;
    return CameraSourceInfo(lens: lens, width: width, height: height, maxZoom: 4);
  }

  @override
  Future<CameraSourceInfo?> setAspect(double aspect) async {
    this.aspect = aspect;
    return reshaped;
  }

  @override
  void setFrameEdge(int edge) => edges.add(edge);

  @override
  Future<GrabbedShot?> grab(String path, {required double aspect, required bool flip}) async {
    grabs++;
    grabFlip = flip;
    final g = grabbed;
    if (g == null) return null;
    await File(path).writeAsBytes(img.encodeBmp(g), flush: true);
    return (path: path, width: g.width, height: g.height);
  }

  @override
  Stream<EngineErrorCode> get faults => faultsOut.stream;

  @override
  Widget preview() =>
      picture ?? const ColoredBox(key: ValueKey('fake.preview'), color: Color(0xFF808080));

  /// 지금 비치는 장면. 진짜 카메라처럼, 쉬다가 다시 받기 시작하면 바로 이 장면이 온다.
  CameraFrame? _scene;
  void show(CameraFrame scene) {
    _scene = scene;
    onFrame?.call(scene);
  }

  @override
  Future<void> startFrames(void Function(CameraFrame frame) onFrame) async {
    this.onFrame = onFrame;
    if (_scene case final scene?) scheduleMicrotask(() => this.onFrame?.call(scene));
  }

  @override
  Future<void> stopFrames() async => onFrame = null;

  @override
  Future<void> setZoom(double ratio) async {}

  @override
  Future<void> setFocusPoint(double x, double y) async {}

  @override
  Future<String> takePicture() async {
    pictures++;
    return picturePath;
  }

  @override
  Future<void> startVideo({void Function(CameraFrame frame)? onFrame}) async {
    if (videoError case final e?) throw e;
    this.onFrame = onFrame;
    framesWhileRecording = onFrame != null;
    recording = true;
    videos++;
  }

  @override
  Future<VideoClip> stopVideo() async {
    recording = false;
    stops++;
    return clip;
  }

  @override
  Future<void> close() async => closed = true;
}
