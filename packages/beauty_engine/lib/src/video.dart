import 'package:beauty_engine/src/engine_error.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// RGBA 그림 한 장 (위에서 아래로, 줄 사이 빈칸 없음).
@immutable
class Pixels {
  const new(this.width, this.height, this.rgba);

  /// 한 칸짜리 단색.
  factory solid(int r, int g, int b) => Pixels(1, 1, Uint8List.fromList([r, g, b, 255]));

  /// 아무것도 안 바꾸는 겹침 그림 (검정 | 흰색) — [VideoLook.tone] 등에 쓴다.
  factory plainPair() => Pixels(2, 1, Uint8List.fromList(const [0, 0, 0, 255, 255, 255, 255, 255]));

  final int width;
  final int height;
  final Uint8List rgba;

  PixelsMsg _msg() => PixelsMsg(width: width, height: height, rgba: rgba);
}

/// 동영상에 입힐 카메라 느낌 (ADR 0048). 숫자는 카메라 미리보기 셰이더에 넣는 값과 같다.
///
/// 겹침 그림([tone]·[stamp])은 왼쪽 반이 검은 바탕, 오른쪽 반이 흰 바탕에 그린 것이다. 셰이더가
/// `원래색 × (흰 − 검) + 검` 으로 풀어 곱하기·화면 섞기·보통 겹침을 한 식으로 그린다.
@immutable
class VideoLook {
  const new({
    required this.lut,
    required this.dodge,
    required this.tone,
    required this.stamp,
    required this.grainGray,
    required this.grainColor,
    this.lutSize = 0,
    this.intensity = 0,
    this.skinProtect = 0,
    this.smooth = 0,
    this.texture = 0,
    this.warmth = 0,
    this.brightness = 0,
    this.shine = 0,
    this.softMix = 0,
    this.softSigma = 0,
    this.bloom = 0,
    this.bloomSpread = 0,
    this.halation = 0,
    this.grayAmount = 0,
    this.colorAmount = 0,
    this.grainScale = 1,
  });

  /// 색표 띠 (size² × size). 필터가 없으면 아무 그림이나 (lutSize 0).
  final Pixels lut;
  final int lutSize;
  final double intensity;
  final double skinProtect;

  final double smooth;
  final double texture;
  final double warmth;
  final double brightness;
  final double shine;

  final double softMix;
  final double softSigma;
  final double bloom;
  final double bloomSpread;

  /// 빛번짐 0~1.
  final double halation;

  /// 플래시 닷지 (검은 바탕의 회색).
  final Pixels dodge;

  /// 플래시 어둠·빛 샘·비네트.
  final Pixels tone;

  /// 먼지·날짜·종이 테두리 (나가는 크기 그대로 — 글자가 또렷하게). [VideoRenderJob.inner] 밖은 종이로 덮는다.
  final Pixels stamp;

  final Pixels grainGray;
  final Pixels grainColor;
  final double grayAmount;
  final double colorAmount;

  /// 무늬 한 칸이 나가는 그림에서 몇 px 인가.
  final double grainScale;

  Float64List _params() => Float64List.fromList([
    shine,
    ...[lutSize.toDouble(), intensity, skinProtect, 0],
    ...[smooth, texture, warmth, brightness],
    ...[softMix, softSigma, bloom, bloomSpread],
    ...[grayAmount, colorAmount, grainScale],
    halation,
  ]);
}

/// 굽기 하나. [crop] 은 바로 선 원본에서 쓸 자리 0~1.
@immutable
class VideoRenderJob {
  const new({
    required this.sourcePath,
    required this.outPath,
    required this.width,
    required this.height,
    required this.look,
    this.crop = _all,
    this.inner = _all,
    this.mirror = false,
    this.bitrate = 12000000,
    this.sound = true,
    this.start = Duration.zero,
    this.end,
    this.maxFps = 0,
    this.speed = 1,
    this.overlay,
    this.overlayFps = 30,
    this.eyes,
  });

  final String sourcePath;
  final String outPath;

  /// 짝수여야 한다 (H.264).
  final int width;
  final int height;
  final VideoLook look;
  final Rect crop;

