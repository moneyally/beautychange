// 진짜 앱을 폰(흉내 기계 포함)에 깔아 돌리는 시험. 가짜 없이 bootstrap() 그대로 — 진짜 DB·저장소·ML Kit·셰이더.
//   flutter test integration_test/device_test.dart -d <기기>        (GitHub Actions: .github/workflows/device.yml)
// 화면은 'SHOT:<이름>' 을 찍으면 바깥 스크립트(tool/device/run.sh)가 기기 화면을 그대로 캡처한다.
// 'MEASURE:' 줄은 잰 값이다. 흉내 기계의 속도는 진짜 폰 속도가 아니라 참고용.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Canvas, FrameTiming, Image, ImageByteFormat, PictureRecorder;

import 'package:beautychange/app/app.dart';
import 'package:beautychange/app/bootstrap.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/batch/batch_look.dart';
import 'package:beautychange/features/batch/batch_maker.dart';
import 'package:beautychange/features/batch/batch_strip.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/collage/collage_maker.dart';
import 'package:beautychange/features/collage/collage_stage.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:beautychange/features/id_photo/id_photo_maker.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:beautychange/features/video/video_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' hide Image;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 결과는 기기 로그로만 나간다 (시험 전용 파일).
void _say(String line) {
  // 결과를 읽을 수 있는 유일한 길.
  // ignore: avoid_print
  print(line);
  _log?.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
}

