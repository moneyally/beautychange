import 'dart:convert';
import 'dart:io';

import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 만든 결과 하나 (앱 안 보관함). 서버는 보관 시간이 지나면 지우므로 결과는 받는 즉시 여기 둔다.
@immutable
class AiHistoryEntry {
  const new({
    required this.jobId,
    required this.template,
    required this.createdAt,
    this.paths = const [],
    this.status = 'pending',
  });

  factory fromJson(Map<String, Object?> j) => AiHistoryEntry(
    jobId: j['job']! as String,
    template: j['template']! as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(j['at']! as int, isUtc: true),
    paths: [for (final p in (j['paths'] as List?) ?? const []) p as String],
    status: j['status'] as String? ?? 'pending',
  );

  final String jobId;
  final String template;
  final DateTime createdAt;

  /// 앱 폴더의 결과 파일.
  final List<String> paths;

  /// pending | done | failed | blocked | expired
  final String status;

  bool get pending => status == 'pending';

  AiHistoryEntry copyWith({List<String>? paths, String? status}) => AiHistoryEntry(
    jobId: jobId,
    template: template,
    createdAt: createdAt,
    paths: paths ?? this.paths,
    status: status ?? this.status,
  );

  Map<String, Object?> toJson() => {
    'job': jobId,
    'template': template,
    'at': createdAt.toUtc().millisecondsSinceEpoch,
    'paths': paths,
    'status': status,
  };
}

/// 결과 보관함 (최근 [max]개). 목록은 기기 설정에, 사진은 앱 폴더 ai_results/ 에.
class AiHistory extends Notifier<List<AiHistoryEntry>> {
  static const _key = 'ai.history.v1';
  static const max = 100;

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  List<AiHistoryEntry> build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const [];
    try {
      return [
        for (final e in jsonDecode(raw) as List) AiHistoryEntry.fromJson(e as Map<String, Object?>),
      ];
    } on Object {
      return const [];
    }
  }

  Future<void> _save(List<AiHistoryEntry> next) async {
    final kept = next.take(max).toList();
    for (final gone in next.skip(max)) {
      for (final p in gone.paths) {
        final f = File(p);
        if (f.existsSync()) await f.delete();
      }
    }
    state = kept;
    await _prefs.setString(_key, jsonEncode([for (final e in kept) e.toJson()]));
  }

  /// 만들기를 보냈을 때. 같은 작업이면 다시 넣지 않는다 (같은 요청 두 번).
  Future<void> started(String jobId, String template) async {
    if (state.any((e) => e.jobId == jobId)) return;
    await _save([
      AiHistoryEntry(jobId: jobId, template: template, createdAt: DateTime.now().toUtc()),
      ...state,
    ]);
  }

  /// 결과를 받아 앱 폴더에 저장한다.
  Future<AiHistoryEntry> finished(String jobId, List<Uint8List> images) async {
    final dirs = await ref.read(appDirsProvider.future);
    final dir = await Directory('${dirs.root.path}/ai_results').create(recursive: true);
    final paths = <String>[];
    for (var i = 0; i < images.length; i++) {
      final f = File('${dir.path}/${jobId}_$i.png');
      await f.writeAsBytes(images[i], flush: true);
      paths.add(f.path);
    }
    return await _update(jobId, (e) => e.copyWith(paths: paths, status: 'done'));
  }

  Future<AiHistoryEntry> markStatus(String jobId, String status) async =>
      await _update(jobId, (e) => e.copyWith(status: status));

  Future<AiHistoryEntry> _update(String jobId, AiHistoryEntry Function(AiHistoryEntry) f) async {
    final i = state.indexWhere((e) => e.jobId == jobId);
    final base = i < 0
        ? AiHistoryEntry(jobId: jobId, template: '', createdAt: DateTime.now().toUtc())
        : state[i];
    final updated = f(base);
    final next = [...state];
    if (i < 0) {
      next.insert(0, updated);
    } else {
      next[i] = updated;
    }
    await _save(next);
    return updated;
  }

  /// 결과 한 장을 숨긴다 (신고한 장, ADR 0022): 파일을 지우고 목록에서 뺀다. 다른 장은 그대로.
  /// 장이 하나도 안 남으면 기록째 지운다.
  Future<void> hideResult(String jobId, String path) async {
    final e = state.where((e) => e.jobId == jobId).firstOrNull;
    if (e == null) return;
    final f = File(path);
    if (f.existsSync()) await f.delete();
    final rest = [
      for (final p in e.paths)
        if (p != path) p,
    ];
    if (rest.isEmpty) {
      await remove(jobId);
    } else {
      await _update(jobId, (x) => x.copyWith(paths: rest));
    }
  }

  Future<void> remove(String jobId) async {
    final e = state.where((e) => e.jobId == jobId).firstOrNull;
    if (e == null) return;
    for (final p in e.paths) {
      final f = File(p);
      if (f.existsSync()) await f.delete();
    }
    await _save([
      for (final x in state)
        if (x.jobId != jobId) x,
    ]);
  }
}

final aiHistoryProvider = NotifierProvider<AiHistory, List<AiHistoryEntry>>(AiHistory.new);

/// 결과 파일 이름(`{jobId}_{n}.png`)에서 서버 결과 번호 n. 숨긴 장이 있어도 번호가 어긋나지 않게 이름에서 읽는다.
int? aiResultIndexOf(String path) {
  final m = RegExp(r'[_-](\d+)\.png$').firstMatch(path);
  return m == null ? null : int.parse(m.group(1)!);
}
