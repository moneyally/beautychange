import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// 인물과 배경을 따로 다루는 도구: 배경 흐림 · 부분 보정 (ADR 0051·0079).
/// 색·톤·화장까지 끝난 사진 위, 효과(알갱이·빛 샘) 아래. 사람 지도는 기기 안에서만 만든다.
const blurTool = 'bg.blur';
const regionTool = 'adjust.region';
const Set<String> personTools = {blurTool, regionTool};

/// 부분 보정이 고치는 부분 (tools.yaml adjust.region 값 이름의 앞머리).
enum Region { person, hair, clothes, background }

/// 부분 보정의 값 (tools.yaml 값 이름의 뒷머리). 색상은 옷만.
const regionValues = ['Brightness', 'Contrast', 'Saturation', 'Temperature', 'Hue'];

/// [r] 부분의 [value] 값 이름 (`personBrightness` …).
String regionParam(Region r, String value) => '${r.name}$value';

/// 한 부분을 어떻게 고치나. [light] = 밝기(-1~1, 옛 인물·배경 빛과 같은 식), [matrix] = 대비·채도·색온도·색상 (null = 그대로).
@immutable
class RegionLook {
  const new({this.light = 0, this.matrix});

  static const none = RegionLook();

  final double light;
  final List<double>? matrix;

  bool get isNone => light == 0 && matrix == null;

  @override
  bool operator ==(Object other) =>
      other is RegionLook &&
      other.light == light &&
      (other.matrix == null) == (matrix == null) &&
      (matrix == null || _same(other.matrix!, matrix!));

  @override
  int get hashCode => Object.hash(light, matrix == null ? null : Object.hashAll(matrix!));
}

bool _same(List<double> a, List<double> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

@immutable
class Depth {
  const new({
    this.blur = 0,
    this.person = RegionLook.none,
    this.hair = RegionLook.none,
    this.clothes = RegionLook.none,
    this.background = RegionLook.none,
  });

  static const none = Depth();

  /// 0~1.
  final double blur;

  final RegionLook person;

  /// 머리·옷은 사람 지도 그림의 초록·파랑 칸에 담긴 지도로 (region_mask.dart `regionMaskOf`).
  final RegionLook hair;
  final RegionLook clothes;
  final RegionLook background;

  bool get isNone =>
      blur == 0 && person.isNone && hair.isNone && clothes.isNone && background.isNone;

  @override
  bool operator ==(Object other) =>
      other is Depth &&
      other.blur == blur &&
      other.person == person &&
      other.hair == hair &&
      other.clothes == clothes &&
      other.background == background;

  @override
  int get hashCode => Object.hash(blur, person, hair, clothes, background);
}

/// 사람 지도 [mask](불투명, 빨강 = 사람 · 초록 = 머리 · 파랑 = 옷, region_mask.dart `regionMaskOf`)의 [channel] 칸(0 빨강 · 1 초록 · 2 파랑)을
/// 한 가지 색의 비치는 그림으로: 알파 = 지도 값. 머리·옷 지도가 없는 사람 지도는 회색이라 빨강 칸 = 사람.
Paint personPaint({
  Color color = const Color(0xFFFFFFFF),
  BlendMode mode = BlendMode.srcOver,
  int channel = 0,
}) => Paint()
  ..filterQuality = FilterQuality.medium
  ..blendMode = mode
  ..colorFilter = ColorFilter.matrix([
    0, 0, 0, 0, color.r * 255, //
    0, 0, 0, 0, color.g * 255, //
    0, 0, 0, 0, color.b * 255, //
    if (channel == 0) 1 else 0, if (channel == 1) 1 else 0, if (channel == 2) 1 else 0, 0, 0, //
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
  _paintLight(canvas, size, d, photo, mask);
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
    _paintLight(c, size, d, photo, mask);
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

/// 부분 보정: 먼저 색(대비·채도·색온도·색상)을 그 부분에만, 그다음 밝기.
/// 밝기는 회색을 '겹쳐 진하게'로 섞는다. 어두운 쪽은 몇 배로 밝아지고 밝은 쪽은 흰색에 닿기 전에 눌려서,
/// 검은 머리가 뿌옇게 뜨거나 흰 옷이 날아가지 않는다. 가운데 회색(0.5) = 그대로.
void _paintLight(
  Canvas canvas,
  Size size,
  Depth d,
  void Function(Canvas canvas) photo,
  void Function(Canvas canvas, Paint paint) mask,
) {
  final area = Offset.zero & size;
  final layer = Paint()..blendMode = BlendMode.overlay;
  Color gray(double v) {
    final g = 0.5 + v * _lightMax / 2;
    return Color.from(alpha: 1, red: g, green: g, blue: g);
  }

  // 사람 → 머리·옷(사람 안의 부분) → 배경 차례. 배경은 사람 지도를 거꾸로 (빨강 칸의 바깥).
  final parts = [
    (d.person, 0, BlendMode.dstIn),
    (d.hair, 1, BlendMode.dstIn),
    (d.clothes, 2, BlendMode.dstIn),
    (d.background, 0, BlendMode.dstOut),
  ];
  for (final (look, channel, keep) in parts) {
    if (look.matrix case final m?) {
      canvas
        ..saveLayer(area, Paint())
        ..saveLayer(area, Paint()..colorFilter = ColorFilter.matrix(m));
      photo(canvas);
      canvas.restore();
      mask(canvas, personPaint(mode: keep, channel: channel));
      canvas.restore();
    }
  }
  for (final (look, channel, keep) in parts) {
    if (look.light == 0) continue;
    canvas.saveLayer(area, layer);
    if (keep == BlendMode.dstIn) {
      mask(canvas, personPaint(color: gray(look.light), channel: channel));
    } else {
      canvas.drawRect(area, Paint()..color = gray(look.light));
      mask(canvas, personPaint(mode: BlendMode.dstOut, channel: channel));
    }
    canvas.restore();
  }
}

/// 막대 끝에서 어두운 쪽이 몇 배까지 움직이나 (0.5 = 1.5배 / 절반).
const _lightMax = 0.5;
