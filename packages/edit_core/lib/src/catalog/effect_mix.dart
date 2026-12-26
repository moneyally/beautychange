import 'dart:convert';

import 'package:edit_core/src/catalog/face_effect_def.dart';
import 'package:edit_core/src/catalog/mix_parts.dart';
import 'package:edit_core/src/registry/tool_def.dart';
import 'package:meta/meta.dart';

/// 한 자리에 놓은 조각: 어느 효과에서 가져왔고, 무엇을 바꿨나. 50 = 만든 모습 그대로.
@immutable
class MixPiece {
  const new(this.from, {this.color, this.lens, this.amount = 50, this.size = 50});

  factory fromJson(Map<String, Object?> j) => MixPiece(
    j['from']! as String,
    color: _hex(j['color']),
    lens: _hex(j['lens']),
    amount: ((j['amount'] as int?) ?? 50).clamp(0, 100),
    size: ((j['size'] as int?) ?? 50).clamp(0, 100),
  );

  /// 조각을 가져온 효과 id.
  final String from;

  /// 바꾼 색 `#RRGGBB` (null = 원래 색). 안경이면 테 색.
  final String? color;

  /// 안경알 색 (안경만).
  final String? lens;
  final int amount;
  final int size;

  bool get asMade => color == null && lens == null && amount == 50 && size == 50;

  static String? _hex(Object? v) {
    if (v == null) return null;
    if (v is String && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(v)) return v.toUpperCase();
    throw FormatException('색이 아니다: $v');
  }

  MixPiece copyWith({
    String? Function()? color,
    String? Function()? lens,
    int? amount,
    int? size,
  }) => MixPiece(
    from,
    color: color != null ? color()?.toUpperCase() : this.color,
    lens: lens != null ? lens()?.toUpperCase() : this.lens,
    amount: (amount ?? this.amount).clamp(0, 100),
    size: (size ?? this.size).clamp(0, 100),
  );

  Map<String, Object?> toJson() => {
    'from': from,
    'color': ?color,
    'lens': ?lens,
    if (amount != 50) 'amount': amount,
    if (size != 50) 'size': size,
  };

  @override
  bool operator ==(Object other) =>
      other is MixPiece &&
      other.from == from &&
      other.color == color &&
      other.lens == lens &&
      other.amount == amount &&
      other.size == size;

  @override
  int get hashCode => Object.hash(from, color, lens, amount, size);
}

/// 사람이 직접 섞은 얼굴 효과 (ADR 0066). 값뿐이라 사진도 얼굴 정보도 없다.
///
/// [id] 가 곧 내용이다 → 효과 id 를 담는 자리(내 효과·찍은 기록)에 그대로 들어간다.
@immutable
class EffectMix {
  const new(this.pieces);

  /// [id] 를 다시 읽는다. 섞은 효과의 id 가 아니거나 모르는 자리·값이면 null (반쪽으로 그리지 않는다).
  static EffectMix? tryParse(String id) {
    if (!id.startsWith(_head)) return null;
    try {
      return fromPieces(jsonDecode(id.substring(_head.length)));
    } on FormatException {
      return null;
    }
  }

  /// 자리 → 조각 묶음(서버가 말을 듣고 고른 것, ADR 0068)을 읽는다. 모르는 자리·값이 있으면 null.
  static EffectMix? fromPieces(Object? pieces) {
    try {
      return EffectMix({
        for (final MapEntry(:key, :value) in (pieces! as Map<String, Object?>).entries)
          MixSlot.values.byName(key): MixPiece.fromJson(value! as Map<String, Object?>),
      });
    } on Object {
      return null;
    }
  }

  /// 판 번호가 이름에 있다: 뜻이 바뀌면 `mix2:`.
  static const _head = 'mix1:';

  final Map<MixSlot, MixPiece> pieces;

  bool get isEmpty => pieces.isEmpty;

  /// 자리 순서가 같아야 같은 내용이 같은 id 가 된다.
  String get id =>
      _head +
      jsonEncode({
        for (final s in MixSlot.values)
          if (pieces[s] case final p?) s.name: p.toJson(),
      });

  /// [piece] 를 놓는다 (null = 뺀다).
  EffectMix put(MixSlot slot, MixPiece? piece) => EffectMix({
    for (final MapEntry(:key, :value) in pieces.entries)
      if (key != slot) key: value,
    slot: ?piece,
  });

  @override
  bool operator ==(Object other) => other is EffectMix && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// 섞은 효과를 앱에 든 효과와 똑같이 다룬다: 미리보기·찍기·저장 판정이 모두 [FaceEffectDef] 하나만 안다.
extension MixCatalog on FaceEffectCatalog {
  /// PRO 조각이 하나라도 있으면 PRO. 조각 하나라도 이 앱에 없는 효과에서 왔으면 null.
  FaceEffectDef? ofMix(EffectMix mix) {
    if (mix.isEmpty) return null;
    var tier = ToolTier.free;
    for (final p in mix.pieces.values) {
      final from = byId(p.from);
      if (from == null) return null;
      if (from.tier == ToolTier.pro) tier = ToolTier.pro;
    }
    return FaceEffectDef(id: mix.id, group: 'mix', glitter: 0, tier: tier, label: '', mix: mix);
  }
}
