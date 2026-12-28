import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'dart:ui' show Offset;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/storage/library_saver.dart';
import 'package:beautychange/features/editor/decor_desk.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/editor/live/live_person.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_red.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/editor/live/region_mask.dart';
import 'package:beautychange/features/editor/pro_steps.dart';

import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// 에디터를 여는 방법: 새 사진 경로 또는 기존 프로젝트 id.
@immutable
class EditorArgs {
  const new({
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

  /// 처음에 펼쳐 둘 도구 묶음 (홈 도구 칸에서 들어올 때). 없으면 기본 묶음.
  final ToolCategory? category;

  /// 새 사진을 이만큼(90° 단위) 돌린 채 시작한다 (카메라 돌리기). 기존 프로젝트에는 쓰지 않는다.
  final int rotateTurns;

  /// 새 사진에 이 필터를 기본(후면) 세기로 한 줄 넣고 시작한다. 모르는 id 면 무시. 기존 프로젝트에는 쓰지 않는다.
  final String? filterId;

  /// [filterId] 의 세기 (0~100, 카메라에서 맞춘 그대로). 없거나 범위 밖이면 필터의 후면 기본 세기.
  final int? filterAmount;

  /// 필터와 같이 거는 도구 값들의 JSON (카메라 묶음). 모르는 도구·값은 무시한다.
  final String? opsJson;

  /// 열자마자 펼칠 도구 id. 이 빌드가 못 쓰는 도구면 무시한다.
  final String? openTool;

  @override
  bool operator ==(Object other) =>
      other is EditorArgs &&
      other.sourcePath == sourcePath &&
      other.projectId == projectId &&
      other.category == category &&
      other.rotateTurns == rotateTurns &&
      other.filterId == filterId &&
      other.filterAmount == filterAmount &&
      other.opsJson == opsJson &&
      other.openTool == openTool;

  @override
  int get hashCode => Object.hash(
    sourcePath,
    projectId,
    category,
    rotateTurns,
    filterId,
    filterAmount,
    opsJson,
    openTool,
  );
}

/// 지금 열어 둔 도구와 아직 적용하지 않은 값.
@immutable
class ToolDraft {
  const new({
    required this.tool,
    required this.params,
    required this.openedAt,
    Map<String, Object?>? start,
    this.applied = false,
  }) : start = start ?? params;

  final ToolDef tool;
  final Map<String, Object?> params;
  final DateTime openedAt;

  /// 열 때의 값 (바꿨는지 보려고).
  final Map<String, Object?> start;

  /// 이미 적용된 값에서 시작했는가.
  final bool applied;

  /// 열고 나서 값을 바꿨는가.
  bool get changed => !mapEquals(params, start);

  ToolDraft withParam(String name, Object? value) => ToolDraft(
    tool: tool,
    params: {...params, name: value},
    openedAt: openedAt,
    start: start,
    applied: applied,
  );
}

enum EditorStatus { empty, loading, ready, failed }

enum SaveStatus { idle, saving, done }

@immutable
class EditorState {
  new({
    this.status = EditorStatus.loading,
    this.project,
    EditStack? stack,
    this.category = ToolCategory.beauty,
    this.draft,
    this.comparing = false,
    this.preview,
    this.engineAvailable = true,
    this.save = SaveStatus.idle,
    this.error,
    this.faces,
    this.deckBase,
    this.autoTone,
    this.person,
    this.parts,
    this.faceId,
    this.picked,
    this.suggestions = const [],
  }) : stack = stack ?? EditStack.empty;

  final EditorStatus status;
  final Project? project;
  final EditStack stack;
  final ToolCategory category;
  final ToolDraft? draft;
  final bool comparing;
  final RenderPreview? preview;

  /// false 면 엔진 없이 원본만 보여준다 (기기 미지원 등).
  final bool engineAvailable;
  final SaveStatus save;
  final EngineErrorCode? error;

  /// 사진에서 찾은 얼굴 (0~1). null = 아직 찾는 중. 비어 있으면 얼굴형 도구를 숨긴다 (실시간 렌더러).
  final List<FaceGeometry>? faces;

  /// 묶음 화면(피부·얼굴형)에 들어올 때의 편집 기록. ✕ 를 누르면 여기로 돌아간다. null = 묶음 화면 밖.
  final EditStack? deckBase;

  /// 자동 보정이 이 사진에 만든 `adjust.basic` 값 (AutoTone.keys). null = 아직이거나 분석 못 함 → 도구를 숨긴다.
  final Map<String, int>? autoTone;

  /// 사람 지도 (person_store.dart 것). null = 아직이거나 사람이 없다 → 배경 흐림·인물/배경 빛이 숨는다.
  final ui.Image? person;

  /// 머리카락·목 재기 (face_parts.dart). null = 아직이거나 얼굴이 없다 → 염색·목 톤이 숨는다.
  final FaceParts? parts;

  /// 고른 얼굴 (per_face.dart faceIdOf). null = 모두에게. 얼굴이 둘 이상인 사진에서만 고른다 (ADR 0037).
  final int? faceId;

  /// 고른 글자·스티커의 번호 (지금 연 도구 안에서).
  final int? picked;

  /// 사진을 보고 고른 손질 (EDIT_PLUS_PLAN.md 3장). 비었으면 칩 줄이 없다.
  final List<Suggestion> suggestions;

  /// 고를 수 있는 얼굴들 (왼쪽부터). 하나 이하면 고르는 줄을 보이지 않는다.
  List<FaceGeometry> get people => pickableFaces(faces);

  /// 고른 얼굴. 모두면 null.
  FaceGeometry? get pickedFace => switch (faceId) {
    final id? => faceById(id, faces ?? const []),
    null => null,
  };

  EditorState copyWith({
    EditorStatus? status,
    Project? project,
    EditStack? stack,
    ToolCategory? category,
    ToolDraft? Function()? draft,
    bool? comparing,
    RenderPreview? Function()? preview,
    bool? engineAvailable,
    SaveStatus? save,
    EngineErrorCode? Function()? error,
    List<FaceGeometry>? faces,
    EditStack? Function()? deckBase,
    Map<String, int>? autoTone,
    ui.Image? person,
    FaceParts? parts,
    int? Function()? faceId,
    int? Function()? picked,
    List<Suggestion>? suggestions,
  }) => EditorState(
    status: status ?? this.status,
    project: project ?? this.project,
    stack: stack ?? this.stack,
    category: category ?? this.category,
    draft: draft != null ? draft() : this.draft,
    comparing: comparing ?? this.comparing,
    preview: preview != null ? preview() : this.preview,
    engineAvailable: engineAvailable ?? this.engineAvailable,
    save: save ?? this.save,
    error: error != null ? error() : this.error,
    faces: faces ?? this.faces,
    deckBase: deckBase != null ? deckBase() : this.deckBase,
    autoTone: autoTone ?? this.autoTone,
    person: person ?? this.person,
    parts: parts ?? this.parts,
    faceId: faceId != null ? faceId() : this.faceId,
    // 도구를 바꾸거나 닫으면 고른 것도 놓는다.
    picked: picked != null
        ? picked()
        : (draft != null && draft()?.tool.id != this.draft?.tool.id ? null : this.picked),
    suggestions: suggestions ?? this.suggestions,
  );
}

/// 저장 시도 결과. 화면은 이것만 보고 페이월·완료 시트·오류를 띄운다.
sealed class SaveOutcome {
  const new();
}

class SaveDone extends SaveOutcome {
  const new(this.result, {required this.inLibrary});
  final ExportResult result;

  /// false 면 보관함에 넣지 못했다 (권한 없음·저장 실패). 결과 파일은 앱 안에 있다.
  final bool inLibrary;
}

class SaveAlreadySaved extends SaveOutcome {
  const new({this.path});

  /// 앞서 저장한 결과 파일. 임시 사본을 지웠으면 null.
  final String? path;
}

class SaveNeedsPro extends SaveOutcome {
  const new(this.lockedTools, {this.canSaveWithout = true});
  final Set<String> lockedTools;

  /// PRO 단계만 빼고 저장할 수 있는가 (AI 결과에 구워진 PRO 는 뺄 수 없다).
  final bool canSaveWithout;
}

class SaveFailed extends SaveOutcome {
  const new(this.code, {this.noSpace = false});

  /// `cancelled` = 이미 저장하는 중이라 새로 하지 않았다 (알리지 않는다).
  final EngineErrorCode code;

  /// 폰에 남은 공간이 모자랐다.
  final bool noSpace;
}

/// 에디터가 지금 다룰 수 있는 도구인지. 붓·영역·곡선·글자 같은 전용 입력 UI 가 필요한 도구와
/// 서버가 필요한 AI 도구는 해당 화면이 붙을 때까지 목록에 넣지 않는다 (누를 수 없는 버튼을 만들지 않는다).
/// 편집기가 여는 macro 도구 (분석해서 다른 도구 값을 만든다). 나머지 macro(화장 한 번에 등)는 아직 숨긴다.
const editorMacros = {'adjust.auto'};

/// 자동 수평을 눌렀을 때 일어난 일.
enum LevelResult { turned, already, unknown }

/// 사진을 눌러 자리를 찍는 도구 (strokes 값). 누를 때마다 자리가 늘고, 완료하면 op 하나로 쌓인다(accumulate).
const Set<String> brushTools = {blemishBrush, pushTool, mosaicTool, drawTool};
const rotateTool = 'edit.rotate';
const blemishBrush = 'skin.blemish.manual';

bool editorSupports(ToolDef tool) {
  if (tool.isCloud || tool.release == ReleaseScope.later) return false;
  if (tool.macro && !editorMacros.contains(tool.id)) return false;
  for (final p in tool.params) {
    switch (p.type) {
      case ParamType.int:
      case ParamType.bool:
      case ParamType.enumeration:
      case ParamType.angle:
        continue;
      case ParamType.asset:
        if (p.assetKind == 'filter') continue;
        return false;
      case ParamType.rect:
        // 자르기 영역은 사진 위 틀(crop_frame.dart)로 고른다. 글자·스티커 자리는 아직 없다.
        // 다리 길이의 띠는 사진 위 두 줄(bend_frame.dart)로.
        if (tool.stage == RenderStage.crop || tool.id == legsTool) continue;
        return false;
      case ParamType.curve:
      case ParamType.hsl8:
        // 곡선 판·색상별 조정판 (color_panels.dart).
        continue;
      case ParamType.color:
        // 색 동그라미 목록(tools.yaml values)이 있을 때만 — 자유 색 고르기 판은 아직 없다.
        if (p.values.isNotEmpty) continue;
        return false;
      case ParamType.strokes:
        // 붓 자리는 사진을 눌러 찍는다 (편집기 미리보기 위 누르기, editor_page _PreviewArea).
        if (brushTools.contains(tool.id)) continue;
        return false;
      case ParamType.layers:
        // 글자·스티커는 사진 위에서 손으로 만진다 (decor_stage.dart).
        if (layerTools.contains(tool.id)) continue;
        return false;
      case ParamType.text:
        return false;
    }
  }
  return true;
}

class EditorController extends Notifier<EditorState> with DecorDesk {
  new(this.args);

  final EditorArgs args;
  int? _previewTexture;
  final _random = Random();

  /// 저장하는 중 (버튼이 잠기기 전에 두 번 눌러도 한 번만).
  bool _saving = false;

  /// 새 사진을 열며 만든 원본 사본. 작업으로 한 번이라도 남기면 null — 안 고치고 닫으면 지운다.
  String? _copy;

  /// 앱이 뒤로 갈 때 고치던 값까지 적어 뒀다 ([keepDraft]). 그 값을 버리면 기록도 되돌려야 한다.
  bool _draftKept = false;

  RenderEngine get _engine => ref.read(renderEngineProvider);
  Analytics get _analytics => ref.read(analyticsProvider);
  ToolRegistry get _registry => ref.read(toolRegistryProvider);

  @override
  EditorState build() {
    // onDispose 안에서는 ref 를 쓸 수 없어서 엔진을 미리 잡아 둔다.
    final engine = _engine;
    ref.onDispose(() {
      final id = _previewTexture;
      if (id != null) unawaited(engine.closePreview(id).catchError((Object _) {}));
      _dropCopy();
    });
    if (args.sourcePath == null && args.projectId == null) {
      return EditorState(status: EditorStatus.empty);
    }
    unawaited(_load());
    return EditorState(category: args.category ?? ToolCategory.beauty);
  }

  /// 작업으로 남지 않은 원본 사본 지우기 (목록에도 임시 파일에도 안 나와 영영 남는다).
  void _dropCopy() {
    final path = _copy;
    _copy = null;
    if (path != null) unawaited(File(path).delete().then((_) {}, onError: (Object _) {}));
  }

  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${_random.nextInt(1 << 32).toRadixString(36)}';

  Future<void> _load() async {
    try {
      final repo = ref.read(projectRepositoryProvider);
      Project? project;
      if (args.projectId != null) project = await repo.find(args.projectId!);
      // 불러오는 사이에 편집기를 닫으면(뒤로 가기) 이미 정리된 곳에 쓰지 않는다.
      if (!ref.mounted) return;
      if (project == null) {
        final src = args.sourcePath;
        if (src == null) {
          state = state.copyWith(status: EditorStatus.failed, error: () => EngineErrorCode.decode);
          return;
        }
        final id = _newId();
        final dirs = await ref.read(appDirsProvider.future);
        final now = DateTime.now();
        final own = await dirs.adoptSource(src, id: id);
        if (own != src) _copy = own;
        if (!ref.mounted) return _dropCopy();
        project = Project(
          id: id,
          sourcePath: own,
          stack: _startStack(now),
          createdAt: now,
          updatedAt: now,
        );
        // 처음 붙는 줄(돌려 찍기·고른 필터)은 사람이 만진 게 아니다 — 제안 칩을 그대로 띄운다.
        _startOps = {for (final op in project.stack.ops) op.id};
      }
      state = state.copyWith(status: EditorStatus.ready, project: project, stack: project.stack);
      final first = ToolCategory.values
          .expand(toolsIn)
          .where((t) => t.id == args.openTool)
          .firstOrNull;
      if (first != null) openTool(first);
      unawaited(_findFaces(project.sourcePath));
      unawaited(_analyzeTone(project.sourcePath));
      unawaited(_suggest(project.sourcePath));
      await _openPreview(project.sourcePath);
    } on Object {
      if (!ref.mounted) return;
      state = state.copyWith(status: EditorStatus.failed, error: () => EngineErrorCode.decode);
    }
  }

  /// 새 프로젝트의 첫 편집 기록. 카메라에서 돌려 찍었으면 회전 한 줄, 템플릿 탭에서 필터를 골라 왔으면
  /// 그 필터 한 줄 (둘 다 되돌리기로 뺄 수 있다).
  EditStack _startStack(DateTime now) {
    var stack = EditStack.empty;
    final turns = args.rotateTurns % 4;
    if (turns != 0) {
      stack = stack.apply(
        EditOp(
          id: _newId(),
          type: _rotateTool,
          params: {'angle': turns * 90, 'flipH': false, 'flipV': false},
          createdAt: now,
        ),
      );
    }
    final filter = FilterShelf.byId(args.filterId);
    if (filter != null) {
      final session = args.opsJson == null ? null : 'camera.${now.microsecondsSinceEpoch}';
      for (final op in lookOps(filter.id, _amountOf(filter), _argOps(), at: now)) {
        stack = stack.apply(
          EditOp(
            id: _newId(),
            type: op.type,
            params: op.params,
            createdAt: now,
            sessionId: session,
          ),
        );
      }
    }
    return stack;
  }

  Map<String, Map<String, Object?>> _argOps() {
    final raw = args.opsJson;
    if (raw == null) return const {};
    try {
      final registry = ref.read(toolRegistryProvider);
      return {
        for (final MapEntry(:key, :value) in (jsonDecode(raw) as Map<String, Object?>).entries)
          if (registry[key] != null && value is Map<String, Object?>) key: value,
      };
    } on Object {
      return const {};
    }
  }

  static const String _rotateTool = rotateTool;

  /// 주소로 온 세기는 1~100 안일 때만 믿는다 (아니면 기본 세기).
  int _amountOf(FilterDef filter) {
    final a = args.filterAmount;
    return a != null && a > 0 && a <= 100 ? a : filter.rearIntensity;
  }

  Future<void> _openPreview(String path) async {
    try {
      // 닫힌 뒤엔 ref 로 엔진을 꺼낼 수 없으니 기다리기 전에 잡아 둔다.
      final engine = _engine;
      final preview = await engine.openPreview(path);
      if (!ref.mounted) {
        // 여는 사이에 닫혔다 → onDispose 는 이미 지나갔으니 여기서 닫는다 (텍스처가 남지 않게).
        unawaited(engine.closePreview(preview.textureId).catchError((Object _) {}));
        return;
      }
      _previewTexture = preview.textureId;
      state = state.copyWith(preview: () => preview, engineAvailable: true);
      await _pushPreview();
    } on EngineException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        engineAvailable: false,
        error: () => e.code == EngineErrorCode.unsupported ? null : e.code,
      );
    }
  }

