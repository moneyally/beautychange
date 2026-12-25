import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/video/trim_bar.dart';
import 'package:beautychange/features/video/video_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_video.dart';
import 'support/test_app.dart';

/// 앨범 영상 보정 (ADR 0057): 고르기 → 필터 톡 → 저장.
class _Rig {
  new({
    this.size = const Size(1080, 1920),
    this.length = const Duration(seconds: 7),
    this.picks = const ['/fake/a.mp4'],
    this.fails = false,
  }) {
    app = TestApp(
      extraOverrides: [
        videoRendererProvider.overrideWithValue(renderer),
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
  final renderer = FakeVideoRenderer();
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
    await tester.tap(find.byKey(ValueKey(key)));
    await settle(tester);
  }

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

final String _free = videoFilters.firstWhere((f) => !f.isPro).id;
final String _pro = videoFilters.firstWhere((f) => f.isPro).id;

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
        .widget<SliderDeck>(find.byKey(const ValueKey('video.slider.smooth')))
        .onChanged('smooth', 60);
    await _Rig.settle(tester);
    final look = tester.widget<LiveCameraPreview>(find.byType(LiveCameraPreview)).look;
    expect(look.skin.smooth, greaterThan(0));
    await _Rig.tap(tester, 'video.compare');
    expect(look.skin.smooth, 0, reason: '비교하는 동안 원본');
    await _Rig.save(tester);
    expect(r.job.look.smooth, greaterThan(0), reason: '비교 중에 저장해도 고른 대로');
    expect(look.skin.smooth, greaterThan(0));
  });

  testWidgets('PRO 필터는 저장할 때 묻고, 빼고 저장하면 피부만 남는다', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _pickFilter(tester, _pro);
    await _Rig.save(tester);
    expect(r.renderer.jobs, isEmpty);
    expect(find.text(en.captureProTitle), findsOneWidget);
    await tester.tap(find.text(en.captureWithoutProButton));
    await _Rig.settle(tester);
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(r.job.look.intensity, 0);
    expect(r.app.media.saved, hasLength(1));
    expect(r.app.container.read(entitlementsProvider).isPro, isFalse);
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
}
