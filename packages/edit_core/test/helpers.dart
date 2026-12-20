import 'package:edit_core/edit_core.dart';

final t0 = DateTime.utc(2026, 12, 20);
var _seq = 0;

/// 테스트용 op. id 는 자동으로 붙는다.
EditOp op(
  String type, [
  Map<String, Object?> params = const {},
  OpTarget target = OpTarget.none,
  String? session,
  String? result,
]) => EditOp(
  id: 'op${_seq++}',
  type: type,
  params: params,
  target: target,
  sessionId: session,
  resultRef: result,
  createdAt: t0,
);

const face0 = OpTarget(faceId: 0);
const face1 = OpTarget(faceId: 1);

EditStack stackOf(List<EditOp> ops) => ops.fold(EditStack.empty, (s, o) => s.apply(o));