  /// 새로 만든 프로젝트의 처음 편집 기록 줄들 (제안 칩 판단에서 사람이 만진 것으로 안 센다).
  Set<String> _startOps = const {};

  /// 자동 수평이 돌리려는 각도 (제안 '수평 맞추기'가 쓴다).
  double? _tilt;

  /// 사진을 보고 제안 칩을 고른다 (EDIT_PLUS_PLAN.md 3장). 이미 하는 분석(얼굴·자동 보정)이 끝난 뒤, 수평은 그다음에.
  /// AI 호출 없음, 사진은 기기 밖으로 안 나간다. 이미 고친 사진(다시 연 작업)엔 안 띄운다.
  Future<void> _suggest(String path) async {
    if (!_untouched) return;
    final sampler = ref.read(autoToneProvider);
    final look = await sampler.look(path);
    final tone = await sampler.analyze(path);
    final faces = await ref.read(faceStoreProvider).facesFor(path);
    if (!ref.mounted || !_untouched) return;
    // 기울기는 선 찾기가 따로 돈다 — 다른 분석이 다 끝난 뒤 한 번만 (ADR 0053 갱신).
    final tilt = await ref.read(horizonFinderProvider).tiltOf(path);
    if (!ref.mounted || !_untouched) return;
    _tilt = tilt;
    final c = ref.read(remoteConfigProvider);
    state = state.copyWith(
      suggestions: pickSuggestions(
        limits: (
          tiltDeg: c.suggestTiltDeg,
          backlightGap: c.suggestBacklightGap,
          darkExposure: c.suggestDarkExposure,
          hazeMid: c.suggestHazeMid,
          hazeSpread: c.suggestHazeSpread,
        ),
        tilt: tilt,
        look: look,
        exposure: tone?['exposure'],
        hasFace: faces.any((f) => f.usable),
      ),
    );
  }