  /// 나가는 그림에서 영상이 놓일 자리 0~1 (종이 테두리 안쪽).
  final Rect inner;
  static const _all = Rect.fromLTWH(0, 0, 1, 1);
  final bool mirror;
  final int bitrate;

  /// false 면 소리를 빼고 저장한다.
  final bool sound;

  /// 원본에서 쓸 구간. [end] null = 끝까지. 겹침의 시각은 자른 뒤 0초부터 센다.
  final Duration start;
  final Duration? end;

  /// 1초에 이만큼까지만 (0 = 원본 그대로).
  final int maxFps;

  /// 빠르기 (1 = 그대로, 2 = 두 배 빠르게). [start]·[end] 는 원본 시각, 겹침의 시각은 빨라진 뒤의 시각.
  final double speed;

  /// 움직이는 겹침(얼굴 효과·반짝이)을 그 시각마다 그려 준다. null 이면 없다.
  final Future<Pixels> Function(Duration at)? overlay;
  final int overlayFps;

  /// 눈 크기 (ADR 0064): 1초에 [eyesFps] 칸, 칸마다 눈 여섯 × (가운데 x·y 0~1, 반지름(너비 비율), 세기). null 이면 없다.
  final Float64List? eyes;
  static const eyesFps = 30;
}

@immutable
class VideoFile {
  const new({
    required this.path,
    required this.width,
    required this.height,
    required this.duration,
  });

  final String path;
  final int width;
  final int height;
  final Duration duration;
}

/// 카메라 장면을 정한 차례대로 묶은 소리 없는 영상 (왔다갔다 찍기, ADR 0063).
@immutable
class ClipJob {
  const new({
    required this.framesPath,
    required this.outPath,
    required this.width,
    required this.height,
    required this.order,
    required this.fps,
    this.bitrate = 12000000,
  });

  /// NV12 장면(밝기 [width]×[height] → 색 반 크기, BT.709 좁은 범위)을 이어 붙인 파일.
  final String framesPath;
  final String outPath;

  /// 짝수여야 한다 (H.264).
  final int width;
  final int height;

  /// 보여 줄 차례: 파일 속 몇 번째 장면인지.
  final List<int> order;
  final int fps;
  final int bitrate;
}

/// 장면 → 영상. 기기 하드웨어로 묶는다.
abstract interface class ClipMaker {
  Future<VideoFile> clip(ClipJob job);
}

/// 찍은 동영상에 느낌을 입혀 다시 굽는다. 기기 하드웨어로 풀고 그리고 묶는다.
abstract interface class VideoRenderer {
  /// 한 번에 하나. 도는 중이면 `busy`, [cancel] 하면 `cancelled` 로 끝난다.
  Future<VideoFile> render(VideoRenderJob job, {void Function(double value)? onProgress});

  Future<void> cancel();
}

class PigeonVideoRenderer implements VideoRenderer, ClipMaker {
  new({VideoHostApi? api, BinaryMessenger? messenger})
    : _api = api ?? VideoHostApi(binaryMessenger: messenger),
      _messenger = messenger;

  final VideoHostApi _api;
  final BinaryMessenger? _messenger;

  @override
  Future<VideoFile> render(VideoRenderJob job, {void Function(double value)? onProgress}) async {
    VideoFlutterApi.setUp(_Callbacks(job, onProgress), binaryMessenger: _messenger);
    try {
      final look = job.look;
      final r = await guardEngine(
        () => _api.render(
          VideoRenderMsg(
            sourcePath: job.sourcePath,
            outPath: job.outPath,
            width: job.width,
            height: job.height,
            crop: _box(job.crop),
            inner: _box(job.inner),
            mirror: job.mirror,
            params: look._params(),
            lut: look.lut._msg(),
            dodge: look.dodge._msg(),
            tone: look.tone._msg(),
            stamp: look.stamp._msg(),
            grainGray: look.grainGray._msg(),
            grainColor: look.grainColor._msg(),
            overlayFps: job.overlay == null ? 0 : job.overlayFps,
            eyes: job.eyes ?? Float64List(0),
            eyesFps: VideoRenderJob.eyesFps,
            bitrate: job.bitrate,
            sound: job.sound,
            startMs: job.start.inMilliseconds,
            endMs: job.end?.inMilliseconds ?? 0,
            maxFps: job.maxFps,
            speed: job.speed,
          ),
        ),
      );
      return _file(r);
    } finally {
      VideoFlutterApi.setUp(null, binaryMessenger: _messenger);
    }
  }

