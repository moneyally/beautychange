import 'dart:async';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/camera/look_bake.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/samples/sample.dart';
import 'package:beautychange/features/samples/sample_store.dart';
import 'package:beautychange/features/samples/samples.g.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 필터 카드 미리보기: 견본 사진에 그 필터를 실제로 입힌 그림.
/// 어느 필터에 어느 견본인지는 [assignSamples] 가 정한다 (서버에서 받아 둔 것 → 앱 안에 든 것, ADR 0043).
/// 편집기·저장과 같은 LUT 계산(bakeLut)이라 카드에 보이는 색 = 찍었을 때 색. 기본 강도(후면)로 입힌다.
///
/// 한 번에 하나씩만 굽고(스크롤로 여러 장이 한꺼번에 보여도 기기가 버벅이지 않게), 구운 것은 [maxCached] 장까지 기억한다.
class FilterThumbs {
  new({required this.luts, this.store, AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const sampleAsset = 'assets/brand/filter_sample.webp';
  static const sampleDir = 'assets/samples/';
  static const maxCached = 48;

  /// 풀어 둔 견본 원본 수 (한 장 0.5MB).
  static const maxSamples = 24;

  final LutCache luts;
  final AssetBundle _bundle;

  /// 서버에서 받아 둔 견본. 없으면 앱 안에 든 견본만 쓴다.
  final Future<SampleStore> Function()? store;
  final _samples = <String, Future<ui.Image>>{};
  Future<({Map<String, Sample> of, SampleStore? store})>? _plan;
  final _done = <String, ui.Image>{};
  final _pending = <String, Future<ui.Image?>>{};

  /// 굽기를 기다리는 그림마다, 부탁한 곳이 아직 화면에 있는지.
  final _wanted = <String, List<bool Function()>>{};

  /// 굽기 줄. 처음 쓸 때 만든다 (만든 곳의 시간 흐름에 묶이지 않게).
  Future<void>? _queue;

  /// 받아 둔 견본은 켤 때 한 번만 읽는다 — 보고 있는 동안 카드 사진이 바뀌지 않게.
  Future<({Map<String, Sample> of, SampleStore? store})> _planOnce() => _plan ??= () async {
    SampleStore? kept;
    var server = const <Sample>[];
    try {
      kept = await store?.call();
      server = await kept?.load() ?? const [];
    } on Object {
      // 앱 폴더를 못 읽으면 앱 안에 든 견본만.
    }
    return (
      of: assignSamples(FilterShelf.all, bundled: bundledSamples, server: server),
      store: kept,
    );
  }();

  /// 견본 원본 (◐ 누르는 동안 보여 준다). [f] 를 주면 그 필터의 견본.
  Future<ui.Image> sample([FilterDef? f]) async {
    if (f == null) return await _asset(sampleAsset);
    final plan = await _planOnce();
    final s = plan.of[f.id];
    if (s == null) return await _asset(sampleAsset);
    if (s.sha256 == null) return await _asset('$sampleDir${s.id}.webp');
    try {
      return await _keepSample(s.sha256!, () => plan.store!.file(s).readAsBytes().then(_decode));
    } on Object {
      return await _asset(sampleAsset); // 쓰는 중에 앱 캐시를 지운 경우.
    }
  }

  Future<ui.Image> _asset(String path) => _keepSample(
    path,
    () => _bundle
        .load(path)
        .then((d) => _decode(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes))),
  );

  /// 오래된 것은 기억에서만 뺀다 (아직 보여 주는 카드가 있을 수 있어 그림은 놓지 않는다).
  Future<ui.Image> _keepSample(String key, Future<ui.Image> Function() load) {
    if (_samples.length >= maxSamples && !_samples.containsKey(key)) {
      _samples.remove(_samples.keys.first)?.ignore();
    }
    return _samples[key] ??= load();
  }

  Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  /// 구운 그림과 풀어 둔 견본을 버린다. 그림은 Dart 밖 메모리라 저절로 비워지기를 기다리면 한참 쌓인다.
  void dispose() {
    _disposed = true;
    for (final image in _done.values) {
      image.dispose();
    }
    _done.clear();
    for (final s in _samples.values) {
      unawaited(s.then((image) => image.dispose(), onError: (Object _) {}));
    }
    _samples.clear();
  }

  bool _disposed = false;

  /// 다 구웠는데 그 사이 버려졌으면 남기지 않는다.
  ui.Image? _keep(String key, ui.Image image) {
    if (_disposed) {
      image.dispose();
      return null;
    }
    return _done[key] = image;
  }

  /// 이미 구운 것 (없으면 null — 그동안 카드는 바탕색).
  ui.Image? cached(String filterId) => _done[filterId];

  /// 굽기. 같은 필터를 여러 번 불러도 한 번만, 다른 필터는 줄을 서서 하나씩.
  /// [wanted] 가 거짓이면(카드가 지나가 버렸으면) 차례가 와도 굽지 않는다 → null.
  Future<ui.Image?> of(FilterDef f, {bool Function()? wanted}) =>
      _line(f.id, wanted, () => _bake(f));

  static bool _always() => true;

  Future<ui.Image?> _line(String key, bool Function()? wanted, Future<ui.Image?> Function() bake) {
    final hit = _done[key];
    if (hit != null) return Future.syncValue(hit);
    (_wanted[key] ??= []).add(wanted ?? _always);
    return _pending.putIfAbsent(key, () {
      final job = (_queue ?? Future<void>.value()).then(
        (_) async => _wanted[key]!.any((w) => w()) ? await bake() : null,
      );
      _queue = job.then((_) {}, onError: (Object _) {});
      // 블록으로 감싼다: `=> _pending.remove(...)` 는 지운 Future(= 이 Future 자신)를 돌려주고,
      // whenComplete 는 돌려받은 Future 를 기다리므로 영원히 끝나지 않는다 (시험이 잡은 실제 버그).
      return job.whenComplete(() {
        _wanted.remove(key);
        unawaited(_pending.remove(key));
      });
    });
  }

  /// 카메라 묶음 카드: 기본 견본에 그 묶음을 통째로 (색·빛·입자·날짜·종이). 같은 사람이라 카메라끼리 견줘 볼 수 있다.
  /// [sample] 을 주면 그 견본에 (홈 카드 — 카메라마다 다른 사진).
  Future<ui.Image?> ofCamera(CameraDef c, {String? sample}) {
    final key = '${FilterSlot.cameraSlotId(c.id)}${sample == null ? '' : '#$sample'}';
    return _line(key, null, () async {
      if (_disposed) return null;
      try {
        final f = FilterShelf.all.firstWhere((f) => f.id == c.filterId);
        final baked = await bakeLook(
          await _asset(sample == null ? sampleAsset : '$sampleDir$sample.webp'),
          FilterLayer.camera(c, f, CameraLens.rear),
          luts,
          bundle: _bundle,
        );
        return _keep(key, baked);
      } on Object {
        return null;
      }
    });
  }

  Future<ui.Image?> _bake(FilterDef f) async {
    if (_disposed) return null;
    try {
      final base = await sample(f);
      final table = await luts.table(f.id, bundle: _bundle);
      final out = await bakeLut(base, table, amount: f.rearIntensity / 100);
      if (_done.length >= maxCached) _done.remove(_done.keys.first);
      return _keep(f.id, out);
    } on Object {
      // LUT 를 못 읽으면 카드는 바탕색 그대로 (이름·사용 단추는 그대로 쓸 수 있다).
      return null;
    }
  }
}

final filterThumbsProvider = Provider<FilterThumbs>((ref) {
  final thumbs = FilterThumbs(
    luts: ref.watch(lutCacheProvider),
    store: () => ref.read(sampleStoreProvider.future),
  );
  ref.onDispose(thumbs.dispose);
  return thumbs;
});