  static const _suggestSession = 'suggest';

  static bool _isSuggested(EditOp op) => op.sessionId?.startsWith('$_suggestSession:') ?? false;

  /// 사람이 아직 아무것도 안 만졌나 (처음 줄·제안으로 넣은 줄만 있다).
  bool get _untouched =>
      state.stack.active.every((op) => _startOps.contains(op.id) || _isSuggested(op));

  /// 칩 줄을 보일까: 고를 게 있고, 도구를 안 열었고, 사람이 다른 걸 아직 안 만졌다. 하나라도 만지면 사라진다.
  bool get showSuggestions => suggestionChips.isNotEmpty && state.draft == null && _untouched;

  /// 띄울 칩: 고른 것 가운데 그 도구가 이 사진·이 기기에서 보이는 것만 (못 그리는 칩은 안 띄운다).
  /// '얼굴 밝게'는 사람 지도가 있어야 한다 — 없으면(아직이거나 못 찾음) 그 자리에 '밝게'.
  List<Suggestion> get suggestionChips {
    final on = suggestedOn;
    final out = <Suggestion>[];
    for (final s in state.suggestions) {
      final x = s == Suggestion.faceLight && (!_canSuggest(s) || on.contains(Suggestion.brighten))
          ? Suggestion.brighten
          : s;
      if (_canSuggest(x) && !out.contains(x)) out.add(x);
    }
    return out;
  }

  bool _canSuggest(Suggestion s) => switch (_registry[_suggestTool(s)]) {
    final t? => toolsIn(t.category).any((x) => x.id == t.id),
    null => false,
  };

  static String _suggestTool(Suggestion s) => switch (s) {
    Suggestion.level => rotateTool,
    Suggestion.faceLight => regionTool,
    Suggestion.brighten => 'adjust.auto',
    Suggestion.dehaze => 'adjust.basic',
    Suggestion.beautyAuto => 'beauty.auto',
  };

  /// 지금 넣어 둔 제안 (넣은 순서).
  List<Suggestion> get suggestedOn => [
    for (final op in state.stack.active)
      if (_isSuggested(op)) Suggestion.values.byName(op.sessionId!.split(':')[1]),
  ];

  /// 칩 누르기: 넣거나 뺀다. 칩마다 편집 기록 한 줄(되돌리기 한 번). 같은 조정 칸을 둘이 쓰면(밝게·안개 걷기) 겹쳐 보이게
  /// 남은 칩을 처음 순서대로 다시 넣는다.
  Future<void> toggleSuggestion(Suggestion s) async {
    if (!showSuggestions) return;
    final on = suggestedOn;
    final next = on.contains(s) ? [...on.where((x) => x != s)] : [...on, s];
    var stack = state.stack;
    for (final op in stack.active.where(_isSuggested).toList()) {
      stack = stack.remove(op.id);
    }
    for (final x in next) {
      final op = _suggestOp(x, stack);
      if (op != null) stack = stack.apply(op);
    }
    state = state.copyWith(stack: stack);
    await _pushPreview();
    await _persist();
  }

  /// 제안 하나 → 편집 기록 한 줄. 할 수 없는 사진이면 null.
  EditOp? _suggestOp(Suggestion s, EditStack on) {
    ToolDef? tool(String id) => _registry[id];
    Map<String, Object?> last(String id) => {
      ...?tool(id)?.defaults,
      ...?on.active.where((op) => op.type == id && op.enabled).lastOrNull?.params,
    };
    final made = switch (s) {
      Suggestion.level => switch (_tilt) {
        final off? => () {
          final p = last(_rotateTool);
          final (:quarter, tilt: _) = splitAngle((p['angle'] as num?) ?? 0);
          final want = (p['flipH'] == true) != (p['flipV'] == true) ? off : -off;
          return (_rotateTool, {...p, 'angle': joinAngle(quarter, want.clamp(-maxTilt, maxTilt))});
        }(),
        null => null,
      },
      Suggestion.faceLight => (
        regionTool,
        {
          ...last(regionTool),
          regionParam(Region.person, 'Brightness'): ref.read(remoteConfigProvider).suggestFaceLight,
        },
      ),
      Suggestion.brighten => (
        'adjust.basic',
        AutoTone.apply(
          last('adjust.basic'),
          state.autoTone ?? const {},
          (last(_suggestTool(s))['amount'] as num?)?.round() ?? 0,
        ),
      ),
      Suggestion.dehaze => (
        'adjust.basic',
        {...last('adjust.basic'), 'dehaze': ref.read(remoteConfigProvider).suggestDehazeAmount},
      ),
      Suggestion.beautyAuto => (_suggestTool(s), {...?tool(_suggestTool(s))?.defaults}),
    };
    if (made == null || tool(made.$1) == null) return null;
    return EditOp(
      id: _newId(),
      type: made.$1,
      params: made.$2,
      createdAt: DateTime.now(),
      sessionId: '$_suggestSession:${s.name}:${_newId()}',
    );
  }

  /// 자동 보정 값을 미리 만들어 둔다 (긴 변 256 그림, 얼굴이 있으면 얼굴 밝기 기준). 못 하면 도구가 숨는다.
  Future<void> _analyzeTone(String path) async {
    final auto = await ref.read(autoToneProvider).analyze(path);
    if (!ref.mounted || auto == null) return;
    state = state.copyWith(autoTone: auto);
  }

