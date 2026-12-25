import 'dart:typed_data';

import 'package:beauty_engine/src/gen/engine_api.g.dart';

/// 고른 것일 가능성 지도 (0~255).
typedef SubjectMap = ({int width, int height, Uint8List values});

/// 사진에서 눈에 띄는 것(사람·반려동물·손에 든 것까지)을 통째로 찾는다. 기기 안에서만.
abstract interface class SubjectFinder {
  /// [path] 의 바로 선 그림에서. 못 하는 폰이거나 찾은 게 없으면 null.
  Future<SubjectMap?> find(String path);
}

class PigeonSubjectFinder implements SubjectFinder {
  new([SubjectHostApi? api]) : _api = api ?? SubjectHostApi();

  final SubjectHostApi _api;

  @override
  Future<SubjectMap?> find(String path) async {
    try {
      final m = await _api.find(path);
      if (m == null || m.width < 1 || m.height < 1 || m.values.length < m.width * m.height) {
        return null;
      }
      return (width: m.width, height: m.height, values: m.values);
    } on Object {
      return null; // 안 되는 폰·시뮬레이터 → 사람 지도로.
    }
  }
}
