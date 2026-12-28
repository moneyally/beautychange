import 'dart:typed_data';

/// 편집기를 열 때 사진을 보고 고를 만한 손질 (EDIT_PLUS_PLAN.md 3장). 화면엔 동작 이름만 나간다.
enum Suggestion {
  /// 수평 맞추기 → 돌리기 한 줄 (자동 수평 값).
  level,

  /// 얼굴 밝게 → 부분 보정의 사람 밝기.
  faceLight,

  /// 밝게 → 자동 보정.
  brighten,

  /// 안개 걷기 → 조정의 안개 걷기.
  dehaze,

  /// 원탭 보정 → 얼굴 원탭 보정 기본값.
  beautyAuto,
}

/// 사진 밝기 숫자 (작은 그림 하나로 잰다, sRGB 밝기 0~1).
class PhotoLook {
  const new({
    required this.scene,
    required this.black,
    required this.white,
    this.face,
    this.backdrop,
  });

  /// 사진 전체의 중간 밝기.
  final double scene;

  /// 얼굴 칸의 중간 밝기 (얼굴이 없으면 null).
  final double? face;

  /// 얼굴 칸 밖의 밝은 쪽(75%) 밝기 — 바탕(창·하늘). 가운데값은 몸·옷이 많아 역광을 못 잡는다 (얼굴이 없으면 null).
  final double? backdrop;

  /// 가장 어두운 2% 의 밝기 — 검정이 떠 있으면 크다.
  final double black;

  /// 가장 밝은 2% 의 밝기.
  final double white;

  /// 밝은 곳과 어두운 곳의 차이.
  double get spread => white - black;

  /// 얼굴 칸에 이만큼 안 되는 픽셀이 들면 얼굴을 안 본다.
  static const leastFace = 0.01;

  /// [rgba] ([w]×[h], 8비트 RGBA). [focus] = 얼굴 칸 (0~1). 너무 작으면 null.
  static PhotoLook? of(
    Uint8List rgba,
    int w,
    int h, {
    ({double x, double y, double w, double h})? focus,
  }) {
    final n = w * h;
    if (w < 8 || h < 8 || rgba.length < n * 4) return null;
    final all = List<int>.filled(256, 0);
    final out = List<int>.filled(256, 0);
    final inside = List<int>.filled(256, 0);
    var (nOut, nIn) = (0, 0);
    final fx0 = focus == null ? 0 : (focus.x * w).floor();
    final fy0 = focus == null ? 0 : (focus.y * h).floor();
    final fx1 = focus == null ? 0 : ((focus.x + focus.w) * w).ceil();
    final fy1 = focus == null ? 0 : ((focus.y + focus.h) * h).ceil();
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final l = (0.2126 * rgba[i] + 0.7152 * rgba[i + 1] + 0.0722 * rgba[i + 2]).round().clamp(
          0,
          255,
        );
        all[l]++;
        if (focus != null && x >= fx0 && x < fx1 && y >= fy0 && y < fy1) {
          inside[l]++;
          nIn++;
        } else {
          out[l]++;
          nOut++;
        }
      }
    }
    final hasFace = nIn >= n * leastFace && nOut > 0;
    return PhotoLook(
      scene: _quantile(all, n, 0.5),
      face: hasFace ? _quantile(inside, nIn, 0.5) : null,
      backdrop: hasFace ? _quantile(out, nOut, 0.75) : null,
      black: _quantile(all, n, 0.02),
      white: _quantile(all, n, 0.98),
    );
  }

  static double _quantile(List<int> hist, int n, double q) {
    final want = q * n;
    var acc = 0;
    for (var v = 0; v < 256; v++) {
      acc += hist[v];
      if (acc >= want) return v / 255;
    }
    return 1;
  }
}

/// 제안을 고르는 문턱 (원격 설정 `suggest_*` 에서 온다 — 오탐이 보이면 앱 업데이트 없이 고친다).
typedef SuggestLimits = ({
  double tiltDeg,
  double backlightGap,
  int darkExposure,
  double hazeMid,
  double hazeSpread,
});

/// 고칠 만한 것을 위에서부터 최대 [most] 개 (EDIT_PLUS_PLAN.md 3장 표).
///
/// [tilt] = 자동 수평이 돌리려는 각도(°, 모르면 null), [exposure] = 자동 보정이 정한 노출 값(모르면 null).
/// 얼굴이 어두우면 '얼굴 밝게'만 — 전체를 밝히면 밝은 배경이 날아간다.
List<Suggestion> pickSuggestions({
  required SuggestLimits limits,
  double? tilt,
  PhotoLook? look,
  int? exposure,
  bool hasFace = false,
  int most = 3,
}) {
  final (face, back) = (look?.face, look?.backdrop);
  final backlit = hasFace && face != null && back != null && back - face >= limits.backlightGap;
  return [
    if (tilt != null && tilt.abs() >= limits.tiltDeg) Suggestion.level,
    if (backlit) Suggestion.faceLight,
    if (!backlit && exposure != null && exposure >= limits.darkExposure) Suggestion.brighten,
    // 대비가 낮은데 어둡지 않다 = 뿌옇다. 먼 산 안개처럼 앞쪽이 까만 사진도 있어 검정 끝만으로는 안 본다.
    if (look != null && look.spread <= limits.hazeSpread && look.scene >= limits.hazeMid)
      Suggestion.dehaze,
    if (hasFace) Suggestion.beautyAuto,
  ].take(most).toList();
}