  /// 얼굴형 도구를 쓸 수 있는지 정하려고 얼굴을 찾는다 (기기 안 ML Kit, ADR 0018). 실패하면 빈 목록.
  Future<void> _findFaces(String path) async {
    final faces = await ref.read(faceStoreProvider).facesFor(path);
    if (!ref.mounted) return;
    state = state.copyWith(faces: faces);
    // 사람 가르기는 그다음에 (두 모델을 한꺼번에 돌리지 않는다 — 느려지고 뜨거워진다).
    // 머리 염색이 먼저 — 더 자주 쓴다.
    final parts = await ref.read(partsStoreProvider).partsFor(path);
    if (!ref.mounted) return;
    if (parts != null) state = state.copyWith(parts: parts);
    final person = await ref.read(personStoreProvider).maskFor(path);
    if (!ref.mounted || person == null) return;
    // 창고가 오래된 지도를 버려도 이 화면은 그대로 쓰게 복사해 든다.
    var mine = person.clone();
    // 머리·옷 지도가 있으면 사람 지도 그림의 초록·파랑 칸에 함께 담는다 (부분 보정, ADR 0079).
    if (parts != null && (parts.hair != null || parts.clothes != null)) {
      try {
        final both = await regionMaskOf(mine, parts);
        mine.dispose();
        mine = both;
        _maskParts = parts;
      } on Object catch (_) {
        // 못 담으면 사람·배경만 (머리·옷 알약을 안 띄운다).
      }
    }
    if (!ref.mounted) {
      mine.dispose();
      return;
    }
    ref.onDispose(mine.dispose);
    state = state.copyWith(person: mine);
  }

  /// 사람 지도 그림에 함께 담은 머리·옷 지도 (없으면 null → 머리·옷 알약 없음).
  FaceParts? _maskParts;

  /// 부분 보정에서 고칠 수 있는 부분 (ADR 0079): 사람 지도가 있으면 사람·배경, 머리·옷은 그 지도가 있을 때만.
  List<Region> get regions => [
    if (state.person != null) ...[
      Region.person,
      if (_maskParts?.hair != null) Region.hair,
      if (_maskParts?.clothes != null) Region.clothes,
      Region.background,
    ],
  ];

  /// 이 사진에서 잰 머리카락·목.
  FaceParts? get parts => state.parts;

  /// 고르기 그림에 쓸 사진.
  @override
  String? get sourcePath => state.project?.sourcePath;

  /// 고르기 그림에 넣을 얼굴: 고른 사람, 아니면 가장 큰 얼굴.
  FaceGeometry? get focusFace {
    if (state.pickedFace case final f?) return f;
    FaceGeometry? best;
    var size = 0.0;
    for (final f in state.people) {
      final box = faceBox(f);
      if (box.width * box.height > size) {
        size = box.width * box.height;
        best = f;
      }
    }
    return best;
  }

  /// 비교할 게 있나 (건 보정이 하나라도 있고, 자르기 틀을 고르는 중이 아님).
  bool get canCompare => !cropping && previewPlan.steps.isNotEmpty;

  /// 얼굴형을 그릴 얼굴이 있는가.
  bool get hasFace => state.faces?.any((f) => f.usable) ?? false;

  /// 찾은 얼굴 중에 이가 보이는 얼굴이 있나 (치아 미백 보이기).
  bool get hasTeeth => _targets.any((f) => f.usable && f.teeth != null);

  /// 찾은 얼굴에 지울 만한 잡티가 하나라도 있나 (가장 세게 했을 때 기준 — 잡티 자동 보이기).
  bool get hasBlemishes =>
      _targets.any((f) => f.blemishes.any((b) => b.score >= blemishThreshold(1)));

  /// 지금 고치는 얼굴들: 고른 사람, 아니면 모두.
  List<FaceGeometry> get _targets => switch (state.pickedFace) {
    final f? => [f],
    null => state.faces ?? const [],
  };

  /// 이 도구를 걸 대상. 얼굴 도구만 고른 사람을 따른다 (색·필터는 늘 사진 전체).
  OpTarget _targetFor(ToolDef tool) =>
      liveOnly && state.pickedFace != null && isPerFaceTool(tool.id)
      ? OpTarget(faceId: state.faceId)
      : OpTarget.none;

  /// 얼굴을 고르는 줄을 보일까: 얼굴 도구를 열었고 사진에 얼굴이 둘 이상.
  bool get canPickFace =>
      liveOnly &&
      state.draft != null &&
      isPerFaceTool(state.draft!.tool.id) &&
      state.people.length > 1;

  /// 고칠 사람을 바꾼다 (null = 모두). 앞 사람에게 바꾼 값은 확정해 두고, 같은 도구를 새 사람 값으로 다시 연다.
  Future<void> pickFace(FaceGeometry? face) async {
    final id = face == null ? null : faceIdOf(face);
    final d = state.draft;
    if (id == state.faceId || d == null) return;
    if (d.changed) _applyDraft(d);
    state = state.copyWith(faceId: () => id);
    // 고른 사람에게 없는 도구(이가 안 보이면 치아)면 첫 도구로.
    final tools = toolsIn(d.tool.category);
    openTool(tools.contains(d.tool) || tools.isEmpty ? d.tool : tools.first);
    await _persist();
  }

  /// 사진을 눌러 고르기 ([base] 원본 0~1). 얼굴 밖이면 그대로, 고른 얼굴을 다시 누르면 모두로.
  void pickFaceAt(Offset base) {
    final f = faceAt(base, state.people);
    if (f == null) return;
    unawaited(pickFace(faceIdOf(f) == state.faceId ? null : f));
  }

  PolicyContext get _policy => ref.read(policyContextProvider);

  /// 화면에 보이는 계획: 적용한 스택 + 열어 둔 도구 값.
  /// 막대 한 칸마다 화면 여러 곳이 묻는다 → 기록과 값이 그대로면 만든 것을 준다.
  RenderPlan get previewPlan {
    final from = (
      state.stack,
      state.draft,
      state.project?.id,
      state.faceId,
      state.faces,
      state.autoTone,
      _policy,
      _registry,
      liveOnly,
    );
    if (_preview case (final had, final plan) when had == from) return plan;
    final plan = RenderPlan.build(
      state.draft == null ? state.stack : state.stack.apply(_draftOp(state.draft!)),
      registry: _registry,
      policy: _policy,
      sourceId: state.project?.id,
    );
    _preview = (from, plan);
    return plan;
  }

  (Object, RenderPlan)? _preview;

  /// 아무것도 안 한 계획 (길게 눌러 원본 비교).
  RenderPlan get originalPlan => RenderPlan.build(
    EditStack.empty,
    registry: _registry,
    policy: _policy,
    sourceId: state.project?.id,
  );

  /// 실시간 렌더러가 쓰는 LUT 표 기억 (미리보기·저장 공통).
  LutCache get luts => ref.read(lutCacheProvider);

  RenderPlan get committedPlan => RenderPlan.build(
    state.stack,
    registry: _registry,
    policy: _policy,
    sourceId: state.project?.id,
  );

  EditOp _draftOp(ToolDraft d) => _opOf(d, id: 'draft', at: d.openedAt);

  /// 고치는 값 → 편집 기록 한 줄. 자동 보정(macro)은 그 자체가 아니라 만든 `adjust.basic` 값으로 남긴다 —
  /// 지금 기본 조정의 다른 값(채도 등)은 그대로 두고 자동이 정하는 값만 바꾼다 (ADR 0033).
  EditOp _opOf(ToolDraft d, {required String id, required DateTime at}) {
    if (d.tool.id == 'adjust.auto') {
      final base = state.stack.active
          .where((op) => op.type == 'adjust.basic' && op.enabled)
          .lastOrNull
          ?.params;
      final amount = (d.params['amount'] as num?)?.round() ?? 100;
      return EditOp(
        id: id,
        type: 'adjust.basic',
        params: AutoTone.apply({...?base}, state.autoTone ?? const {}, amount),
        createdAt: at,
      );
    }
    return EditOp(
      id: id,
      type: d.tool.id,
      params: d.params,
      target: _targetFor(d.tool),
      createdAt: at,
    );
  }

