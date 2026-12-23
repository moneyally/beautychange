import 'dart:io';
import 'dart:math' as math;

import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/live/photo_exif.dart';
import 'package:flutter/painting.dart';

/// 날짜 도장 (overlay.datestamp, docs/design/HIDDEN_TOOLS_PLAN.md 4장): 디카·필름 카메라가 사진 모서리에 찍던 날짜.
///
/// 글꼴 파일 없이 일곱 칸 숫자를 코드로 그린다 (라이선스·용량 0). 자리·크기는 결과 칸 기준이라
/// 미리보기·저장이 같은 모양이다. 날짜는 사진 촬영일([photoDate]) — 오늘 날짜를 쓰면 날마다 그림이 달라진다.
typedef Stamp = ({String style, String corner});

/// 도장 모양 (tools.yaml overlay.datestamp style 선택지와 같은 이름).
const stampStyles = ['digicam', 'film', 'minimal'];

/// 사진의 촬영일: 사진 정보(JPEG·HEIC)의 DateTimeOriginal → 없으면(스크린샷·편집본) 파일이 바뀐 날. 경로마다 한 번만 읽는다.
Future<DateTime> photoDate(String path) => _dates.putIfAbsent(path, () async {
  final file = File(path);
  try {
    final bytes = await file.readAsBytes();
    final exif = PhotoExif.read(bytes);
    final raw =
        exif?.exifIfd['DateTimeOriginal']?.toString() ?? exif?.imageIfd['DateTime']?.toString();
    final d = raw == null ? null : parseExifDate(raw);
    if (d != null) return d;
  } on Object {
    // 못 읽으면 아래 파일 날짜로.
  }
  try {
    return file.lastModifiedSync();
  } on Object {
    return DateTime(2000);
  }
});
final _dates = <String, Future<DateTime>>{};

/// EXIF 날짜 글자 `2026:12:23 14:05:00` → DateTime. 모양이 다르면 null.
DateTime? parseExifDate(String raw) {
  final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2})').firstMatch(raw.trim());
  if (m == null) return null;
  final y = int.parse(m[1]!);
  final mo = int.parse(m[2]!);
  final d = int.parse(m[3]!);
  if (y < 1900 || mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  return DateTime(y, mo, d);
}

/// 도장에 찍히는 글자.
String stampText(DateTime d, String style) {
  String two(int v) => v.toString().padLeft(2, '0');
  final yy = two(d.year % 100);
  return switch (style) {
    'film' => "${two(d.month)} ${two(d.day)} '$yy",
    'minimal' => '${d.year}.${two(d.month)}.${two(d.day)}',
    _ => "'$yy ${two(d.month)} ${two(d.day)}",
  };
}

/// [out] 칸 모서리에 도장을 그린다 (효과 단계 다음, 워터마크 전).
void paintStamp(Canvas canvas, Size out, Stamp s, DateTime date) {
  final long = math.max(out.width, out.height);
  final text = stampText(date, s.style);
  final margin = long * 0.045;
  final right = s.corner != 'bottom_left';
  if (s.style == 'minimal') {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          // 앱에 넣은 글꼴로 — 기기마다 같은 모양으로 저장된다.
          fontFamily: BcFont.family,
          fontWeight: FontWeight.w500,
          fontSize: long * 0.026,
          color: const Color(0xF2FFFFFF),
          letterSpacing: long * 0.002,
          shadows: [Shadow(color: const Color(0x66000000), blurRadius: long * 0.004)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final x = right ? out.width - margin - tp.width : margin;
    tp.paint(canvas, Offset(x, out.height - margin - tp.height));
    tp.dispose();
    return;
  }
  final film = s.style == 'film';
  final h = long * (film ? 0.030 : 0.034);
  final w = h * 0.52;
  final gap = w * 0.34;
  final color = film ? const Color(0xFFFF6A1F) : const Color(0xFFFF8A00);
  final width = _segWidth(text, w, gap);
  final x0 = right ? out.width - margin - width : margin;
  final y0 = out.height - margin - h;
  final glow = Paint()
    ..color = color.withValues(alpha: 0.55)
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.16);
  final ink = Paint()..color = color.withValues(alpha: 0.95);
  final thick = h * (film ? 0.1 : 0.13);
  for (final paint in [glow, ink]) {
    var x = x0;
    for (final ch in text.split('')) {
      _drawChar(canvas, ch, Offset(x, y0), w, h, thick, paint);
      x += _charWidth(ch, w) + gap;
    }
  }
}

double _charWidth(String ch, double w) => switch (ch) {
  ' ' => w * 0.55,
  "'" => w * 0.3,
  _ => w,
};

double _segWidth(String text, double w, double gap) {
  var total = 0.0;
  for (final ch in text.split('')) {
    total += _charWidth(ch, w) + gap;
  }
  return total - gap;
}

/// 일곱 칸: a 위 · b 오른쪽 위 · c 오른쪽 아래 · d 아래 · e 왼쪽 아래 · f 왼쪽 위 · g 가운데.
const _digits = {
  '0': 'abcdef',
  '1': 'bc',
  '2': 'abged',
  '3': 'abgcd',
  '4': 'fgbc',
  '5': 'afgcd',
  '6': 'afgedc',
  '7': 'abc',
  '8': 'abcdefg',
  '9': 'abcdfg',
};

void _drawChar(Canvas canvas, String ch, Offset o, double w, double h, double t, Paint p) {
  if (ch == "'") {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(o.dx + w * 0.05, o.dy, t * 0.9, h * 0.28),
        Radius.circular(t / 2),
      ),
      p,
    );
    return;
  }
  final segs = _digits[ch];
  if (segs == null) return;
  final half = h / 2;
  // 칸 하나 = 양 끝이 뾰족한 육각형 막대 (실제 7세그먼트 표시판 모양).
  void bar(Offset a, Offset b) {
    final d = b - a;
    final len = d.distance;
    final u = d / len;
    final n = Offset(-u.dy, u.dx) * (t / 2);
    final cap = u * (t / 2);
    final s = a + cap * 0.6;
    final e = b - cap * 0.6;
    canvas.drawPath(
      Path()
        ..moveTo(s.dx - cap.dx, s.dy - cap.dy)
        ..lineTo(s.dx + n.dx, s.dy + n.dy)
        ..lineTo(e.dx + n.dx, e.dy + n.dy)
        ..lineTo(e.dx + cap.dx, e.dy + cap.dy)
        ..lineTo(e.dx - n.dx, e.dy - n.dy)
        ..lineTo(s.dx - n.dx, s.dy - n.dy)
        ..close(),
      p,
    );
  }

  // 살짝 기울인 숫자 (디카 표시판처럼).
  Offset at(double x, double y) => o + Offset(x + (h - y) * 0.08, y);
  final l = t / 2;
  final r = w - t / 2;
  final top = t / 2;
  final bot = h - t / 2;
  for (final c in segs.split('')) {
    switch (c) {
      case 'a':
        bar(at(l, top), at(r, top));
      case 'b':
        bar(at(r, top), at(r, half));
      case 'c':
        bar(at(r, half), at(r, bot));
      case 'd':
        bar(at(l, bot), at(r, bot));
      case 'e':
        bar(at(l, half), at(l, bot));
      case 'f':
        bar(at(l, top), at(l, half));
      case 'g':
        bar(at(l, half), at(r, half));
    }
  }
}
