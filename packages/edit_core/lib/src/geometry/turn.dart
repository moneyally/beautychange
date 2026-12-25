import 'dart:math' as math;

/// 돌리기 각도(0~360, 0.1° 단위) = 90° 씩 돌린 횟수 + 조금 기울인 만큼(−45~45).
///
/// 저장 값은 하나(`edit.rotate.angle`)지만 뜻은 둘이다: 90° 는 가로세로가 바뀌고, 기울이기는 칸을 그대로 두고
/// 빈 모서리가 안 보이게 살짝 키운다.
({int quarter, double tilt}) splitAngle(num angle) {
  final a = _tenth(angle.toDouble() % 360);
  final q = (a / 90).round();
  return (quarter: q % 4, tilt: _tenth(a - q * 90));
}

/// [splitAngle] 의 거꾸로. 딱 떨어지면 정수로 돌려준다 (저장 값이 90, 90.0 두 가지가 되지 않게).
num joinAngle(int quarter, double tilt) => cleanAngle(quarter * 90 + tilt);

/// 저장할 각도: 0 이상 360 미만, 0.1° 단위, 딱 떨어지면 정수.
num cleanAngle(num angle) {
  if (!angle.isFinite) return 0;
  final a = _tenth(angle.toDouble() % 360) % 360;
  return a == a.roundToDouble() ? a.round() : a;
}

/// 기울인 그림이 [w]×[h] 칸을 빈 모서리 없이 채우려면 몇 배로 키워야 하는가.
double tiltCover(double w, double h, double tilt) {
  if (tilt == 0 || w <= 0 || h <= 0) return 1;
  final rad = tilt.abs() * math.pi / 180;
  return math.cos(rad) + math.sin(rad) * math.max(w / h, h / w);
}

/// 막대로 기울일 수 있는 끝. 45° 에 닿으면 90° 돌린 것과 헷갈려서 그 앞에서 멈춘다.
const maxTilt = 40.0;

double _tenth(double v) => (v * 10).round() / 10;
