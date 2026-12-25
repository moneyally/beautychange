import 'package:beautychange/core/design/page_width.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_photo.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// 내 필름: 최근에 찍고 고친 사진을 밀착 인화처럼 검은 판에 나란히. 누르면 이어서 고친다.
/// 아직 없으면 빈 필름 칸 — 누르면 사진을 고르러 간다.
class HomeFilm extends StatelessWidget {
  const new({super.key, required this.projects, required this.onOpen, required this.onStart});

  final List<Project> projects;
  final ValueChanged<Project> onOpen;
  final VoidCallback onStart;

  /// 필름 구멍 한 줄 높이.
  static const double _holes = 14;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    if (projects.isEmpty) return _Empty(onStart: onStart);
    return LayoutBuilder(
      builder: (context, box) {
        final columns = isWideWidth(box.maxWidth) ? 8 : 4;
        final shown = projects.take(8).toList();
        final rows = (shown.length / columns).ceil();
        Widget cell(int i) {
          if (i >= shown.length) {
            return ColoredBox(color: p.onCamera.withValues(alpha: 0.1));
          }
          final project = shown[i];
          final day = DateFormat.MMMd(l.localeName).format(project.updatedAt.toLocal());
          return Semantics(
            button: true,
            label: project.name ?? day,
            excludeSemantics: true,
            child: BcPressable(
              child: GestureDetector(
                key: ValueKey('home.film.${project.id}'),
                onTap: () => onOpen(project),
                child: ProjectPhoto(project: project),
              ),
            ),
          );
        }

        final sheet = DecoratedBox(
          decoration: BoxDecoration(
            color: p.camera,
            borderRadius: BorderRadius.circular(BcRadius.lg),
            // 어두운 화면에서도 판이 바탕에 묻히지 않게.
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              for (var r = 0; r < rows; r++) ...[
                const FilmHoles(height: _holes),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.sm),
                  child: Row(
                    spacing: BcSpace.xs,
                    children: [
                      for (var i = 0; i < columns; i++)
                        Expanded(
                          child: AspectRatio(aspectRatio: 3 / 4, child: cell(r * columns + i)),
                        ),
                    ],
                  ),
                ),
              ],
              const FilmHoles(height: _holes),
            ],
          ),
        );
        return sheet;
      },
    );
  }
}

/// 아직 한 장도 없을 때: 밝은 칸 하나 (텅 빈 검은 필름은 고장처럼 보였다).
class _Empty extends StatelessWidget {
  const new({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Semantics(
      button: true,
      child: BcPressable(
        child: Material(
          color: p.surface,
          borderRadius: BorderRadius.circular(BcRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('home.film.empty'),
            onTap: onStart,
            child: Padding(
              padding: const EdgeInsets.all(BcSpace.xl),
              child: Row(
                children: [
                  Icon(
                    Icons.photo_library_outlined,
                    size: BcSize.homeToolIcon,
                    color: p.textPrimary,
                  ),
                  const SizedBox(width: BcSpace.lg),
                  Expanded(
                    child: KeepWordsText(
                      AppLocalizations.of(context).homeEmptyProjects,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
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