  Future<void> _pushPreview() async {
    final id = state.preview?.textureId;
    if (id == null) return;
    final plan = state.comparing
        ? RenderPlan.build(EditStack.empty, registry: _registry, sourceId: state.project?.id)
        : previewPlan;
    await _engine.updatePreview(id, plan).catchError((Object _) {});
  }

  /// 도구 목록: 카테고리 · 출시 범위 · 연령 정책 · 지원 여부로 거른다.
  List<ToolDef> toolsIn(ToolCategory category) {
    final gate = ref.read(paywallGateProvider);
    final e = ref.read(entitlementsProvider);
    final live = liveOnly;
    return [
      for (final t in _registry.byCategory(category))
        if (editorSupports(t) &&
            (!live || liveSupportsTool(t)) &&
            // 실시간 렌더러의 얼굴형·화장은 얼굴 윤곽이 있어야 그린다 — 얼굴을 못 찾은 사진엔 도구를 숨긴다.
            (!live ||
                !(reshapeTools.contains(t.id) ||
                    makeupTools.contains(t.id) ||
                    t.id == 'skin.wrinkle' ||
                    t.id == 'beauty.auto') ||
                hasFace) &&
            // 치아 미백은 사진에 이가 보일 때만 (입을 다문 사진엔 누를 게 없다).
            (!live || t.id != 'skin.teeth' || hasTeeth) &&
            // 붓은 실시간 미리보기 위를 눌러 찍는다 — 네이티브 미리보기(Texture)엔 누를 자리가 아직 없다.
            (live || !(brushTools.contains(t.id) || layerTools.contains(t.id))) &&
            // 잡티 자동은 지울 잡티를 찾은 사진에서만 (깨끗한 얼굴엔 막대를 움직여도 바뀌는 게 없다).
            (!live || t.id != 'skin.blemish.auto' || hasBlemishes) &&
            // 붉은기는 자기 피부색보다 붉은 데가 있는 얼굴에서만.
            (!live || t.id != rednessTool || _targets.any((f) => f.red != null)) &&
            // 자동 보정은 이 사진을 분석해 둔 뒤에만.
            (!t.macro || state.autoTone != null) &&
            // 인물과 배경을 나누는 도구는 사람을 찾은 사진에서만.
            (!live || !personTools.contains(t.id) || state.person != null) &&
            // 염색은 머리카락이 보일 때, 목 톤은 얼굴과 목 색이 다를 때만.
            (!live || t.id != hairTool || state.parts?.hair != null) &&
            (!live || t.id != neckTool || state.parts?.match != null) &&
            gate.toolAccess(t, e, policy: _policy) is! ToolHidden)
          t,
    ];
  }

  /// 묶음 안 작은 탭 (얼굴형: 얼굴·눈·코·입·눈썹). 보일 도구가 있는 것만, 나누지 않는 묶음이면 빈 목록.
  List<ToolPart> partsIn(ToolCategory category) {
    final here = {for (final t in toolsIn(category)) ?t.part};
    return here.length < 2
        ? const []
        : [
            for (final p in ToolPart.values)
              if (here.contains(p)) p,
          ];
  }

  /// 작은 탭: 그 부위의 첫 도구를 연다. 앞 도구 값은 [switchTool] 처럼 남는다.
  Future<void> switchPart(ToolPart part) async {
    final d = state.draft;
    if (d == null || d.tool.part == part) return;
    final first = toolsIn(d.tool.category).where((t) => t.part == part).firstOrNull;
    if (first != null) await switchTool(first);
  }

  /// 네이티브 엔진이 없는 빌드: 실시간 렌더러(ADR 0016)가 그리는 도구·값만.
  bool get liveOnly => !ref.read(fullEngineProvider);

  /// 조절판에 보일 값. 실시간 렌더러만 있으면 그리는 값만 (하이라이트·그림자 등은 엔진이 붙을 때).
  List<ParamDef> paramsOf(ToolDef tool) => [
    for (final p in tool.params)
      if ((!liveOnly || liveSupportsParam(tool, p.name)) && _useful(tool, p.name)) p,
  ];

  /// 지금 고른 값에서는 바꿔도 달라지는 게 없는 조절은 보이지 않는다.
  bool _useful(ToolDef tool, String param) {
    Object? now(String name) => state.draft?.tool.id == tool.id ? state.draft!.params[name] : null;
    return switch ((tool.id, param)) {
      (frameTool, 'size') => (now('frame') ?? 'none') != 'none',
      // 필름은 늘 검은 띠다.
      (frameTool, 'color') => !{'none', 'film', null}.contains(now('frame')),
      (mosaicTool, 'strength') => now('style') != 'erase',
      (drawTool, 'color') => now('style') != 'erase',
      _ => true,
    };
  }

  List<ToolCategory> get categories => [
    for (final c in ToolCategory.values)
      if (toolsIn(c).isNotEmpty) c,
  ];

  void selectCategory(ToolCategory c) => state = state.copyWith(category: c);

  /// 아이콘 줄 + 막대 하나로 여러 도구를 오가는 묶음 (참고 앱 피부 화면, 오너 2026-12-21).
  /// 자르기·돌리기·날짜(편집)만 따로다 — 사진 위 틀·처음 값 버튼이 필요하다.
  static const Set<ToolCategory> deckCategories = {
    ToolCategory.beauty,
    ToolCategory.reshape,
    ToolCategory.makeup,
    ToolCategory.filter,
    ToolCategory.adjust,
    ToolCategory.decor,
  };

  /// 고르기 전엔 '없음'인 도구: 화장은 색·모양·룩을 골라야 칠해진다. 열기만 해도 칠해지면 부위를 둘러보는 동안
  /// 얼굴이 계속 바뀐다. 윤곽(makeup.contour)은 고를 게 없어 처음 값을 보여 준다.
  static bool _choiceFirst(ToolDef t) =>
      t.category == ToolCategory.makeup && t.params.any(_isChoice);

  static bool _isChoice(ParamDef p) =>
      p.type == ParamType.enumeration || (p.type == ParamType.color && p.values.isNotEmpty);

  /// 지금 도구에서 아무것도 안 골랐나 (화장 '없음').
  bool get nothingChosen {
    final d = state.draft;
    return d != null && _choiceFirst(d.tool) && ((d.params['amount'] as num?) ?? 0) <= 0;
  }

  /// 지금 묶음 화면인가.
  bool get inDeck => state.draft != null && deckCategories.contains(state.draft!.tool.category);

  /// 이미 적용한 값이 있으면 그 값에서 시작한다.
  void openTool(ToolDef tool) {
    // 쌓이는 도구(붓)는 매번 빈 값에서 — 지난번 자리를 다시 넣으면 같은 곳이 두 번 들어간다.
    final existing = tool.accumulate
        ? null
        : state.stack.active
              // 고른 사람에게 지금 보이는 값 = 모두에게 건 것 + 그 사람에게만 건 것 중 나중 것.
              .where((op) => op.type == tool.id && op.enabled && _reaches(op, tool))
              .lastOrNull;
    final params = {...tool.defaults, if (_choiceFirst(tool)) 'amount': 0, ...?existing?.params};
    final deck = deckCategories.contains(tool.category);
    state = state.copyWith(
      draft: () => ToolDraft(
        tool: tool,
        params: params,
        openedAt: DateTime.now(),
        applied: existing != null,
      ),
      deckBase: () => deck ? (state.deckBase ?? state.stack) : null,
    );
    _analytics.toolOpen(tool: tool.id);
    unawaited(_pushPreview());
  }

  bool _reaches(EditOp op, ToolDef tool) {
    final id = op.target.faceId;
    return id == null || id == _targetFor(tool).faceId;
  }

  void setParam(String name, Object? value) {
    final d = state.draft;
    if (d == null) return;
    var next = d.withParam(name, value);
    // 화장: '없음'에서 색·모양을 고르면 처음 세기로 칠한다.
    if (nothingChosen && _isChoice(d.tool.params.firstWhere((p) => p.name == name))) {
      next = next.withParam('amount', d.tool.defaults['amount']);
    }
    // 자르기 비율을 바꾸면 그 비율로 가운데에서 가장 크게 다시 잡는다 (옮겨 둔 틀은 버린다).
    if (d.tool.stage == RenderStage.crop && name == 'aspect') next = next.withParam('rect', null);
    state = state.copyWith(draft: () => next);
    unawaited(_pushPreview());
  }

