import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';

/// 한 번에 고르는 장수. 저장은 한 장씩이라 메모리는 늘 한 장 몫이지만, 더 많으면 기다리는 시간이 길어진다.
const batchMaxPhotos = 20;

const beautyAutoTool = 'beauty.auto';
const adjustTool = 'adjust.basic';
const filterTool = 'filter.lut';

/// 여러 장에 똑같이 입힐 보정 한 벌.
@immutable
class BatchLook {
  const new({this.preset, this.beauty = 0, this.tone = 0, this.filter, this.amount = 100});

  /// 저장해 둔 내 보정 (null = 없음).
  final BeautyPreset? preset;

  /// 원탭 보정 세기 0~100. 얼굴이 있는 사진에만 들어간다.
  final int beauty;

  /// 자동 톤 세기 0~100. 값은 사진마다 따로 잰 것.
  final int tone;

  final String? filter;
  final int amount;

  bool get isEmpty => preset == null && beauty == 0 && tone == 0 && filter == null;

  BatchLook copyWith({int? beauty, int? tone}) => BatchLook(
    preset: preset,
    beauty: beauty ?? this.beauty,
    tone: tone ?? this.tone,
    filter: filter,
    amount: amount,
  );

  BatchLook withPreset(BeautyPreset? p) =>
      BatchLook(preset: p, beauty: beauty, tone: tone, filter: filter, amount: amount);

  BatchLook withFilter(String? id, int amount) =>
      BatchLook(preset: preset, beauty: beauty, tone: tone, filter: id, amount: amount);

  /// 이 사진에 들어갈 편집 기록. [auto] = 이 사진을 재서 나온 자동 톤 값 (못 쟀으면 null).
  /// 내 보정을 먼저 입히고, 여기서 직접 고른 것이 그 위를 덮는다 — 편집기에서 하나씩 누른 것과 같은 기록이라
  /// 편집기로 넘기면 그대로 이어서 고칠 수 있다.
  EditStack stackFor({required bool hasFace, required Map<String, int>? auto, DateTime? at}) {
    final now = at ?? DateTime.fromMillisecondsSinceEpoch(0);
    var n = 0;
    String id() => 'batch.${n++}';
    var stack = EditStack.empty;
    void add(String tool, Map<String, Object?> params) {
      stack = stack.apply(EditOp(id: id(), type: tool, params: params, createdAt: now));
    }

    if (preset case final p?) {
      stack = p.applyTo(
        stack,
        faceIds: hasFace ? null : const [],
        newId: id,
        now: now,
        sessionId: 'batch.preset',
      );
    }
    if (tone > 0 && auto != null) {
      final base = stack.active.where((op) => op.type == adjustTool).lastOrNull?.params;
      add(adjustTool, AutoTone.apply({...?base}, auto, tone));
    }
    if (beauty > 0 && hasFace) add(beautyAutoTool, {'amount': beauty});
    if (filter case final f?) add(filterTool, {'filter': f, 'amount': amount});
    return stack;
  }

  @override
  bool operator ==(Object other) =>
      other is BatchLook &&
      other.preset?.id == preset?.id &&
      other.beauty == beauty &&
      other.tone == tone &&
      other.filter == filter &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(preset?.id, beauty, tone, filter, amount);
}
