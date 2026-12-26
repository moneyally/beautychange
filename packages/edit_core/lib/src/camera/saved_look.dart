import 'package:meta/meta.dart';

/// 저장한 내 효과 한 벌 (ADR 0059): 색(카메라 묶음이나 필터)과 진하기, 얼굴 효과.
///
/// 값만 담는다 — 사진도 얼굴 정보도 없다. 그래서 나중에 남에게 보내도 된다.
@immutable
class SavedLook {
  const new({
    required this.id,
    required this.name,
    this.look,
    this.amount = 0,
    this.grain = 50,
    this.faceEffect,
  });

  /// 못 읽는 판이면 [FormatException]. 옛 앱이 새 판을 반쪽으로 그리지 않게 한다.
  factory fromJson(Map<String, Object?> json, {required String id, required String name}) {
    if (json['v'] != version) throw FormatException('모르는 판: ${json['v']}');
    return SavedLook(
      id: id,
      name: name,
      look: json['look'] as String?,
      amount: ((json['amount'] as int?) ?? 0).clamp(0, 100),
      grain: ((json['grain'] as int?) ?? 50).clamp(0, 100),
      faceEffect: json['face'] as String?,
    );
  }

  static const version = 1;

  final String id;
  final String name;

  /// 띠 칸 이름 (`camera:<id>` 또는 필터 id). null 이면 색은 원본 그대로.
  final String? look;

  /// 카메라 묶음이면 진하기, 필터면 세기 (0~100).
  final int amount;

  /// 카메라 묶음의 입자 (0~100, 50 = 정해 둔 만큼).
  final int grain;

  /// 얼굴 효과 id. 직접 만든 효과면 조각들이 그대로 든 id (`EffectMix.id`).
  final String? faceEffect;

  /// 담긴 것이 하나도 없으면 저장할 까닭이 없다.
  bool get isEmpty => look == null && faceEffect == null;

  /// 이름만 다르고 내용이 같은가 (같은 것을 두 번 저장하지 않게).
  bool sameAs(SavedLook o) =>
      look == o.look && amount == o.amount && grain == o.grain && faceEffect == o.faceEffect;

  SavedLook copyWith({String? name, int? amount, int? grain, String? faceEffect}) => SavedLook(
    id: id,
    name: name ?? this.name,
    look: look,
    amount: (amount ?? this.amount).clamp(0, 100),
    grain: (grain ?? this.grain).clamp(0, 100),
    faceEffect: faceEffect ?? this.faceEffect,
  );

  Map<String, Object?> toJson() => {
    'v': version,
    'look': ?look,
    'amount': amount,
    'grain': grain,
    'face': ?faceEffect,
  };

  @override
  bool operator ==(Object other) =>
      other is SavedLook && other.id == id && other.name == name && sameAs(other);

  @override
  int get hashCode => Object.hash(id, name, look, amount, grain, faceEffect);
}
