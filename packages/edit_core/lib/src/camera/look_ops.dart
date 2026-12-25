import 'package:edit_core/src/model/edit_op.dart';

/// 찍을 때 고른 모양 → 편집 기록 줄들: 필터 한 줄 + 카메라 묶음의 나머지. 찍은 사진·확인 화면 저장·편집기가
/// 모두 이걸 써서 셋이 같은 그림이 된다. 묶음이면 [EditOp.sessionId] 가 같아 되돌리기 한 번에 통째로 풀린다.
List<EditOp> lookOps(
  String filterId,
  int amount,
  Map<String, Map<String, Object?>> ops, {
  required DateTime at,
}) {
  final session = ops.isEmpty ? null : 'camera.${at.microsecondsSinceEpoch}';
  return [
    if (amount > 0)
      EditOp(
        id: 'cam.filter',
        type: 'filter.lut',
        params: {'filter': filterId, 'amount': amount},
        createdAt: at,
        sessionId: session,
      ),
    for (final MapEntry(:key, :value) in ops.entries)
      EditOp(id: 'cam.$key', type: key, params: value, createdAt: at, sessionId: session),
  ];
}
