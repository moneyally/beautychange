import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/ai_working_visual.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 보내기 답을 [gate] 가 열릴 때까지 붙잡는 서버.
class _SlowApi extends FakeAiApi {
  final gate = Completer<void>();

  @override
  Future<AiJob> create(AiJobRequest req) async {
    await gate.future;
    return await super.create(req);
  }

  @override
  Future<Uint8List> result(String id, int n) async =>
      img.encodePng(img.Image(width: 40, height: 30));
}

/// 첫 요청은 서버가 받았지만 답이 오다 끊긴다.
class _LostAnswerApi extends _SlowApi {
  new() {
    gate.complete();
  }

  final keys = <String>[];

  @override
  Future<AiJob> create(AiJobRequest req) async {
    keys.add(req.clientKey);
    if (keys.length == 1) throw const AiApiException('network');
    return await super.create(req);
  }
}

/// 멈추기 답이 [gate] 까지 늦고, [reaches] 가 false 면 끝내 안 닿는다. [doneIds] 에 든 작업은 다 됐다.
class _LateCancelApi extends FakeAiApi {
  new({required this.reaches});

  final bool reaches;
  final gate = Completer<void>();
  final doneIds = <String>{};

  AiJob make(String id, String status) => AiJob(
    id: id,
    template: 'free_edit',
    status: status,
    variants: 1,
    credits: 1,
    results: 0,
    error: null,
    expired: false,
    refunded: status == 'failed',
  );

  @override
  Future<AiJob> job(String id) async => make(id, doneIds.contains(id) ? 'done' : 'running');

  @override
  Future<AiJob> cancel(String id) async {
    await gate.future;
    if (!reaches) throw const AiApiException('network');
    return make(id, 'failed');
  }
}

/// 사진을 읽지 않고 말을 작업 번호로 쓰며, 보관함에 적지 않는다.
class _QuickJobs extends AiJobs {
  const new(super._ref, this.api);

  final _LateCancelApi api;

  @override
  Future<AiJob> start({
    required AiTemplateDef template,
    required List<String> photoPaths,
    required int variants,
    required String? prompt,
    required bool consentOther,
    required String clientKey,
    List<Uint8List>? prepared,
    Uint8List? mask,
    bool answer = false,
    List<String> context = const [],
    List<String> memory = const [],
  }) async => api.make(prompt!, 'running');

  @override
  Future<AiJob> stop(String jobId) => api.cancel(jobId);

  @override
  Future<AiHistoryEntry?> collect(String jobId, {bool Function(AiJob job)? seen}) async {
    final job = await api.job(jobId);
    if (seen != null && !seen(job) || !job.finished) return null;
    return AiHistoryEntry(
      jobId: jobId,
      template: 'free_edit',
      createdAt: DateTime.utc(2026),
      status: 'done',
    );
  }
}

