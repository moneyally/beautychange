import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/l10n/camera_labels.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:material_ui/material_ui.dart';

/// 칸 이름: 카메라 묶음이면 그 이름, 아니면 필터 이름 (null 필터 = 원본).
String slotLabel(AppLocalizations l, FilterSlot slot) => switch (slot.camera) {
  _ when slot.saved != null => slot.saved!.name,
  final c? => cameraLabel(l, c.id),
  null => filterLabel(l, slot.filter?.id),
};

/// 작은 그림에 [layer] 를 입힌다 — 색·빛·입자·날짜까지 저장(DartExporter)과 같은 함수, 같은 순서.
///
/// 띠 동그라미와 카메라 고르는 카드가 쓴다. [paper] 면 프레임(종이 테두리)도 두른다 → 그림이 그만큼 커진다.
/// 카드가 작아 날짜·종이가 읽히지 않는 띠에서는 끈다.
Future<ui.Image> bakeLook(
  ui.Image frame,
  FilterLayer layer,
  LutCache luts, {
  CameraLens lens = CameraLens.rear,
  AssetBundle? bundle,
  DateTime? date,
  bool paper = true,
}) async {
  final id = filterIdOfAsset(layer.lutAsset);
  final r = LiveRecipe.from(capturePlan(layer));
  final photo = Size(frame.width.toDouble(), frame.height.toDouble());
  final filtered = id == null || r.filterAmount <= 0
      ? null
      : await bakeLut(
          frame,
          await luts.table(id, lens: lens, bundle: bundle),
          amount: r.filterAmount,
        );
  final grain = await grainFor(r.effects);
  final edge = paper ? r.frame : null;
  final whole = framedSize(edge, photo);
  final outer = Size(whole.width.roundToDouble(), whole.height.roundToDouble());
  final inner = photoIn(edge, photo, outer);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (edge != null) {
    paintFrameBack(canvas, outer, inner, edge);
    canvas
      ..save()
      ..translate(inner.left, inner.top)
      ..clipRect(Offset.zero & photo);
  }
  // 색은 이미 구웠다 (filterAmount 를 또 섞지 않게 구운 것만 한 장으로 그린다).
  final done = filtered ?? frame;
  void result(Canvas c) => c.drawImage(done, Offset.zero, Paint());
  result(canvas);
  if (hasEffects(r.effects)) {
    paintRecipeEffects(canvas, photo, frame, r, grain: grain, result: result);
  }
  if (r.stamp case final stamp? when paper) {
    paintStamp(canvas, photo, stamp, date ?? DateTime.now());
  }
  if (edge != null) {
    canvas.restore();
    paintFrameFront(canvas, outer, inner, edge);
  }
  final picture = recorder.endRecording();
  final out = await picture.toImage(outer.width.round(), outer.height.round());
  picture.dispose();
  filtered?.dispose();
  return out;
}