  /// 붓: 원본 0~1 자리 [base] 를 지금 도구의 자리 목록에 더한다 (그림 밖·상한 넘으면 무시).
  void addSpot(Offset base) {
    final d = state.draft;
    if (d == null || d.tool.id != blemishBrush) return;
    if (base.dx < 0 || base.dx > 1 || base.dy < 0 || base.dy > 1) return;
    final spots = [...?(d.params['spots'] as List?)];
    if (spots.length >= maxManualSpots) return;
    setParam('spots', [...spots, healSpotValue(base.dx, base.dy)]);
  }

  /// 붓: 마지막으로 찍은 자리 하나를 뺀다.
  void undoSpot() {
    final d = state.draft;
    final spots = d?.params['spots'];
    if (d == null || spots is! List || spots.isEmpty) return;
    setParam('spots', spots.sublist(0, spots.length - 1));
  }

  /// 손으로 다듬기: 한 획을 더한다.
  void addStroke(PushStroke stroke) {
    final d = state.draft;
    if (d == null || d.tool.id != pushTool || !stroke.draws) return;
    final strokes = [...?(d.params['strokes'] as List?)];
    if (strokes.length >= maxPushStrokes) return;
    setParam('strokes', [...strokes, stroke.toJson()]);
  }

  /// 모자이크: 한 획을 더한다.
  void addMosaic(MosaicStroke stroke) => _addMosaics([stroke]);

  void _addMosaics(List<MosaicStroke> add) {
    final d = state.draft;
    if (d == null || d.tool.id != mosaicTool) return;
    final strokes = [...?(d.params['strokes'] as List?)];
    if (strokes.length + add.length > maxPushStrokes) return;
    // 가린 게 없는데 지우개부터 문지르면 남길 게 없다.
    if (strokes.isEmpty && add.every((s) => s.mode == MosaicMode.erase)) return;
    setParam('strokes', [...strokes, for (final s in add) s.toJson()]);
  }

  /// 지금 고른 모자이크 방식·세기로 획을 바꾼다.
  MosaicStroke mosaicStroke(PushStroke s) => MosaicStroke.from(
    s,
    mode: MosaicMode.of(state.draft?.params['style']),
    strength: ((state.draft?.params['strength'] as num?) ?? 50).round(),
  );

  /// 그리기: 한 획을 더한다.
  void addDraw(DrawStroke stroke) {
    final d = state.draft;
    if (d == null || d.tool.id != drawTool) return;
    final strokes = [...?(d.params['strokes'] as List?)];
    if (strokes.length >= maxPushStrokes) return;
    if (strokes.isEmpty && stroke.pen == DrawPen.erase) return;
    setParam('strokes', [...strokes, stroke.toJson()]);
  }

  /// 지금 고른 펜·색으로 획을 바꾼다.
  DrawStroke drawStroke(PushStroke s) => DrawStroke.from(
    s,
    pen: DrawPen.of(state.draft?.params['style']),
    color: hexColor(state.draft?.params['color']),
  );

  /// 찾은 얼굴을 모두 가린다. 지우개를 들고 있었어도 가리는 방식으로.
  void hideFaces() {
    final size = _space;
    final d = state.draft;
    if (d == null || size == null) return;
    final mode = MosaicMode.of(d.params['style']);
    _addMosaics([
      for (final f in state.faces ?? const <FaceGeometry>[])
        if (f.usable)
          faceStroke(
            f,
            size.baseW,
            size.baseH,
            mode: mode == MosaicMode.erase ? MosaicMode.pixel : mode,
            strength: ((d.params['strength'] as num?) ?? 50).round(),
          ),
    ]);
  }

  // ───────── 글자·스티커 (ADR 0042) ─────────

  /// 화면이 알려 준 지금 자리 계산 (새로 넣는 것의 자리·크기를 정한다).
  DecorSpace? _space;
  // 화면이 그릴 때마다 알려 준다.
  // ignore: use_setters_to_change_properties
  void noteSpace(DecorSpace space) => _space = space;

  @override
  DecorSpace? get decorSpace => _space;

  /// 지금 연 도구의 글자·스티커.
  @override
  List<DecorLayer> get layers => DecorLayer.parseAll(state.draft?.params['layers']);

  @override
  int? get pickedNumber => state.picked;

  @override
  void pickNumber(int? n) => state = state.copyWith(picked: () => n);

  /// 사진 위에서 누른 것을 고른다. 다른 도구의 것이면 그 도구로 넘어간다.
  Future<void> pickLayer(String tool, int? n) async {
    final d = state.draft;
    if (d?.tool.id != tool) {
      final def = _registry[tool];
      if (def == null || !toolsIn(def.category).contains(def)) return;
      if (d == null) {
        openTool(def);
      } else {
        await switchTool(def);
      }
    }
    if (ref.mounted) state = state.copyWith(picked: () => n);
  }

  @override
  void putLayers(List<DecorLayer> next) => setParam('layers', [for (final l in next) l.toJson()]);

  /// 겹치는 순서의 맨 위 (글자·스티커를 함께 센다).
  @override
  int get topZ => [0, for (final p in decorLayersOf(previewPlan)) p.layer.z + 1].reduce(max);

  /// 손으로 다듬기·모자이크: 마지막 한 획을 뺀다.
  void undoStroke() {
    final d = state.draft;
    final strokes = d?.params['strokes'];
    if (d == null || strokes is! List || strokes.isEmpty) return;
    setParam('strokes', strokes.sublist(0, strokes.length - 1));
  }

  /// 지금 고치는 도구를 처음 값으로 (자르기: 자유 비율·전체 그림).
  /// 90° 씩 돌리기 (+1 = 오른쪽). 조금 기울여 둔 것은 그대로.
  void turnQuarter(int by) {
    final (:quarter, :tilt) = _turn;
    setParam('angle', joinAngle(quarter + by, tilt));
  }

  /// 조금 기울이기 (−[maxTilt] ~ [maxTilt], 시계 방향 +).
  void setTilt(double tilt) =>
      setParam('angle', joinAngle(_turn.quarter, tilt.clamp(-maxTilt, maxTilt)));

  /// 보이는 그대로 뒤집기. 뒤집기는 돌리기보다 먼저 그려지므로, 돌린 사진은 각도도 반대로 해야 보이는 방향으로 뒤집힌다.
  void flipPhoto({required bool vertical}) {
    final name = vertical ? 'flipV' : 'flipH';
    final on = state.draft?.params[name] == true;
    final (:quarter, :tilt) = _turn;
    setParam('angle', joinAngle(-quarter, -tilt));
    setParam(name, !on);
  }

  ({int quarter, double tilt}) get _turn => splitAngle((state.draft?.params['angle'] as num?) ?? 0);

  /// 자동 수평: 사진 속 선으로 반듯한 각도를 찾아 기울인다 (ADR 0053). 모르겠으면 아무것도 안 바꾼다.
  Future<LevelResult> autoLevel() async {
    final path = state.project?.sourcePath;
    if (path == null || state.draft?.tool.id != _rotateTool) return LevelResult.unknown;
    final off = await ref
        .read(horizonFinderProvider)
        .tiltOf(path, bend: LiveRecipe.from(previewPlan).bend);
    // 재는 사이에 도구를 닫았으면 손대지 않는다.
    if (!ref.mounted || state.draft?.tool.id != _rotateTool || off == null) {
      return LevelResult.unknown;
    }
    final d = state.draft!.params;
    final want = (d['flipH'] == true) != (d['flipV'] == true) ? off : -off;
    if ((want - _turn.tilt).abs() < Horizon.level) return LevelResult.already;
    setTilt(want.abs() < Horizon.level ? 0 : want);
    return LevelResult.turned;
  }

  void resetDraft() {
    final d = state.draft;
    if (d == null) return;
    state = state.copyWith(
      draft: () => ToolDraft(
        tool: d.tool,
        params: d.tool.defaults,
        openedAt: d.openedAt,
        start: d.start,
        applied: d.applied,
      ),
    );
    unawaited(_pushPreview());
  }

