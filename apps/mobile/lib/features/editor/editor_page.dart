import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/core/widgets/saved_sheet.dart';
import 'package:beautychange/core/widgets/side_fade.dart';
import 'package:beautychange/features/editor/bend_frame.dart';
import 'package:beautychange/features/editor/color_panels.dart';
import 'package:beautychange/features/editor/crop_frame.dart';
import 'package:beautychange/features/editor/decor_panels.dart';
import 'package:beautychange/features/editor/decor_stage.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/editor_tabs.dart';
import 'package:beautychange/features/editor/face_picker.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/live/live_look.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/editor/live/live_person.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/editor/live/push_layer.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/editor/param_icons.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/editor/region_panel.dart';
import 'package:beautychange/features/editor/rotate_panel.dart';
import 'package:beautychange/features/editor/swatch_row.dart';
import 'package:beautychange/features/editor/tool_icons.dart';
import 'package:beautychange/features/editor/zoom_stage.dart';
import 'package:beautychange/features/presets/preset_bar.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 사진 편집 화면 (설계서 5장·7장).
///
/// 위: 미리보기 (길게 누르면 원본). 아래: 카테고리 → 도구 → 값 조절 → 적용/취소.
/// 적용할 때마다 프로젝트에 자동 저장하고, '저장하기'는 사진 파일을 내보낸다.
class EditorPage extends ConsumerWidget {
  const new({
    super.key,
    this.sourcePath,
    this.projectId,
    this.category,
    this.rotateTurns = 0,
    this.filterId,
    this.filterAmount,
    this.opsJson,
    this.openTool,
  });

  final String? sourcePath;
  final String? projectId;
  final ToolCategory? category;
  final int rotateTurns;
  final String? filterId;
  final int? filterAmount;
  final String? opsJson;
  final String? openTool;

