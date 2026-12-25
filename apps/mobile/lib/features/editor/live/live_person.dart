import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// 인물과 배경을 따로 다루는 도구: 배경 흐림 · 인물/배경 밝기 (ADR 0051).
/// 색·톤·화장까지 끝난 사진 위, 효과(알갱이·빛 샘) 아래. 사람 지도는 기기 안에서만 만든다.
const blurTool = 'bg.blur';
const lightTool = 'light.split';
const Set<String> personTools = {blurTool, lightTool};

@immutable
class Depth {
  const new({this.blur = 0, this.subject = 0, this.background = 0});

  factory of({Map<String, Object?>? blur, Map<String, Object?>? light}) {
    double v(Map<String, Object?>? m, String k, double by) => ((m?[k] as num?) ?? 0) / by;
    return Depth(
      blur: v(blur, 'amount', 100).clamp(0.0, 1.0),
      subject: v(light, 'subject', 50).clamp(-1.0, 1.0),
      background: v(light, 'background', 50).clamp(-1.0, 1.0),
    );
  }

  static const none = Depth();

  /// 0~1.
  final double blur;

  /// -1~1.
  final double subject;
  final double background;

  bool get isNone => blur == 0 && subject == 0 && background == 0;

  @override
  bool operator ==(Object other) =>
      other is Depth &&
      other.blur == blur &&
      other.subject == subject &&
      other.background == background;

  @override
  int get hashCode => Object.hash(blur, subject, background);
}

/// 사람 지도 [mask](불투명 회색, 밝을수록 사람)를 한 가지 색의 비치는 그림으로: 알파 = 지도 값.
Paint personPaint({Color color = const Color(0xFFFFFFFF), BlendMode mode = BlendMode.srcOver}) =>
    Paint()
      ..filterQuality = FilterQuality.medium
      ..blendMode = mode
      ..colorFilter = ColorFilter.matrix([
        0, 0, 0, 0, color.r * 255, //
        0, 0, 0, 0, color.g * 255, //
        0, 0, 0, 0, color.b * 255, //
        1, 0, 0, 0, 0, //
      ]);

/// 배경 흐림의 번짐 크기 (긴 변 대비).
double depthSigma(double blur) => 0.003 + 0.017 * blur;

/// 흐린 배경을 만들 그림의 긴 변 상한. 흐린 그림이라 커 봐야 티가 안 난다.
const _softLongEdge = 900.0;

/// [canvas] 에 이미 그려진 사진([photo] 로 다시 그릴 수 있다) 위에 인물·배경 단계를 얹는다 (미리보기·저장 공통).
/// [mask] = 사람 지도를 사진과 같은 자리에 주어진 칠로 그리는 함수.
void paintDepth(
  Canvas canvas,
  Size size,
  Depth d, {
  required void Function(Canvas canvas) photo,
  required void Function(Canvas canvas, Paint paint) mask,
}) {
  if (d.isNone) return;
  _paintLight(canvas, size, d, mask);
  if (d.blur <= 0) return;
  final area = Offset.zero & size;
  final long = size.longestSide;
  final k = math.min(1, _softLongEdge / long).toDouble();
  final (w, h) = (math.max(1, (size.width * k).round()), math.max(1, (size.height * k).round()));
  final small = Offset.zero & Size(w.toDouble(), h.toDouble());

  ui.Image shrink(void Function(Canvas c) draw) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(w / size.width, h / size.height);
    draw(c);
    final pic = rec.endRecording();
    final image = pic.toImageSync(w, h);
    pic.dispose();
    return image;
  }

  // 사람을 도려낸 배경만 흐린다 → 사람 색이 배경으로 번져 나오는 후광이 안 생긴다.
  final cut = shrink((c) {
    c.saveLayer(area, Paint());
    photo(c);
    _paintLight(c, size, d, mask);
    mask(c, personPaint(mode: BlendMode.dstOut));
    c.restore();
  });
  final sigma = long * k * depthSigma(d.blur);
  final rec = ui.PictureRecorder();
  Canvas(rec).drawImage(
    cut,
    Offset.zero,
    Paint()
      ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
  );
  final pic = rec.endRecording();
  final soft = pic.toImageSync(w, h);
  pic.dispose();
  canvas.saveLayer(area, Paint());
  // 도려낸 자리 둘레는 흐리면서 옅어졌다. 같은 그림을 겹쳐 다시 꽉 채운다 (색은 그대로, 옅은 것만 진해진다).
  for (var i = 0; i < 5; i++) {
    canvas.drawImageRect(soft, small, area, Paint()..filterQuality = FilterQuality.medium);
  }
  mask(canvas, personPaint(mode: BlendMode.dstOut));
  canvas.restore();
  cut.dispose();
  soft.dispose();
}

/// 인물·배경 밝기: 회색을 '겹쳐 진하게'로 섞는다. 어두운 쪽은 몇 배로 밝아지고 밝은 쪽은 흰색에 닿기 전에 눌려서,
/// 검은 머리가 뿌옇게 뜨거나 흰 옷이 날아가지 않는다. 가운데 회색(0.5) = 그대로.
void _paintLight(
  Canvas canvas,
  Size size,
  Depth d,
  void Function(Canvas canvas, Paint paint) mask,
) {
  final area = Offset.zero & size;
  final layer = Paint()..blendMode = BlendMode.overlay;
  Color gray(double v) {
    final g = 0.5 + v * _lightMax / 2;
    return Color.from(alpha: 1, red: g, green: g, blue: g);
  }

  if (d.subject != 0) {
    canvas.saveLayer(area, layer);
    mask(canvas, personPaint(color: gray(d.subject)));
    canvas.restore();
  }
  if (d.background != 0) {
    canvas
      ..saveLayer(area, layer)
      ..drawRect(area, Paint()..color = gray(d.background));
    mask(canvas, personPaint(mode: BlendMode.dstOut));
    canvas.restore();
  }
}

/// 막대 끝에서 어두운 쪽이 몇 배까지 움직이나 (0.5 = 1.5배 / 절반).
const _lightMax = 0.5;
