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
  bool closed = false;

  /// 연 횟수 (껐다 켰는지 보려고).
  int opens = 0;
  String picturePath = '';
  Exception? openError;

  @override
  Future<CameraSourceInfo> open(CameraLens lens) async {
    if (openError case final e?) throw e;
    opened = lens;
    opens++;
    closed = false;
    return CameraSourceInfo(lens: lens, width: width, height: height, maxZoom: 4);
  }

  @override
  Widget preview() =>
      picture ?? const ColoredBox(key: ValueKey('fake.preview'), color: Color(0xFF808080));

  @override
  Future<void> startFrames(void Function(CameraFrame frame) onFrame) async =>
      this.onFrame = onFrame;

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
  Future<void> close() async => closed = true;
}