  EditorArgs get _args => EditorArgs(
    sourcePath: sourcePath,
    projectId: projectId,
    category: category,
    rotateTurns: rotateTurns,
    filterId: filterId,
    filterAmount: filterAmount,
    opsJson: opsJson,
    openTool: openTool,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final provider = editorControllerProvider(_args);
    final s = ref.watch(provider);
    final c = ref.read(provider.notifier);
    // 얼굴형·메이크업 묶음으로 열었는데 얼굴을 못 찾았으면 한 번 알린다 (도구는 숨고 다른 묶음이 보인다 — 말없이 바뀌지 않게).
    ref.listen(provider.select((st) => st.faces), (before, after) {
      if (before == null &&
          after != null &&
          (category == ToolCategory.reshape || category == ToolCategory.makeup) &&
          c.liveOnly &&
          !c.hasFace) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.editorNoFaceToast)));
      }
    });

    if (s.status == EditorStatus.empty) return const _PickPhoto();

    return BackGuard(
      // 온보딩에서 context.go 로 바로 들어오면 밑에 화면이 없다. 그때 뒤로 가기가 앱을 끄지 않게
      // 직접 받아서 홈으로 보낸다.
      canPop: s.draft == null && context.canPop(),
      onBack: () {
        if (s.draft != null) {
          unawaited(_back(context, c));
        } else {
          _leave(context);
        }
      },
      child: Scaffold(
        appBar: BcTopBar(
          close: true,
          closeTooltip: l.commonClose,
          onClose: () => unawaited(_close(context, c)),
          fade: false,
          actions: [
            BcButtonPair(
              children: [
                IconButton(
                  tooltip: l.editorUndo,
                  onPressed: s.stack.canUndo && s.draft == null ? () => unawaited(c.undo()) : null,
                  icon: const Icon(Icons.undo),
                ),
                IconButton(
                  tooltip: l.editorRedo,
                  onPressed: s.stack.canRedo && s.draft == null ? () => unawaited(c.redo()) : null,
                  icon: const Icon(Icons.redo),
                ),
              ],
            ),
            BcSaveButton(
              key: const ValueKey('editor.save'),
              label: l.commonSave,
              busy: s.save == SaveStatus.saving,
              busyLabel: l.exportSaving,
              onPressed: s.status == EditorStatus.ready
                  ? () => unawaited(_save(context, ref))
                  : null,
            ),
          ],
        ),
        body: switch (s.status) {
          EditorStatus.loading => const Center(child: CircularProgressIndicator()),
          EditorStatus.failed => _Failed(error: s.error, onRetry: () => ref.invalidate(provider)),
          EditorStatus.ready || EditorStatus.empty => Column(
            children: [
              Expanded(
                child: _PreviewArea(state: s, controller: c),
              ),
              _Notices(state: s, controller: c),
              // 도구 목록 ↔ 값 조절판: 아래에서 올라오며 바뀐다 (설계서 7장).
              // 도구 판의 글씨는 1.3배까지만 — 더 커지면 작은 폰에서 고칠 사진이 안 보인다.
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : BcMotion.sheet,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  // 넓은 화면에서도 조절판은 폰 폭으로 가운데에 (슬라이더가 끝없이 길어지지 않게).
                  layoutBuilder: (current, previous) => Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: BcSize.contentMax),
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        children: [...previous, ?current],
                      ),
                    ),
                  ),
                  child: s.draft != null && c.inDeck
                      // 묶음 화면은 도구를 바꿔도 같은 판 (판 전체가 다시 들어오지 않게).
                      ? KeyedSubtree(
                          key: ValueKey('deck.${s.draft!.tool.category.name}'),
                          child: _DeckPanel(state: s, draft: s.draft!, controller: c),
                        )
                      : s.draft != null
                      ? KeyedSubtree(
                          key: ValueKey('panel.${s.draft!.tool.id}'),
                          child: _ToolPanel(state: s, draft: s.draft!, controller: c),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('picker'),
                          child: _ToolPicker(state: s, controller: c),
                        ),
                ),
              ),
            ],
          ),
        },
      ),
    );
  }

  /// 폰의 뒤로 가기로 판 닫기: 묶음에서 여러 도구를 고쳤어도 한 번에 되돌아가므로 묻는다. 판 안의 ✕ 는 묻지 않는다.
  Future<void> _back(BuildContext context, EditorController c) async {
    if (!c.losesDeck || await confirmLeave(context)) c.cancelTool();
  }

  /// 왼쪽 위 닫기: 고치던 값이 있으면 묻는다.
  Future<void> _close(BuildContext context, EditorController c) async {
    if (c.losesDraft && !await confirmLeave(context)) return;
    if (!context.mounted) return;
    unawaited(c.leaveDraft());
    _leave(context);
  }

  Future<void> _save(
    BuildContext context,
    WidgetRef ref, {
    bool withoutPro = false,
    bool again = false,
  }) async {
    final l = AppLocalizations.of(context);
    final c = ref.read(editorControllerProvider(_args).notifier);
    final messenger = ScaffoldMessenger.of(context);
    // iOS 는 보관함 추가 권한이 필요하고, Android 10+ 는 필요 없다(notRequired).
    final permission = await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!context.mounted) return;
    final cooled = DartExporter.cooledSaves;
    final outcome = await c.save(
      toLibrary: permission.usable,
      album: l.appName,
      withoutPro: withoutPro,
      again: again,
    );
    if (!context.mounted) {
      // 저장하는 사이에 화면을 닫았다 → 어떻게 됐는지는 지금 보이는 화면에서 짧게 알린다.
      final said = switch (outcome) {
        SaveDone(inLibrary: true) when DartExporter.cooledSince(cooled) => l.saveHotSmallToast,
        SaveDone(inLibrary: true) => l.captureSavedToast,
        SaveDone() => l.permPhotosAddDeniedBody,
        SaveFailed(:final code) when code != EngineErrorCode.cancelled => _failText(l, outcome),
        _ => null,
      };
      if (said != null && messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(said)));
      }
      return;
    }
    switch (outcome) {
      case SaveNeedsPro(:final canSaveWithout):
        // 저장 순간 결제창으로 바로 보내지 않는다 — 고르게 한다 (ADR 0019, 리뷰 1위 불만).
        final choice = await showBcSheet(
          context,
          title: l.exportProTitle,
          body: canSaveWithout ? l.exportProBody : l.exportProBodyBaked,
          primary: canSaveWithout ? l.exportWithoutProButton : l.exportSeeProButton,
          secondary: canSaveWithout ? l.exportSeeProButton : null,
        );
        if (!context.mounted || choice == null) return;
        if (canSaveWithout && choice) {
          await _save(context, ref, withoutPro: true);
          return;
        }
        await context.push(Routes.paywallFor(EvTrigger.proToolSave));
        // 결제했으면 바로 다시 저장한다.
        if (context.mounted && ref.read(entitlementsProvider).isPro) {
          await _save(context, ref);
        }
      case SaveAlreadySaved(:final path):
        // 앨범에서 지웠거나 저장 설정을 바꿨으면 다시 넣을 수 있어야 한다.
        final more = await showSavedSheet(
          context,
          ref,
          title: l.exportAlreadySaved,
          path: path,
          again: true,
        );
        if (more && context.mounted) {
          await _save(context, ref, withoutPro: withoutPro, again: true);
        }
      case SaveFailed(code: EngineErrorCode.cancelled):
        break;
      case SaveFailed():
        messenger.showSnackBar(SnackBar(content: Text(_failText(l, outcome))));
      case SaveDone(inLibrary: false):
        // 결과는 앱 안(프로젝트)에 있다. 영구 거부면 ensurePermission 이 같은 안내를 이미 띄웠다.
        c.resetSaveStatus();
        if (permission != PermissionState.permanentlyDenied) {
          messenger.showSnackBar(SnackBar(content: Text(l.permPhotosAddDeniedBody)));
        }
      case SaveDone(:final result):
        unawaited(HapticFeedback.mediumImpact());
        // 판이 떠 있는 동안에도 저장 버튼이 '저장 중'에 멈춰 있지 않게 먼저 되돌린다.
        c.resetSaveStatus();
        if (DartExporter.cooledSince(cooled)) {
          messenger.showSnackBar(SnackBar(content: Text(l.saveHotSmallToast)));
        }
        await showSavedSheet(context, ref, title: l.exportDoneTitle, path: result.path);
    }
  }
}

String _failText(AppLocalizations l, SaveFailed f) => f.noSpace
    ? l.exportNoSpaceToast
    : switch (f.code) {
        EngineErrorCode.unsupported => l.errorEngineUnavailable,
        EngineErrorCode.gpuLost => l.errorGpu,
        EngineErrorCode.decode => l.errorDecode,
        _ => l.commonErrorGeneric,
      };

/// 편집 화면 닫기. 밑에 화면이 있으면 돌아가고, 없으면(온보딩에서 바로 온 경우) 홈으로.
void _leave(BuildContext context) => context.popOrHome();