/// AI 탭 대화: 보내기 → 만드는 중 → 결과 → 이어서 고치기, 멈추기, 긴 글.
void main() {
  Finder key(String k) => find.byKey(ValueKey(k));
  final input = key('ai.tab.input');
  late String photo;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('bc_ai_thread');
    addTearDown(() => dir.deleteSync(recursive: true));
    photo = '${dir.path}/a.png';
    File(photo).writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 30)));
  });

  TestApp app(FakeAiApi api) =>
      TestApp(aiApi: api, extraPrefs: {galleryPromptedKey: true, 'ai.consent.v1': true})
        ..systemPickResult = photo;

  ProviderContainer box(WidgetTester t) =>
      ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
  List<AiTurn> turns(WidgetTester t) => box(t).read(aiThreadProvider);
  String typed(WidgetTester t) => t.widget<TextField>(input).controller!.text;

  // 파일 읽기·줄이기는 진짜 시간에 끝난다.
  Future<void> until(WidgetTester t, bool Function() ok) async {
    for (var i = 0; i < 60 && !ok(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(ok(), isTrue);
  }

  Future<void> send(WidgetTester t, String text) async {
    if (key('ai.tab.photoChip.0').evaluate().isEmpty) {
      await t.tap(key('ai.tab.photo'));
      await t.pumpAndSettle();
      await t.tap(key('ai.plus.photo'));
      await t.pumpAndSettle();
    }
    await t.enterText(input, text);
    await t.pump();
    await t.tap(key('ai.tab.send'));
    await t.pump();
  }

  testWidgets('보내면 같은 자리에서 대화가 되고, 결과가 나오면 그 사진에 이어서 고친다', (tester) async {
    final api = _SlowApi()..gate.complete();
    await app(api).pump(tester, location: Routes.ai);
    await send(tester, '  하늘을 노을로  ');
    expect(key('ai.thread'), findsOneWidget);
    expect(key('ai.tab.list'), findsNothing);
    expect(typed(tester), isEmpty, reason: '보낸 뒤에는 비운다');
    await until(tester, () => turns(tester).single.status == AiTurnStatus.making);
    final req = api.created.single;
    expect((req.template, req.prompt, req.variants), ('free_edit', '하늘을 노을로', 1));
    expect(key('ai.tab.stop'), findsOneWidget);
    expect(key('ai.tab.send'), findsNothing);
    // 소담은 그리기로 정하기 전(첫 한 줄 전)엔 생각만: 물결 칸이 아직 없다.
    expect(find.byType(AiWorkingVisual), findsNothing);
    api.notes = ['하늘을 노을로 바꾸는 중이에요'];
    await until(tester, () => turns(tester).single.notes.isNotEmpty);
    await tester.pump();
    expect(find.byType(AiWorkingVisual), findsOneWidget);

    api
      ..status = 'done'
      ..results = 1;
    await until(tester, () => turns(tester).single.status == AiTurnStatus.done);
    await tester.pumpAndSettle();
    expect(key('ai.turn.save.0'), findsOneWidget);
    // 결과가 입력창에 붙어 있어서 사진을 다시 안 고르고 이어서 보낸다.
    expect(key('ai.tab.photoChip.0'), findsOneWidget);
    final result = box(tester).read(aiHistoryProvider).single.paths.single;
    api
      ..status = 'running'
      ..results = 0;
    await send(tester, '머리는 단발로');
    await until(tester, () => api.created.length == 2);
    expect(turns(tester).last.photos, [result]);
    expect(api.created.first.context, isEmpty, reason: '첫 말엔 앞 대화가 없다');
    expect(api.created.last.context, ['job-1'], reason: '앞 작업 id 를 보내 소담이 앞 대화를 이어 본다');
    expect(turns(tester), hasLength(2));
    // 끝내기 (움직이는 그림이 남지 않게).
    await tester.tap(key('ai.tab.stop'));
    await tester.pumpAndSettle();
  });

  testWidgets('붙은 결과를 ✕ 로 빼면 사진 없이 소담에게 말로 보낸다 (물어보기·새로 그리기)', (tester) async {
    final api = _SlowApi()
      ..gate.complete()
      ..status = 'done'
      ..results = 1;
    final a = app(api);
    await a.pump(tester, location: Routes.ai);
    await send(tester, '밝게');
    await until(tester, () => turns(tester).single.status == AiTurnStatus.done);
    await tester.pumpAndSettle();
    await tester.tap(key('ai.tab.photoRemove.0'));
    await tester.pumpAndSettle();
    expect(key('ai.tab.photoChip.0'), findsNothing);
    final picks = a.systemPicks;
    await tester.enterText(input, '더 밝게');
    await tester.pump();
    await tester.tap(key('ai.tab.send'));
    await until(tester, () => api.created.length == 2);
    expect(a.systemPicks, picks, reason: '사진을 고르라고 하지 않는다');
    expect(api.created.last.images, isEmpty);
    expect(typed(tester), isEmpty);
    await until(tester, () => turns(tester).last.status == AiTurnStatus.done);
    await tester.pumpAndSettle();
    // 새로 시작하면 처음 화면으로.
    await tester.tap(key('ai.tab.new'));
    await tester.pumpAndSettle();
    expect(key('ai.tab.list'), findsOneWidget);
  });

  testWidgets('만드는 중에 멈추면 서버도 멈추고 보관함에 안 남고, 고쳐서 다시 보낼 수 있다', (tester) async {
    final api = _SlowApi()..gate.complete();
    await app(api).pump(tester, location: Routes.ai);
    await send(tester, '바닷가로');
    await until(tester, () => turns(tester).single.status == AiTurnStatus.making);
    await tester.tap(key('ai.tab.stop'));
    await tester.pumpAndSettle();
    expect(api.canceled, hasLength(1));
    expect(find.text(en.aiStoppedRefund), findsOneWidget);
    expect(box(tester).read(aiHistoryProvider), isEmpty);
    expect(key('ai.tab.send'), findsOneWidget);
    await tester.tap(key('ai.turn.edit.0'));
    await tester.pumpAndSettle();
    expect(typed(tester), '바닷가로');
    expect(key('ai.tab.photoChip.0'), findsOneWidget);
  });

  testWidgets('크레딧을 못 돌려받았으면 그렇게 말한다', (tester) async {
    final api = _SlowApi()
      ..gate.complete()
      ..refunds = false;
    await app(api).pump(tester, location: Routes.ai);
    await send(tester, '바닷가로');
    await until(tester, () => turns(tester).single.status == AiTurnStatus.making);
    await tester.tap(key('ai.tab.stop'));
    await tester.pumpAndSettle();
    expect(find.text(en.aiStoppedSpent), findsOneWidget);
  });

  testWidgets('보내는 사이에 멈추면 바로 멈춘 화면이고, 답이 늦게 와도 서버에서 멈춘다', (tester) async {
    final api = _SlowApi();
    await app(api).pump(tester, location: Routes.ai);
    await send(tester, '바닷가로');
    await tester.tap(key('ai.tab.stop'));
    await tester.pumpAndSettle();
    expect(turns(tester).single.status, AiTurnStatus.stopped);
    expect(api.canceled, isEmpty);
    api.gate.complete();
    await until(tester, () => api.canceled.isNotEmpty);
    expect(turns(tester).single.status, AiTurnStatus.stopped);
  });

  testWidgets('멈추기가 서버에 안 닿으면 계속 만드는 중으로 되돌리고 알린다', (tester) async {
    final api = _SlowApi()
      ..gate.complete()
      ..cancelError = const AiApiException('network');
    await app(api).pump(tester, location: Routes.ai);
    await send(tester, '바닷가로');
    await until(tester, () => turns(tester).single.status == AiTurnStatus.making);
    await tester.tap(key('ai.tab.stop'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(turns(tester).single.status, AiTurnStatus.making);
    expect(find.text(en.aiStopFailedToast), findsOneWidget);
    expect(
      tester.getRect(find.byType(SnackBar)).bottom,
      lessThanOrEqualTo(tester.getRect(input).top),
      reason: '알림이 입력창을 덮지 않는다',
    );
    // 그 뒤에도 결과를 이어서 받는다.
    api
      ..status = 'done'
      ..results = 1;
    await until(tester, () => turns(tester).single.status == AiTurnStatus.done);
  });

  testWidgets('답을 못 받고 끊겼으면 다시 보낼 때 같은 열쇠를 쓴다 (크레딧이 두 번 나가지 않게)', (tester) async {
    final api = _LostAnswerApi();
    await app(api).pump(tester, location: Routes.ai);
    await send(tester, '바닷가로');
    await until(tester, () => turns(tester).single.status == AiTurnStatus.failed);
    expect(api.keys, hasLength(1));
    await tester.pumpAndSettle();
    await tester.tap(key('ai.turn.again.0'));
    await until(tester, () => turns(tester).last.status == AiTurnStatus.making);
    expect(api.keys, hasLength(2));
    expect(api.keys.toSet(), hasLength(1), reason: '같은 부탁은 같은 열쇠');
    // 만들어진 뒤에 '다시'는 새로 만드는 것이라 새 열쇠다.
    api
      ..status = 'done'
      ..results = 1;
    await until(tester, () => turns(tester).last.status == AiTurnStatus.done);
    await tester.pumpAndSettle();
    api
      ..status = 'running'
      ..results = 0;
    await tester.tap(key('ai.turn.again.1'));
    await until(tester, () => api.keys.length == 3);
    expect(api.keys.toSet(), hasLength(2));
    await until(tester, () => turns(tester).last.status == AiTurnStatus.making);
    await tester.tap(key('ai.tab.stop'));
    await tester.pumpAndSettle();
  });

  testWidgets('앞 마디의 멈추기 답이 늦게 와도 그 뒤에 보낸 마디는 끝까지 받는다', (tester) async {
    for (final reaches in [true, false]) {
      final api = _LateCancelApi(reaches: reaches);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          aiApiProvider.overrideWithValue(api),
          aiJobsProvider.overrideWith((ref) => _QuickJobs(ref, api)),
          analyticsSinkProvider.overrideWithValue(RecordingSink()),
          appSettingsProvider.overrideWithBuild((_, _) => const AppSettings(birthYear: 1998)),
        ],
      );
      final thread = c.read(aiThreadProvider.notifier);
      final edit = c.read(aiFreeEditProvider)!;
      c.listen(aiThreadProvider, (_, _) {});
      await thread.send(template: edit, photos: [photo], prompt: 'A');
      final stopping = thread.stop();
      await thread.send(template: edit, photos: [photo], prompt: 'B');
      expect(c.read(aiThreadProvider).last.status, AiTurnStatus.making);
      api.gate.complete();
      expect(await stopping, reaches);
      api.doneIds.add('B');
      await tester.pump(AiThread.poll * 2);
      await tester.pump();
      expect(c.read(aiThreadProvider).last.status, AiTurnStatus.done, reason: '멈추기 닿음=$reaches');
      c.dispose();
    }
  });

  testWidgets('못 만들어 돌려받은 크레딧이 같은 화면의 숫자에 바로 보인다', (tester) async {
    final api = _SlowApi()
      ..gate.complete()
      ..balance = 4;
    await app(api).pump(tester, location: Routes.ai);
    await send(tester, '바닷가로');
    await until(tester, () => turns(tester).single.status == AiTurnStatus.making);
    api
      ..status = 'failed'
      ..balance = 5;
    await until(tester, () => turns(tester).single.status == AiTurnStatus.failed);
    await tester.pumpAndSettle();
    expect(find.text(en.aiCreditBadge(5)), findsOneWidget);
  });

  testWidgets('멈추기 직전에 다 됐으면 만든 사진을 버리지 않는다', (tester) async {
    final api = _SlowApi()..gate.complete();
    await app(api).pump(tester, location: Routes.ai);
    await send(tester, '바닷가로');
    await until(tester, () => turns(tester).single.status == AiTurnStatus.making);
    api
      ..status = 'done'
      ..results = 1;
    await tester.tap(key('ai.tab.stop'));
    await until(tester, () => turns(tester).single.status == AiTurnStatus.done);
    expect(api.canceled, isEmpty);
  });

  testWidgets('길게 적으면 입력창이 여섯 줄까지 늘고, 크게 쓰기에서 고친 글이 그대로 남는다', (tester) async {
    await app(FakeAiApi()).pump(tester, location: Routes.ai);
    double height() => tester.getSize(input).height;
    final one = height();
    expect(key('ai.tab.expand'), findsNothing);
    await tester.enterText(input, List.filled(5, '줄').join('\n'));
    await tester.pumpAndSettle();
    final five = height();
    expect(five, greaterThan(one * 4));
    await tester.enterText(input, List.filled(12, '줄').join('\n'));
    await tester.pumpAndSettle();
    expect(height(), closeTo(one * 6, 2), reason: '여섯 줄을 넘으면 안에서 넘긴다');
    await tester.tap(key('ai.tab.expand'));
    await tester.pumpAndSettle();
    await tester.enterText(key('ai.big.input'), '짧게');
    await tester.tap(key('ai.big.done'));
    await tester.pumpAndSettle();
    expect(typed(tester), '짧게');
  });

  testWidgets('복사·모두 지우기, 거의 다 차면 글자 수가 보인다', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await app(FakeAiApi()).pump(tester, location: Routes.ai);
    await tester.enterText(input, '하늘을 노을로');
    await tester.pumpAndSettle();
    await tester.tap(key('ai.tab.copy'));
    await tester.pump();
    expect(copied, '하늘을 노을로');
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    expect(find.textContaining('/$aiPromptMaxChars'), findsNothing);
    await tester.enterText(input, '가' * (aiPromptMaxChars - 10));
    await tester.pumpAndSettle();
    expect(find.text(en.aiPromptCount(aiPromptMaxChars - 10, aiPromptMaxChars)), findsOneWidget);
    await tester.tap(key('ai.tab.clear'));
    await tester.pumpAndSettle();
    expect(typed(tester), isEmpty);
    expect(key('ai.paste'), findsOneWidget);
  });

  testWidgets('서랍의 새로 만들기는 대화를 비우고 처음 화면으로 돌아간다', (tester) async {
    final api = _SlowApi()..gate.complete();
    await app(api).pump(tester, location: Routes.ai);
    await send(tester, '하늘을 노을로');
    expect(turns(tester), isNotEmpty);
    await tester.tap(key('ai.tab.drawer'));
    // 만드는 중 그림이 계속 움직여서 settle 은 끝나지 않는다.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(key('ai.drawer'), findsOneWidget);
    await tester.tap(key('ai.drawer.new'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(turns(tester), isEmpty);
    expect(key('ai.drawer'), findsNothing);
    expect(key('ai.tab.list'), findsOneWidget);
  });
}
