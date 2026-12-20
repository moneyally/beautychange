import 'package:meta/meta.dart';

/// 도구가 작용하는 대상. 얼굴 도구는 faceId, 영역 도구는 maskRef 를 쓴다.
@immutable
class OpTarget {
  const new({this.faceId, this.maskRef});

  factory fromJson(Map<String, Object?> json) =>
      OpTarget(faceId: json['faceId'] as int?, maskRef: json['maskRef'] as String?);

  static const none = OpTarget();

  final int? faceId;
  final String? maskRef;

  /// 마지막 값 적용(last-wins) 판정에 쓰는 키.
  String get key => '${faceId ?? '-'}|${maskRef ?? '-'}';

  Map<String, Object?> toJson() => {
    if (faceId != null) 'faceId': faceId,
    if (maskRef != null) 'maskRef': maskRef,
  };

  @override
  bool operator ==(Object other) =>
      other is OpTarget && other.faceId == faceId && other.maskRef == maskRef;

  @override
  int get hashCode => Object.hash(faceId, maskRef);
}

/// 도구 1회 적용. 값만 담고 픽셀은 담지 않는다.
@immutable
class EditOp {
  const new({
    required this.id,
    required this.type,
    required this.createdAt,
    this.params = const {},
    this.target = OpTarget.none,
    this.enabled = true,
    this.sessionId,
    this.resultRef,
  });

  factory fromJson(Map<String, Object?> json) => EditOp(
    id: json['id']! as String,
    type: json['type']! as String,
    params: Map<String, Object?>.from(json['params'] as Map? ?? const {}),
    target: OpTarget.fromJson(Map<String, Object?>.from(json['target'] as Map? ?? const {})),
    enabled: json['enabled'] as bool? ?? true,
    sessionId: json['sessionId'] as String?,
    resultRef: json['resultRef'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(json['createdAt']! as int, isUtc: true),
  );

  final String id;

  /// ssot/tools.yaml 의 도구 id (예: skin.smooth).
  final String type;
  final Map<String, Object?> params;
  final OpTarget target;

  /// false 면 기록에는 남지만 그리지 않는다 (편집 기록의 '이 단계 끄고 보기').
  final bool enabled;

  /// 슬라이더를 끌고 있는 동안처럼 한 번의 조작을 묶는 id. 같은 세션의 연속 op 는 하나로 합친다.
  final String? sessionId;

  /// cloud 도구의 결과 이미지(GeneratedAsset id). 결과가 있어야 기준 이미지가 된다.
  final String? resultRef;
  final DateTime createdAt;

  EditOp copyWith({
    Map<String, Object?>? params,
    bool? enabled,
    String? resultRef,
    OpTarget? target,
  }) => EditOp(
    id: id,
    type: type,
    params: params ?? this.params,
    target: target ?? this.target,
    enabled: enabled ?? this.enabled,
    sessionId: sessionId,
    resultRef: resultRef ?? this.resultRef,
    createdAt: createdAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type,
    if (params.isNotEmpty) 'params': params,
    if (target != OpTarget.none) 'target': target.toJson(),
    if (!enabled) 'enabled': false,
    if (sessionId != null) 'sessionId': sessionId,
    if (resultRef != null) 'resultRef': resultRef,
    'createdAt': createdAt.toUtc().millisecondsSinceEpoch,
  };
}