class _PickPhoto extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: BcTopBar(close: true, closeTooltip: l.commonClose, onClose: () => _leave(context)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(BcSpace.xxxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l.editorPickPhoto,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: BcSpace.xxl),
              FilledButton(
                key: const ValueKey('editor.pick'),
                onPressed: () async {
                  final path = (await pickPhotos(context, ref)).firstOrNull;
                  if (path != null && context.mounted) {
                    context.pushReplacement(Routes.editorWith(source: path));
                  }
                },
                child: Text(l.editorPickButton),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 불러오기 실패: 무엇이 안 됐는지 + 다시 시도 (막다른 곳 금지, 설계서 7장).
class _Failed extends StatelessWidget {
  const new({required this.error, required this.onRetry});

  final EngineErrorCode? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(BcSpace.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              error == EngineErrorCode.decode ? l.errorDecode : l.commonErrorGeneric,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: BcSpace.lg),
            OutlinedButton(onPressed: onRetry, child: Text(l.commonRetry)),
          ],
        ),
      ),
    );
  }
}

Widget _photoFailed(BuildContext context, VoidCallback retry) =>
    _Failed(error: EngineErrorCode.decode, onRetry: retry);

class _PreviewArea extends StatefulWidget {
  const new({required this.state, required this.controller});

  final EditorState state;
  final EditorController controller;

  @override
  State<_PreviewArea> createState() => _PreviewAreaState();
}

class _PreviewAreaState extends State<_PreviewArea> {
  /// 글자·스티커를 고른 동안 두 손가락은 그것의 크기 (사진은 가만히).
  final ValueNotifier<bool> _hold = ValueNotifier(false);

  /// 자르기에 드나들어도 같은 사진 위젯 — 구워 둔 필터·염색을 버리고 원본부터 다시 보이지 않게.
  final GlobalKey _photo = GlobalKey();

  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onHide: () => unawaited(widget.controller.keepDraft()));
  }

  @override
  void dispose() {
    _life.dispose();
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final controller = widget.controller;
    final l = AppLocalizations.of(context);
    final preview = state.preview;
    final project = state.project;
    final draft = state.draft;
    if (project != null && draft != null && controller.cropping) {
      // 자르기: 자르기 전 전체 그림 위에 틀을 얹는다. 길게 눌러 비교는 끄기와 겹치니 쓰지 않는다.
      final aspect = draft.params['aspect'];
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(BcSpace.lg),
          child: LivePhoto(
            key: _photo,
            sourcePath: project.sourcePath,
            plan: controller.previewPlan,
            luts: controller.luts,
            faces: state.faces ?? const [],
            person: state.person,
            parts: state.parts,
            applyCrop: false,
            failed: _photoFailed,
            overlay: (_, _) => CropFrame(
              rect: draft.params['rect'],
              aspect: aspect is String ? aspect : null,
              onChanged: (r) => controller.setParam('rect', r.toJson()),
            ),
          ),
        ),
      );
    }
    final tool = draft?.tool.id;
    final layering = layerTools.contains(tool);
    // 손가락이 사진 위에서 다른 일을 하는 도구.
    final pushing =
        tool == pushTool || tool == mosaicTool || tool == drawTool || tool == legsTool || layering;
    final Widget image;
    if (preview != null) {
      image = AspectRatio(
        aspectRatio: preview.height == 0 ? 1 : preview.width / preview.height,
        child: Texture(textureId: preview.textureId),
      );
    } else if (project != null && controller.liveOnly) {
      // 네이티브 엔진이 없으면 Flutter 안에서 같은 계획을 바로 그린다 (ADR 0016). 비교 중이면 원본.
      // 잡티 붓을 열어 두면 사진을 누른 자리를 지운다.
      final spots = draft != null && draft.tool.id == blemishBrush && !state.comparing;
      final push = tool == pushTool && !state.comparing;
      final hiding = tool == mosaicTool && !state.comparing;
      double unit(String name) => ((draft!.params[name] as num?) ?? 0) / 100;
      image = ZoomStage(
        // 사진이 바뀌면 확대도 처음부터.
        key: ValueKey('editor.zoom.${project.id}'),
        hold: _hold,
        builder: (context, zoom) => LivePhoto(
          key: _photo,
          sourcePath: project.sourcePath,
          plan: state.comparing ? controller.originalPlan : controller.previewPlan,
          luts: controller.luts,
          faces: state.faces ?? const [],
          person: state.person,
          parts: state.parts,
          onTapBase: spots
              ? controller.addSpot
              : controller.canPickFace && !state.comparing
              ? controller.pickFaceAt
              : null,
          failed: _photoFailed,
          ring: controller.canPickFace && !state.comparing ? state.pickedFace : null,
          brush: push
              ? PushBrush(
                  mode: PushMode.of(draft!.params['mode']),
                  size: unit('size'),
                  strength: unit('strength'),
                  zoom: zoom,
                  onStroke: controller.addStroke,
                )
              : hiding
              ? PushBrush(
                  mode: PushMode.push,
                  size: unit('size'),
                  strength: unit('strength'),
                  zoom: zoom,
                  onStroke: (s) => controller.addMosaic(controller.mosaicStroke(s)),
                  mosaic: controller.mosaicStroke,
                )
              : tool == drawTool && !state.comparing
              ? PushBrush(
                  mode: PushMode.push,
                  size: unit('size'),
                  strength: 1,
                  zoom: zoom,
                  onStroke: (s) => controller.addDraw(controller.drawStroke(s)),
                  draw: controller.drawStroke,
                )
              : null,
          overlay: switch (tool) {
            _ when state.comparing => null,
            legsTool => (_, space) => LegsFrame(
              band: draft!.params['band'],
              space: space,
              onChanged: (v) => controller.setParam('band', v),
            ),
            perspectiveTool || rotateTool => (_, _) => const TiltGrid(),
            _ => null,
          },
          // 글자·스티커는 도구를 열지 않았어도 누르면 다시 고칠 수 있다. 다른 도구 중엔 손대지 않는다.
          decor: (draft == null || layering) && !state.comparing
              ? (space, layers) => DecorStage(
                  space: space,
                  layers: layers,
                  edit: DecorEdit(
                    tool: tool,
                    picked: state.picked,
                    zoom: zoom,
                    hold: _hold,
                    onSpace: controller.noteSpace,
                    onPick: (tool, n) => unawaited(controller.pickLayer(tool, n)),
                    onChange: controller.changeLayer,
                    onDelete: controller.deleteLayer,
                    onDuplicate: () => addDecor(context, controller, controller.duplicateLayer),
                    onCorner: () => tool == textTool
                        ? unawaited(writeText(context, controller, again: true))
                        : controller.flipLayer(),
                  ),
                )
              : null,
        ),
      );
    } else if (project != null) {
      image = Image.file(
        File(project.sourcePath),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Text(l.errorDecode),
      );
    } else {
      image = const SizedBox.shrink();
    }
    return Semantics(
      label: l.editorCompare,
      hint: l.onboardingCompareHint,
      child: GestureDetector(
        // 손으로 다듬는 중엔 누르고 있는 것도 붓질이다 — 비교는 오른쪽 아래 버튼으로.
        onLongPressStart: pushing ? null : (_) => controller.setComparing(on: true),
        onLongPressEnd: pushing ? null : (_) => controller.setComparing(on: false),
        onLongPressCancel: pushing ? null : () => controller.setComparing(on: false),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 사진은 화면 폭을 꽉 채운다 (여백은 위아래만).
            Padding(
              padding: const EdgeInsets.symmetric(vertical: BcSpace.sm),
              child: Center(child: image),
            ),
            Positioned(
              top: BcSpace.lg,
              left: 0,
              right: 0,
              // 원본 비교 알약: 누르는 동안 스며들어 나타난다.
              child: AnimatedOpacity(
                opacity: state.comparing ? 1 : 0,
                duration: BcMotion.crossfade,
                child: state.comparing
                    ? Center(child: _Pill(text: l.captureReviewCompare))
                    : const SizedBox.shrink(),
              ),
            ),
            if (project != null && controller.canCompare)
              Positioned(
                right: BcSpace.md,
                bottom: BcSpace.lg,
                child: _CompareButton(controller: controller),
              ),
          ],
        ),
      ),
    );
  }
}

