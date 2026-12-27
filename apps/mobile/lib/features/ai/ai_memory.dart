import 'dart:convert';

import 'package:beautychange/core/state/providers.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 소담이 기억해 둔 취향 한 줄 (사용자가 대화에서 말로 알려 준 것, ADR 0075 보탬 3).
class AiMemoryNote {
  const new({required this.text, required this.saved, required this.used});

  factory fromJson(Map<String, Object?> j) {
    final saved = DateTime.tryParse(j['saved'] as String? ?? '') ?? DateTime.now();
    return AiMemoryNote(
      text: j['text']! as String,
      saved: saved,
      used: DateTime.tryParse(j['used'] as String? ?? '') ?? saved,
    );
  }

  final String text;
  final DateTime saved;

  /// 마지막으로 소담에게 같이 보낸 때. [aiMemoryDays] 동안 안 쓰면 지운다.
  final DateTime used;

  Map<String, Object?> toJson() => {
    'text': text,
    'saved': saved.toIso8601String(),
    'used': used.toIso8601String(),
  };
}

/// 서버가 이번 말에서 뽑은 것: 새로 기억할 한 줄과, 그 줄로 고칠 앞 기억.
@immutable
class AiRemember {
  const new({required this.text, this.replaces});

  static List<AiRemember> listFrom(Object? v) => [
    if (v case final List<Object?> list)
      for (final e in list)
        if (e case {'text': final String t} when t.trim().isNotEmpty)
          AiRemember(
            text: t.trim(),
            replaces: switch (e['replaces']) {
              final String r when r.trim().isNotEmpty => r.trim(),
              _ => null,
            },
          ),
  ];

  final String text;
  final String? replaces;

  @override
  bool operator ==(Object other) =>
      other is AiRemember && other.text == text && other.replaces == replaces;

  @override
  int get hashCode => Object.hash(text, replaces);
}

/// 켜짐 여부 + 적어 둔 줄들.
class AiMemoryState {
  const new({this.on = false, this.notes = const []});

  final bool on;
  final List<AiMemoryNote> notes;

  /// 소담에게 같이 보낼 줄 (꺼져 있으면 없음).
  List<String> get sendable => on ? [for (final n in notes) n.text] : const [];
}

/// 소담 취향 기억. **폰에만 둔다** (얼굴 사진 옆 정보라 서버에 오래 두지 않는다 — 서버엔 말과 같이 24시간).
/// 끄면 적어 둔 것도 지운다. [aiMemoryDays] 동안 대화에 안 쓴 줄은 지우고, [aiMemoryMax] 줄까지만 (오래 안 쓴 것부터 밀림).
class AiMemory extends Notifier<AiMemoryState> {
  static const _onKey = 'ai.memory_on.v1';
  static const _notesKey = 'ai.memory.v1';

  /// 시험에서 날짜를 바꾼다.
  DateTime Function() now = DateTime.now;

  @override
  AiMemoryState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final on = prefs.getBool(_onKey) ?? false;
    var notes = <AiMemoryNote>[];
    try {
      final raw = prefs.getString(_notesKey);
      if (raw != null) {
        notes = [
          for (final e in jsonDecode(raw) as List<Object?>)
            if (e case final Map<String, Object?> m when m['text'] is String)
              AiMemoryNote.fromJson(m),
        ];
      }
    } on FormatException {
      notes = [];
    }
    final fresh = _fresh(notes);
    return AiMemoryState(on: on, notes: on ? fresh : const []);
  }

  List<AiMemoryNote> _fresh(List<AiMemoryNote> notes) {
    final cut = now().subtract(const Duration(days: aiMemoryDays));
    return [
      for (final n in notes)
        if (n.used.isAfter(cut)) n,
    ];
  }

  Future<void> _store(AiMemoryState s) async {
    state = s;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(_onKey, s.on);
    await prefs.setString(_notesKey, jsonEncode([for (final n in s.notes) n.toJson()]));
  }

  /// 켜기·끄기. 끄면 적어 둔 것도 지운다.
  Future<void> setOn({required bool on}) =>
      _store(AiMemoryState(on: on, notes: on ? state.notes : const []));

  /// 서버가 뽑은 것을 적는다 (켜져 있을 때만). 고칠 줄은 바꾸고, 잊을 줄은 지우고, 같은 줄은 두 번 안 적는다.
  Future<void> apply(List<AiRemember> add, List<String> forget) async {
    if (!state.on || (add.isEmpty && forget.isEmpty)) return;
    final t = now();
    final drop = {...forget, for (final a in add) ?a.replaces};
    final notes = [
      for (final n in state.notes)
        if (!drop.contains(n.text) && !add.any((a) => a.text == n.text)) n,
      for (final a in add) AiMemoryNote(text: a.text, saved: t, used: t),
    ];
    // 넘치면 오래 안 쓴 것부터 뺀다 (방금 적은 것은 남는다).
    while (notes.length > aiMemoryMax) {
      final oldest = notes.reduce((a, b) => a.used.isBefore(b.used) ? a : b);
      notes.remove(oldest);
    }
    await _store(AiMemoryState(on: true, notes: notes));
  }

  /// 소담에게 같이 보냈다 → 쓴 날을 오늘로 (안 쓰는 줄만 저절로 지워진다).
  Future<void> used() async {
    if (!state.on || state.notes.isEmpty) return;
    final t = now();
    await _store(
      AiMemoryState(
        on: true,
        notes: [for (final n in state.notes) AiMemoryNote(text: n.text, saved: n.saved, used: t)],
      ),
    );
  }

  Future<void> remove(String text) => _store(
    AiMemoryState(
      on: state.on,
      notes: [
        for (final n in state.notes)
          if (n.text != text) n,
      ],
    ),
  );

  Future<void> clear() => _store(AiMemoryState(on: state.on));
}

final aiMemoryProvider = NotifierProvider<AiMemory, AiMemoryState>(AiMemory.new);
