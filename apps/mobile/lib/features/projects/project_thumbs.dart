import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 프로젝트의 편집 계획 — 편집기·저장과 같은 도구 목록·정책(나이 상한 등)으로 만든다.
/// 목록의 '저장됨' 표시와 썸네일이 편집기에서 저장한 결과와 같은 계획을 보게.
RenderPlan projectPlan(
  Project p, {
  required ToolRegistry registry,
  required PolicyContext policy,
}) => RenderPlan.build(p.stack, registry: registry, policy: policy, sourceId: p.id);

/// 작업 카드 썸네일: 편집한 모습을 긴 변 [longEdge] 로 작게 그린 JPEG (ADR 0029 6).
///
/// - 그리기는 저장과 같은 엔진 길(`RenderEngine.export`)이라 카드 = 저장했을 때 모습.
/// - 파일 이름 `<프로젝트>.<계획 해시 앞 16자>.jpg` — 편집이 바뀌면 이름도 바뀌어 옛 그림이 남지 않고,
///   새 그림을 쓰면 같은 프로젝트의 옛 파일은 지운다. DB 칸이 따로 없다 (파일 = 원본).
/// - 한 번에 하나씩만 그린다. 편집 중에 여러 번 부르면 마지막 계획만 그린다 (중간 것은 건너뜀).
/// - 그리지 못하면(엔진 오류) 이번 실행에선 다시 시도하지 않고 카드는 원본 사진을 보여 준다.
class ProjectThumbs {
  new({required this.engine, required this.dir});

  static const longEdge = 480;
  static const quality = 85;

  final RenderEngine engine;
  final Future<Directory> Function() dir;

  final _ready = <String, String>{};
  final _failed = <String>{};
  final _pending = <String, Future<String?>>{};

  /// 프로젝트마다 가장 최근에 부탁받은 계획 해시.
  final _latest = <String, String>{};
  Future<void>? _queue;

  static String fileName(String projectId, String planHash) =>
      '$projectId.${planHash.substring(0, 16)}.jpg';

  static String _key(String id, String hash) => '$id|$hash';

  /// 이미 그린 썸네일 (없으면 null).
  String? cached(String projectId, RenderPlan plan) => _ready[_key(projectId, plan.hash)];

  /// 썸네일 경로. 편집이 없으면(원본 그대로) null — 카드는 원본을 보여 준다.
  Future<String?> of(Project p, RenderPlan plan) {
    if (plan.steps.isEmpty) return Future.syncValue(null);
    final key = _key(p.id, plan.hash);
    final hit = _ready[key];
    if (hit != null) return Future.syncValue(hit);
    if (_failed.contains(key)) return Future.syncValue(null);
    _latest[p.id] = plan.hash;
    return _pending.putIfAbsent(key, () {
      final job = (_queue ?? Future<void>.value()).then((_) => _make(p, plan));
      _queue = job.then((_) {}, onError: (Object _) {});
      return job.whenComplete(() {
        unawaited(_pending.remove(key));
      });
    });
  }

  Future<String?> _make(Project p, RenderPlan plan) async {
    // 줄을 서는 동안 편집이 더 바뀌었으면 이 계획은 건너뛴다 (다음 부탁이 새 계획으로 그린다).
    if (_latest[p.id] != plan.hash) return null;
    final key = _key(p.id, plan.hash);
    try {
      final d = await dir();
      final name = fileName(p.id, plan.hash);
      final out = File('${d.path}/$name');
      if (!out.existsSync()) {
        final r = await engine.export(
          ExportRequest(
            sourcePath: p.sourcePath,
            plan: plan,
            outPath: out.path,
            maxLongEdge: longEdge,
            quality: quality,
          ),
        );
        if (r.path != out.path || !out.existsSync()) {
          _failed.add(key);
          return null;
        }
      }
      // 파일을 지우기 전에 기억도 지운다 — 되돌려서 앞 편집으로 오면 다시 그려야 한다 (지운 파일을 가리키지 않게).
      _ready.removeWhere((k, _) => k != key && k.startsWith('${p.id}|'));
      await _dropOthers(d, p.id, keep: name);
      return _ready[key] = out.path;
    } on Object {
      _failed.add(key);
      return null;
    }
  }

  static Future<void> _dropOthers(Directory d, String id, {required String keep}) async {
    if (!d.existsSync()) return;
    await for (final f in d.list()) {
      final name = f.uri.pathSegments.last;
      if (f is File && name != keep && name.startsWith('$id.')) {
        try {
          await f.delete();
        } on FileSystemException {
          // 남은 작은 그림은 다음에 새로 그릴 때 다시 지운다.
        }
      }
    }
  }

  /// 완전히 지워진 프로젝트들의 썸네일을 지운다.
  static Future<void> forget(Directory d, Iterable<String> ids) async {
    if (!d.existsSync()) return;
    final prefixes = [for (final id in ids) '$id.'];
    if (prefixes.isEmpty) return;
    await for (final f in d.list()) {
      final name = f.uri.pathSegments.last;
      if (f is File && prefixes.any(name.startsWith)) {
        try {
          await f.delete();
        } on FileSystemException {
          // 앱 저장 공간만 조금 차지한다.
        }
      }
    }
  }
}

final projectThumbsProvider = Provider<ProjectThumbs>(
  (ref) => ProjectThumbs(
    engine: ref.watch(renderEngineProvider),
    dir: () async => await (await ref.read(appDirsProvider.future)).thumbs,
  ),
);
