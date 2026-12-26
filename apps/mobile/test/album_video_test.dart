import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/my_effects/my_effect_store.dart';
import 'package:beautychange/features/video/trim_bar.dart';
import 'package:beautychange/features/video/video_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'camera_live_test.dart' show FakeFaces;
import 'support/face_fixture.dart';
import 'support/fake_video.dart';
import 'support/test_app.dart';

/// 앨범 영상 보정 (ADR 0057): 고르기 → 필터 톡 → 저장.
class _Rig {
  new({
    this.size = const Size(1080, 1920),
    this.length = const Duration(seconds: 7),
    this.picks = const ['/fake/a.mp4'],
    this.fails = false,
    FakeVideoRenderer? renderer,
    FakeMediaLibrary? media,
  }) : renderer = renderer ?? FakeVideoRenderer() {
    app = TestApp(
      media: media,
      extraOverrides: [
        videoRendererProvider.overrideWithValue(this.renderer),
        videoScannerProvider.overrideWithValue(scanner),
        videoFaceFinderProvider.overrideWithValue(() => finder),
        systemVideoPickerProvider.overrideWithValue(() async {
          final p = picks[asked < picks.length ? asked : picks.length - 1];
          asked++;
          return p;
        }),
        albumStageProvider.overrideWithValue((path) {
          final s = FakeVideoStage(path, fails: fails, size: size, length: length);
          stages.add(s);
          return s;
        }),
      ],
    );
  }

  final Size size;
  final Duration length;
  final List<String?> picks;
  bool fails;
  int asked = 0;
  final FakeVideoRenderer renderer;
  final scanner = FakeVideoScanner();

  /// 영상 가운데보다 조금 왼쪽에 있는 얼굴.
  FakeFaces finder = FakeFaces([testFace(cx: 0.4)]);
  final stages = <FakeVideoStage>[];
  late final TestApp app;

  FakeVideoStage get stage => stages.last;
  VideoRenderJob get job => renderer.jobs.last;

  Future<void> open(WidgetTester tester) async {
    await app.pump(tester);
    await tester.tap(find.byKey(const ValueKey('home.go.video')));
    await settle(tester);
  }