/// 누르고 있는 동안 원본 (사진을 길게 누르는 것과 같은 일 — 눈에 보이는 버튼으로도).
class _CompareButton extends StatelessWidget {
  const new({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    void show(bool on) => controller.setComparing(on: on);
    return Tooltip(
      message: AppLocalizations.of(context).editorCompare,
      triggerMode: TooltipTriggerMode.manual,
      child: GestureDetector(
        key: const ValueKey('editor.compare'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => show(true),
        onTapUp: (_) => show(false),
        onTapCancel: () => show(false),
        // 길게 눌러도 놓을 때까지 (바깥 길게 누르기가 가져가지 않게).
        onLongPressStart: (_) => show(true),
        onLongPressEnd: (_) => show(false),
        child: SizedBox.square(
          dimension: BcSize.touchTarget,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(color: p.scrim, shape: BoxShape.circle),
              child: Padding(
                padding: const EdgeInsets.all(BcSpace.sm),
                child: Icon(Icons.compare, size: BcSize.toolIcon, color: p.onCamera),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surfaceRaised,
        borderRadius: BorderRadius.circular(BcRadius.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.md, vertical: BcSpace.xs),
        child: Text(text, style: Theme.of(context).textTheme.labelMedium),
      ),
    );
  }
}

/// 미리보기 아래 한 줄 안내. 우선순위대로 하나만 보여준다.
class _Notices extends ConsumerWidget {
  const new({required this.state, required this.controller});

  final EditorState state;
  final EditorController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    ref.watch(entitlementsProvider);
    final policy = ref.watch(policyContextProvider);
    final draft = state.draft;
    final text = switch (()) {
      _ when !state.engineAvailable && !controller.liveOnly => l.errorEngineUnavailable,
      _ when controller.hasLockedPro => l.editorProPreview,
      _ when policy.isUnder14 && draft?.tool.category == ToolCategory.reshape => l.editorMinorCap,
      // 막대가 보일 때만 (없는 막대를 찾게 하지 않는다).
      _
          when draft != null &&
              !draft.changed &&
              state.stack.active.isEmpty &&
              // 회전 판엔 제 안내가 있다.
              draft.tool.id != rotateTool &&
              !controller.nothingChosen &&
              _sliders(controller.paramsOf(draft.tool)).isNotEmpty =>
        l.onboardingFirstEditHint,
      _ => null,
    };
    if (text == null) return const SizedBox(height: BcSpace.sm);
    return Padding(
      padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.sm),
      child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

class _ToolPicker extends StatelessWidget {
  const new({required this.state, required this.controller});

  final EditorState state;
  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final categories = controller.categories;
    final category = categories.contains(state.category) ? state.category : categories.first;
    final tools = controller.toolsIn(category);
    final applied = {
      for (final op in state.stack.active)
        if (op.enabled) op.type,
    };
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PresetBar(
            controller: controller,
            stack: state.stack,
            leading: [
              if (controller.showSuggestions)
                for (final s in controller.suggestionChips)
                  // 바로 아래 아이콘 줄에 같은 이름이 있으면 (뷰티 탭의 원탭 보정) 두 번 보이지 않게.
                  if (!tools.any((t) => toolLabel(l, t.id) == _suggestLabel(l, s)))
                    BarChip(
                      key: ValueKey('suggest.${s.name}'),
                      label: _suggestLabel(l, s),
                      icon: _suggestIcon(s),
                      selected: controller.suggestedOn.contains(s),
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        unawaited(controller.toggleSuggestion(s));
                      },
                    ),
            ],
          ),
          SizedBox(
            height: _toolRowHeight(context),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
              itemCount: tools.length,
              separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
              itemBuilder: (context, i) => _ToolButton(
                tool: tools[i],
                applied: applied.contains(tools[i].id),
                onTap: () => controller.openTool(tools[i]),
              ),
            ),
          ),
          EditorTabs(
            keyPrefix: 'editor.category',
            labels: [for (final c in categories) (c.name, toolCategoryLabel(l, c))],
            selected: category.name,
            onSelect: (id) => controller.selectCategory(ToolCategory.values.byName(id)),
          ),
          const SizedBox(height: BcSpace.sm),
        ],
      ),
    );
  }
}

