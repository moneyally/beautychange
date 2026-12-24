import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:material_ui/material_ui.dart';

/// 휘기 셰이더 (shaders/live_warp.frag). 한 번만 읽는다. 못 읽으면 null (얼굴형은 그리지 않고 나머지는 그대로).
Future<ui.FragmentProgram?> liveWarpProgram() =>
    _warpProgram ??= ui.FragmentProgram.fromAsset('shaders/live_warp.frag')
        .then<ui.FragmentProgram?>((p) => p, onError: (Object _) => null);
Future<ui.FragmentProgram?>? _warpProgram;

/// 한 얼굴의 휘기를 셰이더 값으로 (셰이더 uniform 순서 그대로). 남는 칸은 0 = 없음.
List<double> warpUniforms(Size size, FaceWarps w) {
  final out = <double>[size.width, size.height];
  for (var i = 0; i < maxTranslateWarps; i++) {
    if (i < w.moves.length) {
      final m = w.moves[i];
      out.addAll([m.c.dx, m.c.dy, m.d.dx, m.d.dy]);
    } else {
      out.addAll([0, 0, 0, 0]);
    }
  }
  // 반경 16개 = vec4 네 개.
  for (var i = 0; i < maxTranslateWarps; i++) {
    out.add(i < w.moves.length ? w.moves[i].r : 0);
  }
  for (var i = 0; i < maxScaleWarps; i++) {
    if (i < w.scales.length) {
      final s = w.scales[i];
      out.addAll([s.c.dx, s.c.dy, s.a, s.r]);
    } else {
      out.addAll([0, 0, 0, 0]);
    }
  }
  // 윤곽 감쇠 (옮기기가 같이 쓰는 하나).
  final m = w.mask;
  if (m == null) {
    out.addAll(List.filled(12, 0));
  } else {
    final f = m.frame;
    out.addAll([
      f.c.dx,
      f.c.dy,
      f.ax.dx,
      f.ax.dy,
      f.down.dx,
      f.down.dy,
      m.a,
      m.b,
      m.margin,
      1,
      0,
      0,
    ]);
  }
  // 세로 띠 (턱·중안부·인중·이마).
  for (var i = 0; i < maxBandWarps; i++) {
    if (i >= w.bands.length) {
      out.addAll(List.filled(16, 0));
      continue;
    }
    final b = w.bands[i];
    final f = b.frame;
    out.addAll([
      f.c.dx, f.c.dy, f.ax.dx, f.ax.dy, //
      f.down.dx, f.down.dy, b.from, b.to,
      b.d, b.x0, b.x1, b.tail0,
      b.tail1, 1, 0, 0,
    ]);
  }
  // 부위 (코·입·눈·눈썹).
  for (var i = 0; i < maxPatchWarps; i++) {
    if (i >= w.patches.length) {
      out.addAll(List.filled(12, 0));
      continue;
    }
    final q = w.patches[i];
    final f = q.frame;
    // 아래 축은 가로 축에 수직이라 방향(±1)만 보낸다.
    final flip = f.ax.dx * f.down.dy - f.ax.dy * f.down.dx >= 0 ? 1.0 : -1.0;
    out.addAll([
      f.c.dx, f.c.dy, q.rx, q.ry, //
      q.d.dx, q.d.dy, q.sx, q.sy,
      q.turn, f.ax.dx, f.ax.dy, flip,
    ]);
  }
  return out;
}

/// 사진에 한 번에 휘는 얼굴 수 상한 (큰 얼굴부터). 얼굴마다 셰이더를 한 번씩 돈다.
/// 얼굴 찾기 상한(mlkit_face_locator.dart maxFaces)과 같게 — 고른 얼굴이 작다고 빠지지 않게.
const maxWarpFaces = 8;

