import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

/// 찍은 동영상을 되풀이해 틀어 주는 것 (시험은 가짜).
abstract interface class VideoStage {
  /// 파일을 연다. 못 열면 예외.
  Future<void> load();

  /// 바로 선 크기·길이 ([load] 뒤).
  Size get size;
  Duration get length;

  /// 지금 재생 시각 (화면 프레임마다). 얼굴 효과·반짝이가 이걸 따라간다.
  ValueNotifier<Duration> get position;

  Widget view();
  Future<void> setSound({required bool on});

  /// 빠르기 (1 = 그대로). [position] 은 늘 원본 시각이다.
  Future<void> setSpeed(double speed);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration at);
  Future<void> dispose();
}

final videoStageProvider = Provider<VideoStage Function(String path)>(
  (ref) => PluginVideoStage.new,
);

/// 앨범에서 고른 영상 (가로 영상도 있다).
final albumStageProvider = Provider<VideoStage Function(String path)>(
  (ref) => PluginVideoStage.album,
);

/// 공식 video_player 플러그인.
class PluginVideoStage implements VideoStage {
  new(String path) : this._(path, upright: true);
  new album(String path) : this._(path, upright: false);
  new _(String path, {required this.upright}) : _player = VideoPlayerController.file(File(path));

  /// 늘 세로로 선 영상인가 (우리 카메라로 찍은 것).
  final bool upright;

  final VideoPlayerController _player;
  late final Ticker _ticker = Ticker(_tick);

  /// 플러그인은 시각을 가끔만 알려 준다 → 그 사이는 흐른 시간으로 채운다.
  Duration _base = Duration.zero;
  Duration _reported = Duration.zero;
  Duration _baseAt = Duration.zero;

  @override
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);

  @override
  Future<void> load() async {
    await _player.initialize();
    await _player.setLooping(true);
  }

  Duration _now = Duration.zero;

  void _tick(Duration now) {
    _now = now;
    final v = _player.value;
    if (v.position != _reported) {
      _reported = _base = v.position;
      _baseAt = now;
    }
    if (!v.isPlaying) {
      _baseAt = now;
      return;
    }
    final at = _base + (now - _baseAt) * _speed;
    position.value = at > length ? length : at;
  }

  @override
  Size get size {
    final s = _player.value.size;
    // 우리 카메라는 늘 세로로 찍는다. 돌려 담긴 파일을 눕혀 알려 주는 기기가 있어도 바로 세운다.
    return upright && s.width > s.height ? s.flipped : s;
  }

  @override
  Duration get length => _player.value.duration;

  @override
  Widget view() => VideoPlayer(_player);

  @override
  Future<void> setSound({required bool on}) => _player.setVolume(on ? 1 : 0);

  double _speed = 1;

  @override
  Future<void> setSpeed(double speed) async {
    // 이제까지 흐른 만큼은 옛 빠르기로 셈해 두고 새로 센다 (안 그러면 재생 막대가 튄다).
    _base = position.value;
    _baseAt = _now;
    _speed = speed;
    await _player.setPlaybackSpeed(speed);
  }

  @override
  Future<void> play() async {
    await _player.play();
    if (!_ticker.isActive) _ticker.start();
  }

  @override
  Future<void> pause() async {
    _ticker.stop();
    await _player.pause();
  }

  @override
  Future<void> seek(Duration at) async {
    // 흐른 시간으로 채우는 시각도 새 자리에서 다시 잰다.
    position.value = at;
    await _player.seekTo(at);
  }

  @override
  Future<void> dispose() async {
    _ticker.dispose();
    position.dispose();
    await _player.dispose();
  }
}
