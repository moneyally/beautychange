import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 필터 카드 미리보기: 견본 사진에 그 필터를 실제로 입힌 그림.
/// 견본은 필터마다 `assets/samples/<필터 id>.webp` 가 있으면 그것(음식·풍경·밤·계절 — 출처 `docs/assets/sample_photos.md`),
/// 없으면 가상 인물 여러 장(`assets/samples/people_NN.webp`)을 필터 차례대로 돌려 쓴다 — 옆 카드끼리 같은 얼굴이 안 나오게.
/// 인물 사진을 늘리려면 파일만 더 넣으면 된다. 하나도 없으면 [sampleAsset].
/// 편집기·저장과 같은 LUT 계산(bakeLut)이라 카드에 보이는 색 = 찍었을 때 색. 기본 강도(후면)로 입힌다.
///
/// 한 번에 하나씩만 굽고(스크롤로 여러 장이 한꺼번에 보여도 기기가 버벅이지 않게), 구운 것은 [maxCached] 장까지 기억한다.
class FilterThumbs {
  new({required this.luts, AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const sampleAsset = 'assets/brand/filter_sample.webp';
  static const sampleDir = 'assets/samples/';
  static const maxCached = 48;

  final LutCache luts;
  final AssetBundle _bundle;
  final _samples = <String, Future<ui.Image>>{};
  Future<Set<String>>? _assets;
  final _done = <String, ui.Image>{};
  final _pending = <String, Future<ui.Image?>>{};

  /// 굽기 줄. 처음 쓸 때 만든다 (만든 곳의 시간 흐름에 묶이지 않게).
  Future<void>? _queue;

  static const peoplePrefix = '${sampleDir}people_';

  /// [filterId] 의 견본 자산. 같은 필터는 언제나 같은 사진.
  static String sampleAssetFor(String filterId, Set<String> assets) {
    final own = '$sampleDir$filterId.webp';
    if (assets.contains(own)) return own;
    final people = assets.where((a) => a.startsWith(peoplePrefix)).toList()..sort();
    final at = builtInFilters.indexWhere((f) => f.id == filterId);
    return people.isEmpty || at < 0 ? sampleAsset : people[at % people.length];
  }

  /// 견본 원본 (◐ 누르는 동안 보여 준다). [f] 를 주면 그 필터의 견본.
  Future<ui.Image> sample([FilterDef? f]) async {
    final asset = f == null ? sampleAsset : sampleAssetFor(f.id, await _assetList());
    return await (_samples[asset] ??= _decode(asset));
  }

  Future<Set<String>> _assetList() => _assets ??= () async {
    try {
      return (await AssetManifest.loadFromAssetBundle(_bundle)).listAssets().toSet();
    } on Object {
      return const <String>{}; // 목록을 못 읽으면 모두 기본 견본
    }
  }();

  Future<ui.Image> _decode(String asset) async {
    final data = await _bundle.load(asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  /// 이미 구운 것 (없으면 null — 그동안 카드는 바탕색).
  ui.Image? cached(String filterId) => _done[filterId];

  /// 굽기. 같은 필터를 여러 번 불러도 한 번만, 다른 필터는 줄을 서서 하나씩.
  Future<ui.Image?> of(FilterDef f) {
    final hit = _done[f.id];
    if (hit != null) return Future.syncValue(hit);
    return _pending.putIfAbsent(f.id, () {
      final job = (_queue ?? Future<void>.value()).then((_) => _bake(f));
      _queue = job.then((_) {}, onError: (Object _) {});
      // 블록으로 감싼다: `=> _pending.remove(...)` 는 지운 Future(= 이 Future 자신)를 돌려주고,
      // whenComplete 는 돌려받은 Future 를 기다리므로 영원히 끝나지 않는다 (시험이 잡은 실제 버그).
      return job.whenComplete(() {
        unawaited(_pending.remove(f.id));
      });
    });
  }

  Future<ui.Image?> _bake(FilterDef f) async {
    try {
      final base = await sample(f);
      final table = await luts.table(f.id, bundle: _bundle);
      final out = await bakeLut(base, table, amount: f.rearIntensity / 100);
      if (_done.length >= maxCached) _done.remove(_done.keys.first);
      return _done[f.id] = out;
    } on Object {
      // LUT 를 못 읽으면 카드는 바탕색 그대로 (이름·사용 단추는 그대로 쓸 수 있다).
      return null;
    }
  }
}

final filterThumbsProvider = Provider<FilterThumbs>(
  (ref) => FilterThumbs(luts: ref.watch(lutCacheProvider)),
);