  @override
  Future<VideoFile> clip(ClipJob job) async => _file(
    await guardEngine(
      () => _api.clip(
        ClipMsg(
          framesPath: job.framesPath,
          outPath: job.outPath,
          width: job.width,
          height: job.height,
          order: Int32List.fromList(job.order),
          fps: job.fps,
          bitrate: job.bitrate,
        ),
      ),
    ),
  );

  static VideoFile _file(VideoResultMsg r) => VideoFile(
    path: r.path,
    width: r.width,
    height: r.height,
    duration: Duration(milliseconds: r.durationMs),
  );

  static Float64List _box(Rect r) => Float64List.fromList([r.left, r.top, r.width, r.height]);

  @override
  Future<void> cancel() => guardEngine(_api.cancel);
}

class _Callbacks implements VideoFlutterApi {
  new(this.job, this.progress);

  final VideoRenderJob job;
  final void Function(double value)? progress;

  @override
  void onProgress(double value) => progress?.call(value.clamp(0, 1));

  @override
  Future<PixelsMsg> overlayAt(int timeMs) async =>
      (await job.overlay!(Duration(milliseconds: timeMs)))._msg();
}

/// 영상에서 줄여 꺼낸 장면 하나. 파일에 담긴 방향 그대로라 [rotation] 만큼 시계 방향으로 돌리면 바로 선다.
@immutable
class VideoScene {
  const new({
    required this.at,
    required this.width,
    required this.height,
    required this.bytesPerRow,
    required this.rotation,
    required this.bgra,
    required this.bytes,
  });

  final Duration at;
  final int width;
  final int height;
  final int bytesPerRow;
  final int rotation;

  /// true = BGRA, false = NV21.
  final bool bgra;
  final Uint8List bytes;
}

/// 앨범 영상을 훑으며 장면을 차례로 꺼낸다 (얼굴 찾기, ADR 0065).
abstract interface class VideoScanner {
  /// [start]~[end] 를 1초에 [fps] 장까지, 긴 변 [longEdge] 로 줄여서. [onScene] 이 끝나야 다음 장면이 오고, false 를 주면 그만한다.
  /// 한 번에 하나만.
  Future<int> scan(
    String path, {
    required Duration start,
    required Duration end,
    required int fps,
    required int longEdge,
    required Future<bool> Function(VideoScene scene) onScene,
  });
}

class PigeonVideoScanner implements VideoScanner {
  new({VideoScanHostApi? api, BinaryMessenger? messenger})
    : _api = api ?? VideoScanHostApi(binaryMessenger: messenger),
      _messenger = messenger;

  final VideoScanHostApi _api;
  final BinaryMessenger? _messenger;

  @override
  Future<int> scan(
    String path, {
    required Duration start,
    required Duration end,
    required int fps,
    required int longEdge,
    required Future<bool> Function(VideoScene scene) onScene,
  }) async {
    VideoScanFlutterApi.setUp(_Scenes(onScene), binaryMessenger: _messenger);
    try {
      return await guardEngine(
        () => _api.scan(
          VideoScanMsg(
            sourcePath: path,
            startMs: start.inMilliseconds,
            endMs: end.inMilliseconds,
            fps: fps,
            longEdge: longEdge,
          ),
        ),
      );
    } finally {
      VideoScanFlutterApi.setUp(null, binaryMessenger: _messenger);
    }
  }
}

class _Scenes implements VideoScanFlutterApi {
  new(this.onScene);

  final Future<bool> Function(VideoScene scene) onScene;

  @override
  Future<bool> sceneAt(VideoSceneMsg s) => onScene(
    VideoScene(
      at: Duration(milliseconds: s.timeMs),
      width: s.width,
      height: s.height,
      bytesPerRow: s.bytesPerRow,
      rotation: s.rotation,
      bgra: s.bgra,
      bytes: s.bytes,
    ),
  );
}