  /// 자르기 틀을 고르는 중 (미리보기는 자르기 전 전체 그림 + 틀).
  bool get cropping => state.draft?.tool.stage == RenderStage.crop;

  /// 묶음 화면에서 다른 도구로. 지금 도구를 바꿨으면 그 값은 확정해 두고 넘어간다 (✕ 면 묶음 전체가 되돌아간다).
  Future<void> switchTool(ToolDef next) async {
    final d = state.draft;
    if (d != null && d.tool.id == next.id) return;
    if (d != null && d.changed) _applyDraft(d);
    openTool(next);
    await _persist();
  }

  /// 세기 막대가 0 이라 그릴 게 없는 값인가 (그대로 ✓ 하면 빈 기록을 남기지 않는다).
  bool _blank(ToolDraft d) =>
      d.params['amount'] == 0 ||
      _emptyBrush(d) ||
      (layerTools.contains(d.tool.id) && (d.params['layers'] as List? ?? const []).isEmpty) ||
      (d.tool.id == frameTool && (d.params['frame'] ?? 'none') == 'none');

  /// 붓을 열어만 보고 아무 데도 안 댔다 (붓 크기만 바꿨어도) — 기록을 남기지 않는다.
  bool _emptyBrush(ToolDraft d) =>
      brushTools.contains(d.tool.id) &&
      // 모자이크는 앞에 가린 것을 이어서 고친다 → 다 지웠으면 '다 지움'도 남겨야 한다.
      !d.applied &&
      (d.params[d.tool.id == blemishBrush ? 'spots' : 'strokes'] as List? ?? const []).isEmpty;

  /// 묶음 화면 아래 탭으로 다른 묶음에: 바꾼 값은 확정하고, 새 묶음의 첫 도구를 연다.
  /// ✕ 는 새 묶음에서 한 것만 되돌린다 (앞 묶음에서 끝낸 일까지 사라지지 않게).
  Future<void> switchCategory(ToolCategory category) async {
    final d = state.draft;
    if (d == null || d.tool.category == category) return;
    if (d.changed) _applyDraft(d);
    final face = state.faceId;
    state = state.copyWith(draft: () => null, deckBase: () => null, category: category);
    final tools = toolsIn(category);
    if (deckCategories.contains(category) && tools.isNotEmpty) {
      state = state.copyWith(faceId: () => face);
      openTool(tools.first);
    } else {
      state = state.copyWith(faceId: () => null);
      await _pushPreview();
    }
    await _persist();
  }

  /// ✕: 묶음 화면이면 들어올 때로 되돌린다. 아니면 열어 둔 값만 버린다.
  void cancelTool() {
    final d = state.draft;
    if (d == null) return;
    _analytics.toolCancel(tool: d.tool.id);
    final base = state.deckBase;
    final restore = base != null && !identical(base, state.stack);
    state = state.copyWith(
      draft: () => null,
      deckBase: () => null,
      stack: restore ? base : null,
      faceId: () => null,
    );
    unawaited(_pushPreview());
    if (restore || _draftKept) unawaited(_persist());
  }

  /// 고치던 값이 있어 그냥 나가면 사라지나.
  bool get losesDraft => switch (state.draft) {
    final d? => d.changed && !_emptyBrush(d),
    null => false,
  };

  /// 지금 판을 되돌리며 닫으면([cancelTool]) 사라지는 것이 있나 — 묶음에서 앞서 고친 도구까지.
  bool get losesDeck {
    final base = state.deckBase;
    return losesDraft || (state.draft != null && base != null && !identical(base, state.stack));
  }

  /// 앱이 뒤로 갈 때: 고치던 값까지 작업에 적어 둔다 — 그대로 꺼져도 남는다. 화면은 고치던 그대로다.
  Future<void> keepDraft() async {
    final (p, d) = (state.project, state.draft);
    if (p == null || d == null || !losesDraft) return;
    _draftKept = true;
    _copy = null;
    final now = DateTime.now();
    final stack = state.stack.apply(_opOf(d, id: _newId(), at: now));
    await ref.read(projectsProvider.notifier).save(p.copyWith(stack: stack, updatedAt: now));
  }

  /// 고치던 값을 버리고 나간다. [keepDraft] 가 적어 둔 것이 있으면 되돌린다.
  Future<void> leaveDraft() async {
    if (_draftKept) await _persist();
  }

  void _applyDraft(ToolDraft d) {
    if (_emptyBrush(d)) return;
    final op = _opOf(d, id: _newId(), at: DateTime.now());
    final amount = d.params['amount'];
    _analytics.toolApply(
      tool: d.tool.id,
      amount: amount is int ? amount : 0,
      durationMs: DateTime.now().difference(d.openedAt).inMilliseconds,
    );
    state = state.copyWith(stack: state.stack.apply(op));
  }

  /// ✓: 열어 둔 값을 확정한다 (묶음 화면이면 묶음 끝). 이미 적용된 값을 안 바꿨으면 기록을 늘리지 않는다.
  Future<void> applyTool() async {
    final d = state.draft;
    if (d == null) return;
    if (d.changed || (!d.applied && !_blank(d))) _applyDraft(d);
    // 다음 도구는 다시 모두에게서 시작한다 (고른 사람을 잊고 다른 도구를 한 사람에게만 거는 일이 없게).
    state = state.copyWith(draft: () => null, deckBase: () => null, faceId: () => null);
    await _pushPreview();
    await _persist();
  }

  /// 내 보정을 입힌 기록의 묶음 번호 = `preset:<내 보정 id>:<얼굴 번호|all>:<새 번호>`.
  static const _presetSession = 'preset';

  List<String>? get _wornSession {
    final parts = state.stack.active.lastOrNull?.sessionId?.split(':');
    return parts != null && parts.length == 4 && parts.first == _presetSession ? parts : null;
  }

  /// 방금 입혀 둔 내 보정 (그 뒤에 다른 걸 고쳤으면 null).
  String? get wornPreset => _wornSession?[1];

  /// 사진 속 얼굴들 (왼쪽부터).
  List<FaceGeometry> get people => state.people;

  /// 얼굴 보정을 걸기 전에 누구인지 물어야 하는 사진 (얼굴 둘 이상).
  bool get asksWho => liveOnly && state.people.length > 1;

  /// 이 사람에게만 건 값이 있는 얼굴들 — 누구 보정을 저장할지 물어야 하는가.
  List<FaceGeometry> get ownFaces {
    final ids = committedPlan.faceIds;
    return [
      for (final f in state.people)
        if (ids.any((id) => identical(faceById(id, state.people), f))) f,
    ];
  }

  /// 지금 적용된 값을 내 보정으로. [face] 가 null 이면 모두에게 건 값만.
  /// 다시 찾은 얼굴 번호가 조금 달라도 저장된 번호로 읽는다.
  BeautyPreset presetNow({String? name, FaceGeometry? face, bool withImage = true}) =>
      BeautyPreset.fromStack(
        state.stack,
        id: _newId(),
        name: name ?? '',
        faceId: face == null
            ? null
            : committedPlan.faceIds
                      .where((id) => identical(faceById(id, state.people), face))
                      .firstOrNull ??
                  faceIdOf(face),
        withImage: withImage,
        registry: _registry,
      );

  /// 저장할 보정이 있나 (입혀 둔 내 보정 그대로면 또 저장하게 하지 않는다).
  bool get canSavePreset =>
      wornPreset == null &&
      (!presetNow().isEmpty || ownFaces.any((f) => !presetNow(face: f).isEmpty));

