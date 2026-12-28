import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/widgets/rounded_image.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/camera/live/live_shader.dart';
import 'package:beautychange/features/camera/live_thumbs.dart';
import 'package:beautychange/features/camera/look_bake.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/lut_files.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/fake_live_source.dart';
import 'support/test_app.dart';

/// NV21 프레임 (센서 [w]×[h]). [y] 가 밝기, 색은 회색 (U = V = 128).
CameraFrame nv21(
  int w,
  int h,
  int Function(int x, int y) y, {
  int rotation = 0,
  bool mirror = false,
}) {
  final bytes = Uint8List(w * h * 3 ~/ 2)..fillRange(w * h, w * h * 3 ~/ 2, 128);
  for (var sy = 0; sy < h; sy++) {
    for (var sx = 0; sx < w; sx++) {
      bytes[sy * w + sx] = y(sx, sy);
    }
  }
  return CameraFrame(
    width: w,
    height: h,
    format: FrameFormat.nv21,
    planes: [FramePlane(bytes, bytesPerRow: w)],
    rotation: rotation,
    mirror: mirror,
  );
}

/// BGRA 프레임 (줄 끝 여백 [pad] 바이트).
CameraFrame bgra(int w, int h, (int, int, int) Function(int x, int y) rgb, {int pad = 0}) {
  final row = w * 4 + pad;
  final bytes = Uint8List(row * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (r, g, b) = rgb(x, y);
      final i = y * row + x * 4;
      bytes[i] = b;
      bytes[i + 1] = g;
      bytes[i + 2] = r;
      bytes[i + 3] = 255;
    }
  }
  return CameraFrame(
    width: w,
    height: h,
    format: FrameFormat.bgra8888,
    planes: [FramePlane(bytes, bytesPerRow: row, bytesPerPixel: 4)],
  );
}

/// 저장기가 받은 요청과 그때 원본 파일을 기억한다 (실제 그리기는 건너뛴다).
class RecordingExporter extends DartExporter {
  new({super.faces});

  /// 받은 순서대로. 찍기는 필터 입힌 사진을 먼저, 입히기 전 사진(있으면)을 다음에 맡긴다.
  final List<ExportRequest> requests = [];
  ExportRequest? get request => requests.firstOrNull;
  CameraLens? lens;
  img.Image? source;

  /// 요청마다 받은 얼굴 효과 그리기 (없으면 null).
  final List<void Function(Canvas canvas, Size size)?> overlays = [];

  /// 요청마다 같이 받은 얼굴.
  final List<List<FaceGeometry>?> known = [];

  @override
  Future<ExportResult> export(
    ExportRequest request, {
    CameraLens lens = CameraLens.rear,
    void Function(Canvas canvas, Size size)? overlay,
    List<FaceGeometry>? known,
  }) async {
    requests.add(request);
    overlays.add(overlay);
    this.known.add(known);
    this.lens = lens;
    final file = File(request.sourcePath);
    if (request.sourcePath.endsWith('.bmp')) source = img.decodeBmp(await file.readAsBytes());
    return ExportResult(
      path: request.outPath,
      width: source?.width ?? 1,
      height: source?.height ?? 1,
      renderHash: request.plan.hash,
    );
  }
}

class FakeFaces implements FrameFaceFinder {
  new(this.faces, {this.inPhoto});

  final List<FaceGeometry> faces;

  /// 찍은 사진 속 얼굴 (안 주면 [faces]).
  final List<FaceGeometry>? inPhoto;
  int calls = 0;

  @override
  Future<List<FaceGeometry>> still(ui.Image upright) async => inPhoto ?? faces;

  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) async {
    calls++;
    return faces;
  }

  @override
  Future<void> close() async {}
}

FilterSlot slot(FilterDef f) =>
    FilterOrder.build(filters: [f], categories: builtInFilterCategories).slots.last;

FilterLayer full(FilterDef f) => FilterLayer.of(f, CameraLens.rear, 100);

FilterDef _filterWith(bool Function(FilterDef f) test) => builtInFilters.firstWhere(test);

FilterLayer _layer(FilterDef f, {CameraLens lens = CameraLens.rear, int? intensity}) =>
    FilterLayer.of(f, lens, intensity ?? f.rearIntensity);