  static Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  static Future<void> tap(WidgetTester tester, String key) async {
    // 시험 글꼴은 넓어서 옆으로 넘겨야 보이는 것이 있다.
    await tester.ensureVisible(find.byKey(ValueKey(key)));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey(key)));
    await settle(tester);
  }

  /// 진짜 시간이 드는 일이 [done] 될 때까지 (필터 색 풀기 등).
  static Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// 저장이 끝났나 (저장 막대가 사라지고 아래 탭이 돌아온다).
  static bool idle() => find.byKey(const ValueKey('video.progress')).evaluate().isEmpty;

  /// 굽기 그림(LUT·도장)을 만드는 일은 진짜 시간이 든다.
  static Future<void> save(WidgetTester tester, {String key = 'video.save'}) async {
    await tester.tap(find.byKey(ValueKey(key)));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 구운 영상을 진짜 파일로 남긴다. [onRender] 는 굽기를 시작할 때 (앱이 뒤로 가는 일 등).
class _FileRenderer extends FakeVideoRenderer {
  final Directory dir = Directory.systemTemp.createTempSync('bc_video');
  void Function(int time)? onRender;

  @override
  Future<VideoFile> render(VideoRenderJob job, {void Function(double value)? onProgress}) async {
    onRender?.call(jobs.length);
    final f = await super.render(job, onProgress: onProgress);
    final path = '${dir.path}/${jobs.length}.mp4';
    File(path).writeAsBytesSync([1]);
    return VideoFile(path: path, width: f.width, height: f.height, duration: f.duration);
  }
}

final String _free = videoFilters.first.id;

Future<void> _pickFilter(WidgetTester tester, String id) async {
  await tester.scrollUntilVisible(
    find.byKey(ValueKey('video.filter.$id')),
    200,
    scrollable: find.descendant(
      of: find.byKey(const ValueKey('video.filters')),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.tap(find.byKey(ValueKey('video.filter.$id')).first);
  await _Rig.settle(tester);
}

void main() {
  testWidgets('홈에서 세 번: 영상 고르기 → 필터 톡 → 저장이면 앨범에 들어간다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    expect(r.asked, 1);
    expect(r.stage.playing, isTrue);
    await _pickFilter(tester, _free);
    final look = tester.widget<LiveCameraPreview>(find.byType(LiveCameraPreview)).look;
    expect(look.left.lutAsset, contains(_free));
    await _Rig.save(tester);
    expect(r.job.sourcePath, '/fake/a.mp4');
    expect(r.job.look.intensity, greaterThan(0));
    expect(r.job.maxFps, 30);
    expect((r.job.start, r.job.end), (Duration.zero, null));
    expect(r.app.media.saved, hasLength(1));
    expect(find.text(en.captureSavedToast), findsOneWidget);
    expect(r.stage.playing, isTrue, reason: '저장이 끝나면 다시 튼다');
    final e = r.app.analytics.named('album_video_save').single;
    expect((e['ending'], e['filter_id'], e['trimmed']), ('saved', _free, false));
  });

  testWidgets('4K 가로 영상은 가로 그대로 긴 변 1920 으로 굽는다', (tester) async {
    final r = _Rig(size: const Size(3840, 2160));
    await r.open(tester);
    await _Rig.save(tester);
    expect((r.job.width, r.job.height), (1920, 1080));
  });

  testWidgets('작은 영상은 키우지 않는다', (tester) async {
    final r = _Rig(size: const Size(720, 1280));
    await r.open(tester);
    await _Rig.save(tester);
    expect((r.job.width, r.job.height), (720, 1280));
  });

  testWidgets('안 고르면 홈으로 돌아온다', (tester) async {
    final r = _Rig(picks: const [null]);
    await r.open(tester);
    expect(find.byType(VideoPage), findsNothing);
    expect(find.byKey(const ValueKey('home.go.video')), findsOneWidget);
  });

  testWidgets('못 여는 영상이면 다시 고를 수 있다', (tester) async {
    final r = _Rig(fails: true);
    await r.open(tester);
    expect(find.text(en.videoEditOpenFailed), findsOneWidget);
    expect(find.byKey(const ValueKey('video.save')), findsNothing);
    r.fails = false;
    await _Rig.tap(tester, 'video.pickAgain');
    expect(find.byKey(const ValueKey('video.save')), findsOneWidget);
  });

  testWidgets('1분이 넘으면 앞 1분이 골라져 있고, 끝을 밀면 구간이 통째로 옮겨 간다', (tester) async {
    final r = _Rig(length: const Duration(minutes: 5));
    await r.open(tester);
    await _Rig.tap(tester, 'video.tab.trim');
    expect(tester.widget<Text>(find.byKey(const ValueKey('video.trim.length'))).data, '1:00');
    await tester.drag(find.byKey(const ValueKey('video.trim.end')), const Offset(120, 0));
    await _Rig.settle(tester);
    final bar = tester.widget<TrimBar>(find.byType(TrimBar));
    expect(bar.start, greaterThan(const Duration(seconds: 30)));
    expect(bar.end - bar.start, VideoPage.longest);
    expect(r.stage.seeks.last, bar.start, reason: '놓으면 고른 구간 처음부터');
    await _Rig.save(tester);
    expect((r.job.start, r.job.end), (bar.start, bar.end));
    expect(r.app.analytics.named('album_video_save').single['trimmed'], isTrue);
  });

  testWidgets('자른 구간만 되풀이하고 1초보다 짧게는 못 자른다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _Rig.tap(tester, 'video.tab.trim');
    await tester.drag(find.byKey(const ValueKey('video.trim.end')), const Offset(-900, 0));
    await _Rig.settle(tester);
    final bar = tester.widget<TrimBar>(find.byType(TrimBar));
    expect((bar.start, bar.end), (Duration.zero, TrimBar.shortest));
    r.stage.seeks.clear();
    r.stage.position.value = const Duration(milliseconds: 1005);
    await tester.pump();
    expect(r.stage.seeks, [Duration.zero]);

    // 처음으로 옮겨 가는 동안 재생 시각이 더 와도 다시 부르지 않는다 (계속 부르면 폰이 버벅인다).
    r.stage.seeks.clear();
    r.stage.seekGate = Completer();
    for (final ms in [1010, 1030, 1050]) {
      r.stage.position.value = Duration(milliseconds: ms);
    }
    expect(r.stage.seeks, hasLength(1));
    r.stage.seekGate!.complete();
    await tester.pump();
    r.stage.position.value = const Duration(milliseconds: 1010);
    expect(r.stage.seeks, hasLength(2), reason: '다음 바퀴에는 다시 옮긴다');
  });

  testWidgets('피부 막대는 미리보기와 굽는 값에 같이 들어간다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _Rig.tap(tester, 'video.tab.skin');
    tester
        .widget<SliderDeck>(find.byKey(const ValueKey('video.slider.skin')))
        .onChanged('skin.smooth', 60);
    await _Rig.settle(tester);
    final look = tester.widget<LiveCameraPreview>(find.byType(LiveCameraPreview)).look;
    expect(look.skin.smooth, greaterThan(0));
    await _Rig.tap(tester, 'video.compare');
    expect(look.skin.smooth, 0, reason: '비교하는 동안 원본');
    await _Rig.save(tester);
    expect(r.job.look.smooth, greaterThan(0), reason: '비교 중에 저장해도 고른 대로');
    expect(look.skin.smooth, greaterThan(0));
  });

  testWidgets('소리를 끄면 소리 없이 굽고, 저장한 뒤 공유는 다시 굽지 않는다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _Rig.tap(tester, 'video.sound');
    expect(r.stage.sound, isFalse);
    await _Rig.save(tester);
    expect(r.job.sound, isFalse);
    await _Rig.save(tester, key: 'video.share');
    expect(r.renderer.jobs, hasLength(1));
    expect(r.app.sharer.shared, hasLength(1));
    await _Rig.tap(tester, 'video.sound');
    await _Rig.save(tester, key: 'video.share');
    expect(r.renderer.jobs, hasLength(2), reason: '바뀐 것은 다시 굽는다');
  });

  testWidgets('굽는 동안 재생을 멈추고 진행률을 보이며, 취소하면 아무것도 안 넣는다', (tester) async {
    final r = _Rig();
    r.renderer.gate = Completer<void>();
    await r.open(tester);
    await _Rig.save(tester);
    expect(r.stage.playing, isFalse);
    r.renderer.progress!(0.42);
    await tester.pump();
    expect(find.text(en.videoSaving(42)), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(VideoPage), findsOneWidget, reason: '굽는 중에는 뒤로가 안 된다');
    await _Rig.tap(tester, 'video.cancel');
    expect(r.renderer.cancels, 1);
    expect(r.app.media.saved, isEmpty);
    expect(find.text(en.videoSaveFailed), findsNothing);
    expect(find.byKey(const ValueKey('video.save')), findsOneWidget);
    expect(r.app.analytics.named('album_video_save').single['ending'], 'cancelled');
  });

  testWidgets('굽기에 실패하면 알리고 다시 할 수 있다', (tester) async {
    final r = _Rig();
    r.renderer.failWith = EngineErrorCode.unknown;
    await r.open(tester);
    await _Rig.save(tester);
    expect(find.text(en.videoSaveFailed), findsOneWidget);
    r.renderer.failWith = null;
    await _Rig.save(tester);
    expect(r.app.media.saved, hasLength(1));
  });

  testWidgets('굽기를 준비하는 동안 그만두면 굽지 않는다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _pickFilter(tester, _free);
    await tester.tap(find.byKey(const ValueKey('video.save')));
    await tester.pump();
    expect(r.renderer.jobs, isEmpty, reason: '아직 준비 중');
    await tester.tap(find.byKey(const ValueKey('video.cancel')));
    r.renderer.failWith = null; // 진짜 폰: 아직 시작 안 한 굽기는 그만둘 것이 없다.
    await _Rig.until(tester, _Rig.idle);
    expect(r.renderer.jobs, isEmpty);
    expect(r.app.media.saved, isEmpty);
    expect(find.text(en.videoSaveFailed), findsNothing);
    expect(find.byKey(const ValueKey('video.save')), findsOneWidget);
  });

  group('굽는 동안 앱이 뒤로 가면', () {
    void go(WidgetTester tester, List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
    const back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

    testWidgets('실패해도 돌아왔을 때 처음부터 한 번 더 굽고 저장한다', (tester) async {
      final renderer = _FileRenderer();
      addTearDown(() => renderer.dir.deleteSync(recursive: true));
      final r = _Rig(renderer: renderer);
      renderer.onRender = (time) {
        renderer.failWith = time == 0 ? EngineErrorCode.gpuLost : null;
        if (time == 0) go(tester, away);
      };
      await r.open(tester);
      await _Rig.save(tester);
      expect(renderer.jobs, hasLength(1), reason: '뒤에 있는 동안은 기다린다');
      expect(find.text(en.videoSaveFailed), findsNothing);
      go(tester, back);
      await _Rig.until(tester, _Rig.idle);
      expect(renderer.jobs, hasLength(2));
      expect(r.app.media.saved, hasLength(1));
      expect(find.text(en.videoSaveFailed), findsNothing);
    });

    testWidgets('두 번째도 실패하면 알린다', (tester) async {
      final renderer = _FileRenderer()..failWith = EngineErrorCode.gpuLost;
      addTearDown(() => renderer.dir.deleteSync(recursive: true));
      final r = _Rig(renderer: renderer);
      renderer.onRender = (time) {
        if (time == 0) go(tester, away);
      };
      await r.open(tester);
      await _Rig.save(tester);
      go(tester, back);
      await _Rig.until(tester, _Rig.idle);
      expect(renderer.jobs, hasLength(2));
      expect(r.app.media.saved, isEmpty);
      expect(find.text(en.videoSaveFailed), findsOneWidget);
    });
  });

  testWidgets('굽는 도중에 화면이 통째로 사라져도 굽기를 그만두고 재생기를 치운다', (tester) async {
    final r = _Rig();
    r.renderer.gate = Completer<void>();
    await r.open(tester);
    await _Rig.save(tester);
    await _Rig.until(tester, () => r.renderer.jobs.isNotEmpty);
    r.app.router.go(Routes.home);
    await _Rig.settle(tester);
    expect(find.byType(VideoPage), findsNothing);
    expect(r.renderer.cancels, 1);
    expect(r.stage.disposed, isTrue);
  });

  testWidgets('앨범에 못 넣었으면 저장한 것으로 치지 않는다 (나갈 때 묻는다)', (tester) async {
    final r = _Rig(media: FakeMediaLibrary(failWith: EngineErrorCode.unknown));
    await r.open(tester);
    await _Rig.tap(tester, 'video.sound');
    await _Rig.save(tester);
    await _Rig.until(tester, _Rig.idle);
    expect(find.text(en.videoSaveFailed), findsOneWidget);
    await _Rig.tap(tester, 'video.close');
    expect(find.text(en.editLeaveTitle), findsOneWidget);
  });

  testWidgets('고쳐서 다시 구우면 앞서 구운 파일은 지운다', (tester) async {
    final renderer = _FileRenderer();
    addTearDown(() => renderer.dir.deleteSync(recursive: true));
    final r = _Rig(renderer: renderer);
    await r.open(tester);
    await _Rig.save(tester);
    await _Rig.until(tester, _Rig.idle);
    await _Rig.tap(tester, 'video.sound');
    await _Rig.save(tester);
    await _Rig.until(tester, _Rig.idle);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(renderer.dir.listSync().map((f) => f.uri.pathSegments.last), ['2.mp4']);
  });

  testWidgets('화면을 톡 하면 멈추고 다시 톡 하면 튼다. 나가면 재생기를 치운다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _Rig.tap(tester, 'video.screen');
    expect(r.stage.playing, isFalse);
    await _Rig.tap(tester, 'video.screen');
    expect(r.stage.playing, isTrue);
    await _Rig.tap(tester, 'video.close');
    expect(find.byType(VideoPage), findsNothing);
    expect(r.stage.disposed, isTrue);
  });

  testWidgets('홈 도구 칸: 폰은 좁아도 셋씩 두 줄, 글자가 아주 크면 둘씩', (tester) async {
    double top(String id) => tester.getTopLeft(find.byKey(ValueKey('home.go.$id'))).dy;
    final r = _Rig();
    await r.app.pump(tester);
    void threes() {
      expect(top('edit'), top('video'));
      expect(top('idPhoto'), greaterThan(top('edit')));
      expect(top('templates'), top('idPhoto'));
    }

    threes();
    await tester.binding.setSurfaceSize(const Size(320, 860));
    await _Rig.settle(tester);
    threes();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _Rig.settle(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home.go.video')),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(top('edit'), top('decor'));
    expect(top('video'), greaterThan(top('edit')));
  });

  testWidgets('피부 셋: 매끈·피부톤·번들거림이 같이 들어가 구워진다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _Rig.tap(tester, 'video.tab.skin');
    final skin = find.byKey(const ValueKey('video.slider.skin'));
    final deck = tester.widget<SliderDeck>(skin);
    expect([for (final i in deck.items) i.id], ['skin.smooth', 'skin.tone', 'skin.shine', eyeTool]);
    expect(deck.items.every((i) => i.value == 0), isTrue, reason: '고르기 전엔 원본 그대로');
    for (final (id, v) in [('skin.smooth', 40), ('skin.tone', 20), ('skin.shine', 60)]) {
      tester.widget<SliderDeck>(skin).onChanged(id, v);
      await _Rig.settle(tester);
    }
    await _Rig.save(tester);
    final look = r.job.look;
    expect(look.smooth, greaterThan(0));
    expect(look.brightness, greaterThan(0));
    expect(look.shine, greaterThan(0));
  });

  group('얼굴 효과 (ADR 0065)', () {
    LiveLook look(WidgetTester tester) =>
        tester.widget<LiveCameraPreview>(find.byType(LiveCameraPreview)).look;

    Future<void> effect(WidgetTester tester, String id) async {
      await _Rig.tap(tester, 'video.tab.effect');
      await tester.dragUntilVisible(
        find.byKey(ValueKey('video.effect.$id')),
        find.byKey(const ValueKey('video.effects')),
        const Offset(-200, 0),
      );
      await _Rig.tap(tester, 'video.effect.$id');
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    final free = builtInFaceEffects.firstWhere((e) => e.tier == ToolTier.free && !e.isGlasses);
    final paid = builtInFaceEffects.firstWhere((e) => e.tier == ToolTier.pro && !e.isGlasses);

    testWidgets('고르면 영상에서 얼굴을 찾아 그 자리에 붙고, 저장본에도 원본 시각 그대로 들어간다', (tester) async {
      final r = _Rig(length: const Duration(seconds: 6));
      await r.open(tester);
      expect(r.scanner.asked, isEmpty, reason: '안 쓰면 안 찾는다');
      await effect(tester, free.id);
      expect(r.scanner.asked, hasLength(3), reason: '6초 = 2초씩 셋');
      expect(look(tester).faceEffect?.id, free.id);
      expect(look(tester).faces.value.single.center.dx, closeTo(0.4, 0.03));
      expect(look(tester).skin.smooth, greaterThan(0), reason: '매끈·눈 크기도 같이');
      await _Rig.save(tester);
      expect(r.job.overlay, isNotNull);
      expect(r.job.eyes, isNotNull);
      final e = r.app.analytics.named('album_video_save').single;
      expect(e['effect_id'], free.id);
      // 다시 [효과 없음] 이면 깨끗하다.
      await _Rig.tap(tester, 'video.effect.tab.${builtInFaceEffectGroups.first.id}');
      await effect(tester, 'none');
      expect(look(tester).faceEffect, isNull);
      expect(look(tester).skin.smooth, 0);
    });

    testWidgets('카메라에서 만들어 저장한 내 효과가 맨 앞 묶음에 있고, 고르면 저장본에도 들어간다', (tester) async {
      const mix = EffectMix({MixSlot.glitter: MixPiece('silver_dew', color: '#FF8FC4')});
      final r = _Rig();
      final store = MyEffectStore(r.app.db);
      final at = DateTime.utc(2026, 12, 26);
      await store.add(
        SavedLook(id: 'a', name: '내 반짝', faceEffect: mix.id),
        at: at,
      );
      // 앱에 든 효과를 저장한 것과 필터만 저장한 것은 여기 안 나온다 (이미 다른 칸에 있다).
      await store.add(
        SavedLook(id: 'b', name: '곰돌이', faceEffect: free.id),
        at: at,
      );
      await store.add(
        SavedLook(id: 'c', name: '필터만', look: _free, amount: 60),
        at: at,
      );
      await r.open(tester);
      await _Rig.tap(tester, 'video.tab.effect');
      expect(find.byKey(const ValueKey('video.effect.tab.mine')), findsOneWidget);
      expect(find.text('내 반짝'), findsOneWidget);
      expect(find.text('곰돌이'), findsNothing);
      expect(find.text('필터만'), findsNothing);
      await effect(tester, 'mine.0');
      expect(look(tester).faceEffect?.id, mix.id);
      await _Rig.save(tester);
      expect(r.job.overlay, isNotNull);
      final e = r.app.analytics.named('album_video_save').single;
      expect(e['effect_id'], 'mine', reason: '만든 내용을 통계로 보내지 않는다');
    });

    testWidgets('저장해 둔 내 효과가 없으면 묶음도 없다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await _Rig.tap(tester, 'video.tab.effect');
      expect(find.byKey(const ValueKey('video.effect.tab.mine')), findsNothing);
    });

    testWidgets('비율을 바꾸면 얼굴 자리도 잘린 칸 기준으로 옮긴다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await effect(tester, free.id);
      final before = look(tester).faces.value.single.center;
      await _Rig.tap(tester, 'video.tab.ratio');
      await _Rig.tap(tester, 'video.ratio.1:1');
      final after = look(tester).faces.value.single.center;
      expect(after.dx, closeTo(before.dx, 0.01));
      // 9:16 → 1:1: 세로 1920 가운데 1080.
      expect(after.dy, closeTo((before.dy * 1920 - 420) / 1080, 0.01));
    });

    testWidgets('PRO 효과는 저장할 때 묻고, 빼고 저장하면 효과 없이', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await effect(tester, paid.id);
      await _Rig.save(tester);
      expect(r.renderer.jobs, isEmpty);
      await tester.tap(find.text(en.videoEditWithoutPro));
      await _Rig.settle(tester);
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(r.job.overlay, isNull);
    });

    testWidgets('얼굴을 찾다 멈췄으면 그렇다고 하고, 저장할 때 다시 찾는다. 또 안 되면 묻는다', (tester) async {
      final r = _Rig();
      r.scanner.failWith = EngineErrorCode.decode;
      await r.open(tester);
      await effect(tester, free.id);
      expect(find.text(en.videoEditFindStopped), findsOneWidget);
      expect(find.text(en.videoEditNoFace), findsNothing);
      await _Rig.save(tester);
      expect(r.scanner.asked, hasLength(2));
      expect(r.renderer.jobs, isEmpty);
      await tester.tap(find.text(en.commonCancel));
      await _Rig.settle(tester);
      expect(r.renderer.jobs, isEmpty);
      expect(find.text(en.videoSaveFailed), findsNothing);
      await _Rig.save(tester);
      await tester.tap(find.text(en.videoEditPartButton));
      await _Rig.settle(tester);
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(r.app.media.saved, hasLength(1));
      // 이번엔 다시 찾으니 된다 → 묻지 않고 효과까지.
      r.scanner.failWith = null;
      await _Rig.save(tester);
      expect(r.app.media.saved, hasLength(2));
    });

    testWidgets('얼굴이 없는 영상이면 알려 주고, 저장은 된다', (tester) async {
      final r = _Rig()..finder = FakeFaces(const []);
      await r.open(tester);
      await effect(tester, free.id);
      expect(find.text(en.videoEditNoFace), findsOneWidget);
      await _Rig.save(tester);
      expect(r.app.media.saved, hasLength(1));
    });

    testWidgets('숨은 줄은 손가락을 안 받는다: 피부 탭 빈 곳을 눌러도 필터·효과가 안 바뀐다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await _Rig.tap(tester, 'video.tab.speed');
      final panel = tester.getRect(find.byKey(const ValueKey('video.panel')));
      for (var x = panel.left + 40; x < panel.right; x += 60) {
        await tester.tapAt(Offset(x, panel.center.dy + 30));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(look(tester).left.lutAsset, isNull);
      expect(look(tester).faceEffect, isNull);
      expect(r.scanner.asked, isEmpty);
    });
  });

  testWidgets('속도: 바로 그 빠르기로 틀고, 저장될 길이가 보이고, 그대로 굽는다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _Rig.tap(tester, 'video.tab.speed');
    await _Rig.tap(tester, 'video.speed.2.0');
    expect(r.stage.speed, 2);
    await _Rig.tap(tester, 'video.tab.trim');
    expect(find.text('0:03'), findsOneWidget, reason: '7초를 두 배로 = 3.5초');
    await _Rig.save(tester);
    expect((r.job.speed, r.job.start, r.job.end), (2, Duration.zero, null));
    final e = r.app.analytics.named('album_video_save').single;
    expect((e['speed'], e['seconds'], e['trimmed']), (200, 3, false));
  });

  testWidgets('저장되는 길이는 빠르기를 바꿔도 60초까지', (tester) async {
    final r = _Rig(length: const Duration(seconds: 200));
    await r.open(tester);
    TrimBar bar() => tester.widget<TrimBar>(find.byType(TrimBar));
    await _Rig.tap(tester, 'video.tab.trim');
    expect(bar().end, const Duration(seconds: 60));
    await _Rig.tap(tester, 'video.tab.speed');
    await _Rig.tap(tester, 'video.speed.2.0');
    await _Rig.tap(tester, 'video.tab.trim');
    expect(bar().end, const Duration(seconds: 120), reason: '안 잘랐으면 두 배 빠르게 = 두 배 길게 담긴다');
    bar().onChanged(const Duration(seconds: 10), const Duration(seconds: 100), moving: false);
    await _Rig.settle(tester);
    await _Rig.tap(tester, 'video.tab.speed');
    await _Rig.tap(tester, 'video.speed.0.5');
    await _Rig.tap(tester, 'video.tab.trim');
    expect(
      (bar().start, bar().end),
      (const Duration(seconds: 10), const Duration(seconds: 40)),
      reason: '잘라 둔 시작은 지키고 뒤만 줄인다',
    );
    await _Rig.save(tester);
    expect(r.job.end! - r.job.start, const Duration(seconds: 30));
  });

  testWidgets('비율: 가운데를 자르고, 밀면 그 자리로, 끝을 넘지 않는다. 원본으로 돌아온다', (tester) async {
    final r = _Rig(size: const Size(1920, 1080));
    await r.open(tester);
    await _Rig.tap(tester, 'video.tab.ratio');
    await _Rig.tap(tester, 'video.ratio.9:16');
    final screen = find.byKey(const ValueKey('video.screen'));
    expect(tester.getSize(screen).aspectRatio, closeTo(9 / 16, 0.01));
    await _Rig.save(tester);
    expect(r.job.width / r.job.height, closeTo(9 / 16, 0.01));
    expect(r.job.crop.height, 1);
    expect(r.job.crop.center.dx, closeTo(0.5, 0.001));
    // 영상을 왼쪽으로 끝까지 밀면 오른쪽 끝이 남는다.
    await tester.drag(screen, const Offset(-2000, 0));
    await _Rig.settle(tester);
    await _Rig.save(tester);
    expect(r.renderer.jobs, hasLength(2), reason: '자리를 옮겼으면 다시 굽는다');
    expect(r.job.crop.right, closeTo(1, 0.001));
    await _Rig.tap(tester, 'video.ratio.original');
    await _Rig.save(tester);
    expect(r.job.crop, const Rect.fromLTWH(0, 0, 1, 1));
    expect((r.job.width, r.job.height), (1920, 1080));
  });

  testWidgets('속도나 비율만 바꿔도 나갈 때 묻는다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _Rig.tap(tester, 'video.tab.speed');
    await _Rig.tap(tester, 'video.speed.0.5');
    await _Rig.tap(tester, 'video.close');
    expect(find.byType(VideoPage), findsOneWidget);
    expect(find.text(en.editLeaveTitle), findsOneWidget);
  });

  test('반짝이 필터는 얼굴 자리를 찾아야 해서 목록에 없다', () {
    expect(videoFilters, isNotEmpty);
    expect(videoFilters.where((f) => (f.effects['sparkle'] ?? 0) > 0), isEmpty);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(390, 844), 1.6),
    (Size(844, 390), 1.0),
  ]) {
    testWidgets('작은 폰·큰 글자·눕힌 폰에서 넘치지 않는다 $size x$scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final r = _Rig();
      await r.app.pump(tester, location: Routes.video);
      await tester.binding.setSurfaceSize(size);
      await _Rig.settle(tester);
      for (final t in ['filter', 'skin', 'trim']) {
        await _Rig.tap(tester, 'video.tab.$t');
        expect(tester.takeException(), isNull, reason: t);
        expect(tester.getSize(find.byKey(const ValueKey('video.screen'))).height, greaterThan(40));
      }
    });
  }

  group('글자·스티커 (ADR 0061)', () {
    Future<void> write(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(const ValueKey('decor.input')), text);
      await _Rig.tap(tester, 'decor.input.done');
    }

    Future<List<int>> stampOf(_Rig r) async => r.job.look.stamp.rgba;

    testWidgets('글자를 넣으면 영상 위에 보이고 저장에도 들어간다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await _Rig.save(tester);
      expect(await stampOf(r), hasLength(8), reason: '안 넣었으면 도장도 없다');
      await _Rig.tap(tester, 'video.tab.text');
      await _Rig.tap(tester, 'decor.text.add');
      await write(tester, 'hello');
      expect(find.byKey(const ValueKey('decor.resize')), findsOneWidget);
      expect(find.byKey(const ValueKey('video.sound')), findsNothing, reason: '손잡이와 안 겹치게 비킨다');
      await _Rig.save(tester);
      expect(r.renderer.jobs, hasLength(2), reason: '글자가 바뀌었으니 다시 굽는다');
      final stamp = r.job.look.stamp;
      expect((stamp.width, stamp.height), (r.job.width * 2, r.job.height));
      final black = [
        for (var y = 0; y < stamp.height; y++)
          for (var x = 0; x < stamp.width ~/ 2; x += 3)
            if (stamp.rgba[(y * stamp.width + x) * 4] > 200) y / stamp.height,
      ];
      expect(black, isNotEmpty);
      expect(black.reduce((a, b) => a > b ? a : b), lessThan(0.81), reason: '아래 버튼에 가려지지 않게');
      expect(r.app.analytics.named('album_video_save').last['decor'], 1);
    });

    testWidgets('다른 탭에서 글자를 누르면 멈추지 않고 그 글자를 고치러 간다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await _Rig.tap(tester, 'video.tab.text');
      await _Rig.tap(tester, 'decor.text.add');
      await write(tester, 'hello');
      final at =
          tester.getCenter(find.byKey(const ValueKey('decor.resize'))) - const Offset(40, 30);
      await _Rig.tap(tester, 'video.tab.trim');
      expect(find.byType(TrimBar), findsOneWidget);
      await tester.tapAt(at);
      await _Rig.settle(tester);
      expect(find.byKey(const ValueKey('decor.resize')), findsOneWidget);
      expect(r.stage.playing, isTrue);
      // 빈 곳: 처음엔 고른 것만 풀고, 다음엔 멈춘다.
      final empty =
          tester.getTopLeft(find.byKey(const ValueKey('video.screen'))) + const Offset(40, 40);
      await tester.tapAt(empty);
      await _Rig.settle(tester);
      expect(find.byKey(const ValueKey('decor.resize')), findsNothing);
      expect(r.stage.playing, isTrue);
      await tester.tapAt(empty);
      await _Rig.settle(tester);
      expect(r.stage.playing, isFalse);
    });

    testWidgets('스티커를 붙이고 비율을 바꿔도 칸 안에 남는다', (tester) async {
      final r = _Rig(size: const Size(1920, 1080));
      await r.open(tester);
      final before = tester.getSize(find.byKey(const ValueKey('video.panel')));
      await _Rig.tap(tester, 'video.tab.sticker');
      expect(
        tester.getSize(find.byKey(const ValueKey('video.panel'))),
        before,
        reason: '영상 크기가 안 흔들린다',
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await _Rig.tap(tester, 'decor.sticker.${builtInStickers.first.id}');
      final screen = find.byKey(const ValueKey('video.screen'));
      final right = tester.getRect(screen).centerRight;
      await tester.dragFrom(tester.getCenter(screen), right - tester.getCenter(screen));
      await _Rig.settle(tester);
      await _Rig.tap(tester, 'video.tab.ratio');
      await _Rig.tap(tester, 'video.ratio.9:16');
      await _Rig.tap(tester, 'video.tab.sticker');
      await tester.tapAt(tester.getRect(screen).centerRight - const Offset(20, 0));
      await _Rig.settle(tester);
      expect(find.byKey(const ValueKey('decor.resize')), findsOneWidget);
      await _Rig.tap(tester, 'decor.delete');
      expect(find.byKey(const ValueKey('decor.resize')), findsNothing);
    });

    testWidgets('글 쓰는 동안 느낌 고르는 줄은 자판 위에 있다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await _Rig.tap(tester, 'video.tab.text');
      await _Rig.tap(tester, 'decor.text.add');
      final ratio = tester.view.devicePixelRatio;
      tester.view.viewInsets = FakeViewPadding(bottom: 300 * ratio);
      addTearDown(tester.view.resetViewInsets);
      await _Rig.settle(tester);
      final row = tester.getRect(find.byKey(const ValueKey('decor.input.look.list')));
      expect(row.bottom, lessThanOrEqualTo(860 - 300));
    });
  });
}
