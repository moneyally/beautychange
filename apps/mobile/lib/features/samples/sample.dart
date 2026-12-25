import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';

/// 견본 사진 한 장 (ADR 0043). 앱 안에 든 것의 목록은 ssot/samples.yaml → `samples.g.dart`,
/// 서버가 주는 것은 GET /v1/samples. 사용자 사진은 여기 섞이지 않는다.
@immutable
class Sample {
  const new({
    required this.id,
    this.sha256,
    this.tags = const [],
    this.filters = const [],
    this.person,
  });

  /// 서버가 준 한 줄. 모양이 틀리면 null (그 사진만 뺀다).
  static Sample? fromJson(Object? j) {
    if (j is! Map<String, Object?>) return null;
    final id = j['id'];
    final sha = j['sha256'];
    if (id is! String || sha is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) return null;
    List<String> texts(String k) => [if (j[k] case final List<Object?> v) ...v.whereType<String>()];
    return Sample(
      id: id,
      sha256: sha,
      tags: texts('tags'),
      filters: texts('filters'),
      person: j['person'] is String ? j['person']! as String : null,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'sha256': sha256,
    'tags': tags,
    'filters': filters,
    'person': person,
  };

  final String id;

  /// 서버에서 받은 사진만. 파일 이름이자 확인값. 앱 안에 든 것은 null.
  final String? sha256;

  /// 어울리는 필터 분류.
  final List<String> tags;

  /// 이 필터엔 꼭 이 사진.
  final List<String> filters;

  /// 같은 사람이면 같은 값, 얼굴이 없으면 null.
  final String? person;

  /// 한 화면에 두 번 나오면 '돌려쓴 티'가 나는 단위: 같은 사람 또는 같은 사진.
  String get face => person ?? id;
}

/// 필터마다 견본 정하기. 꼭 맞춘 사진이 먼저, 없으면 그 분류 사진 중 **가장 오래전에 쓴 것** —
/// 목록에서 가까운 카드끼리 같은 얼굴·같은 사진이 나오지 않게. [server] 가 [bundled] 보다 먼저다.
/// 같은 입력이면 언제나 같은 답. 맞는 사진이 없는 필터는 빠진다.
Map<String, Sample> assignSamples(
  List<FilterDef> filters, {
  required List<Sample> bundled,
  List<Sample> server = const [],
}) {
  final last = <String, int>{};
  final out = <String, Sample>{};
  Sample? own(List<Sample> from, String id) =>
      from.where((s) => s.filters.contains(id)).firstOrNull;
  for (final (i, f) in filters.indexed) {
    var pick = own(server, f.id) ?? own(bundled, f.id);
    if (pick == null) {
      for (final from in [server, bundled]) {
        for (final s in from) {
          if (!s.tags.contains(f.category)) continue;
          if (pick == null || (last[s.face] ?? -1) < (last[pick.face] ?? -1)) pick = s;
        }
        if (pick != null) break;
      }
    }
    if (pick == null) continue;
    out[f.id] = pick;
    last[pick.face] = i;
  }
  return out;
}