/// 아이폰은 구운 앱을 'flutter drive' 로 돌리는데, 그때는 앱이 찍은 글이 바깥에 안 나온다 → 파일로도 남긴다 (run.sh 가 읽는다).
File? _log;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  Future<void> wait(WidgetTester tester, [int ms = 600]) async {
    await Future<void>.delayed(Duration(milliseconds: ms));
    await tester.pump();
  }

  /// 화면이 자리 잡은 뒤 바깥 스크립트에 찍어 달라고 하고, 찍었다는 표시(shot_<이름> 파일)가 올 때까지 그 화면에 머문다.
  Future<void> shot(WidgetTester tester, String name) async {
    await wait(tester, 1200);
    final done = File('${(await getTemporaryDirectory()).path}/shot_$name');
    _say('SHOT:$name');
    final end = DateTime.now().add(const Duration(seconds: 40));
    while (!done.existsSync() && DateTime.now().isBefore(end)) {
      await wait(tester, 200);
    }
    if (!done.existsSync()) _say('SHOT_LATE:$name');
  }

  /// [body] 동안 화면 한 장에 걸린 시간: 앱이 계산한 것과 그래픽이 그린 것을 나눠 잰다.
  Future<void> timed(String name, Future<void> Function() body) async {
    final build = <int>[];
    final raster = <int>[];
    void on(List<FrameTiming> ts) {
      for (final t in ts) {
        build.add(t.buildDuration.inMicroseconds);
        raster.add(t.rasterDuration.inMicroseconds);
      }
    }

    binding.addTimingsCallback(on);
    await body();
    binding.removeTimingsCallback(on);
    build.sort();
    raster.sort();
    if (build.isEmpty) return _say('MEASURE: $name 0장');
    String ms(List<int> v, double at) => (v[(v.length * at).floor()] / 1000).toStringAsFixed(1);
    _say(
      'MEASURE: $name ${build.length}장 · 계산 가운데 ${ms(build, 0.5)}ms 느린 쪽 ${ms(build, 0.95)}ms · '
      '그리기 가운데 ${ms(raster, 0.5)}ms 느린 쪽 ${ms(raster, 0.95)}ms',
    );
  }

  Future<void> until(WidgetTester tester, String what, bool Function() ok, {int sec = 60}) async {
    final end = DateTime.now().add(Duration(seconds: sec));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('$sec초 안에 안 됨: $what');
      await wait(tester, 100);
    }
  }

  testWidgets('앱을 켜서 화면을 돌고, 진짜 얼굴 찾기로 보정·붓·저장까지', (tester) async {
    if (Platform.isIOS) _log = File('${(await getTemporaryDirectory()).path}/device_say.txt');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'app_settings.v1',
      jsonEncode(
        const AppSettings(
          onboardingDone: true,
          birthYear: 2000,
          language: 'ko',
          themeMode: AppThemeMode.light,
        ).toJson(),
      ),
    );
    // 영상 고르는 창은 시스템 것이라 시험이 누를 수 없다 → 찍은 영상을 고른 것으로.
    String? albumVideo;
    await bootstrap(extra: [systemVideoPickerProvider.overrideWithValue(() async => albumVideo)]);
    await until(tester, '첫 화면', () => find.byType(BeautychangeApp).evaluate().isNotEmpty);
    await wait(tester, 3000);

    // 셰이더가 이 기기 그래픽에서 실제로 읽히나 (못 읽으면 앱은 조용히 그 단계를 뺀다).
    expect(await liveToneProgram(), isNotNull, reason: '피부·톤 셰이더');
    expect(await liveWarpProgram(), isNotNull, reason: '얼굴형 셰이더');

    final container = ProviderScope.containerOf(tester.element(find.byType(BeautychangeApp)));
    final router = container.read(routerProvider);

    // 얼굴 효과 (ADR 0062): 표면 점 478개를 이 기기가 진짜로 찾나. 견본 얼굴에 미리 재 둔 점과 견준다.
    final model = await container.read(faceModelProvider.future);
    final finder = MeshFrameFaceFinder(fallback: _NoFallback());
    double off(FaceGeometry g) {
      final (a, b) = (g.mesh!, model.face.mesh!);
      var sum = 0.0;
      for (var i = 0; i < 468; i++) {
        sum += (Offset(a[i * 3], a[i * 3 + 1]) - Offset(b[i * 3], b[i * 3 + 1])).distance;
      }
      return sum / 468;
    }

    final rgba = (await model.image.toByteData())!.buffer.asUint8List();
    final first = Stopwatch()..start();
    final photo = await finder.still(model.image);
    _say('MEASURE: 얼굴 점 첫 찾기 ${first.elapsedMilliseconds}ms · 어긋남 ${off(photo.single)}');
    expect(off(photo.single), lessThan(0.012), reason: '찍은 사진에서');
    for (final (name, frame) in [
      ('아이폰 프레임', _bgraFrame(rgba, model.image.width)),
      ('안드로이드 앞 카메라 프레임', _nv21Frame(rgba, model.image.width)),
    ]) {
      final took = <int>[];
      late FaceGeometry g;
      for (var i = 0; i < 20; i++) {
        final w = Stopwatch()..start();
        g = (await finder.find(frame)).single;
        took.add(w.elapsedMicroseconds);
      }
      took.sort();
      _say(
        'MEASURE: 얼굴 점 $name 가운데 ${(took[10] / 1000).toStringAsFixed(1)}ms · 어긋남 ${off(g).toStringAsFixed(4)}',
      );
      expect(off(g), lessThan(0.015), reason: name);
    }
    await finder.close();
    // 이 기기 그래픽으로 그린 효과 (결과 그림은 눈으로 본다).
    await FxLight.load();
    for (final id in ['panda_glasses', 'silver_dew', 'heart_sun', 'cat_glitter']) {
      final rec = PictureRecorder();
      final canvas = Canvas(rec)
        ..scale(2)
        ..drawImage(model.image, Offset.zero, Paint());
      final side = model.image.width.toDouble();
      paintFaceFx(
        canvas,
        Size(side, side),
        photo,
        faceFxOf(builtInFaceEffects.firstWhere((e) => e.id == id)),
        t: 0.3,
      );
      final out = await rec.endRecording().toImage(side.toInt() * 2, side.toInt() * 2);
      final png = (await out.toByteData(format: ImageByteFormat.png))!;
      final file = File('${(await getTemporaryDirectory()).path}/fx_$id.png')
        ..writeAsBytesSync(png.buffer.asUint8List());
      _say('RESULT_FILE:fx_$id=${file.path}');
    }

    // 필터 카드: 색 입히기가 이 기기에서 되는지, 얼마나 걸리는지 (느리면 견본 사진이 먼저 보인다).
    final thumbs = container.read(filterThumbsProvider);
    final bake = Stopwatch()..start();
    for (final (i, f) in builtInFilters.take(6).indexed) {
      expect(await thumbs.of(f), isNotNull, reason: f.id);
      if (i == 0) _say('MEASURE: 필터 카드 첫 장 ${bake.elapsedMilliseconds}ms');
    }
    _say('MEASURE: 필터 카드 6장 ${bake.elapsedMilliseconds}ms');

    for (final (name, route) in [
      ('01_home', Routes.home),
      ('02_templates', Routes.templates),
      ('03_my', Routes.my),
      ('04_settings', Routes.settings),
      ('05_paywall', Routes.paywall),
    ]) {
      router.go(route);
      await shot(tester, name);
      expect(tester.takeException(), isNull, reason: name);
    }

    // 가상 인물 사진(앱에 든 템플릿 표지)을 파일로 꺼내 편집기를 연다.
    final data = await rootBundle.load('assets/ai_covers/studio_profile.webp');
    final tmp = await getTemporaryDirectory();
    final src = File('${tmp.path}/device_face.webp')
      ..writeAsBytesSync(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final args = EditorArgs(sourcePath: src.path, category: ToolCategory.beauty);
    final watch = Stopwatch()..start();
    router.go(Routes.editorWith(source: src.path, category: ToolCategory.beauty));
    EditorState state() => container.read(editorControllerProvider(args));
    await until(tester, '얼굴 찾기 끝', () => state().faces != null);
    _say('MEASURE: 편집기 열고 얼굴 찾기까지 ${watch.elapsedMilliseconds}ms');

    // 진짜 ML Kit 이 주는 점 수 — 그림 코드가 기대하는 만큼 오는지 (눈 16점, 입술·눈썹 안쪽 선).
    final f = state().faces!.single;
    _say(
      'MEASURE: 점 수 테두리 ${f.oval.length} 왼눈 ${f.leftEye.length} 오른눈 ${f.rightEye.length} '
      '윗입술 ${f.upperLip.length} 아랫입술 ${f.mouth.length} 안쪽위 ${f.innerUpperLip.length} '
      '안쪽아래 ${f.innerLowerLip.length} 눈썹 ${f.leftBrow.length}/${f.leftBrowBottom.length} '
      '코밑 ${f.noseBottom.length} 볼 ${f.leftCheek.length} · 입술 가림 ${f.lipsCovered} '
      '· 이 보임 ${f.teeth != null} · 잡티 ${f.blemishes.length}',
    );
    expect(f.usable, isTrue);
    expect(f.leftEye.length, greaterThanOrEqualTo(12));
    expect(f.innerUpperLip, isNotEmpty);
    expect(f.lipsCovered, isFalse, reason: '입술이 다 보이는 사진');
    // 점이 사진 좌표와 맞나: 눈이 입보다 위, 얼굴 테두리 안.
    expect(f.leftEyeCenter.dy, lessThan(f.mouth.first.dy));

    final c = container.read(editorControllerProvider(args).notifier);
    final ids = c.toolsIn(ToolCategory.beauty).map((t) => t.id).toList();
    _say('MEASURE: 피부 도구 ${ids.join(' ')}');
    expect(ids, containsAll(['beauty.auto', 'skin.blemish.manual', 'skin.detail', 'skin.wrinkle']));
    await until(
      tester,
      '사진이 그려짐',
      () => find.byKey(const ValueKey('editor.live')).evaluate().isNotEmpty,
    );
    await shot(tester, '10_editor_beauty');

    // 원탭 보정: 막대를 끌 때 한 장 그리는 시간도 잰다.
    c.openTool(ToolRegistry.builtIn['beauty.auto']!);
    await wait(tester);
    await timed('원탭 막대 끌기', () async {
      for (var v = 0; v <= 100; v += 4) {
        c.setParam('amount', v);
        await wait(tester, 40);
      }
      await wait(tester, 1500);
    });
    // 화면 사진은 사람이 쓰는 세기로 남긴다 — 끝까지 올린 사진으로는 자연스러운지 볼 수 없다 (오너 2026-12-25).
    c.setParam('amount', 60);
    await wait(tester);
    await shot(tester, '11_beauty_auto');
    await c.applyTool();
    await wait(tester);

    // 잡티 붓: 진짜로 사진을 손가락으로 누른다.
    c.openTool(ToolRegistry.builtIn['skin.blemish.manual']!);
    await until(
      tester,
      '붓으로 누를 자리',
      () => find.byKey(const ValueKey('editor.live.tap')).evaluate().isNotEmpty,
    );
    final area = tester.getRect(find.byKey(const ValueKey('editor.live.tap')));
    final cheek = f.leftCheek.isNotEmpty ? f.leftCheek.first : f.center;
    await tester.tapAt(area.topLeft + Offset(cheek.dx * area.width, cheek.dy * area.height));
    await wait(tester, 800);
    final spots = state().draft!.params['spots']! as List;
    expect(spots, hasLength(1), reason: '한 번 누르면 한 곳');
    final spot = spots.single as List;
    expect((spot[0] as num).toDouble(), closeTo(cheek.dx, 0.02), reason: '누른 자리 = 원본 자리');
    expect((spot[1] as num).toDouble(), closeTo(cheek.dy, 0.02));
    await shot(tester, '12_blemish_brush');
    await c.applyTool();

    // 얼굴형·화장까지 겹쳐 본다.
    for (final (tool, params) in [
      ('face.shape.slim', {'amount': 30}),
      ('face.eyes.size', {'amount': 25}),
      ('face.midface.length', {'amount': -30}),
      ('face.eyes.aegyo', {'amount': 40}),
      ('makeup.look', {'look': 'glam', 'amount': 60}),
    ]) {
      c.openTool(ToolRegistry.builtIn[tool]!);
      params.forEach(c.setParam);
      await wait(tester, 400);
      if (tool == 'makeup.look') {
        // 룩 카드: 내 얼굴에 칠한 그림이 실제로 뜨는지, 얼마나 걸리는지.
        final card = Stopwatch()..start();
        await until(
          tester,
          '룩 카드 그림',
          () => find.byKey(const ValueKey('editor.look.daily.drawn')).evaluate().isNotEmpty,
        );
        _say('MEASURE: 룩 카드 ${card.elapsedMilliseconds}ms');
        await shot(tester, '13a_looks');
      }
      await c.applyTool();
    }
    await shot(tester, '13_shape_makeup');
    expect(tester.takeException(), isNull);

    // 손으로 밀기: 진짜로 사진을 손가락으로 민다. 그물(drawVertices)이 이 기기 그래픽에서 그려지는지는 여기서만 확인된다.
    c.openTool(ToolRegistry.builtIn[pushTool]!);
    await until(
      tester,
      '미는 붓',
      () => find.byKey(const ValueKey('editor.live.push')).evaluate().isNotEmpty,
    );
    final pushArea = tester.getRect(find.byKey(const ValueKey('editor.live.push')));
    // 어깨 살을 흰 옷 쪽으로 — 색이 뚜렷이 바뀌고, 얼굴 확인(입술 색)과 겹치지 않는다.
    final from = pushArea.topLeft + Offset(pushArea.width * 0.2, pushArea.height * 0.8);
    await timed('밀기', () async {
      await tester.timedDragFrom(
        from,
        Offset(pushArea.width * 0.2, 0),
        const Duration(milliseconds: 900),
      );
      await wait(tester, 800);
    });
    expect(state().draft!.params['strokes'], hasLength(1), reason: '한 번 밀면 한 획');
    await shot(tester, '13b_push');
    await c.applyTool();
    expect(tester.takeException(), isNull);

    // 저장: 앱 저장 길 그대로 (사진 보관함 창은 띄우지 않게 앱 안에만).
    final saveWatch = Stopwatch()..start();
    final saved = await c.save(toLibrary: false, album: 'beautychange');
    _say('MEASURE: 저장 ${saveWatch.elapsedMilliseconds}ms → ${saved.runtimeType}');
    expect(saved, isA<SaveDone>());
    final result = (saved as SaveDone).result;
    final out = img.decodeImage(File(result.path).readAsBytesSync())!;
    final before = img.decodeImage(src.readAsBytesSync())!;
    expect((out.width, out.height), (result.width, result.height));
    expect(out.width, before.width);
    // 입술이 실제로 붉어졌나 (빈 그림·원본 그대로가 아니다).
    final lip =
        (f.upperLip.reduce((a, b) => a + b) / f.upperLip.length.toDouble() +
            f.innerUpperLip.reduce((a, b) => a + b) / f.innerUpperLip.length.toDouble()) /
        2;
    num red(img.Image im) {
      final p = im.getPixel((lip.dx * im.width).round(), (lip.dy * im.height).round());
      return p.r - p.g;
    }

    _say('MEASURE: 입술 붉은 기 원본 ${red(before)} → 저장 ${red(out)}');
    expect(red(out), greaterThan(red(before)), reason: '화장이 저장 사진에 들어갔다');
    // 그림이 통째로 제대로 나왔나: 거의 흰 가로줄이 새로 생기면 그래픽이 덜 그린 것 (2026-12-24 아이폰 흉내 폰에서 실제).
    // 이 사진엔 원래 그런 줄이 하나도 없다.
    final blank = [
      for (var y = 0; y < out.height; y++)
        if ([
              for (var x = 0; x < out.width; x += 4)
                if (out.getPixel(x, y) case final p when math.min(p.r, math.min(p.g, p.b)) > 247) x,
            ].length >
            out.width / 4 * 0.6)
          y,
    ];
    _say('MEASURE: 저장 사진의 빈 줄 ${blank.length}');
    expect(blank, isEmpty, reason: '저장 사진에 덜 그려진 줄');
    // 민 자리가 저장 사진에서도 달라졌나 (그물이 비거나 원본 그대로면 0 에 가깝다).
    var most = 0.0;
    for (var i = 0; i < 60; i++) {
      final x = (before.width * (0.2 + 0.004 * i)).round();
      final y = (before.height * 0.8).round();
      final p = before.getPixel(x, y);
      final q = out.getPixel(x, y);
      most = math.max(most, ((p.r - q.r).abs() + (p.g - q.g).abs() + (p.b - q.b).abs()) / 3);
    }
    _say('MEASURE: 민 자리 가장 큰 색 차이 ${most.toStringAsFixed(1)} (0~255)');
    expect(most, greaterThan(25), reason: '민 것이 저장 사진에 들어갔다');
    _say('RESULT_FILE:${result.path}');

    // 꾸미기 (ADR 0042): 모자이크 칸 그림·글꼴·스티커·프레임이 이 기기 그래픽에서 저장까지 그려지나.
    c.openTool(ToolRegistry.builtIn[mosaicTool]!);
    await wait(tester, 500);
    c.hideFaces();
    await wait(tester, 500);
    expect(mosaicOf(c.previewPlan), hasLength(1), reason: '얼굴 하나를 가렸다');
    await c.switchTool(ToolRegistry.builtIn[frameTool]!);
    c.setParam('frame', 'instant');
    await wait(tester, 500);
    await c.switchTool(ToolRegistry.builtIn[stickerTool]!);
    await wait(tester, 500);
    c.addSticker('red_heart');
    final heart = c.pickedLayer!;
    // 왼쪽 위 빈 벽으로 — 가린 얼굴을 재는 데 끼어들지 않게.
    c.changeLayer(heart.copyWith(x: 0.14, y: 0.14));
    await wait(tester, 800);
    await c.switchTool(ToolRegistry.builtIn[textTool]!);
    await wait(tester, 500);
    c.addText('봄날의 기록');
    c.changeLayer(c.pickedLayer!.copyWith(font: 'pen', style: DecorStyle.outline));
    await wait(tester, 800);
    await shot(tester, '13c_decor');
    final stage = tester.getRect(find.byKey(const ValueKey('decor.stage')));
    await timed('글자 끌기', () async {
      await tester.timedDragFrom(
        stage.topLeft + Offset(stage.width * 0.5, stage.height * 0.7),
        Offset(0, stage.height * 0.12),
        const Duration(milliseconds: 900),
      );
      await wait(tester, 500);
    });
    await c.applyTool();
    expect(tester.takeException(), isNull);
    final decorWatch = Stopwatch()..start();
    final decorSaved = await c.save(toLibrary: false, album: 'beautychange');
    _say('MEASURE: 꾸민 사진 저장 ${decorWatch.elapsedMilliseconds}ms');
    final deco = img.decodeImage(File((decorSaved as SaveDone).result.path).readAsBytesSync())!;
    expect(deco.width, greaterThan(before.width), reason: '프레임만큼 넓어졌다');
    final slot = photoIn(
      frameOf(c.previewPlan),
      Size(before.width.toDouble(), before.height.toDouble()),
      Size(deco.width.toDouble(), deco.height.toDouble()),
    );
    // 가린 눈: 원래 눈은 밝고 어두운 차이가 크고, 가린 뒤엔 한 칸이라 거의 없다.
    int spread(img.Image im, Offset at, double r) {
      var (lo, hi) = (255, 0);
      for (var i = -6; i <= 6; i++) {
        final p = im.getPixel((at.dx + r * i / 6).round(), at.dy.round());
        final y = ((p.r + p.g + p.b) / 3).round();
        (lo, hi) = (math.min(lo, y), math.max(hi, y));
      }
      return hi - lo;
    }

    final eye = f.leftEyeCenter;
    final wide = (f.leftEye.map((p) => p.dx).reduce(math.max) - eye.dx).abs();
    final was = spread(
      before,
      Offset(eye.dx * before.width, eye.dy * before.height),
      wide * before.width,
    );
    final now = spread(
      deco,
      slot.topLeft + Offset(eye.dx * slot.width, eye.dy * slot.height),
      wide * slot.width,
    );
    _say('MEASURE: 가린 눈의 밝기 차이 원본 $was → 저장 $now');
    expect(now, lessThan(was / 2), reason: '가린 눈이 저장 사진에서도 안 보인다');
    final dyed = deco.getPixel(
      (slot.left + slot.width * 0.14).round(),
      (slot.top + slot.height * 0.14).round(),
    );
    _say('MEASURE: 하트 자리 색 ${dyed.r},${dyed.g},${dyed.b}');
    expect(dyed.r - dyed.g, greaterThan(80), reason: '스티커가 저장 사진에 들어갔다');
    _say('RESULT_FILE:decor=${decorSaved.result.path}');

    // 두 명 사진: 얼굴마다 윤곽이 오는지, 한 사람만 골라지는지 (ADR 0037).
    final pairData = await rootBundle.load('assets/ai_covers/film_couple.webp');
    final pair = File('${tmp.path}/device_pair.webp')
      ..writeAsBytesSync(
        pairData.buffer.asUint8List(pairData.offsetInBytes, pairData.lengthInBytes),
      );
    final pairArgs = EditorArgs(sourcePath: pair.path, category: ToolCategory.makeup);
    final pairWatch = Stopwatch()..start();
    router.go(Routes.editorWith(source: pair.path, category: ToolCategory.makeup));
    EditorState pairState() => container.read(editorControllerProvider(pairArgs));
    await until(tester, '두 명 얼굴 찾기', () => pairState().faces != null);
    final people = pairState().people;
    _say(
      'MEASURE: 두 명 사진 ${pairWatch.elapsedMilliseconds}ms, 얼굴 ${people.length} · '
      '${people.map((p) => '${p.oval.length}점 (${p.center.dx.toStringAsFixed(2)}, ${p.center.dy.toStringAsFixed(2)}) 입 가림 ${p.lipsCovered}').join(' / ')}',
    );
    expect(people, hasLength(2), reason: '두 사람 다 윤곽까지');
    // 빈 화면을 놓고 '빠르다·안 꺼진다'고 읽지 않게, 사진이 정말 보인 다음에만 잰다 (2026-12-25 아이폰에서 실제로 비어 있었다).
    await until(
      tester,
      '두 명 사진이 그려짐',
      () =>
          find.byKey(const ValueKey('editor.live')).evaluate().isNotEmpty ||
          find.byKey(const ValueKey('live.failed')).evaluate().isNotEmpty,
    );
    _say('MEASURE: 두 명 사진이 보이기까지 ${pairWatch.elapsedMilliseconds}ms');
    expect(find.byKey(const ValueKey('live.failed')), findsNothing, reason: '사진을 풀지 못함');
    final pc = container.read(editorControllerProvider(pairArgs).notifier)
      ..openTool(ToolRegistry.builtIn['makeup.look']!);
    await until(
      tester,
      '얼굴 고르는 줄',
      () => find.byKey(const ValueKey('editor.face.1')).evaluate().isNotEmpty,
    );
    // 한 사람에게만 화장을 건다.
    await tester.tap(find.byKey(const ValueKey('editor.face.1')));
    await wait(tester, 300);
    pc
      ..setParam('look', 'glam')
      ..setParam('amount', 60);
    await wait(tester, 1500);
    // 다른 사람을 고르면 테두리가 잠깐 뜬다. 그동안 사진(피부·화장)을 다시 그리지 않아야 한다 —
    // 여기서 그래픽 시간 초과로 앱이 꺼진 적이 있다. 이 사람에겐 아무것도 안 건다.
    await timed('얼굴 테두리', () async {
      await tester.tap(find.byKey(const ValueKey('editor.face.0')));
      await wait(tester, 2000);
    });
    await shot(tester, '14_one_of_two');
    await pc.applyTool();
    expect(pairState().stack.active.single.target.faceId, isNotNull);
    expect(tester.takeException(), isNull);

    // 증명사진: 진짜 ML Kit 로 사람과 배경을 가른다.
    // 여는 데 아이폰 흉내 폰에서 282초가 걸린 적이 있다 (2026-12-25, 안드로이드는 4~8초) → 어느 단계인지 가른다.
    // 두 번째는 모델을 이미 읽은 뒤라, 첫 번째만 느리면 준비 시간이다.
    for (final turn in ['첫', '둘째']) {
      final step = Stopwatch()..start();
      final small = await decodePhoto(src.path, maxLongEdge: IdPhotoMaker.previewLongEdge);
      final opened = step.elapsedMilliseconds;
      await small.toByteData(format: ImageByteFormat.png);
      final png = step.elapsedMilliseconds;
      await container.read(personSegmenterProvider).segment(small);
      _say(
        'MEASURE: 증명사진 $turn 번째 · 사진 풀기 ${opened}ms · PNG ${png - opened}ms · '
        '사람 가르기(PNG 포함) ${step.elapsedMilliseconds - png}ms',
      );
      small.dispose();
    }
    // 앱은 15초만 기다린다. 여기서는 답이 맞는지 보려고 끝까지 기다린다.
    final app = container.read(idPhotoMakerProvider);
    final maker = IdPhotoMaker(
      faces: app.faces,
      segmenter: app.segmenter,
      export: app.export,
      media: app.media,
      dirs: app.dirs,
      segmentLimit: const Duration(minutes: 8),
    );
    final idWatch = Stopwatch()..start();
    final subject = await maker.open(src.path);
    expect(subject, isNotNull);
    final mask = subject!.mask;
    _say(
      'MEASURE: 증명사진 열기 ${idWatch.elapsedMilliseconds}ms, 사람 지도 ${mask?.width}×${mask?.height}, '
      '머리 ${subject.head.crownY.round()}~${subject.head.chinY.round()} / ${subject.height}, '
      '고개 ${subject.turn.toStringAsFixed(1)}도',
    );
    expect(mask, isNotNull, reason: '사람·배경 가르기');
    // 얼굴 가운데는 사람, 왼쪽 위 구석은 배경.
    expect(mask!.at(f.center.dx, f.center.dy), greaterThan(0.8));
    expect(mask.at(0.03, 0.03), lessThan(0.2));
    router.go(Routes.idPhoto);
    await shot(tester, '15_id_photo');
    router.go(Routes.idPhotoWith(spec: 'resume_3x4', source: src.path));
    await until(
      tester,
      '증명사진 맞추기',
      () => find.byKey(const ValueKey('idPhoto.preview')).evaluate().isNotEmpty,
    );
    await shot(tester, '16_id_photo_resume');
    router.go(Routes.idPhotoWith(spec: 'passport', source: src.path));
    await wait(tester, 1000);
    await until(
      tester,
      '여권 맞추기',
      () => find.byKey(const ValueKey('idPhoto.preview')).evaluate().isNotEmpty,
    );
    await shot(tester, '17_id_photo_passport');

    // 콜라주: 진짜 그래픽으로 네 장을 놓고, 필터까지 입혀 한 장으로 저장한다.
    router.go(Routes.collageWith([src.path, pair.path, src.path, pair.path]));
    await until(tester, '콜라주', () => find.byType(CollageStage).evaluate().isNotEmpty);
    await wait(tester, 4000);
    await shot(tester, '18_collage');
    final collageMaker = container.read(collageMakerProvider);
    final sheet = tester.widget<CollageStage>(find.byType(CollageStage)).collage;
    expect(sheet.photos.first!.cy, isNot(0.5), reason: '얼굴 자리로 맞춰짐');
    for (final (id, filter) in [('strip_four', null), ('four_square', 'film_instant')]) {
      final made = sheet
          .copyWith(photos: [for (final p in sheet.photos) p!.withFilter(filter, 80)])
          .withLayout(builtInCollages.firstWhere((l) => l.id == id))
          .collage;
      final collageWatch = Stopwatch()..start();
      final path = await collageMaker.render(made, longEdge: CollageMaker.saveEdge(made, 2048));
      final size = await photoSize(path);
      _say('MEASURE: 콜라주 $id 저장 ${collageWatch.elapsedMilliseconds}ms, $size');
      expect(size!.width / size.height, closeTo(made.paperAspect, 0.01));
    }
    expect(tester.takeException(), isNull);

    // 여러 장 보정: 진짜 얼굴 찾기·작은 그림·한 장 저장 시간.
    router.go(Routes.batchWith([src.path, pair.path]));
    await until(tester, '여러 장', () => find.byType(BatchStrip).evaluate().isNotEmpty);
    await wait(tester, 5000);
    await shot(tester, '18_batch');
    final batchWatch = Stopwatch()..start();
    final batchPlan = RenderPlan.build(
      const BatchLook(beauty: 50, tone: 60).stackFor(hasFace: true, auto: const {'exposure': 10}),
    );
    final batchImage = await container.read(batchMakerProvider).thumb(src.path, batchPlan);
    _say('MEASURE: 여러 장 작은 그림 ${batchWatch.elapsedMilliseconds}ms');
    batchImage.dispose();

    // 배경 흐림: 진짜 사람 가르기로.
    final maskWatch = Stopwatch()..start();
    final person = await container.read(personStoreProvider).maskFor(src.path);
    _say('MEASURE: 사람 지도 ${maskWatch.elapsedMilliseconds}ms, ${person?.width}x${person?.height}');
    router.go(
      Routes.editorWith(
        source: src.path,
        filterId: builtInFilters.first.id,
        ops: const {
          'bg.blur': {'amount': 80},
        },
      ),
    );
    await wait(tester, 8000);
    await shot(tester, '19_bg_blur');
    expect(tester.takeException(), isNull);

    // 어두운 화면.
    container
        .read(appSettingsProvider.notifier)
        .update((s) => s.copyWith(themeMode: AppThemeMode.dark));
    router.go(Routes.home);
    await shot(tester, '20_home_dark');
    // 바뀌는 중에 찍힌 것과 정말 색이 안 바뀐 것을 가린다.
    await wait(tester, 6000);
    await shot(tester, '20_home_dark_later');
    router.go(Routes.my);
    await shot(tester, '21_my_dark');
    expect(tester.takeException(), isNull);

    // 카메라: 안드로이드 흉내 폰에는 움직이는 가짜 카메라가 있다 (아이폰 흉내 폰에는 카메라가 없다).
    if (Platform.isAndroid) {
      final granted = File('${(await getTemporaryDirectory()).path}/granted_camera');
      _say('GRANT:camera');
      await until(tester, '카메라 권한', granted.existsSync);
      expect(await liveCameraProgram(), isNotNull, reason: '카메라 필터 셰이더');
      router.go(Routes.camera);
      await wait(tester);
      CameraViewState camera() => container.read(cameraControllerProvider);
      final opened = Stopwatch()..start();
      await until(tester, '카메라가 켜짐', () {
        final s = camera().status;
        return s == CameraStatus.ready || s == CameraStatus.failed;
      });
      expect(camera().status, CameraStatus.ready, reason: '${camera().error}');
      final look = (container.read(cameraEngineProvider) as LiveCameraView).liveLook!;
      await until(tester, '카메라 프레임이 옴', () => look.thumb.value != null);
      _say(
        'MEASURE: 카메라 켜고 첫 프레임까지 ${opened.elapsedMilliseconds}ms · 렌즈 ${camera().lens.name} · '
        '미리보기 ${look.info!.width}×${look.info!.height}',
      );
      final cam = container.read(cameraControllerProvider.notifier);
      Future<void> pick(String? id) async {
        await cam.selectIndex(id == null ? 0 : camera().order.indexOf(id));
        // 셀카는 처음 세기가 80 이라(front_scale) 색이 조금 남는 게 맞다 → 끝까지 올려서 잰다.
        await cam.setIntensity(100);
        await wait(tester, 1500);
      }

      // 사진의 평균 채도 0~1 (흑백 필터가 미리보기·사진에 정말 걸리나).
      double colorful(String path) {
        final im = img.decodeImage(File(path).readAsBytesSync())!;
        var sum = 0.0;
        var n = 0;
        for (var y = 0; y < im.height; y += 8) {
          for (var x = 0; x < im.width; x += 8) {
            final p = im.getPixel(x, y);
            final hi = math.max(p.r, math.max(p.g, p.b));
            sum += hi == 0 ? 0 : (hi - math.min(p.r, math.min(p.g, p.b))) / hi;
            n++;
          }
        }
        return sum / n;
      }

      for (final lens in ['a', 'b']) {
        await pick(null);
        await shot(tester, '30_camera_${lens}_plain');
        await pick('bw_classic');
        await timed('카메라 흑백 미리보기', () => wait(tester, 2000));
        await shot(tester, '31_camera_${lens}_bw');
        final took = Stopwatch()..start();
        final r = await cam.capture();
        expect(r, isNotNull, reason: '찍기 ${camera().error}');
        final (raw, mono) = (colorful(r!.rawPath!), colorful(r.path));
        _say(
          'MEASURE: 찍기 ${took.elapsedMilliseconds}ms ${r.lens.name} ${r.width}×${r.height} 소리 없이 ${r.silent} · '
          '채도 원본 ${raw.toStringAsFixed(3)} → 흑백 ${mono.toStringAsFixed(3)}',
        );
        _say('RESULT_FILE:camera_${lens}_raw=${r.rawPath}');
        _say('RESULT_FILE:camera_${lens}_bw=${r.path}');
        expect(r.silent, isTrue);
        expect(r.height, greaterThan(r.width), reason: '세로로 든 폰은 세로 사진');
        expect(mono, lessThan(0.03), reason: '흑백 필터가 찍은 사진에 들어갔다');
        await cam.flip();
        await wait(tester, 2500);
        expect(camera().status, CameraStatus.ready, reason: '앞뒤 바꾸기 ${camera().error}');
      }
      expect(tester.takeException(), isNull);

      // 동영상 (ADR 0048): 찍기 → 확인 화면 → 굽기 → 앨범. 마이크는 허락하지 않은 채라 소리 없이.
      // 앞에서 찍은 사진 확인 화면을 닫고.
      cam.clearCapture();
      await wait(tester, 1000);
      final started = Stopwatch()..start();
      expect(await cam.startVideo(sound: false), isTrue, reason: '녹화 시작 ${camera().error}');
      _say('MEASURE: 녹화 시작까지 ${started.elapsedMilliseconds}ms');
      await shot(tester, '32_video_recording');
      await wait(tester, 2500);
      await cam.finishVideo();
      expect(camera().lastVideo, isNotNull, reason: '녹화 끝 ${camera().error}');
      await until(
        tester,
        '확인 화면 재생',
        () => find.byKey(const ValueKey('camera.videoReview.play')).evaluate().isNotEmpty,
      );
      await shot(tester, '33_video_review');
      final recorded = camera().lastVideo!.path;
      final copy = await File(recorded).copy('${(await getTemporaryDirectory()).path}/album.mp4');
      final baking = Stopwatch()..start();
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.save')));
      await until(tester, '동영상 저장', () => camera().lastVideo == null, sec: 480);
      _say('MEASURE: 동영상 굽고 앨범에 넣기 ${baking.elapsedMilliseconds}ms');
      await until(tester, '카메라 다시 켜짐', () => camera().status == CameraStatus.ready);
      expect(tester.takeException(), isNull);
      router.go(Routes.home);
      await wait(tester);

      // 앨범 영상 보정 (ADR 0057): 고르기 → 필터 → 앞뒤 자르기 → 저장.
      Finder key(String k) => find.byKey(ValueKey(k));
      albumVideo = copy.path;
      unawaited(router.push(Routes.video));
      await until(tester, '앨범 영상 재생', () => key('video.save').evaluate().isNotEmpty);
      final film = videoFilters.firstWhere((f) => !f.isPro);
      await tester.tap(key('video.filter.${film.id}').first);
      await wait(tester, 1500);
      await shot(tester, '34_album_video');
      await tester.tap(key('video.tab.trim'));
      await wait(tester, 500);
      await tester.drag(key('video.trim.end'), const Offset(-120, 0));
      await wait(tester, 1500);
      await shot(tester, '35_album_trim');
      final album = Stopwatch()..start();
      await tester.tap(key('video.save'));
      await until(tester, '굽기 시작', () => key('video.progress').evaluate().isNotEmpty);
      await until(tester, '앨범 영상 저장', () => key('video.progress').evaluate().isEmpty, sec: 480);
      final saved = find.textContaining('저장했어요').evaluate().isNotEmpty;
      _say('MEASURE: 앨범 영상 굽고 넣기 ${album.elapsedMilliseconds}ms');
      expect(saved, isTrue, reason: '저장했다는 알림');
      expect(tester.takeException(), isNull);
      router.go(Routes.home);
      await wait(tester);
    }
    _say('DEVICE_TEST_DONE');
  }, timeout: const Timeout(Duration(minutes: 40)));
}

