import 'dart:async';

import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';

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

  @override
  Future<CameraSourceInfo> open(CameraLens lens, {bool sound = false}) async {
    this.sound = sound;
    if (openError case final e?) throw e;
    opened = lens;
    opens++;
    closed = false;
    return CameraSourceInfo(lens: lens, width: width, height: height, maxZoom: 4);
  }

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
