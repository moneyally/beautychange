import 'dart:async';
import 'dart:io';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_thumbs.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 작업 한 장의 그림: 편집한 모습(없으면 원본). 작업 목록·홈의 내 필름·홈 카메라 카드가 같이 쓴다.
class ProjectPhoto extends ConsumerStatefulWidget {
  const new({super.key, required this.project, this.original = false, this.onThumb});

  final Project project;

  /// 길게 누르는 동안 원본을 보여 줄 때.
  final bool original;

  /// 편집한 그림이 있는지 바뀌면 (원본 비교를 켤지 정하는 데 쓴다).
  final ValueChanged<bool>? onThumb;

  @override
  ConsumerState<ProjectPhoto> createState() => _ProjectPhotoState();
}

class _ProjectPhotoState extends ConsumerState<ProjectPhoto> {
  String? _thumb;

  /// 썸네일을 부탁한 계획 해시 (같은 계획을 두 번 부탁하지 않게).
  String? _asked;

  RenderPlan get _plan => projectPlan(
    widget.project,
    registry: ref.read(toolRegistryProvider),
    policy: ref.read(policyContextProvider),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ensureThumb();
  }

  @override
  void didUpdateWidget(covariant ProjectPhoto old) {
    super.didUpdateWidget(old);
    _ensureThumb();
  }

  void _set(String? path) {
    final had = _thumb != null;
    _thumb = path;
    if (had != (path != null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onThumb?.call(_thumb != null);
      });
    }
  }

  /// 편집기에 가려진 동안은 Riverpod 3 가 이 카드의 다시 그리기를 멈춰 둔다(TickerMode 꺼짐) → 편집할 때마다
  /// 그리지 않고, 돌아와서 보일 때 마지막 편집으로 한 번 그린다 (시험: 편집기에 가려진 동안엔 그리지 않고…).
  void _ensureThumb() {
    final plan = _plan;
    final thumbs = ref.read(projectThumbsProvider);
    final cached = thumbs.cached(widget.project.id, plan);
    if (cached != null || plan.steps.isEmpty) {
      _set(cached);
      _asked = plan.hash;
      return;
    }
    if (_asked == plan.hash) return;
    _asked = plan.hash;
    // 편집이 바뀌었는데 새 그림이 아직이면 옛 그림 대신 원본을 보여 준다 (다른 모습을 보여 주지 않게).
    _set(null);
    final hash = plan.hash;
    unawaited(
      thumbs.of(widget.project, plan).then((path) {
        if (!mounted || _asked != hash) return;
        setState(() => _set(path));
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 정책(생년)이 바뀌면 계획도 다시 본다.
    ref
      ..watch(toolRegistryProvider)
      ..watch(policyContextProvider);
    _ensureThumb();
    final thumb = _thumb;
    final shown = widget.original || thumb == null ? widget.project.sourcePath : thumb;
    return AnimatedSwitcher(
      duration: BcMotion.crossfade,
      child: Image.file(
        File(shown),
        key: ValueKey(shown),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: 360,
        errorBuilder: (_, _, _) => ColoredBox(color: BcTheme.of(context).surface),
      ),
    );
  }
}
