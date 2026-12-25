import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:edit_core/edit_core.dart';
import 'package:material_ui/material_ui.dart';

/// 콜라주 그리기 (ADR 0049). 미리보기와 저장이 이 함수들만 쓴다 — 보이던 그대로 저장된다.

Color collageColor(String hex) => Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

Rect collageRect(CollageBox b) => Rect.fromLTWH(b.left, b.top, b.width, b.height);

/// 칸 [box] 에 사진 [image] 를 놓는다 (자르기는 부르는 쪽).
void paintCollagePhoto(Canvas canvas, Rect box, CollagePhoto p, ui.Image image) {
  final b = p.within(box.width, box.height, image.width / image.height);
  final center = Offset(box.left + b.left + b.width / 2, box.top + b.top + b.height / 2);
  final size = p.turns.isOdd ? Size(b.height, b.width) : Size(b.width, b.height);
  canvas
    ..save()
    ..translate(center.dx, center.dy);
  if (p.flip) canvas.scale(-1, 1);
  canvas
    ..rotate(p.turns * math.pi / 2)
    ..drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(center: Offset.zero, width: size.width, height: size.height),
      Paint()..filterQuality = FilterQuality.medium,
    )
    ..restore();
}

/// 종이 바탕 + 칸마다 [cell] + 네컷 아래 글자.
void paintCollage(
  Canvas canvas,
  Size size,
  Collage c,
  void Function(Canvas canvas, Rect box, int index) cell,
) {
  canvas.drawRect(Offset.zero & size, Paint()..color = collageColor(c.paper));
  for (final (i, b) in c.boxes(size.width, size.height).indexed) {
    final r = collageRect(b);
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(r, Radius.circular(c.cornerOf(b))));
    cell(canvas, r, i);
    canvas.restore();
  }
  _paintFooter(canvas, size, c);
}

/// 네컷 아래 글자 글꼴 (꾸미기 글꼴 목록 decor.yaml 의 serif).
final DecorFont _footerFont = builtInDecorFonts.firstWhere((f) => f.id == 'serif');

void _paintFooter(Canvas canvas, Size size, Collage c) {
  final foot = c.footerBox(size.width, size.height);
  if (foot == null || c.footer.trim().isEmpty) return;
  final dark = collageColor(c.paper).computeLuminance() > 0.4;
  TextPainter at(double fontSize) => TextPainter(
    text: TextSpan(
      text: c.footer.trim(),
      style: TextStyle(
        fontFamily: _footerFont.family,
        fontWeight: FontWeight.values.firstWhere((w) => w.value == _footerFont.weight),
        fontSize: fontSize,
        letterSpacing: fontSize * 0.06,
        color: dark ? const Color(0xFF111114) : const Color(0xFFFFFFFF),
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  var tp = at(foot.height * 0.24);
  if (tp.width > foot.width) {
    // 긴 글은 줄을 바꾸지 않고 작게.
    final small = tp.text!.style!.fontSize! * foot.width / tp.width * 0.98;
    tp.dispose();
    tp = at(small);
  }
  tp
    ..paint(
      canvas,
      Offset(foot.left + (foot.width - tp.width) / 2, foot.top + (foot.height - tp.height) / 2),
    )
    ..dispose();
}