/// 얼굴 점 부품이 정말 도는지 보려고, 다른 찾기로 새면 바로 실패한다.
class _NoFallback implements FrameFaceFinder {
  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) => fail('얼굴 점 부품이 안 켜짐');

  @override
  Future<List<FaceGeometry>> still(Image upright) => fail('얼굴 점 부품이 안 켜짐');

  @override
  Future<void> close() async {}
}

CameraFrame _bgraFrame(Uint8List rgba, int side) {
  final px = Uint8List(rgba.length);
  for (var i = 0; i < px.length; i += 4) {
    px[i] = rgba[i + 2];
    px[i + 1] = rgba[i + 1];
    px[i + 2] = rgba[i];
    px[i + 3] = 255;
  }
  return CameraFrame(
    format: FrameFormat.bgra8888,
    width: side,
    height: side,
    planes: [FramePlane(px, bytesPerRow: side * 4, bytesPerPixel: 4)],
  );
}

/// 안드로이드 앞 카메라가 주는 모양: 옆으로 누운 NV21 + 거울.
CameraFrame _nv21Frame(Uint8List rgba, int side) {
  final px = Uint8List(side * side * 3 ~/ 2);
  final frame = CameraFrame(
    format: FrameFormat.nv21,
    width: side,
    height: side,
    rotation: 270,
    mirror: true,
    planes: [FramePlane(px, bytesPerRow: side)],
  );
  int byte(double v) => v.round().clamp(0, 255);
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final i = (y * side + x) * 4;
      final (r, g, b) = (rgba[i], rgba[i + 1], rgba[i + 2]);
      final luma = 0.299 * r + 0.587 * g + 0.114 * b;
      final (sx, sy) = frame.sensorAt(x, y);
      px[sy * side + sx] = byte(luma);
      if (sx.isEven && sy.isEven) {
        final c = side * side + (sy ~/ 2) * side + sx;
        px[c] = byte(128 + 0.713 * (r - luma));
        px[c + 1] = byte(128 + 0.564 * (b - luma));
      }
    }
  }
  return frame;
}