String _suggestLabel(AppLocalizations l, Suggestion s) => switch (s) {
  Suggestion.level => l.suggestLevelButton,
  Suggestion.faceLight => l.suggestFaceLightButton,
  Suggestion.brighten => l.suggestBrightenButton,
  Suggestion.dehaze => l.suggestDehazeButton,
  Suggestion.beautyAuto => l.suggestBeautyAutoButton,
};

IconData _suggestIcon(Suggestion s) => switch (s) {
  Suggestion.level => Icons.straighten,
  Suggestion.faceLight => Icons.face_retouching_natural,
  Suggestion.brighten => Icons.wb_sunny_outlined,
  Suggestion.dehaze => paramIcon('dehaze'),
  Suggestion.beautyAuto => Icons.auto_fix_high,
};

class _ToolButton extends StatelessWidget {
  new({
    required this.tool,
    required this.applied,
    required this.onTap,
    this.selected = false,
    String keyPrefix = 'editor.tool',
  }) : super(key: ValueKey('$keyPrefix.${tool.id}'));

  static const double width = 72;

  final ToolDef tool;
  final bool applied;
  final VoidCallback onTap;

  /// 묶음 화면에서 지금 고르고 있는 도구.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final pro = tool.tier == ToolTier.pro;
    return Semantics(
      button: true,
      label: [toolLabel(l, tool.id), if (pro) 'PRO'].join(', '),
      excludeSemantics: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BcRadius.md),
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                height: BcSize.homeToolIcon + BcSpace.xs,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    ToolIcon(
                      tool.id,
                      fallback: _icon(tool.category),
                      size: BcSize.toolIcon + BcSpace.xxs,
                      color: selected ? p.accentText : p.textPrimary,
                    ),
                    if (pro)
                      Positioned(
                        left: BcSize.toolIcon,
                        top: -BcSpace.xs,
                        child: Text(
                          'PRO',
                          textScaler: TextScaler.noScaling,
                          style: theme.textTheme.labelSmall?.copyWith(color: p.accentText),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: BcSpace.xs),
              Text(
                toolLabel(l, tool.id),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: selected ? p.accentText : p.textSecondary,
                ),
              ),
              const SizedBox(height: BcSpace.xs),
              // 이미 건 도구엔 점 하나.
              AnimatedOpacity(
                opacity: applied ? 1 : 0,
                duration: BcMotion.fast,
                child: Container(
                  key: applied ? ValueKey('editor.applied.${tool.id}') : null,
                  width: BcSpace.xs,
                  height: BcSpace.xs,
                  decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _icon(ToolCategory c) => switch (c) {
    ToolCategory.beauty => Icons.face_retouching_natural,
    ToolCategory.reshape => Icons.face_outlined,
    ToolCategory.body => Icons.accessibility_new,
    ToolCategory.makeup => Icons.brush_outlined,
    ToolCategory.filter => Icons.filter_vintage_outlined,
    ToolCategory.adjust => Icons.tune,
    ToolCategory.edit => Icons.crop_rotate,
    ToolCategory.decor => Icons.sticky_note_2_outlined,
    ToolCategory.ai => Icons.auto_fix_high_outlined,
  };
}

/// 도구 줄 높이: 아이콘 + 이름 한 줄(기기 글자 크기만큼 늘어난다) + 점.
double _toolRowHeight(BuildContext context) {
  final style = Theme.of(context).textTheme.labelMedium;
  final line =
      MediaQuery.textScalerOf(context).scale(style?.fontSize ?? BcType.caption.size) *
      (style?.height ?? 1.4);
  return BcSize.homeToolIcon + line + BcSpace.xs * 4 + BcSpace.md;
}

/// 묶음 화면 (자르기·돌리기 말고 전부): 위 = 고른 도구의 막대·고르기, 가운데 = 도구 아이콘 줄,
/// 아래 = ✕ · 묶음 탭 · ✓. 아이콘을 바꿔도 앞 도구 값은 남고, ✕ 는 묶음에 들어올 때로 되돌린다.
class _DeckPanel extends StatelessWidget {
  const new({required this.state, required this.draft, required this.controller});

  final EditorState state;
  final ToolDraft draft;
  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final parts = controller.partsIn(draft.tool.category);
    final tools = [
      for (final t in controller.toolsIn(draft.tool.category))
        if (parts.isEmpty || t.part == draft.tool.part) t,
    ];
    final applied = {
      for (final op in state.stack.active)
        if (op.enabled) op.type,
    };
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FaceRow(state: state, controller: controller),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            child: _ParamArea(draft: draft, controller: controller),
          ),
          if (parts.isNotEmpty)
            EditorTabs(
              keyPrefix: 'deck.part',
              small: true,
              labels: [for (final p in parts) (p.name, toolPartLabel(l, p))],
              selected: draft.tool.part?.name,
              onSelect: (id) => unawaited(controller.switchPart(ToolPart.values.byName(id))),
            ),
          // 도구가 하나뿐인 부위(손으로)는 줄을 접는다 — 탭 이름이 곧 도구 이름이고, 사진이 그만큼 커진다.
          if (tools.length > 1)
            _ToolRow(
              // 부위를 바꾸면 새 줄이다.
              key: ValueKey(['deck.tools', ?draft.tool.part?.name].join('.')),
              tools: tools,
              selected: draft.tool.id,
              isApplied: (id) => applied.contains(id) || (id == draft.tool.id && draft.changed),
              onTap: (tool) => unawaited(controller.switchTool(tool)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.sm),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('editor.tool.cancel'),
                  tooltip: l.commonCancel,
                  style: bcPanelStyle(BcTheme.of(context), keep: false),
                  onPressed: controller.cancelTool,
                  icon: const Icon(Icons.close),
                ),
                Expanded(
                  child: EditorTabs(
                    keyPrefix: 'deck.category',
                    labels: [
                      for (final c in controller.categories) (c.name, toolCategoryLabel(l, c)),
                    ],
                    selected: draft.tool.category.name,
                    onSelect: (id) =>
                        unawaited(controller.switchCategory(ToolCategory.values.byName(id))),
                  ),
                ),
                IconButton(
                  key: const ValueKey('editor.tool.done'),
                  tooltip: l.commonDone,
                  style: bcPanelStyle(BcTheme.of(context), keep: true),
                  onPressed: () => unawaited(controller.applyTool()),
                  icon: const Icon(Icons.check),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 묶음 화면의 도구 줄. 고른 도구가 늘 보이게 스스로 넘긴다 (먼 도구를 열었는데 줄이 처음에 머물면 뭘 고치는지 모른다).
class _ToolRow extends StatefulWidget {
  const new({
    super.key,
    required this.tools,
    required this.selected,
    required this.isApplied,
    required this.onTap,
  });

  final List<ToolDef> tools;
  final String selected;
  final bool Function(String toolId) isApplied;
  final ValueChanged<ToolDef> onTap;

  @override
  State<_ToolRow> createState() => _ToolRowState();
}

class _ToolRowState extends State<_ToolRow> {
  static const double _step = _ToolButton.width + BcSpace.sm;

  ScrollController? _scroll;
  double _width = 0;

  int get _index => widget.tools.indexWhere((t) => t.id == widget.selected);

  /// 고른 도구가 가운데에 오는 자리.
  double _centered() =>
      math.max(0, BcSpace.lg + _index * _step + _ToolButton.width / 2 - _width / 2);

  @override
  void didUpdateWidget(_ToolRow old) {
    super.didUpdateWidget(old);
    final scroll = _scroll;
    if (old.selected == widget.selected || _index < 0 || scroll == null || !scroll.hasClients) {
      return;
    }
    final left = BcSpace.lg + _index * _step;
    final at = scroll.position;
    // 이미 다 보이면 가만히 둔다 (누를 때마다 줄이 움직이면 어지럽다).
    if (left >= at.pixels && left + _ToolButton.width <= at.pixels + at.viewportDimension) return;
    final to = _centered().clamp(0.0, at.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(to);
    } else {
      scroll.animateTo(to, duration: BcMotion.sheet, curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _toolRowHeight(context),
    child: LayoutBuilder(
      builder: (context, box) {
        _width = box.maxWidth;
        final all = BcSpace.lg * 2 + widget.tools.length * _step - BcSpace.sm;
        final scroll = _scroll ??= ScrollController(
          initialScrollOffset: _centered().clamp(0.0, math.max(0, all - _width)),
        );
        return ListView.separated(
          controller: scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
          itemCount: widget.tools.length,
          separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
          itemBuilder: (context, i) => _ToolButton(
            keyPrefix: 'deck.tool',
            tool: widget.tools[i],
            selected: widget.tools[i].id == widget.selected,
            applied: widget.isApplied(widget.tools[i].id),
            onTap: () => widget.onTap(widget.tools[i]),
          ),
        );
      },
    ),
  );
}

/// 고칠 사람 고르는 줄 (얼굴이 둘 이상인 사진에서 얼굴 도구를 열었을 때만, ADR 0037).
class _FaceRow extends StatelessWidget {
  const new({required this.state, required this.controller});

  final EditorState state;
  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final path = state.project?.sourcePath;
    if (path == null || !controller.canPickFace) return const SizedBox.shrink();
    return FacePicker(
      sourcePath: path,
      faces: state.people,
      selected: state.faceId,
      onPick: (f) => unawaited(controller.pickFace(f)),
    );
  }
}

/// 열어 둔 도구의 값 조절 칸 (도구 판·묶음 판 공통).
class _ParamArea extends StatelessWidget {
  const new({required this.draft, required this.controller});

  final ToolDraft draft;
  final EditorController controller;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 260),
    child: SingleChildScrollView(
      child: Column(
        children: [
          if (draft.tool.id == rotateTool)
            RotatePanel(draft: draft, controller: controller)
          else if (draft.tool.id == regionTool)
            RegionPanel(draft: draft, controller: controller, regions: controller.regions)
          // 값이 여럿이면 아이콘 줄 + 큰 막대 하나 (카메라 보정 앱처럼), 하나뿐이면 막대 그대로.
          // 막대 값은 전부 같은 막대 (− / + 1 단위, 세밀하게). 하나뿐이면 아이콘 줄 없이 막대만.
          else if (_sliders(controller.paramsOf(draft.tool)).isNotEmpty) ...[
            for (final p in controller.paramsOf(draft.tool))
              if (!_isSlider(p)) _ParamControl(param: p, draft: draft, c: controller),
            ParamDeck(
              params: _sliders(controller.paramsOf(draft.tool)),
              values: draft.params,
              onChanged: controller.setParam,
            ),
          ] else
            for (final p in controller.paramsOf(draft.tool))
              _ParamControl(param: p, draft: draft, c: controller),
        ],
      ),
    ),
  );
}

/// 열어 둔 도구의 값 조절. 값 종류마다 알맞은 컨트롤을 쓴다.
bool _isSlider(ParamDef p) => p.type == ParamType.int || p.type == ParamType.angle;

List<ParamDef> _sliders(List<ParamDef> params) => [
  for (final p in params)
    if (_isSlider(p)) p,
];

class _ToolPanel extends StatelessWidget {
  const new({required this.state, required this.draft, required this.controller});

  final EditorState state;
  final ToolDraft draft;
  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _FaceRow(state: state, controller: controller),
            _ParamArea(draft: draft, controller: controller),
            if (controller.cropping)
              Align(
                child: TextButton.icon(
                  key: const ValueKey('editor.tool.reset'),
                  onPressed: controller.resetDraft,
                  icon: const Icon(Icons.restart_alt),
                  label: Text(l.commonReset),
                ),
              ),
            if (draft.tool.id == rotateTool) const SizedBox(height: BcSpace.sm),
            Text(
              toolLabel(l, draft.tool.id),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: BcSpace.sm),
            // 왼쪽 취소 · 오른쪽 완료 (오너 2026-12-21). 완료 = 이 보정을 확정하고 프로젝트에 바로 저장.
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('editor.tool.cancel'),
                    onPressed: controller.cancelTool,
                    child: Text(l.commonCancel),
                  ),
                ),
                const SizedBox(width: BcSpace.md),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('editor.tool.done'),
                    onPressed: () => unawaited(controller.applyTool()),
                    child: Text(l.commonDone),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ParamControl extends StatelessWidget {
  const new({required this.param, required this.draft, required this.c});

  final ParamDef param;
  final ToolDraft draft;
  final EditorController c;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final label = paramLabel(l, param.name);
    final value = param.normalize(draft.params[param.name]);
    switch (param.type) {
      case ParamType.int:
      case ParamType.angle:
        final lo = (param.type == ParamType.angle ? 0 : param.min ?? 0).toDouble();
        final hi = (param.type == ParamType.angle ? 359 : param.max ?? 100).toDouble();
        final v = ((value as int?) ?? 0).toDouble().clamp(lo, hi);
        return Row(
          children: [
            SizedBox(width: 88, child: Text(label, style: theme.textTheme.labelMedium)),
            Expanded(
              child: GestureDetector(
                // 두 번 누르면 기본값으로 (카메라 강도 슬라이더와 같은 동작).
                onDoubleTap: () => c.setParam(param.name, param.defaultValue),
                child: Slider(
                  value: v,
                  min: lo,
                  max: hi,
                  semanticFormatterCallback: (x) => '$label ${x.round()}',
                  onChanged: (x) => c.setParam(param.name, x.round()),
                ),
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(
                '${v.round()}',
                textAlign: TextAlign.end,
                style: theme.textTheme.labelMedium,
              ),
            ),
          ],
        );
      case ParamType.bool:
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: (value as bool?) ?? false,
          onChanged: (x) => c.setParam(param.name, x),
        );
      case ParamType.enumeration when draft.tool.id == 'makeup.look':
        final path = c.sourcePath;
        if (path == null) return const SizedBox.shrink();
        return LookChoices(
          sourcePath: path,
          face: c.focusFace,
          looks: param.values,
          selected: c.nothingChosen ? null : value as String?,
          onSelect: (id) => id == null ? c.setParam('amount', 0) : c.setParam(param.name, id),
        );
      case ParamType.enumeration when draft.tool.id == hairTool:
        final path = c.sourcePath;
        final parts = c.parts;
        if (path == null || parts == null) return const SizedBox.shrink();
        return HairChoices(
          sourcePath: path,
          face: c.focusFace,
          parts: parts,
          shades: param.values,
          selected: c.nothingChosen ? null : value as String?,
          onSelect: (id) => id == null ? c.setParam('amount', 0) : c.setParam(param.name, id),
        );
      case ParamType.enumeration when draft.tool.id == frameTool:
        final path = c.sourcePath;
        if (path == null) return const SizedBox.shrink();
        return FrameChoices(
          sourcePath: path,
          kinds: param.values,
          selected: value as String?,
          color: draft.params['color'],
          onSelect: (id) => c.setParam(param.name, id),
        );
      case ParamType.enumeration
          when draft.tool.id == pushTool ||
              draft.tool.id == mosaicTool ||
              draft.tool.id == drawTool:
        // 붓 방식은 이름만 봐도 안다 → 앞 이름 없이 한 줄에. 좁은 화면·큰 글씨에선 옆으로 넘긴다.
        return SizedBox(
          height: BcSize.touchTarget,
          child: Center(
            child: SideFade(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: BcSpace.sm,
                  children: [
                    for (final option in param.values)
                      ChoiceChip(
                        key: ValueKey(
                          '${draft.tool.id.split('.').last.replaceFirst('liquify', 'push')}.mode.$option',
                        ),
                        label: Text(
                          paramValueLabel(l, option),
                          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                        ),
                        selected: option == value,
                        showCheckmark: false,
                        onSelected: (_) => c.setParam(param.name, option),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      case ParamType.enumeration:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: BcSpace.xs),
          child: Row(
            children: [
              SizedBox(width: 88, child: Text(label, style: theme.textTheme.labelMedium)),
              Expanded(
                child: Wrap(
                  spacing: BcSpace.sm,
                  runSpacing: BcSpace.xs,
                  children: [
                    for (final option in param.values)
                      ChoiceChip(
                        label: Text(paramValueLabel(l, option)),
                        selected: option == value && !c.nothingChosen,
                        showCheckmark: false,
                        onSelected: (_) => c.setParam(param.name, option),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      case ParamType.asset when param.assetKind == 'filter':
        final path = c.sourcePath;
        if (path == null) return const SizedBox.shrink();
        return FilterChoices(
          sourcePath: path,
          face: c.focusFace,
          luts: c.luts,
          selected: value as String?,
          onSelect: (id) {
            // 따라 한 색감은 제 세기부터 (흑백은 끝까지). 보통 필터로 돌아오면 그 필터의 세기로.
            if (ColorLook.isLook(id) || ColorLook.isLook(value)) {
              c.setParam('amount', filterAmountOf(id) ?? draft.tool.defaults['amount']);
            }
            c.setParam(param.name, id);
          },
        );
      case ParamType.curve:
        return CurveEditor(value: value, onChanged: (v) => c.setParam(param.name, v));
      case ParamType.hsl8:
        return HslPanel(value: value, onChanged: (v) => c.setParam(param.name, v));
      case ParamType.color when param.values.isNotEmpty:
        return SwatchRow(
          colors: param.values,
          selected: c.nothingChosen ? null : value as String?,
          onSelect: (hex) => c.setParam(param.name, hex),
        );
      case ParamType.strokes when draft.tool.id == pushTool:
        return Row(
          children: [
            Expanded(
              child: Text(
                switch (PushMode.of(draft.params['mode'])) {
                  PushMode.push => l.pushHintPush,
                  PushMode.bloat => l.pushHintBloat,
                  PushMode.pinch => l.pushHintPinch,
                  PushMode.restore => l.pushHintRestore,
                },
                key: const ValueKey('push.hint'),
                style: theme.textTheme.bodySmall,
              ),
            ),
            IconButton(
              key: const ValueKey('push.undo'),
              tooltip: l.pushUndoStroke,
              onPressed: value is List && value.isNotEmpty ? c.undoStroke : null,
              icon: const Icon(Icons.undo),
            ),
          ],
        );
      case ParamType.strokes when draft.tool.id == drawTool:
        return Row(
          children: [
            Expanded(
              child: Text(
                DrawPen.of(draft.params['style']) == DrawPen.erase ? l.drawEraseHint : l.drawHint,
                key: const ValueKey('draw.hint'),
                style: theme.textTheme.bodySmall,
              ),
            ),
            IconButton(
              key: const ValueKey('draw.undo'),
              tooltip: l.pushUndoStroke,
              onPressed: value is List && value.isNotEmpty ? c.undoStroke : null,
              icon: const Icon(Icons.undo),
            ),
          ],
        );
      case ParamType.strokes when draft.tool.id == mosaicTool:
        return MosaicBar(c: c, draft: draft);
      case ParamType.layers:
        return draft.tool.id == textTool ? TextPanel(c: c) : StickerPanel(c: c);
      case ParamType.strokes when draft.tool.id == blemishBrush:
        // 붓: 사진을 눌러 찍는다. 여기는 안내 한 줄 + 방금 찍은 자리 되돌리기.
        final count = value is List ? value.length : 0;
        return Row(
          children: [
            Expanded(
              child: Text(
                count == 0 ? l.blemishTapHint : l.blemishSpotCount(count),
                key: const ValueKey('editor.spots.hint'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
            IconButton(
              key: const ValueKey('editor.spots.undo'),
              tooltip: l.blemishUndoSpot,
              onPressed: count == 0 ? null : c.undoSpot,
              icon: const Icon(Icons.undo),
            ),
          ],
        );
      case ParamType.rect when draft.tool.id == legsTool:
        return Text(l.legsHint, key: const ValueKey('legs.hint'), style: theme.textTheme.bodySmall);
      case ParamType.asset:
      case ParamType.color:
      case ParamType.strokes:
      case ParamType.rect:
      case ParamType.text:
        // editorSupports 가 이런 도구를 목록에서 뺀다.
        return const SizedBox.shrink();
    }
  }
}
