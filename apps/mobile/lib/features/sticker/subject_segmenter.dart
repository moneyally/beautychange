import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 스티커로 오려 낼 것 찾기: 눈에 띄는 것 통째로(손에 든 컵·반려동물까지) → 못 하는 폰이면 사람만 (ADR 0055).
class SubjectSegmenter implements PersonSegmenter {
  const new(this.finder, this.person, {this.personLimit = const Duration(seconds: 15)});

  final SubjectFinder finder;
  final PersonSegmenter person;

  /// 사람 가르기를 기다리는 한도 (증명사진과 같다). 넘으면 못 찾은 것으로 보고 칠해서 고르게 한다.
  final Duration personLimit;

  /// 거의 온 사진이 잡혔으면 고른 게 아니다.
  static const maxShare = 0.97;

  @override
  Future<PersonMask?> segment(ui.Image upright) async =>
      await _subject(upright) ??
      await person.segment(upright).timeout(personLimit, onTimeout: () => null);

  Future<PersonMask?> _subject(ui.Image upright) async {
    final png = await upright.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return null;
    final dir = await Directory.systemTemp.createTemp('bc_subject');
    try {
      final file = File('${dir.path}/p.png');
      await file.writeAsBytes(png.buffer.asUint8List(), flush: true);
      final m = await finder.find(file.path);
      if (m == null) return null;
      var on = 0;
      final n = m.width * m.height;
      for (var i = 0; i < n; i++) {
        if (m.values[i] > 127) on++;
      }
      return on < n * 0.003 || on > n * maxShare ? null : PersonMask(m.width, m.height, m.values);
    } on FileSystemException {
      return null;
    } finally {
      await dir.delete(recursive: true).catchError((Object _) => dir);
    }
  }
}

final subjectFinderProvider = Provider<SubjectFinder>((ref) => PigeonSubjectFinder());

final stickerSegmenterProvider = Provider<PersonSegmenter>(
  (ref) => SubjectSegmenter(ref.watch(subjectFinderProvider), ref.watch(personSegmenterProvider)),
);