  /// 내 보정을 입힌다. [face] 가 null 이면 모두에게. 방금 입힌 다른 내 보정은 바꿔 입는다 (겹쳐 쌓이지 않게).
  /// 그릴 게 하나도 없으면(얼굴이 없는 사진에 얼굴 보정만) false.
  Future<bool> wearPreset(BeautyPreset preset, {FaceGeometry? face}) async {
    final path = state.project?.sourcePath;
    if (path == null || state.draft != null) return false;
    var faces = state.faces;
    if (liveOnly && faces == null) {
      faces = await ref.read(faceStoreProvider).facesFor(path);
      if (!ref.mounted || state.draft != null) return false;
    }
    final none = liveOnly && !(faces?.any((f) => f.usable) ?? false);
    final target = face == null ? 'all' : '${faceIdOf(face)}';
    final worn = _wornSession;
    final base = worn != null && worn[2] == target ? state.stack.undo() : state.stack;
    final next = preset.applyTo(
      base,
      faceIds: none
          ? const []
          : face == null
          ? null
          : [faceIdOf(face)],
      newId: _newId,
      now: DateTime.now(),
      sessionId: '$_presetSession:${preset.id}:$target:${_newId()}',
      registry: _registry,
    );
    final added = next.active.length - base.active.length;
    if (added == 0) return false;
    _analytics.presetApply(tools: added, who: face == null ? EvWho.all : EvWho.one);
    state = state.copyWith(stack: next);
    await _pushPreview();
    await _persist();
    return true;
  }

  Future<void> undo() async {
    if (!state.stack.canUndo) return;
    state = state.copyWith(stack: state.stack.undo(), draft: () => null, deckBase: () => null);
    await _pushPreview();
    await _persist();
  }

  Future<void> redo() async {
    if (!state.stack.canRedo) return;
    state = state.copyWith(stack: state.stack.redo(), draft: () => null, deckBase: () => null);
    await _pushPreview();
    await _persist();
  }

  void setComparing({required bool on}) {
    if (state.comparing == on) return;
    state = state.copyWith(comparing: on);
    unawaited(_pushPreview());
  }

  /// 편집할 때마다 프로젝트를 저장한다. 앱이 꺼져도 이어서 고칠 수 있게.
  Future<void> _persist() async {
    final p = state.project;
    if (p == null) return;
    _copy = null;
    _draftKept = false;
    final next = p.copyWith(stack: state.stack, updatedAt: DateTime.now());
    state = state.copyWith(project: next);
    await ref.read(projectsProvider.notifier).save(next);
  }

  /// PRO 가 필요한 도구가 계획에 들어 있는지 (미리보기 안내용).
  bool get hasLockedPro {
    if (ref.read(entitlementsProvider).isPro) return false;
    return previewPlan.proToolIds.isNotEmpty;
  }

  /// [toLibrary] 는 화면이 보관함 저장 권한을 확인한 결과. [album] 은 Android 폴더 이름.
  /// [withoutPro] 면 PRO 도구 단계만 빼고 저장한다 (프로젝트 편집 기록은 그대로 — ADR 0019, 저장이 막히지 않게).
  /// [again] 이면 이미 저장한 사진이라도 다시 넣는다 (앨범에서 지웠거나 저장 설정을 바꿨을 때).
  Future<SaveOutcome> save({
    required bool toLibrary,
    required String album,
    bool withoutPro = false,
    bool again = false,
  }) async {
    if (_saving) return const SaveFailed(EngineErrorCode.cancelled);
    _saving = true;
    // 저장하는 동안 화면을 닫아도 보관함에 넣는 데까지 끝낸다.
    final hold = ref.keepAlive();
    try {
      return await _save(toLibrary: toLibrary, album: album, withoutPro: withoutPro, again: again);
    } finally {
      _saving = false;
      hold.close();
    }
  }

  Future<SaveOutcome> _save({
    required bool toLibrary,
    required String album,
    required bool withoutPro,
    required bool again,
  }) async {
    if (state.project == null) return const SaveFailed(EngineErrorCode.decode);
    if (state.draft != null) await applyTool();
    // applyTool 이 프로젝트를 새 스택으로 바꿨다. 앞에서 잡아 둔 프로젝트로 저장하면
    // 마지막 편집이 날아간다.
    final p = state.project;
    if (p == null) return const SaveFailed(EngineErrorCode.decode);
    final plan = withoutPro ? _planWithoutPro(committedPlan) : committedPlan;
    final decision = ref.read(paywallGateProvider).export(plan, ref.read(entitlementsProvider));
    if (!decision.allowed) {
      final baked = committedPlan.baked.any(isProStep);
      return SaveNeedsPro(decision.lockedProTools, canSaveWithout: !withoutPro && !baked);
    }
    // 워터마크·해상도가 다르면 다른 결과다 (PRO 가 된 뒤 깨끗한 사진으로 다시 저장할 수 있게).
    final key = Project.exportKey(
      plan.hash,
      watermark: decision.watermark,
      maxLongEdge: decision.maxLongEdge,
    );
    if (!again && p.isSavedAs(key)) {
      final out = await _outOf(p, plan);
      return SaveAlreadySaved(path: File(out).existsSync() ? out : null);
    }

    state = state.copyWith(save: SaveStatus.saving);
    try {
      final out = await _outOf(p, plan);
      final settings = ref.read(appSettingsProvider);
      final result = await _engine.export(
        ExportRequest(
          sourcePath: p.sourcePath,
          plan: plan,
          outPath: out,
          maxLongEdge: decision.maxLongEdge ?? 0,
          watermark: decision.watermark,
          keepLocation: settings.keepLocation,
          retouchedLabel: settings.retouchedLabel,
        ),
      );
      final inLibrary = toLibrary && await _saveToLibrary(result.path, p, album: album);
      // 보관함에 못 넣었으면 '저장됨'으로 남기지 않는다. 다시 누르면 다시 저장한다.
      // 저장하는 사이에 고친 것이 있으면 그 기록 위에 적는다 (누른 순간의 기록으로 덮지 않게).
      final now = state.project ?? p;
      final saved = inLibrary
          ? now.copyWith(
              stack: state.stack,
              exportedHash: result.renderHash,
              exportedKey: key,
              updatedAt: DateTime.now(),
            )
          : now;
      state = state.copyWith(project: saved, save: SaveStatus.done);
      if (inLibrary) {
        _copy = null;
        await ref.read(projectsProvider.notifier).save(saved);
      }
      _analytics.exportSuccess(
        source: EvExportSuccessSource.gallery,
        toolsUsed: [for (final s in plan.steps) s.tool.id],
        format: EvFormat.jpeg,
        hdr: false,
      );
      return SaveDone(result, inLibrary: inLibrary);
    } on EngineException catch (e) {
      state = state.copyWith(save: SaveStatus.idle);
      return SaveFailed(e.code);
    } on Object catch (e) {
      // 앱 안에서 그려 파일로 쓰는 길은 엔진 오류가 아닌 것도 던진다 (공간 부족·원본 없음·풀기 실패).
      state = state.copyWith(save: SaveStatus.idle);
      return SaveFailed(
        e is PathNotFoundException ? EngineErrorCode.decode : EngineErrorCode.unknown,
        noSpace: e is FileSystemException && e.osError?.errorCode == _noSpace,
      );
    }
  }

  /// 남은 공간이 없다 (ENOSPC, 안드로이드·아이폰 같음).
  static const _noSpace = 28;

  Future<String> _outOf(Project p, RenderPlan plan) async {
    final dirs = await ref.read(appDirsProvider.future);
    return '${(await dirs.exports).path}/${p.id}-${plan.hash.substring(0, 8)}.jpg';
  }

  /// PRO 단계만 뺀 계획 (적용한 편집 순서 그대로).
  RenderPlan _planWithoutPro(RenderPlan plan) => RenderPlan.build(
    dropPro(state.stack, plan),
    registry: _registry,
    policy: _policy,
    sourceId: state.project?.id,
  );

  /// 결과를 보관함에 넣는다. '원본도 함께 저장'이 켜져 있으면 원본은 처음 한 번만 넣는다.
  Future<bool> _saveToLibrary(String path, Project p, {required String album}) {
    final settings = ref.read(appSettingsProvider);
    return ref
        .read(librarySaverProvider)
        .save(
          path,
          album: album,
          keepLocation: settings.keepLocation,
          original: settings.saveOriginal && p.exportedHash == null ? p.sourcePath : null,
        );
  }

  void resetSaveStatus() => state = state.copyWith(save: SaveStatus.idle);
}

final NotifierProviderFamily<EditorController, EditorState, EditorArgs> editorControllerProvider =
    NotifierProvider.autoDispose.family<EditorController, EditorState, EditorArgs>(
      EditorController.new,
    );
