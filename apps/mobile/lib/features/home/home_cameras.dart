import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/camera_labels.g.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_photo.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 홈 맨 위 카메라 카드 줄 (docs/design/CAMERA_REMODEL_PLAN.md ⑤). 누르면 그 카메라로 바로 찍는다.
/// 카드 그림 = 그 카메라로 찍은 내 최근 사진, 아직 없으면 견본 (카메라마다 다른 견본).
class HomeCameras extends StatelessWidget {
  const new({super.key, required this.projects, required this.onTap});

  /// 최근 것부터.
  final List<Project> projects;
  final ValueChanged<CameraDef> onTap;

  static const double _width = 148;
  static const double _height = 176;

  /// [camera] 로 찍은 사진인가: 그 묶음의 도구가 기록에 다 남아 있다 (값은 고쳤어도 그 카메라 사진이다).
  static bool takenWith(Project p, CameraDef camera) {
    final ops = p.stack.active.where((o) => o.sessionId?.startsWith('camera.') ?? false);
    return ops.any((o) => o.type == 'filter.lut' && o.params['filter'] == camera.filterId) &&
        camera.ops.keys.every((id) => ops.any((o) => o.type == id));
  }

  static double heightOf(BuildContext context) {
    final t = Theme.of(context).textTheme;
    double line(TextStyle? s) =>
        MediaQuery.textScalerOf(context).scale(s?.fontSize ?? BcType.caption.size) *
        (s?.height ?? 1.4);
    return _height + BcSpace.sm + (line(t.titleSmall) + line(t.bodySmall)).ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context).textTheme;
    return SizedBox(
      height: heightOf(context),
      child: ListView.separated(
        key: const ValueKey('home.cameras'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        itemCount: builtInCameras.length,
        separatorBuilder: (_, _) => const SizedBox(width: BcSpace.md),
        itemBuilder: (context, i) {
          final camera = builtInCameras[i];
          final mine = projects.where((x) => takenWith(x, camera)).firstOrNull;
          final name = cameraLabel(l, camera.id);
          final note = cameraNote(l, camera.id);
          return SizedBox(
            width: _width,
            child: Semantics(
              button: true,
              label: '$name, $note',
              excludeSemantics: true,
              child: BcPressable(
                child: InkWell(
                  key: ValueKey('home.camera.${camera.id}'),
                  onTap: () => onTap(camera),
                  borderRadius: BorderRadius.circular(BcRadius.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(BcRadius.lg),
                        child: SizedBox(
                          width: _width,
                          height: _height,
                          child: ColoredBox(
                            color: p.surface,
                            child: mine == null
                                ? _CameraSample(camera: camera)
                                : ProjectPhoto(
                                    key: ValueKey('home.camera.mine.${mine.id}'),
                                    project: mine,
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: BcSpace.sm),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.titleSmall,
                      ),
                      Text(
                        note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.bodySmall?.copyWith(color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CameraSample extends ConsumerStatefulWidget {
  const new({required this.camera});

  final CameraDef camera;

  @override
  ConsumerState<_CameraSample> createState() => _CameraSampleState();
}

class _CameraSampleState extends ConsumerState<_CameraSample> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref.read(filterThumbsProvider).ofCamera(widget.camera, sample: widget.camera.sample).then((
        image,
      ) {
        if (mounted && image != null) setState(() => _image = image);
      }, onError: (Object _) {}),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: BcMotion.crossfade,
    child: _image == null
        ? const SizedBox.expand()
        : RawImage(
            image: _image,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          ),
  );
}