/// 큰 얼굴부터 [maxWarpFaces] 개.
List<FaceGeometry> warpFaces(List<FaceGeometry> faces) {
  double area(FaceGeometry f) {
    var x0 = double.infinity;
    var x1 = -double.infinity;
    var y0 = double.infinity;
    var y1 = -double.infinity;
    for (final p in f.oval) {
      if (p.dx < x0) x0 = p.dx;
      if (p.dx > x1) x1 = p.dx;
      if (p.dy < y0) y0 = p.dy;
      if (p.dy > y1) y1 = p.dy;
    }
    return (x1 - x0) * (y1 - y0);
  }

  final usable = [
    for (final f in faces)
      if (f.usable) f,
  ]..sort((a, b) => area(b).compareTo(area(a)));
  return usable.take(maxWarpFaces).toList();
}

/// 휘기가 실제로 생기는가 (얼굴이 있고 값이 0 이 아님).
/// [own] = 얼굴마다 따로 정한 얼굴형 (ADR 0037).
bool hasWarp(List<FaceGeometry> faces, Reshape v, {Own<Reshape> own = const Own()}) =>
    faces.any((f) => f.usable && own.of(f, v) != noReshape);

void _paintPass(Canvas canvas, ui.FragmentProgram program, ui.Image image, List<double> uniforms) {
  final shader = program.fragmentShader();
  for (var i = 0; i < uniforms.length; i++) {
    shader.setFloat(i, uniforms[i]);
  }
  // 휜 곳이 계단처럼 안 보이게 이웃 픽셀을 섞어 읽는다 (기본값 none = 가장 가까운 픽셀).
  shader.setImageSampler(0, image, filterQuality: FilterQuality.low);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    Paint()..shader = shader,
  );
  shader.dispose();
}

ui.Picture _pass(ui.FragmentProgram program, ui.Image image, FaceGeometry face, Reshape v) {
  final size = Size(image.width.toDouble(), image.height.toDouble());
  return _passWarps(program, image, faceWarps(face, v, size));
}

ui.Picture _passWarps(ui.FragmentProgram program, ui.Image image, FaceWarps w) {
  final size = Size(image.width.toDouble(), image.height.toDouble());
  final rec = ui.PictureRecorder();
  _paintPass(Canvas(rec), program, image, warpUniforms(size, w));
  return rec.endRecording();
}

/// 휘기 목록 그대로 한 번 (셰이더 칸 시험용 — 얼굴 없이 칸마다 값을 넣어 본다).
Future<ui.Image> warpPassForTest(ui.FragmentProgram program, ui.Image image, FaceWarps w) async {
  final pic = _passWarps(program, image, w);
  final out = await pic.toImage(image.width, image.height);
  pic.dispose();
  return out;
}

/// 미리보기용: 얼굴마다 한 번씩 바로(sync) 휜다. 휠 게 없으면 같은 그림을 그대로 돌려준다(새로 안 만듦).
/// 새로 만든 그림은 부른 쪽이 dispose 한다 (`identical(result, image)` 이면 만든 것 아님).
ui.Image warpImageSync(
  ui.FragmentProgram program,
  ui.Image image,
  List<FaceGeometry> faces,
  Reshape v, {
  Own<Reshape> own = const Own(),
}) {
  if (!hasWarp(faces, v, own: own)) return image;
  var cur = image;
  for (final f in warpFaces(faces)) {
    final mine = own.of(f, v);
    if (mine == noReshape) continue;
    final pic = _pass(program, cur, f, mine);
    final next = pic.toImageSync(image.width, image.height);
    pic.dispose();
    if (!identical(cur, image)) cur.dispose();
    cur = next;
  }
  return cur;
}

/// 저장용: 다 그려질 때까지 기다린다.
Future<ui.Image> warpImage(
  ui.FragmentProgram program,
  ui.Image image,
  List<FaceGeometry> faces,
  Reshape v, {
  Own<Reshape> own = const Own(),
}) async {
  if (!hasWarp(faces, v, own: own)) return image;
  var cur = image;
  for (final f in warpFaces(faces)) {
    final mine = own.of(f, v);
    if (mine == noReshape) continue;
    final pic = _pass(program, cur, f, mine);
    final next = await pic.toImage(image.width, image.height);
    pic.dispose();
    if (!identical(cur, image)) cur.dispose();
    cur = next;
  }
  return cur;
}