void main() {
  group('카메라 프레임', () {
    test('NV21 을 90° 돌리면 센서 왼쪽 아래가 바로 선 그림의 왼쪽 위가 된다', () {
      // 센서 4×2: 왼쪽 아래 (0,1) 만 밝다.
      final f = nv21(4, 2, (x, y) => x == 0 && y == 1 ? 250 : 10, rotation: 90);
      expect((f.uprightWidth, f.uprightHeight), (2, 4));
      final (luma, w, h) = uprightLuma(f);
      expect((w, h), (2, 4));
      expect(luma[0], 250, reason: '바로 선 (0,0) = 센서 (0, 높이-1)');
      expect(luma.where((v) => v == 250).length, 1);
    });

    test('270° 와 거울: 바로 세운 뒤 좌우가 뒤집힌다', () {
      final f = nv21(4, 2, (x, y) => x == 0 && y == 0 ? 250 : 10, rotation: 270);
      // 270°: 바로 선 (ux, uy) = 센서 (W-1-uy, ux) → 센서 (0,0) 은 바로 선 (0, 3).
      final (plain, w, _) = uprightLuma(f);
      expect(plain[3 * w + 0], 250);
      final (mirrored, mw, _) = uprightLuma(f.withMirror(true));
      expect(mirrored[3 * mw + (mw - 1)], 250, reason: '거울이면 같은 줄 반대쪽');
    });

    test('BGRA 는 줄 끝 여백을 건너뛰고 색 순서를 바로 읽는다', () {
      final f = bgra(3, 2, (x, y) => x == 2 && y == 1 ? (200, 40, 10) : (0, 0, 0), pad: 8);
      expect(f.rgbAt(2, 1), (200, 40, 10));
      expect(f.lumaAt(2, 1), (0.2126 * 200 + 0.7152 * 40 + 0.0722 * 10).round());
    });

    test('NV21 색: 회색(U=V=128)은 회색, V 가 크면 붉다', () {
      final f = nv21(2, 2, (x, y) => 120);
      expect(f.rgbAt(1, 1), (120, 120, 120));
      // NV21 색 칸: Y 다음 V, U 순서.
      f.planes.first.bytes[4] = 200; // V
      f.planes.first.bytes[5] = 128; // U
      final (r, g, b) = f.rgbAt(0, 0);
      expect(r, greaterThan(200));
      expect(g, lessThan(120));
      expect(b, 120);
    });

    test('비율에 맞춰 가운데를 자른다', () {
      expect(centerCrop(300, 400, 3 / 4), (x: 0, y: 0, w: 300, h: 400));
      expect(centerCrop(300, 400, 1), (x: 0, y: 50, w: 300, h: 300));
      expect(centerCrop(400, 300, 1), (x: 50, y: 0, w: 300, h: 300));
      final rgba = uprightRgba(nv21(4, 8, (x, y) => y * 30), aspect: 1);
      expect((rgba.w, rgba.h), (4, 4));
      expect(rgba.rgba[0], 60, reason: '위 두 줄을 잘라낸 다음 줄부터');
    });
  });

  group('반짝이 따라가기', () {
    test('가까운 점은 앞 자리를 이어받아 조금씩 따라가고, 먼 점은 새로 생긴다', () {
      final prev = [(x: 0.5, y: 0.5, strength: 1.0)];
      final next = [(x: 0.52, y: 0.5, strength: 0.6), (x: 0.1, y: 0.9, strength: 0.8)];
      final out = trackSparkles(prev, next);
      expect(out.length, 2);
      expect(out[0].x, closeTo(0.51, 1e-9));
      expect(out[0].strength, closeTo(0.8, 1e-9));
      expect(out[1], next[1]);
    });

    test('앞 점 하나는 한 번만 이어받는다', () {
      final out = trackSparkles(
        [(x: 0.5, y: 0.5, strength: 1.0)],
        [(x: 0.51, y: 0.5, strength: 1.0), (x: 0.49, y: 0.5, strength: 1.0)],
      );
      expect(out[1].x, 0.49, reason: '둘째 점은 짝이 없어 그대로');
    });
  });

  group('필터 → 효과·저장 계획', () {
    test('LUT 자산으로 필터를 찾고, 필터 기본 효과를 강도에 맞춰 준다', () {
      final glitter = _filterWith((f) => (f.effects['sparkle'] ?? 0) > 0);
      final layer = _layer(glitter);
      expect(filterIdOfAsset(layer.lutAsset), glitter.id);
      final fx = effectsOfLayer(layer);
      expect(fx.sparkle, closeTo(glitter.effects['sparkle']! / 100, 1e-9));
      expect(fx.sparkleStyle, glitter.sparkleStyle ?? 'star');
      expect(effectsOfLayer(FilterLayer.original), noEffects);
    });

    test('전면 전용 LUT 도 그 필터로 알아본다', () {
      final f = _filterWith((f) => f.lutAsset(CameraLens.front) != f.lutAsset(CameraLens.rear));
      expect(filterIdOfAsset(f.lutAsset(CameraLens.front)), f.id);
    });

    test('찍은 사진 계획에는 지금 필터 하나가 강도 그대로 들어간다', () {
      final f = builtInFilters.first;
      final plan = capturePlan(_layer(f, intensity: 63));
      expect(plan.steps.single.tool.id, 'filter.lut');
      expect(plan.steps.single.params['filter'], f.id);
      expect(plan.steps.single.params['amount'], 63);
      expect(capturePlan(FilterLayer.original).steps, isEmpty);
    });
  });

  group('실시간 카메라 엔진', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('bc_live_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    LiveCameraEngine engine(
      FakeCameraSource source,
      RecordingExporter exporter, {
      FrameFaceFinder? faces,
    }) => LiveCameraEngine(
      source: source,
      exporter: exporter,
      faces: faces,
      analyzeEvery: Duration.zero,
      facesEvery: Duration.zero,
      captureDir: () async => dir,
    );

    test('열면 플러그인 미리보기 크기로 세션을 주고 프레임을 받기 시작한다', () async {
      final source = FakeCameraSource();
      final e = engine(source, RecordingExporter());
      final s = await e.open(const CameraConfig(lens: CameraLens.front));
      expect(s.textureId, -1);
      expect((s.width, s.height, s.lens, s.maxZoom), (30, 40, CameraLens.front, 4.0));
      expect(source.onFrame, isNotNull);
      expect(e.liveLook.info, isNotNull);
      await e.close();
      expect(source.closed, isTrue);
      expect(e.liveLook.info, isNull);
    });

    test('플러그인이 없는 빌드면 unsupported', () async {
      final source = FakeCameraSource()..openError = MissingPluginException();
      final e = engine(source, RecordingExporter());
      await expectLater(
        e.open(const CameraConfig(lens: CameraLens.rear)),
        throwsA(isA<EngineException>().having((x) => x.code, 'code', EngineErrorCode.unsupported)),
      );
    });

    test('반짝이 필터면 밝은 점 근처에 반짝이를 찾고, 원본으로 돌리면 지운다', () async {
      final source = FakeCameraSource(width: 120, height: 160);
      final e = engine(source, RecordingExporter());
      await e.open(const CameraConfig(lens: CameraLens.rear));
      final glitter = _filterWith(
        (f) => (f.effects['sparkle'] ?? 0) > 0 && (f.sparkleSource ?? 'highlights') == 'highlights',
      );
      await e.setFilter(_layer(glitter));
      // 어두운 바탕에 밝은 점 하나 (센서 (90, 40)).
      source.onFrame!(
        nv21(120, 160, (x, y) => (x - 90).abs() < 3 && (y - 40).abs() < 3 ? 250 : 20),
      );
      final pts = e.liveLook.sparkles.value;
      expect(pts, isNotEmpty);
      expect(pts.first.x, closeTo(90 / 120, 0.05));
      expect(pts.first.y, closeTo(40 / 160, 0.05));

      await e.setFilter(FilterLayer.original);
      source.onFrame!(nv21(120, 160, (x, y) => 20));
      expect(e.liveLook.sparkles.value, isEmpty);
    });

    test('스와이프 중이면 두 필터와 경계를, 다 넘기면 한 필터만 미리보기에 건다', () async {
      final e = engine(FakeCameraSource(), RecordingExporter());
      await e.open(const CameraConfig(lens: CameraLens.rear));
      final a = _layer(builtInFilters[0]);
      final b = _layer(builtInFilters[1]);
      await e.setFilter(a, right: b, split: 0.4);
      expect((e.liveLook.left, e.liveLook.right, e.liveLook.split), (a, b, 0.4));
      await e.setFilter(b);
      expect((e.liveLook.left, e.liveLook.right, e.liveLook.split), (b, null, 1.0));
    });

    test('얼굴을 찾으면 얼굴 상자 알림을 보낸다', () async {
      final face = FaceGeometry(
        oval: [for (var i = 0; i < 12; i++) Offset(0.3 + i * 0.03, 0.2 + (i % 4) * 0.1)],
        leftEye: const [Offset(0.4, 0.4), Offset(0.42, 0.4), Offset(0.41, 0.41)],
        rightEye: const [Offset(0.6, 0.4), Offset(0.62, 0.4), Offset(0.61, 0.41)],
      );
      final source = FakeCameraSource();
      final e = engine(source, RecordingExporter(), faces: FakeFaces([face]));
      final events = <EngineEvent>[];
      final sub = e.events.listen(events.add);
      await e.open(const CameraConfig(lens: CameraLens.front));
      source.onFrame!(nv21(30, 40, (x, y) => 100));
      await pumpEventQueue();
      final got = events.whereType<FacesDetected>().single.faces.single;
      expect(got.left, closeTo(0.3, 1e-9));
      expect(got.top, closeTo(0.2, 1e-9));
      expect(got.wearsGlasses, isFalse);
      await sub.cancel();
    });

    test('조용한 촬영: 마지막 프레임을 비율대로 잘라 저장기에 넘긴다 (기기 사진 찍기 없음)', () async {
      final source = FakeCameraSource(width: 4, height: 8);
      final exporter = RecordingExporter();
      final e = engine(source, exporter);
      await e.open(const CameraConfig(lens: CameraLens.rear, aspectRatio: 1));
      final f = builtInFilters.first;
      await e.setFilter(_layer(f, intensity: 55));
      source.onFrame!(nv21(4, 8, (x, y) => 10 + y * 20));
      final r = await e.capture();
      expect(source.pictures, 0, reason: '셔터음이 날 수 있는 기기 사진 찍기를 하지 않는다');
      expect(r.silent, isTrue);
      expect((r.width, r.height), (4, 4));
      expect(exporter.source!.getPixel(0, 0).r, 10 + 2 * 20, reason: '가운데 정사각형 (위 2줄 잘림)');
      expect(exporter.request!.plan.steps.single.params['amount'], 55);
      expect(exporter.lens, CameraLens.rear);
      expect(r.path, exporter.request!.outPath);
    });

    test('필터를 입혀 찍으면 입히기 전 사진도 남기고 어떤 필터·세기였는지 알려 준다 (ADR 0019 보탬)', () async {
      final source = FakeCameraSource(width: 4, height: 8);
      final exporter = RecordingExporter();
      final e = engine(source, exporter);
      await e.open(const CameraConfig(lens: CameraLens.rear, aspectRatio: 1));
      final f = builtInFilters.first;
      await e.setFilter(_layer(f, intensity: 55));
      source.onFrame!(nv21(4, 8, (x, y) => 10 + y * 20));
      final r = await e.capture();
      expect(exporter.requests, hasLength(2));
      final raw = exporter.requests[1];
      expect(raw.plan.steps, isEmpty, reason: '입히기 전 사진엔 필터가 없다');
      expect(raw.sourcePath, exporter.requests[0].sourcePath, reason: '같은 프레임에서');
      expect(r.rawPath, raw.outPath);
      expect(r.rawPath, isNot(r.path));
      expect((r.filterId, r.filterAmount), (f.id, 55));
    });

    test('필터 없이 찍으면 사진은 하나뿐이고 원본·필터 칸이 비어 있다', () async {
      final source = FakeCameraSource(width: 4, height: 8);
      final exporter = RecordingExporter();
      final e = engine(source, exporter);
      await e.open(const CameraConfig(lens: CameraLens.rear, aspectRatio: 1));
      await e.setFilter(FilterLayer.original);
      source.onFrame!(nv21(4, 8, (x, y) => 10));
      final r = await e.capture();
      expect(exporter.requests, hasLength(1));
      expect(r.rawPath, isNull);
      expect(r.filterId, isNull);
    });

    test('고화질 촬영은 기기 사진을 그대로 입히기 전 사진으로 쓴다 (다시 저장하지 않음)', () async {
      final source = FakeCameraSource()..picturePath = '${dir.path}/photo.jpg';
      final exporter = RecordingExporter();
      final e = engine(source, exporter);
      await e.open(const CameraConfig(lens: CameraLens.rear, silent: false));
      final f = builtInFilters.first;
      await e.setFilter(_layer(f, intensity: 40));
      final r = await e.capture();
      expect(exporter.requests, hasLength(1));
      expect(r.rawPath, source.picturePath);
      expect((r.filterId, r.filterAmount), (f.id, 40));
    });

    test('전면을 보이는 그대로 저장하지 않으면 거울을 풀어 저장한다', () async {
      Future<img.Image> shoot({required bool mirrorFront}) async {
        final source = FakeCameraSource(width: 4, height: 2);
        final exporter = RecordingExporter();
        final e = engine(source, exporter);
        await e.open(
          CameraConfig(lens: CameraLens.front, mirrorFront: mirrorFront, aspectRatio: 2),
        );
        // Android 전면처럼 거울로 보여 주는 프레임. 센서 왼쪽 끝만 밝다.
        source.onFrame!(nv21(4, 2, (x, y) => x == 0 ? 250 : 10, mirror: true));
        await e.capture();
        return exporter.source!;
      }

      final shown = await shoot(mirrorFront: true);
      expect(shown.getPixel(3, 0).r, 250, reason: '화면(거울)과 같게: 밝은 쪽이 오른쪽');
      final plain = await shoot(mirrorFront: false);
      expect(plain.getPixel(0, 0).r, 250, reason: '거울을 풀면 밝은 쪽이 왼쪽');
    });

    test('비율을 바꾸면 껐다 켜지 않고 다음 사진부터 그 비율로 자른다', () async {
      final source = FakeCameraSource(width: 4, height: 8);
      final exporter = RecordingExporter();
      final e = engine(source, exporter);
      await e.open(const CameraConfig(lens: CameraLens.rear, aspectRatio: 1 / 2));
      expect(e.setAspectRatio(1), isTrue);
      expect(source.closed, isFalse);
      source.onFrame!(nv21(4, 8, (x, y) => 10));
      await e.capture();
      expect((exporter.source!.width, exporter.source!.height), (4, 4));
    });

    test('고화질 촬영을 켰을 때만 기기 사진 찍기를 쓴다', () async {
      final source = FakeCameraSource()..picturePath = '${dir.path}/photo.jpg';
      final exporter = RecordingExporter();
      final e = engine(source, exporter);
      await e.open(const CameraConfig(lens: CameraLens.rear, silent: false));
      final r = await e.capture();
      expect(source.pictures, 1);
      expect(r.silent, isFalse);
      expect(exporter.request!.sourcePath, source.picturePath);
    });

    test('폰 카메라가 원래 크기로 찍어 주면 그 그림을 저장기에 넘긴다 (작은 장면을 늘리지 않음, ADR 0072)', () async {
      final source = FakeCameraSource(width: 4, height: 8)
        ..grabbed = (img.Image(width: 30, height: 40)..clear(img.ColorRgb8(200, 100, 50)));
      final exporter = RecordingExporter();
      final e = engine(source, exporter);
      await e.open(const CameraConfig(lens: CameraLens.rear));
      await e.setFilter(_layer(builtInFilters.first, intensity: 50));
      final r = await e.capture();
      expect(source.grabs, 1);
      expect(source.grabFlip, isFalse);
      expect((exporter.source!.width, exporter.source!.height), (30, 40));
      expect(exporter.source!.getPixel(0, 0).r, 200);
      expect(r.silent, isTrue);
      expect(source.pictures, 0, reason: '셔터음이 날 수 있는 기기 사진 찍기를 하지 않는다');
    });

    test('폰 카메라로 찍을 때 전면을 거울 없이 저장하면 좌우를 뒤집어 달라고 한다', () async {
      final source = FakeCameraSource()..grabbed = img.Image(width: 4, height: 4);
      final e = engine(source, RecordingExporter());
      await e.open(const CameraConfig(lens: CameraLens.front, mirrorFront: false));
      await e.capture();
      expect(source.grabFlip, isTrue);
    });

    test('열 때 화면 비율과 고화질 촬영 여부를 카메라에 알린다', () async {
      final source = FakeCameraSource();
      final e = engine(source, RecordingExporter());
      await e.open(const CameraConfig(lens: CameraLens.rear, aspectRatio: 9 / 16, silent: false));
      expect(source.aspect, 9 / 16);
      expect(source.photo, isTrue);
      await e.close();
    });

    test('비율을 바꿔 카메라가 장면 모양을 바꾸면 새 미리보기 크기로 갈아 끼운다', () async {
      final source = FakeCameraSource()
        ..reshaped = const CameraSourceInfo(lens: CameraLens.rear, width: 9, height: 16);
      final e = engine(source, RecordingExporter());
      await e.open(const CameraConfig(lens: CameraLens.rear));
      expect(e.setAspectRatio(9 / 16), isTrue);
      await pumpEventQueue();
      expect(source.aspect, 9 / 16);
      expect((e.liveLook.info!.width, e.liveLook.info!.height), (9, 16));
    });

    test('쓰는 중 카메라가 끊기면 엔진 오류로 알린다', () async {
      final source = FakeCameraSource();
      final e = engine(source, RecordingExporter());
      await e.open(const CameraConfig(lens: CameraLens.rear));
      final got = e.events.firstWhere((x) => x is EngineFault);
      source.faultsOut.add(EngineErrorCode.cameraInUse);
      expect(((await got) as EngineFault).code, EngineErrorCode.cameraInUse);
      await e.close();
    });

    test('소리 끔을 켜고 끄면 다시 열지 않고 다음 사진부터 찍는 방식이 바뀐다 (ADR 0073)', () async {
      final source = FakeCameraSource(width: 4, height: 8)..picturePath = '${dir.path}/photo.jpg';
      final e = engine(source, RecordingExporter());
      await e.open(const CameraConfig(lens: CameraLens.rear, silent: false));
      expect(source.photo, isTrue, reason: '사진 칸은 늘 묶는다');
      expect(e.setSilent(silent: true), isTrue);
      source.onFrame!(nv21(4, 8, (x, y) => 10));
      final quiet = await e.capture();
      expect((quiet.silent, source.pictures, source.opens), (true, 0, 1));
      expect(e.setSilent(silent: false), isTrue);
      final loud = await e.capture();
      expect((loud.silent, source.pictures, source.opens), (false, 1, 1));
    });

    test('프레임이 오기 전에 찍으면 busy', () async {
      final e = engine(FakeCameraSource(), RecordingExporter());
      await e.open(const CameraConfig(lens: CameraLens.rear));
      await expectLater(
        e.capture(),
        throwsA(isA<EngineException>().having((x) => x.code, 'code', EngineErrorCode.busy)),
      );
    });
  });

  group('엔진 고르기', () {
    test('네이티브 엔진이 없으면 실시간 엔진으로 열고 미리보기 모양을 내준다', () async {
      final live = LiveCameraEngine(source: FakeCameraSource(), exporter: RecordingExporter());
      final e = FallbackCameraEngine(FakeCameraEngine(failWith: EngineErrorCode.unsupported), live);
      expect(e.liveLook, isNull);
      final s = await e.open(const CameraConfig(lens: CameraLens.rear));
      expect(s.textureId, -1);
      expect(e.liveLook, same(live.liveLook));
      await e.setFilter(_layer(builtInFilters.first));
      expect(live.liveLook.left.lutAsset, builtInFilters.first.lutAsset(CameraLens.rear));
    });

    test('네이티브 엔진이 있으면 그쪽을 쓰고 실시간 모양은 없다', () async {
      final native = FakeCameraEngine();
      final e = FallbackCameraEngine(
        native,
        LiveCameraEngine(source: FakeCameraSource(), exporter: RecordingExporter()),
      );
      await e.open(const CameraConfig(lens: CameraLens.rear));
      expect(e.liveLook, isNull);
      await e.setFilter(_layer(builtInFilters.first));
      expect(native.left, isNotNull);
    });

    test('다른 오류는 실시간 엔진으로 넘기지 않는다', () async {
      final e = FallbackCameraEngine(
        FakeCameraEngine(failWith: EngineErrorCode.cameraInUse),
        LiveCameraEngine(source: FakeCameraSource(), exporter: RecordingExporter()),
      );
      await expectLater(
        e.open(const CameraConfig(lens: CameraLens.rear)),
        throwsA(isA<EngineException>()),
      );
      expect(e.liveLook, isNull);
    });
  });

  group('필터 셰이더 (live_camera.frag)', () {
    /// 색 띠 그림 (가로 = 색상, 세로 = 밝기) RGBA.
    Uint8List swatch(int w, int h) {
      final out = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final c = HSVColor.fromAHSV(
            1,
            x / w * 360,
            0.15 + 0.8 * (y % 3) / 2,
            0.15 + 0.8 * y / h,
          ).toColor();
          final i = (y * w + x) * 4;
          out[i] = (c.r * 255).round();
          out[i + 1] = (c.g * 255).round();
          out[i + 2] = (c.b * 255).round();
          out[i + 3] = 255;
        }
      }
      return out;
    }

    Future<ui.Image> imageOf(Uint8List rgba, int w, int h) {
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, done.complete);
      return done.future;
    }

    /// 셰이더를 그림 붓으로 그려 픽셀을 읽는다 (시험 렌더러는 ImageFilter.shader 를 못 써서 같은 셰이더를 붓으로).
    Future<Uint8List> runShader(
      ui.Image input,
      ui.Image lutL,
      ui.Image lutR, {
      required List<double> left,
      required List<double> right,
      double split = 1,
      List<double> skin = const [0, 0, 0, 0, 0],
      List<double> glow = const [0, 0, 0, 0],
      List<double>? eyes,
    }) async {
      final prog = (await liveCameraProgram())!;
      final w = input.width.toDouble();
      final h = input.height.toDouble();
      final shader = prog.fragmentShader()
        ..setFloat(0, w)
        ..setFloat(1, h);
      for (final (i, v) in [
        ...left,
        ...right,
        split,
        ...skin,
        ...glow,
        0.0,
        ...eyes ?? Float64List(maxEyes * 4),
      ].indexed) {
        shader.setFloat(2 + i, v);
      }
      shader
        ..setImageSampler(
          0,
          input,
          filterQuality: eyes == null ? ui.FilterQuality.none : ui.FilterQuality.low,
        )
        ..setImageSampler(1, lutL)
        ..setImageSampler(2, lutR);
      final rec = ui.PictureRecorder();
      Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..shader = shader);
      final out = await rec.endRecording().toImage(input.width, input.height);
      return (await out.toByteData())!.buffer.asUint8List();
    }

    testWidgets('편집기 LUT 계산(4면체 보간·강도 섞기)과 같은 색을 낸다', (tester) async {
      final f = builtInFilters.firstWhere((d) => !d.tonal && d.id.startsWith('film'));
      const w = 48;
      const h = 24;
      final src = swatch(w, h);
      final result = await tester.runAsync(() async {
        final asset = f.lutAsset(CameraLens.rear);
        final strip = (await lutStripImage(asset))!;
        final table = decodeLutPng(await loadLutBytes(asset));
        final input = await imageOf(src, w, h);
        final gpu = await runShader(
          input,
          strip,
          strip,
          left: [strip.height.toDouble(), 0.7, 0, 0],
          right: [0, 0, 0, 0],
        );
        return (gpu, applyLutRgba(src, table, 0.7));
      });
      final (gpu, cpu) = result!;
      var worst = 0;
      for (var i = 0; i < gpu.length; i++) {
        if (i % 4 == 3) continue;
        worst = math.max(worst, (gpu[i] - cpu[i]).abs());
      }
      // LUT 그림을 8비트로 풀고(표는 16비트) CPU 쪽엔 디더가 있어 몇 단계 차이는 난다.
      expect(worst, lessThanOrEqualTo(4), reason: '필터 ${f.id}');
      final changed = [
        for (var i = 0; i < gpu.length; i++)
          if (i % 4 != 3 && gpu[i] != src[i]) i,
      ].length;
      expect(changed, greaterThan(gpu.length ~/ 4), reason: '필터가 실제로 색을 바꿨다');
    });

    testWidgets('뽀용·디카: 라이브의 흐림·뽀샤시가 찍은 사진(저장 코드)과 거의 같다', (tester) async {
      resetGrainTiles();
      for (final id in ['milky', 'digicam']) {
        final camera = builtInCameras.firstWhere((c) => c.id == id);
        final f = builtInFilters.firstWhere((f) => f.id == camera.filterId);
        final diffs = await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(
            File('assets/ai_covers/spring_film.webp').readAsBytesSync(),
            targetWidth: 320,
          );
          final input = (await codec.getNextFrame()).image;
          // 흐림·뽀샤시만 견준다 (입자·플래시·날짜는 라이브도 저장과 같은 함수가 그린다).
          final whole = FilterLayer.camera(camera, f, CameraLens.rear);
          final layer = FilterLayer(
            lutAsset: whole.lutAsset,
            intensity: whole.intensity,
            skinProtect: whole.skinProtect,
            ops: {
              // 묶음의 흐림은 약해서 잴 것이 없다 → 막대를 올린 만큼으로 견준다.
              for (final e in whole.ops.entries)
                if (e.key == 'effect.soft') e.key: {...e.value, 'amount': 50},
              'effect.bloom': ?whole.ops['effect.bloom'],
            },
          );
          final want = (await (await bakeLook(
            input,
            layer,
            LutCache(),
          )).toByteData())!.buffer.asUint8List();
          final strip = (await lutStripImage(f.lutAsset(CameraLens.rear)))!;
          final fx = effectsOfLayer(layer);
          Future<Uint8List> live(List<double> glow) => runShader(
            input,
            strip,
            strip,
            left: [strip.height.toDouble(), 1, f.skinProtect / 100, 0],
            right: [0, 0, 0, 0],
            glow: glow,
          );
          double mean(Uint8List a) {
            var sum = 0;
            for (var i = 0; i < a.length; i += 4) {
              for (var c = 0; c < 3; c++) {
                sum += (a[i + c] - want[i + c]).abs();
              }
            }
            return sum / (a.length / 4 * 3);
          }

          return (
            mean(
              await live([
                softMix(fx.soft),
                softSigma(fx.softSize),
                fx.bloom,
                bloomSpread(fx.bloomSize),
              ]),
            ),
            mean(await live(const [0, 0, 0, 0])),
          );
        });
        final (near, without) = diffs!;
        printOnFailure('$id 차이 $near, 안 넣었을 때 $without');
        expect(near, lessThan(2.5), reason: id);
        expect(near, lessThan(without * 0.75), reason: '$id: 넣은 쪽이 훨씬 가깝다');
      }
    });

    testWidgets('경계 오른쪽은 오른쪽 필터(원본이면 그대로)로 그린다', (tester) async {
      final f = builtInFilters.firstWhere((d) => d.id.startsWith('film'));
      const w = 40;
      const h = 8;
      final src = swatch(w, h);
      final gpu = await tester.runAsync(() async {
        final strip = (await lutStripImage(f.lutAsset(CameraLens.rear)))!;
        final input = await imageOf(src, w, h);
        return await runShader(
          input,
          strip,
          strip,
          left: [strip.height.toDouble(), 1, 0, 0],
          right: [0, 0, 0, 0],
          split: 0.5,
        );
      });
      for (var y = 0; y < h; y++) {
        for (var x = w ~/ 2 + 1; x < w; x++) {
          final i = (y * w + x) * 4;
          expect((gpu![i] - src[i]).abs(), lessThanOrEqualTo(1), reason: '오른쪽 ($x, $y) 은 원본');
        }
      }
      var leftChanged = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w ~/ 2 - 1; x++) {
          final i = (y * w + x) * 4;
          if ((gpu![i] - src[i]).abs() > 2) leftChanged++;
        }
      }
      expect(leftChanged, greaterThan(0));
    });

    testWidgets('피부 보호를 켜면 피부색의 색상 변화가 4° 상한 안으로 줄어든다', (tester) async {
      final skin = Uint8List.fromList([224, 172, 140, 255]);
      double hue(List<int> p) => HSVColor.fromColor(Color.fromARGB(255, p[0], p[1], p[2])).hue;
      final base = hue(skin);
      double dh(double a) => ((a - base + 540) % 360 - 180).abs();
      final out = await tester.runAsync(() async {
        // 피부색 색상을 가장 많이 돌리는 필터로 (보호가 없으면 상한을 넘어야 시험이 뜻이 있다).
        FilterDef? pick;
        var most = 0.0;
        final s3 = Float32List(3);
        for (final f in builtInFilters.where((d) => !d.tonal)) {
          decodeLutPng(await loadLutBytes(f.lutAsset(CameraLens.rear)))
              .sampleInto(skin[0] / 255, skin[1] / 255, skin[2] / 255, s3);
          final d = dh(hue([for (final v in s3) (v * 255).round()]));
          if (d > most) {
            most = d;
            pick = f;
          }
        }
        final strip = (await lutStripImage(pick!.lutAsset(CameraLens.rear)))!;
        final input = await imageOf(skin, 1, 1);
        final size = strip.height.toDouble();
        final off = await runShader(
          input,
          strip,
          strip,
          left: [size, 1, 0, 0],
          right: [0, 0, 0, 0],
        );
        final on = await runShader(input, strip, strip, left: [size, 1, 1, 0], right: [0, 0, 0, 0]);
        return (off, on, pick.id);
      });
      final (off, on, id) = out!;
      expect(dh(hue(off)), greaterThan(6), reason: '$id 는 보호 없이 피부색을 크게 돌린다');
      expect(dh(hue(on)), lessThanOrEqualTo(4.5), reason: '$id: 상한 4° (+ 8비트 반올림)');
    });

    // 피부색 판(살구색)에 잔결(±12 체크무늬) + 오른쪽 위 파란 칸 + 가운데 어두운 가로줄(눈썹 같은 경계).
    Uint8List skinPatch(int w, int h) {
      final out = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          final n = (x + y).isEven ? 12 : -12;
          var (r, g, b) = (220 + n, 170 + n, 140 + n);
          if (x >= w * 3 ~/ 4 && y < h ~/ 4) (r, g, b) = (40 + n, 90 + n, 200 + n);
          if (y == h ~/ 2 || y == h ~/ 2 + 1) (r, g, b) = (70, 45, 35);
          out
            ..[i] = r
            ..[i + 1] = g
            ..[i + 2] = b
            ..[i + 3] = 255;
        }
      }
      return out;
    }

    testWidgets('눈 크기: 편집기의 눈 크기와 같은 그림, 눈 둘레 밖은 그대로 (ADR 0064)', (tester) async {
      const w = 300;
      const h = 400;
      // 부드러운 무늬 — 읽는 자리가 조금만 달라도 값이 달라진다.
      final src = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          src.setAll((y * w + x) * 4, [
            (128 + 100 * math.sin(x / 3)).round(),
            (128 + 100 * math.cos(y / 3)).round(),
            (x + y) * 255 ~/ (w + h),
            255,
          ]);
        }
      }
      final face = testFace();
      final (live, editor) = (await tester.runAsync(() async {
        final input = await imageOf(src, w, h);
        final blank = await imageOf(Uint8List.fromList(const [0, 0, 0, 255]), 1, 1);
        const size = Size(300, 400);
        final live = await runShader(
          input,
          blank,
          blank,
          left: [0, 0, 0, 0],
          right: [0, 0, 0, 0],
          eyes: eyeUniforms([face], 0.8, whole: size, box: size),
        );
        final warped = await warpImage((await liveWarpProgram())!, input, [
          face,
        ], const Reshape({eyeTool: 0.8}));
        return (live, (await warped.toByteData())!.buffer.asUint8List());
      }))!;
      int gap(Uint8List a, Uint8List b, int x, int y) {
        final i = (y * w + x) * 4;
        return [for (var k = 0; k < 3; k++) (a[i + k] - b[i + k]).abs()].reduce(math.max);
      }

      final eye = face.leftEyeCenter;
      final (ex, ey) = ((eye.dx * w).round(), (eye.dy * h).round());
      var moved = 0;
      for (var y = ey - 20; y < ey + 20; y++) {
        for (var x = ex - 20; x < ex + 20; x++) {
          expect(gap(live, editor, x, y), lessThan(4), reason: '$x,$y');
          moved = math.max(moved, gap(live, src, x, y));
        }
      }
      expect(moved, greaterThan(12), reason: '눈은 정말 커졌다');
      for (final (x, y) in const [(10, 10), (290, 390), (150, 300)]) {
        expect(gap(live, src, x, y), 0, reason: '눈에서 먼 $x,$y');
      }
    });

    testWidgets('피부 매끈: 피부 잔결은 줄이고, 파란 칸·어두운 경계는 그대로 둔다 (필터 없어도)', (tester) async {
      // 흐림 반경 = 긴 변/200 이라 실제 미리보기만큼 큰 그림으로.
      const w = 400;
      const h = 300;
      final src = skinPatch(w, h);
      final out = await tester.runAsync(() async {
        final input = await imageOf(src, w, h);
        final blank = await imageOf(Uint8List.fromList(const [0, 0, 0, 255]), 1, 1);
        return await runShader(
          input,
          blank,
          blank,
          left: [0, 0, 0, 0],
          right: [0, 0, 0, 0],
          skin: [1, 0, 0, 0, 0],
        );
      });
      double rough(Uint8List px, int x0, int x1, int y0, int y1) {
        var d = 0.0;
        var n = 0;
        for (var y = y0; y < y1; y++) {
          for (var x = x0; x < x1 - 1; x++) {
            d += (px[(y * w + x) * 4 + 1] - px[(y * w + x + 1) * 4 + 1]).abs();
            n++;
          }
        }
        return d / n;
      }

      final before = rough(src, 20, 250, 200, 280);
      final after = rough(out!, 20, 250, 200, 280);
      expect(after, lessThan(before * 0.5), reason: '피부 잔결 $before → $after');
      expect(
        rough(out, 320, 390, 10, 60),
        closeTo(rough(src, 320, 390, 10, 60), 1),
        reason: '파란 칸은 피부가 아님',
      );
      const edge = (h ~/ 2 * w + 20) * 4;
      expect((out[edge] - src[edge]).abs(), lessThan(20), reason: '어두운 경계는 덜 섞는다');
    });

    testWidgets('피부 톤: 밝기를 올리면 피부만 밝아진다, 결을 1 로 두면 매끈해도 잔결이 남는다', (tester) async {
      const w = 64;
      const h = 48;
      final src = skinPatch(w, h);
      final (bright, keep) = (await tester.runAsync(() async {
        final input = await imageOf(src, w, h);
        final blank = await imageOf(Uint8List.fromList(const [0, 0, 0, 255]), 1, 1);
        Future<Uint8List> run(List<double> skin) =>
            runShader(input, blank, blank, left: [0, 0, 0, 0], right: [0, 0, 0, 0], skin: skin);
        return (await run([0, 0, 0, 1, 0]), await run([1, 1, 0, 0, 0]));
      }))!;
      const skin = (36 * w + 10) * 4;
      const blue = (4 * w + 56) * 4;
      expect(bright[skin + 1], greaterThan(src[skin + 1] + 10));
      expect(bright[blue + 2], src[blue + 2], reason: '피부 아닌 곳은 그대로');
      var same = 0;
      for (var i = 0; i < keep.length; i += 4) {
        if ((keep[i + 1] - src[i + 1]).abs() <= 2) same++;
      }
      expect(same, greaterThan(keep.length ~/ 4 * 0.9), reason: '결 1 = 원래 결 그대로');
    });
  });

  group('화면', () {
    testWidgets('효과·반짝이가 있는 필터면 미리보기 위에 효과 칸을 그린다', (tester) async {
      final source = FakeCameraSource(width: 120, height: 160);
      final e = LiveCameraEngine(
        source: source,
        exporter: RecordingExporter(),
        analyzeEvery: Duration.zero,
      );
      await tester.runAsync(() => e.open(const CameraConfig(lens: CameraLens.rear)));
      final glitter = _filterWith((f) => (f.effects['sparkle'] ?? 0) > 0);
      await e.setFilter(_layer(glitter));
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(width: 300, height: 400, child: LiveCameraPreview(look: e.liveLook)),
          ),
        ),
      );
      source.onFrame!(
        nv21(120, 160, (x, y) => (x - 60).abs() < 3 && (y - 80).abs() < 3 ? 250 : 20),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('fake.preview')), findsOneWidget);
      expect(find.byKey(const ValueKey('camera.live.sparkles')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 박자는 1초에 30번만. 화면 박자(60~120번)를 걸면 아무것도 안 바뀌어도 화면 전체를 다시 그려 뜨거워진다.
      CustomPainter painter() =>
          tester.widget<CustomPaint>(find.byKey(const ValueKey('camera.live.sparkles'))).painter!;
      final now = painter();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '다음 장을 걸어 두지 않는다');
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 34));
      expect(painter().shouldRepaint(now), isTrue, reason: '반짝임은 계속 움직인다');
      await tester.pumpWidget(
        TickerMode(
          enabled: false,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(width: 300, height: 400, child: LiveCameraPreview(look: e.liveLook)),
            ),
          ),
        ),
      );
      final covered = painter();
      await tester.pump(const Duration(milliseconds: 200));
      expect(painter().shouldRepaint(covered), isFalse, reason: '다른 화면이 덮으면 쉰다');

      await e.setFilter(FilterLayer.original);
      await tester.pump();
      expect(find.byKey(const ValueKey('camera.live.sparkles')), findsNothing);
      expect(find.byKey(const ValueKey('camera.live.effects')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('네이티브 엔진이 없는 빌드: 카메라 화면이 실시간 미리보기를 쓰고, 보정 판엔 피부만(얼굴형 없음)', (tester) async {
      final source = FakeCameraSource();
      final app = TestApp(
        cameraEngine: FallbackCameraEngine(
          FakeCameraEngine(failWith: EngineErrorCode.unsupported),
          LiveCameraEngine(source: source, exporter: RecordingExporter()),
        ),
      );
      await app.pump(tester, location: Routes.camera);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      expect(find.byKey(const ValueKey('camera.live')), findsOneWidget);
      expect(find.byType(Texture), findsNothing);
      expect(find.byTooltip(l.faceEffectTray), findsNothing, reason: '얼굴을 못 찾는 엔진');
      expect(find.byTooltip(l.cameraTimer), findsOneWidget, reason: '나머지 도구는 그대로');
      await tester.tap(find.byTooltip(l.cameraBeautyAdjust));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('deck.item.skin.smooth')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('deck.item.face.shape.slim')),
        findsNothing,
        reason: '얼굴형은 못 그린다',
      );
      expect(source.opened, CameraLens.front);
      expect(tester.takeException(), isNull);
    });
  });
  group('필터 띠 동그라미 = 지금 비친 모습', () {
    setUp(resetGrainTiles);
    test('가운데 정사각형을 화면 방향 그대로 뽑는다 (90° 돌림·거울)', () {
      // 센서 4×2, 90° → 바로 선 2×4. 가운데 정사각형 = 바로 선 줄 1~2.
      // 바로 선 (0,1) = 센서 (1, 1) → 이 점만 빨갛게 보이도록 밝게.
      final f = nv21(4, 2, (x, y) => x == 1 && y == 1 ? 250 : 10, rotation: 90);
      final rgba = uprightSquareRgba(f, side: 2);
      expect(rgba.length, 2 * 2 * 4);
      expect(rgba[0], 250, reason: '정사각형 (0,0) = 바로 선 (0,1)');
      expect(rgba[4], 10);
      expect([rgba[3], rgba[7]], [255, 255], reason: '불투명');
      final m = uprightSquareRgba(f.withMirror(true), side: 2);
      expect(m[4], 250, reason: '거울이면 같은 줄 반대쪽');
      expect(m[0], 10);
    });

    test('세로로 긴 프레임은 위아래를 똑같이 잘라 가운데를 쓴다', () {
      // 바로 선 2×4 (돌림 없음): 줄 0·3 은 어둡고 줄 1·2 만 밝다 → 가운데 정사각형은 전부 밝다.
      final f = nv21(2, 4, (x, y) => y == 1 || y == 2 ? 200 : 0);
      final rgba = uprightSquareRgba(f, side: 4);
      for (var i = 0; i < rgba.length; i += 4) {
        expect(rgba[i], 200);
      }
    });

    test('카메라가 켜진 동안 발열을 다시 읽어, 뜨거우면 알리고 얼굴 찾기·동그라미 굽기를 덜 자주 한다', () async {
      final source = FakeCameraSource();
      final faces = FakeFaces(const []);
      var now = DateTime(2026, 12, 24, 12);
      var level = 0;
      var reads = 0;
      final e = LiveCameraEngine(
        source: source,
        exporter: RecordingExporter(),
        faces: faces,
        idleFacesEvery: const Duration(milliseconds: 400),
        heat: () async {
          reads++;
          return level;
        },
        heatEvery: const Duration(milliseconds: 20),
        clock: () => now,
      );
      final heats = <int>[];
      final sub = e.events.listen((ev) {
        if (ev is ThermalChanged) heats.add(ev.level);
      });
      await e.open(const CameraConfig(lens: CameraLens.rear));
      final frame = nv21(30, 40, (x, y) => 128);
      Future<void> tick(int ms) async {
        now = now.add(Duration(milliseconds: ms));
        source.onFrame!(frame);
        await Future<void>.delayed(Duration.zero);
      }

      // 반짝이가 있는 필터는 프레임을 쉬지 않고 받는다 (없으면 평소엔 쉰다 — camera_rest_test.dart).
      await e.setFilter(_layer(_filterWith((f) => (f.effects['sparkle'] ?? 0) > 0)));
      await tick(0);
      expect((faces.calls, e.liveLook.thumb.value!.gen), (1, 1));
      await tick(400);
      expect(faces.calls, 2, reason: '보통이면 0.4초마다');
      expect(heats, isEmpty, reason: '보통 온도는 알리지 않는다');

      level = 2;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(heats, [2], reason: '쓰는 중 뜨거워진 걸 알아챈다');
      expect(e.heatLevel, 2);
      expect(e.liveLook.heat, 2, reason: '미리보기 반짝임도 같이 늦춘다');
      await tick(400);
      expect(faces.calls, 2, reason: '심하면 3배 간격(1.2초)');
      await tick(800);
      expect(faces.calls, 3);
      await tick(1800);
      expect(e.liveLook.thumb.value!.gen, 1, reason: '동그라미도 6초로 늦춘다 (보통 2초)');
      await tick(2600);
      expect(e.liveLook.thumb.value!.gen, 2, reason: '처음부터 6초 지남');

      expect(e.watchingHeat, isTrue);
      await e.close();
      expect(e.watchingHeat, isFalse, reason: '닫으면 타이머도 멈춘다');
      final after = reads;
      level = 0;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(reads, after, reason: '카메라를 닫으면 더 읽지 않는다');
      await sub.cancel();
    });

    test('발열 단계마다 간격: 보통·조금은 그대로, 심함 3배·위험 6배, 얼굴 효과는 쉬다가 0.4초까지', () {
      const base = Duration(milliseconds: 150);
      expect(
        [for (var h = 0; h < 4; h++) LiveCameraEngine.slowed(base, h).inMilliseconds],
        [150, 150, 450, 900],
      );
      expect(LiveCameraEngine.slowed(base, 9), base * 6, reason: '모르는 값은 위험으로');
      expect(LiveCameraEngine.faceEffectEvery(0), Duration.zero);
      expect(LiveCameraEngine.faceEffectEvery(3), const Duration(milliseconds: 400));
    });

    test('엔진은 몇 초마다 작은 프레임을 넘기고, 렌즈를 바꾸면 다음 프레임을 바로 넘긴다', () async {
      final source = FakeCameraSource();
      var now = DateTime(2026, 12, 23, 12);
      final e = LiveCameraEngine(
        source: source,
        exporter: RecordingExporter(),
        analyzeEvery: Duration.zero,
        facesEvery: Duration.zero,
        clock: () => now,
      );
      await e.open(const CameraConfig(lens: CameraLens.rear));
      final frame = nv21(30, 40, (x, y) => 128);
      source.onFrame!(frame);
      final first = e.liveLook.thumb.value!;
      expect((first.side, first.gen, first.lens), (LiveCameraEngine.thumbSide, 1, CameraLens.rear));
      expect(first.rgba.length, first.side * first.side * 4);

      now = now.add(const Duration(seconds: 1));
      source.onFrame!(frame);
      expect(e.liveLook.thumb.value!.gen, 1, reason: '2초가 안 됐으면 그대로');

      now = now.add(const Duration(seconds: 1));
      source.onFrame!(frame);
      expect(e.liveLook.thumb.value!.gen, 2);

      await e.switchLens(CameraLens.front);
      now = now.add(const Duration(milliseconds: 100));
      source.onFrame!(frame);
      final selfie = e.liveLook.thumb.value!;
      expect((selfie.gen, selfie.lens), (3, CameraLens.front), reason: '셀카로 바꾸면 기다리지 않고 바로');
      await e.close();
    });

    testWidgets('필터마다 다른 그림을 굽고, 새 프레임을 굽는 동안은 앞 그림을 그대로 보여 준다', (tester) async {
      final src = ValueNotifier<LiveThumbFrame?>(null);
      // 셰이더·결 읽기가 진짜 시간으로 끝나게 runAsync 안에서 만든다.
      final thumbs = (await tester.runAsync(() async => LiveThumbs(src)))!;
      addTearDown(thumbs.dispose);
      Uint8List frame(int r, int g, int b) {
        final out = Uint8List(8 * 8 * 4);
        for (var i = 0; i < out.length; i += 4) {
          out
            ..[i] = r
            ..[i + 1] = g
            ..[i + 2] = b
            ..[i + 3] = 255;
        }
        return out;
      }

      final bw = _filterWith((f) => f.category == 'bw');
      final warm = _filterWith((f) => f.id == 'portrait_cream');
      Future<void> until(bool Function() ok) async {
        for (var i = 0; i < 200 && !ok(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(ok(), isTrue);
      }

      await tester.runAsync(() async {
        expect(thumbs.imageFor(slot(bw), full(bw)), isNull, reason: '프레임 전엔 없음');
        src.value = (rgba: frame(200, 60, 40), side: 8, gen: 1, lens: CameraLens.rear, face: null);
        await until(() => thumbs.gen == 1);
        thumbs
          ..imageFor(slot(bw), full(bw))
          ..imageFor(slot(warm), full(warm));
        await until(
          () =>
              thumbs.imageFor(slot(bw), full(bw)) != null &&
              thumbs.imageFor(slot(warm), full(warm)) != null,
        );
        final a = (await thumbs.imageFor(slot(bw), full(bw))!.toByteData())!.buffer.asUint8List();
        final b = (await thumbs.imageFor(slot(warm), full(warm))!.toByteData())!.buffer
            .asUint8List();
        expect(a[0] == a[1] && a[1] == a[2], isTrue, reason: '흑백 필터는 회색');
        expect(b[0], greaterThan(b[2] + 30), reason: '붉은 프레임에 따뜻한 필터는 그대로 붉다');

        final old = thumbs.imageFor(slot(bw), full(bw))!;
        src.value = (rgba: frame(20, 60, 220), side: 8, gen: 2, lens: CameraLens.rear, face: null);
        await until(() => thumbs.gen == 2);
        final fresh = thumbs.imageFor(slot(bw), full(bw));
        expect(fresh, allOf(isNotNull, isNot(same(old))), reason: '새 프레임은 기다리지 않고 바로');
        expect(thumbs.imageFor(slot(bw), full(bw)), same(fresh), reason: '같은 프레임은 한 번만 그린다');
        final c = (await thumbs.imageFor(slot(bw), full(bw))!.toByteData())!.buffer.asUint8List();
        expect(c[0], isNot(a[0]), reason: '새 프레임(파란)으로 다시 구움');

        // 셀카 프레임이면 전면 전용 색표 (찍었을 때와 같은 색).
        final skin = frame(205, 150, 125);
        src.value = (rgba: skin, side: 8, gen: 3, lens: CameraLens.rear, face: null);
        await until(() => thumbs.gen == 3);
        final rear = (await thumbs.imageFor(slot(warm), full(warm))!.toByteData())!.buffer
            .asUint8List();
        src.value = (rgba: skin, side: 8, gen: 4, lens: CameraLens.front, face: null);
        await until(() => thumbs.gen == 4);
        final still = thumbs.imageFor(slot(warm), full(warm));
        await until(() => !identical(thumbs.imageFor(slot(warm), full(warm)), still));
        final front = (await thumbs.imageFor(slot(warm), full(warm))!.toByteData())!.buffer
            .asUint8List();
        final diff =
            (rear[0] - front[0]).abs() + (rear[1] - front[1]).abs() + (rear[2] - front[2]).abs();
        expect(
          diff,
          greaterThan(0),
          reason: '전면 색표 ${front.take(3).toList()} / 후면 ${rear.take(3).toList()}',
        );
      });
    });

    testWidgets('앞 프레임을 굽는 사이 새 프레임이 와도 새 프레임 그림이 뜬다 (화면은 알림 받을 때만 다시 묻는다)', (tester) async {
      final src = ValueNotifier<LiveThumbFrame?>(null);
      final thumbs = (await tester.runAsync(() async => LiveThumbs(src)))!;
      final f = _filterWith((d) => d.id == 'portrait_cream');
      ui.Image? last;
      // 화면(ListenableBuilder)처럼 알림이 올 때만 그림을 묻는다.
      thumbs.addListener(() => last = thumbs.imageFor(slot(f), full(f)));
      addTearDown(thumbs.dispose);
      final bright = Uint8List(4 * 4 * 4)..fillRange(0, 64, 230);
      final dark = Uint8List(4 * 4 * 4)..fillRange(0, 64, 30);
      var red = -1;
      await tester.runAsync(() async {
        src.value = (rgba: bright, side: 4, gen: 1, lens: CameraLens.rear, face: null);
        for (var i = 0; i < 100 && thumbs.gen != 1; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
        // 1번 굽기(색표 읽기)가 끝나기 전에 2번 프레임.
        src.value = (rgba: dark, side: 4, gen: 2, lens: CameraLens.rear, face: null);
        for (var i = 0; i < 300 && red < 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          final img = last;
          if (img == null) continue;
          final v = (await img.toByteData())!.buffer.asUint8List()[0];
          if (v < 128) red = v; // 2번(어두운) 프레임 그림
        }
      });
      expect(thumbs.gen, 2);
      expect(red, inInclusiveRange(0, 127), reason: '1번 그림에 멈추지 않고 2번 프레임 그림까지 온다');
    });

    testWidgets('실시간 카메라 화면: 동그라미에 지금 비친 프레임에 필터를 입힌 그림이 뜨고 원본은 하얗다', (tester) async {
      final source = FakeCameraSource();
      final engine = LiveCameraEngine(source: source, exporter: RecordingExporter());
      final app = TestApp(
        cameraEngine: FallbackCameraEngine(
          FakeCameraEngine(failWith: EngineErrorCode.unsupported),
          engine,
        ),
      );
      await app.pump(tester, location: Routes.camera);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(RoundedImage), findsNothing, reason: '프레임 전 = 이름 글자');
      source.onFrame!(nv21(30, 40, (x, y) => 140));
      for (var i = 0; i < 300 && find.byType(RoundedImage).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      final shown = tester.widgetList<RoundedImage>(find.byType(RoundedImage)).toList();
      expect(shown, isNotEmpty);
      expect(shown.first.image.width, LiveCameraEngine.thumbSide, reason: '견본 사진이 아니라 지금 프레임');
      final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      final original = find.bySemanticsLabel(RegExp('^${RegExp.escape(l.filterOriginal)}\$'));
      expect(
        find.descendant(of: original.first, matching: find.byType(RoundedImage)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
  group('얼굴 효과 (실시간 엔진, ADR 0034)', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('bc_fx_test'));
    tearDown(() => dir.deleteSync(recursive: true));
    FaceEffectDef fx(String id) => builtInFaceEffects.firstWhere((e) => e.id == id);

    test('얼굴을 못 찾는 엔진은 얼굴 효과를 받지 않는다 (버튼도 숨김)', () async {
      final e = LiveCameraEngine(source: FakeCameraSource(), exporter: RecordingExporter());
      await e.open(const CameraConfig(lens: CameraLens.front));
      await e.setFaceEffect(fx('cat_glitter'));
      expect(e.liveLook.faceFx, isNull);
      expect(e.liveLook.canDrawFaces, isFalse);
      await e.close();
    });

    test('효과를 켜면 얼굴을 쉬지 않고 찾고, 찾은 얼굴을 미리보기에 넘긴다 · 끄면 비운다', () async {
      final source = FakeCameraSource();
      final finder = FakeFaces([testFace()]);
      final e = LiveCameraEngine(
        source: source,
        exporter: RecordingExporter(),
        faces: finder,
        facesEvery: const Duration(hours: 1),
      );
      await e.open(const CameraConfig(lens: CameraLens.front));
      expect(e.liveLook.canDrawFaces, isTrue);
      final frame = nv21(30, 40, (x, y) => 120);
      Future<void> feed() async {
        await Future<void>.delayed(Duration.zero);
        source.onFrame?.call(frame);
        await Future<void>.delayed(Duration.zero);
      }

      await feed();
      await feed();
      expect(finder.calls, 1, reason: '효과 없으면 정한 간격(1시간)마다');
      await e.setFaceEffect(fx('cat_glitter'));
      expect(e.liveLook.faceFx, isNotNull);
      await feed();
      await feed();
      expect(finder.calls, 3, reason: '효과를 켜면 프레임마다 (하나 끝나면 다음)');
      expect(e.liveLook.faces.value, hasLength(1));
      await e.setFaceEffect(null);
      expect(e.liveLook.faceFx, isNull);
      expect(e.liveLook.faces.value, isEmpty);
      await e.close();
    });

    test('눈 크기: 얼굴 효과가 없어도 얼굴을 쉬지 않고 따라가고, 찍은 사진은 화면에서 보던 그 얼굴로 키운다 (ADR 0064)', () async {
      final source = FakeCameraSource(width: 40);
      final exporter = RecordingExporter();
      final finder = FakeFaces([testFace(cx: 0.3)]);
      final e = LiveCameraEngine(
        source: source,
        exporter: exporter,
        faces: finder,
        captureDir: () async => dir,
      );
      await e.open(const CameraConfig(lens: CameraLens.front, mirrorFront: false, aspectRatio: 1));
      final eyes = RenderPlan.build(
        EditStack.empty.apply(
          EditOp(
            id: 'u',
            type: eyeTool,
            params: const {'amount': 40},
            createdAt: DateTime.utc(2026),
          ),
        ),
      );
      await e.setBeautyPlan(eyes);
      expect(e.liveLook.eyes, closeTo(0.4, 1e-6));
      source.onFrame!(nv21(40, 40, (x, y) => 120, mirror: true));
      await Future<void>.delayed(Duration.zero);
      expect(e.liveLook.faces.value, hasLength(1));
      await e.capture();
      final r = exporter.requests.first;
      expect(r.plan.steps.map((s) => s.tool.id), contains(eyeTool));
      expect(exporter.known.first!.single.center.dx, closeTo(0.7, 0.02), reason: '거울을 풀면 얼굴 자리도');
      expect(exporter.overlays.first, isNull);
      // 효과를 껐다 켜도 눈 크기가 있는 동안엔 얼굴을 안 놓는다. 눈 크기까지 끄면 놓는다.
      await e.setFaceEffect(fx('silver_dew'));
      await e.setFaceEffect(null);
      expect(e.liveLook.faces.value, hasLength(1));
      await e.setBeautyPlan(RenderPlan.build(EditStack.empty));
      expect(e.liveLook.eyes, 0);
      expect(e.liveLook.faces.value, isEmpty);
      await e.close();
    });

    test('찍으면 필터 입힌 사진·입히기 전 사진 둘 다 얼굴 효과를 그리고, 거울을 풀면 효과 자리도 같이 뒤집힌다', () async {
      Future<(int, int)> shoot({required bool mirrorFront}) async {
        final source = FakeCameraSource(width: 40);
        final exporter = RecordingExporter();
        // 화면(거울) 기준 왼쪽에 얼굴.
        final e = LiveCameraEngine(
          source: source,
          exporter: exporter,
          faces: FakeFaces([testFace(cx: 0.3)]),
          analyzeEvery: Duration.zero,
          captureDir: () async => dir,
        );
        await e.open(
          CameraConfig(lens: CameraLens.front, mirrorFront: mirrorFront, aspectRatio: 1),
        );
        await e.setFilter(_layer(builtInFilters.first, lens: CameraLens.front));
        await e.setFaceEffect(fx('geek'));
        source.onFrame!(nv21(40, 40, (x, y) => 120, mirror: true));
        await Future<void>.delayed(Duration.zero);
        await e.capture();
        expect(exporter.overlays, hasLength(2));
        expect(exporter.overlays.every((o) => o != null), isTrue, reason: '두 사진 모두 효과');
        // 효과를 200×200 에 그려 왼쪽·오른쪽 절반에 그려진 양을 잰다.
        final rec = ui.PictureRecorder();
        exporter.overlays.first!(ui.Canvas(rec), const Size(200, 200));
        final im = await rec.endRecording().toImage(200, 200);
        final px = (await im.toByteData())!.buffer.asUint8List();
        var left = 0;
        var right = 0;
        for (var y = 0; y < 200; y++) {
          for (var x = 0; x < 200; x++) {
            if (px[(y * 200 + x) * 4 + 3] > 30) x < 100 ? left++ : right++;
          }
        }
        await e.close();
        return (left, right);
      }

      final (sl, sr) = await shoot(mirrorFront: true);
      expect(sl, greaterThan(sr * 2), reason: '보이는 그대로면 안경도 화면처럼 왼쪽');
      final (pl, pr) = await shoot(mirrorFront: false);
      expect(pr, greaterThan(pl * 2), reason: '거울을 풀면 얼굴과 함께 오른쪽');
    });

    test('고화질 촬영: 그 사진에서 얼굴을 다시 찾아 그리고, 입히기 전 사진도 효과를 그려 새로 쓴다', () async {
      final source = FakeCameraSource()..picturePath = '${dir.path}/photo.jpg';
      final exporter = RecordingExporter(faces: _FixedFaces([testFace()]));
      final e = LiveCameraEngine(
        source: source,
        exporter: exporter,
        faces: FakeFaces([testFace()]),
        captureDir: () async => dir,
      );
      await e.open(const CameraConfig(lens: CameraLens.rear, silent: false));
      await e.setFilter(_layer(builtInFilters.first));
      await e.setFaceEffect(fx('cat_glitter'));
      final r = await e.capture();
      expect(exporter.overlays, hasLength(2));
      expect(exporter.overlays.every((o) => o != null), isTrue);
      expect(r.rawPath, isNot(source.picturePath), reason: '효과 없는 기기 사진을 원본으로 두지 않는다');
      await e.close();
    });

    group('고화질 전면 사진 거울 (기기 사진은 거울 없이 나온다, ADR 0073)', () {
      /// 300×400 기기 사진을 찍는다. 사진 속 얼굴은 왼쪽(0.3)에 있다. 얼굴 효과 그림의 x 무게중심도 잰다.
      Future<(CaptureResult, RecordingExporter, double)> shoot({
        required CameraLens lens,
        required bool mirrorFront,
        bool face = true,
      }) async {
        final photo = File('${dir.path}/hq.jpg')
          ..writeAsBytesSync(img.encodeJpg(img.Image(width: 300, height: 400)));
        final source = FakeCameraSource()..picturePath = photo.path;
        final exporter = RecordingExporter();
        final e = LiveCameraEngine(
          source: source,
          exporter: exporter,
          faces: FakeFaces([testFace()], inPhoto: [testFace(cx: 0.3)]),
          captureDir: () async => dir,
        );
        await e.open(CameraConfig(lens: lens, silent: false, mirrorFront: mirrorFront));
        await e.setFilter(_layer(builtInFilters.first));
        if (face) await e.setFaceEffect(fx('geek'));
        final r = await e.capture();
        if (!face) {
          await e.close();
          return (r, exporter, -1.0);
        }
        final rec = ui.PictureRecorder();
        exporter.overlays.first!(ui.Canvas(rec), const Size(200, 200));
        final im = await rec.endRecording().toImage(200, 200);
        final px = (await im.toByteData())!.buffer.asUint8List();
        var sum = 0.0;
        var n = 0;
        for (var y = 0; y < 200; y++) {
          for (var x = 0; x < 200; x++) {
            if (px[(y * 200 + x) * 4 + 3] > 30) {
              sum += x;
              n++;
            }
          }
        }
        await e.close();
        return (r, exporter, sum / n / 200);
      }

      bool? flipOf(ExportRequest r) => [
        for (final s in r.plan.steps)
          if (s.tool.id == 'edit.rotate') s.params['flipH'] == true,
      ].firstOrNull;

      test('셀카를 거울처럼 저장(기본)이면 저장본·입히기 전 사진 모두 좌우를 뒤집고 효과도 뒤집힌 얼굴 자리에', () async {
        final (r, ex, cx) = await shoot(lens: CameraLens.front, mirrorFront: true);
        expect(ex.requests.map(flipOf), [true, true]);
        expect(r.rawPath, isNot(endsWith('hq.jpg')), reason: '안 뒤집은 기기 사진을 원본으로 두지 않는다');
        expect(cx, greaterThan(0.6), reason: '사진 왼쪽(0.3) 얼굴은 뒤집으면 오른쪽(0.7)');
      });

      testWidgets('저장 계획의 뒤집기는 진짜 저장기에서 좌우가 바뀐다', (tester) async {
        // 왼쪽 빨강 · 오른쪽 파랑.
        final lr = img.Image(width: 40, height: 20)..clear(img.ColorRgb8(0, 0, 255));
        img.fillRect(lr, x1: 0, y1: 0, x2: 19, y2: 19, color: img.ColorRgb8(255, 0, 0));
        final src = File('${dir.path}/lr.png')..writeAsBytesSync(img.encodePng(lr));
        await tester.runAsync(
          () => DartExporter().export(
            ExportRequest(
              sourcePath: src.path,
              plan: capturePlan(FilterLayer.original, mirror: true),
              outPath: '${dir.path}/lr_out.png',
              format: ImageFormat.png,
            ),
          ),
        );
        final out = img.decodePng(File('${dir.path}/lr_out.png').readAsBytesSync())!;
        expect(out.getPixel(5, 10).b, greaterThan(200), reason: '왼쪽이 파랑');
        expect(out.getPixel(35, 10).r, greaterThan(200), reason: '오른쪽이 빨강');
      });

      test('효과가 없어도 뒤집으면 입히기 전 사진을 뒤집어 새로 쓴다', () async {
        final (r, ex, _) = await shoot(lens: CameraLens.front, mirrorFront: true, face: false);
        expect(ex.requests.map(flipOf), [true, true]);
        expect(r.rawPath, isNot(endsWith('hq.jpg')));
      });

      test('거울 저장을 끄면 기기 사진 그대로', () async {
        final (_, ex, cx) = await shoot(lens: CameraLens.front, mirrorFront: false);
        expect(ex.requests.map(flipOf).toSet(), {null});
        expect(cx, lessThan(0.4));
      });

      test('후면은 거울 저장 설정과 상관없이 뒤집지 않는다', () async {
        final (_, ex, cx) = await shoot(lens: CameraLens.rear, mirrorFront: true);
        expect(ex.requests.map(flipOf).toSet(), {null});
        expect(cx, lessThan(0.4));
      });
    });

    group('고화질 촬영 비율 (기기 사진은 센서 비율로 나온다)', () {
      /// 300×400(3:4) 기기 사진으로 [ratio] 비율을 골라 찍는다. 얼굴 효과를 켜면 그 그림 y 무게중심도 잰다.
      Future<(CaptureResult, RecordingExporter, double?)> shootHq(
        double ratio, {
        bool face = false,
      }) async {
        final photo = File('${dir.path}/hq.jpg')
          ..writeAsBytesSync(img.encodeJpg(img.Image(width: 300, height: 400)));
        final source = FakeCameraSource()..picturePath = photo.path;
        final exporter = RecordingExporter();
        final e = LiveCameraEngine(
          source: source,
          exporter: exporter,
          faces: FakeFaces([testFace()], inPhoto: [testFace(cy: 0.72)]),
          captureDir: () async => dir,
        );
        await e.open(CameraConfig(lens: CameraLens.rear, silent: false, aspectRatio: ratio));
        await e.setFilter(_layer(builtInFilters.first));
        if (face) await e.setFaceEffect(fx('geek'));
        final r = await e.capture();
        double? cy;
        if (face) {
          final rec = ui.PictureRecorder();
          exporter.overlays.first!(ui.Canvas(rec), const Size(200, 200));
          final im = await rec.endRecording().toImage(200, 200);
          final px = (await im.toByteData())!.buffer.asUint8List();
          var sum = 0.0;
          var n = 0;
          for (var y = 0; y < 200; y++) {
            for (var x = 0; x < 200; x++) {
              if (px[(y * 200 + x) * 4 + 3] > 30) {
                sum += y;
                n++;
              }
            }
          }
          cy = sum / n / 200;
        }
        await e.close();
        return (r, exporter, cy);
      }

      String? cropOf(ExportRequest r) => [
        for (final s in r.plan.steps)
          if (s.tool.id == 'edit.crop') s.params['aspect'] as String?,
      ].firstOrNull;

      test('1:1 을 고르면 저장본·입히기 전 사진 모두 가운데 1:1 로 자른다', () async {
        final (r, ex, _) = await shootHq(1);
        expect(ex.requests.map(cropOf), ['r1_1', 'r1_1']);
        expect(r.rawPath, isNot(endsWith('hq.jpg')), reason: '자르지 않은 기기 사진을 원본으로 두지 않는다');
      });

      test('센서와 같은 3:4 면 자르지 않고 기기 사진을 그대로 원본으로 쓴다', () async {
        final (r, ex, _) = await shootHq(3 / 4);
        expect(ex.requests.map(cropOf), [null]);
        expect(r.rawPath, endsWith('hq.jpg'));
      });

      test('잘라도 얼굴 효과는 자른 그림 속 얼굴 자리에 그린다', () async {
        final (_, _, full) = await shootHq(3 / 4, face: true);
        final (_, _, square) = await shootHq(1, face: true);
        // 400 높이에서 가운데 300 을 남기면 y → (y − 0.125) / 0.75.
        expect(square, closeTo((full! - 0.125) / 0.75, 0.03));
      });
    });

    test('효과 없이 찍으면 그리기를 넘기지 않는다', () async {
      final source = FakeCameraSource(width: 4, height: 8);
      final exporter = RecordingExporter();
      final e = LiveCameraEngine(
        source: source,
        exporter: exporter,
        faces: FakeFaces([testFace()]),
        captureDir: () async => dir,
      );
      await e.open(const CameraConfig(lens: CameraLens.rear, aspectRatio: 1));
      source.onFrame!(nv21(4, 8, (x, y) => 50));
      await e.capture();
      expect(exporter.overlays.single, isNull);
      await e.close();
    });

    testWidgets('실시간 카메라 화면: 비율 버튼은 카메라를 껐다 켜지 않는다 (깜빡임 없음)', (tester) async {
      final source = FakeCameraSource();
      final engine = LiveCameraEngine(source: source, exporter: RecordingExporter());
      final app = TestApp(
        cameraEngine: FallbackCameraEngine(
          FakeCameraEngine(failWith: EngineErrorCode.unsupported),
          engine,
        ),
      );
      await app.pump(tester, location: Routes.camera);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      final before = source.opens;
      await tester.tap(find.byKey(const ValueKey('camera.more')));
      await tester.pump();
      await tester.tap(find.byTooltip(l.cameraRatio));
      await tester.pumpAndSettle();
      expect(source.opens, before);
      expect(source.closed, isFalse);
      expect(app.container.read(cameraControllerProvider).aspectRatio, 9 / 16);
    });

    testWidgets('실시간 카메라 화면: 얼굴 효과 버튼이 보이고, 고르면 효과 칸이 그려진다', (tester) async {
      final source = FakeCameraSource();
      final engine = LiveCameraEngine(
        source: source,
        exporter: RecordingExporter(),
        faces: FakeFaces([testFace()]),
      );
      final app = TestApp(
        cameraEngine: FallbackCameraEngine(
          FakeCameraEngine(failWith: EngineErrorCode.unsupported),
          engine,
        ),
      );
      await app.pump(tester, location: Routes.camera);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      expect(find.byTooltip(l.faceEffectTray), findsOneWidget);
      await tester.tap(find.byTooltip(l.faceEffectTray));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.faceEffectGroupAnimal));
      await tester.pumpAndSettle();
      final cat = fx('cat_glitter');
      await tester.tap(
        find.bySemanticsLabel(RegExp('^${RegExp.escape(faceEffectLabel(l, cat.id))}')),
      );
      // 반짝임 박자가 계속 돌아서 pumpAndSettle 은 끝나지 않는다 — 판이 닫힐 만큼만.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(engine.liveLook.faceEffect?.id, 'cat_glitter');
      source.onFrame!(nv21(30, 40, (x, y) => 120));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      expect(find.byKey(const ValueKey('camera.live.faceFx')), findsOneWidget);
      expect(engine.liveLook.faces.value, isNotEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
  group('피부 보정 (실시간 엔진)', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('bc_skin_test'));
    tearDown(() => dir.deleteSync(recursive: true));
    ToolDef tool(String id) => builtInTools.firstWhere((t) => t.id == id);
    RenderPlan beautyPlan(Map<String, Map<String, Object?>> ops) {
      var stack = EditStack.empty;
      for (final MapEntry(:key, :value) in ops.entries) {
        stack = stack.apply(
          EditOp(
            id: 'b.$key',
            type: key,
            params: {...tool(key).defaults, ...value},
            createdAt: DateTime.utc(2026),
          ),
        );
      }
      return RenderPlan.build(stack);
    }

    test('그릴 수 있는 건 피부 단계(매끈·톤)와 눈 크기만 — 다른 얼굴형은 보정 판에도 안 올린다', () {
      expect(LiveCameraEngine.drawsTool(tool('skin.smooth')), isTrue);
      expect(LiveCameraEngine.drawsTool(tool('skin.tone')), isTrue);
      expect(LiveCameraEngine.drawsTool(tool(eyeTool)), isTrue);
      expect(LiveCameraEngine.drawsTool(tool('face.shape.slim')), isFalse);
      expect(LiveCameraEngine.drawsTool(tool('skin.detail')), isFalse, reason: '카메라 셰이더엔 선명하게가 없다');
      expect(LiveCameraEngine.drawsTool(tool('skin.wrinkle')), isFalse, reason: '주름 완화는 편집기만');
      expect(LiveCameraEngine.drawsTool(tool('beauty.auto')), isFalse, reason: '원탭 보정은 편집기만');
    });

    test('보정 계획에서 피부 값만 미리보기에 넘기고, 찍으면 필터 사진·입히기 전 사진 둘 다 같은 피부 보정', () async {
      final source = FakeCameraSource(width: 4, height: 8);
      final exporter = RecordingExporter();
      final e = LiveCameraEngine(source: source, exporter: exporter, captureDir: () async => dir);
      await e.open(const CameraConfig(lens: CameraLens.rear, aspectRatio: 1));
      await e.setBeautyPlan(
        beautyPlan({
          'skin.smooth': {'amount': 60},
          'skin.tone': {'brightness': 20},
          'face.shape.slim': {'amount': 40},
        }),
      );
      expect(e.liveLook.skin.smooth, closeTo(0.6, 1e-9));
      expect(e.liveLook.skin.brightness, greaterThan(0));
      final f = builtInFilters.first;
      await e.setFilter(_layer(f));
      source.onFrame!(nv21(4, 8, (x, y) => 120));
      final r = await e.capture();
      List<String> tools(ExportRequest q) => [for (final s in q.plan.steps) s.tool.id];
      expect(tools(exporter.requests[0]), containsAll(['skin.smooth', 'skin.tone', 'filter.lut']));
      expect(tools(exporter.requests[0]), isNot(contains('face.shape.slim')));
      expect(tools(exporter.requests[1]), containsAll(['skin.smooth', 'skin.tone']));
      expect(
        tools(exporter.requests[1]),
        isNot(contains('filter.lut')),
        reason: '입히기 전 사진 = 필터만 뺀 것',
      );
      expect(r.filterId, f.id);
      await e.setBeautyPlan(RenderPlan.build(EditStack.empty));
      expect(e.liveLook.skin, noSkin, reason: '보정 끄면 미리보기도 원래대로');
      await e.close();
    });

    test('필터 없이 피부 보정만 켜고 찍어도 사진은 하나, 피부 보정은 들어간다', () async {
      final source = FakeCameraSource(width: 4, height: 8);
      final exporter = RecordingExporter();
      final e = LiveCameraEngine(source: source, exporter: exporter, captureDir: () async => dir);
      await e.open(const CameraConfig(lens: CameraLens.rear, aspectRatio: 1));
      await e.setBeautyPlan(
        beautyPlan({
          'skin.smooth': {'amount': 50},
        }),
      );
      source.onFrame!(nv21(4, 8, (x, y) => 120));
      final r = await e.capture();
      expect(exporter.requests, hasLength(1));
      expect([for (final s in exporter.request!.plan.steps) s.tool.id], ['skin.smooth']);
      expect(r.filterId, isNull);
      expect(r.rawPath, isNull);
      await e.close();
    });

    testWidgets('실시간 카메라 화면: 보정 막대를 올리면 미리보기 피부 값이 바로 바뀐다', (tester) async {
      final source = FakeCameraSource();
      final engine = LiveCameraEngine(source: source, exporter: RecordingExporter());
      final app = TestApp(
        cameraEngine: FallbackCameraEngine(
          FakeCameraEngine(failWith: EngineErrorCode.unsupported),
          engine,
        ),
      );
      await app.pump(tester, location: Routes.camera);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      await tester.tap(find.byTooltip(l.cameraBeautyAdjust));
      await tester.pumpAndSettle();
      final before = engine.liveLook.skin.smooth;
      await tester.tap(find.byKey(const ValueKey('deck.plus')));
      await tester.pumpAndSettle();
      expect(engine.liveLook.skin.smooth, greaterThan(before));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

class _FixedFaces extends FaceStore {
  new(this.faces) : super(const NoFaceLocator());

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> facesFor(String path) async => faces;
}
