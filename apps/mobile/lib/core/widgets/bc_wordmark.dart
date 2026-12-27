import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/design/wordmark_shapes.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 로고 글자 「뷰티체인지」 (ADR 0074): 명조 글자 모양 + 앞의 작은 로즈 점. 앱 이름이 들어가는 머리에만 쓴다.
/// 글꼴 파일 없이 글자 모양만 그린다 (design/wordmark). 한국어가 아니면 영어 이름.
class BcWordmark extends StatelessWidget {
  const new({super.key, this.height = BcSize.wordmark, this.mark = true});

  /// 글자 높이 (가장 높은 획부터 가장 낮은 획까지).
  final double height;

  /// 앞의 로즈 점.
  final bool mark;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final ko = Localizations.localeOf(context).languageCode == 'ko';
    final path = wordmarkPath(ko ? wordmarkKo : wordmarkEn);
    final b = path.getBounds();
    final scale = height / b.height;
    // 글씨를 크게 써도 로고는 1.3배까지만 (머리 줄이 넘치지 않게).
    final grow = MediaQuery.textScalerOf(context).scale(BcSize.wordmark) / BcSize.wordmark;
    final s = scale * grow.clamp(1.0, 1.3);
    final w = b.width * s;
    return Semantics(
      header: true,
      label: AppLocalizations.of(context).appName,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (mark) ...[
              Container(
                width: BcSize.mark,
                height: BcSize.mark,
                decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: BcSpace.sm),
            ],
            CustomPaint(
              size: Size(w, b.height * s),
              painter: _WordmarkPainter(path, b, s, p.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

final _cache = <String, Path>{};

/// 숫자 줄(design/wordmark/make_wordmark.py)을 모양으로. 한 번 만든 것은 기억한다.
@visibleForTesting
Path wordmarkPath(String data) => _cache.putIfAbsent(data, () {
  final v = data.split(' ').map(double.parse).toList();
  final path = Path();
  var i = 0;
  while (i < v.length) {
    switch (v[i++].toInt()) {
      case 0:
        path.moveTo(v[i], v[i + 1]);
        i += 2;
      case 1:
        path.lineTo(v[i], v[i + 1]);
        i += 2;
      case 2:
        path.quadraticBezierTo(v[i], v[i + 1], v[i + 2], v[i + 3]);
        i += 4;
      case 3:
        path.cubicTo(v[i], v[i + 1], v[i + 2], v[i + 3], v[i + 4], v[i + 5]);
        i += 6;
      default:
        path.close();
    }
  }
  return path;
});

class _WordmarkPainter extends CustomPainter {
  const new(this.path, this.bounds, this.scale, this.color);

  final Path path;
  final Rect bounds;
  final double scale;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(scale)
      ..translate(-bounds.left, -bounds.top)
      ..drawPath(path, Paint()..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(_WordmarkPainter old) =>
      old.path != path || old.scale != scale || old.color != color;
}
