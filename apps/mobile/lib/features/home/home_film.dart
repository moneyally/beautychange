import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_photo.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// 내 필름 (ADR 0074): 최근에 고친 사진 여덟 장을 둥근 사진 칸으로 옆으로 나란히, 아래에 날짜. 누르면 이어서 고친다.
/// 아직 없으면 글자 줄 하나 — 누르면 사진을 고르러 간다. (예전 검은 필름 판은 사진이 없을 때 고장처럼 보였다.)
class HomeFilm extends StatelessWidget {
  const new({super.key, required this.projects, required this.onOpen, required this.onStart});

  final List<Project> projects;
  final ValueChanged<Project> onOpen;
  final VoidCallback onStart;

  /// 사진 칸 너비 (3:4).
  static const double _width = BcSize.homeFilmW;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    if (projects.isEmpty) return _Empty(onStart: onStart);
    final shown = projects.take(8).toList();
    final caption = text.labelMedium?.copyWith(fontWeight: FontWeight.w400);
    final line = MediaQuery.textScalerOf(context)
        .scale((caption?.fontSize ?? BcType.label.size) * (caption?.height ?? 1.4));
    return SizedBox(
      height: _width * 4 / 3 + BcSpace.xs + line.ceilToDouble() + 2,
      // 여덟 장뿐이라 한 번에 다 만든다 (옆으로 밀어 끝까지).
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        // 왼쪽은 화면 여백에 맞추고 오른쪽 끝까지 흘러가게.
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl),
        child: Row(
          spacing: BcSpace.sm,
          children: [
            for (final project in shown)
              _cell(
                context,
                project,
                day: DateFormat.MMMd(l.localeName).format(project.updatedAt.toLocal()),
                caption: caption,
                p: p,
              ),
          ],
        ),
      ),
    );
  }

  Widget _cell(
    BuildContext context,
    Project project, {
    required String day,
    required TextStyle? caption,
    required BcPalette p,
  }) {
    return Semantics(
      button: true,
      label: project.name ?? day,
      excludeSemantics: true,
      child: BcPressable(
        child: GestureDetector(
          key: ValueKey('home.film.${project.id}'),
          onTap: () => onOpen(project),
          child: SizedBox(
            width: _width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(BcRadius.lg),
                  child: ColoredBox(
                    color: p.surface,
                    child: SizedBox(
                      width: _width,
                      height: _width * 4 / 3,
                      child: ProjectPhoto(project: project),
                    ),
                  ),
                ),
                const SizedBox(height: BcSpace.xs),
                Text(day, maxLines: 1, overflow: TextOverflow.ellipsis, style: caption),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 아직 한 장도 없을 때: 상자 없는 글자 줄 하나 (사진 아이콘 · 안내 · ›).
class _Empty extends StatelessWidget {
  const new({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        key: const ValueKey('home.film.empty'),
        onTap: onStart,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl, vertical: BcSpace.md),
          child: Row(
            children: [
              Icon(Icons.photo_library_outlined, size: BcSize.toolIcon, color: p.textPrimary),
              const SizedBox(width: BcSpace.md),
              Expanded(
                child: KeepWordsText(
                  AppLocalizations.of(context).homeEmptyProjects,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: p.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// 필름 가장자리 구멍 한 줄.
class FilmHoles extends StatelessWidget {
  const new({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: CustomPaint(
      painter: _HolesPainter(BcTheme.of(context).onCamera.withValues(alpha: 0.22)),
    ),
  );
}

class _HolesPainter extends CustomPainter {
  const new(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const w = 6.0;
    const h = 5.0;
    const gap = 8.0;
    final n = ((size.width - BcSpace.sm * 2 + gap) / (w + gap)).floor();
    final start = (size.width - n * w - (n - 1) * gap) / 2;
    for (var i = 0; i < n; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(start + i * (w + gap), (size.height - h) / 2, w, h),
          const Radius.circular(1.5),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_HolesPainter old) => old.color != color;
}
