import 'package:meta/meta.dart';

/// 연령 구간. 스토어 연령 신호나 출생연도에서 정한다. 원본 연령 값은 저장하지 않는다.
enum AgeBand { under14, age14to17, adult, unknown }

/// 렌더·도구 노출 정책 판정에 쓰는 사용자 상황.
@immutable
class PolicyContext {
  const new({this.ageBand = AgeBand.unknown, this.glassesFaceIds = const {}});

  static const standard = PolicyContext();

  final AgeBand ageBand;

  /// 안경이 감지된 얼굴 id.
  final Set<int> glassesFaceIds;

  /// 만 14세 미만 보호 정책 대상 (설계서 3.1, 16.3).
  bool get isUnder14 => ageBand == AgeBand.under14;
}
