// 진짜 시험 서버에 소담을 두 번 부른다 (돈이 든다 — 오너가 허락했을 때만, `.github/workflows/ai_live.yml` 을 손으로 돌린다).
//   flutter test integration_test/ai_live_test.dart -d <기기> --dart-define=BC_API_URL=https://…
// 앱은 bootstrap() 그대로(가짜 없음). 시스템 사진 고르는 창만 누를 수 없어서 가상 인물 사진을 고른 것으로 한다.
// 화면은 'SHOT:<이름>' 을 찍으면 바깥 스크립트(tool/device/run.sh)가 기기 화면을 그대로 찍는다.
import 'dart:convert';
import 'dart:io';

import 'package:beautychange/app/app.dart';
import 'package:beautychange/app/bootstrap.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_memory.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// both = 두 번 다 (사진 고르기·기억하기 포함), second = 두 번째만 — 앞 판에서 첫 번째가 이미 불린 뒤, 호출 수를 지키려고
/// 기억 한 줄을 미리 넣고 얼굴 사진 한 장으로 '이어서 고치기'만 한 번 부른다.
const _step = String.fromEnvironment('AI_LIVE_STEP', defaultValue: 'both');

void _say(String line) {
  // 결과를 읽을 수 있는 유일한 길.
  // ignore: avoid_print
  print(line);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  Future<void> wait(WidgetTester tester, [int ms = 600]) async {
    await Future<void>.delayed(Duration(milliseconds: ms));
    await tester.pump();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await wait(tester, 1500);
    final done = File('${(await getTemporaryDirectory()).path}/shot_$name');
    _say('SHOT:$name');
    final end = DateTime.now().add(const Duration(seconds: 40));
    while (!done.existsSync() && DateTime.now().isBefore(end)) {
      await wait(tester, 200);
    }
  }

  Future<void> until(WidgetTester tester, String what, bool Function() ok, {int sec = 60}) async {
    final end = DateTime.now().add(Duration(seconds: sec));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('$sec초 안에 안 됨: $what');
      await wait(tester, 300);
    }
  }

  testWidgets('소담 두 번: 사진 고치기 → 기억하기 → 이어서 고치기', (tester) async {
    expect(bcApiUrl, isNotEmpty, reason: '--dart-define=BC_API_URL 이 없다');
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
    // 사진 읽기 안내는 이미 봤다 → 권한만 있으면 앱 안 격자(아래에서 올라오는 판)가 뜬다.
    // 바깥 스크립트가 가상 인물 사진을 앨범에 넣어 두고, 'GRANT:photos' 를 보면 사진 권한을 준다.
    await prefs.setBool(galleryPromptedKey, true);
    if (_step == 'second') {
      final now = DateTime.now().toIso8601String();
      await prefs.setBool('ai.memory_on.v1', true);
      await prefs.setString(
        'ai.memory.v1',
        jsonEncode([
          {'text': '앞머리 있는 단발을 좋아함', 'saved': now, 'used': now},
        ]),
      );
    }
    await bootstrap();
    await until(tester, '첫 화면', () => find.byType(BeautychangeApp).evaluate().isNotEmpty);
    await wait(tester, 3000);
    final c = ProviderScope.containerOf(tester.element(find.byType(BeautychangeApp)));
    c.read(routerProvider).go(Routes.ai);
    await wait(tester, 2000);
    await shot(tester, 'a0_ai');

    Future<void> tapKey(String k) async {
      await until(tester, k, () => find.byKey(ValueKey(k)).evaluate().isNotEmpty, sec: 30);
      await tester.tap(find.byKey(ValueKey(k)).first);
      await wait(tester, 1200);
    }

    // 동의 창이 뜨면 받는다 (사진 AI 동의 → 그다음 화면).
    // 동의 창이 뜨면 받는다: 사진 AI 동의 → (두 장 넘으면) 함께 나오는 사람 동의. 보내졌으면 끝.
    Future<void> agree(int before) async {
      for (var i = 0; i < 40 && c.read(aiThreadProvider).length <= before; i++) {
        for (final (text, name) in [('동의하고 계속', 'a_consent'), ('동의받았어요', 'a_others')]) {
          final f = find.text(text);
          if (f.evaluate().isNotEmpty) {
            await shot(tester, name);
            await tester.tap(f.last);
            await wait(tester, 1500);
          }
        }
        await wait(tester, 500);
      }
    }

    Future<AiTurn> turn(String words, String name) async {
      final before = c.read(aiThreadProvider).length;
      // 기억 창 같은 판이 닫힌 뒤엔 입력 연결이 꼬일 수 있다 → 놓았다가 다시 눌러서 치고, 들어갔는지 본다.
      final input = find.byKey(const ValueKey('ai.tab.input'));
      for (var i = 0; i < 3 && find.text(words).evaluate().isEmpty; i++) {
        FocusManager.instance.primaryFocus?.unfocus();
        await wait(tester);
        await tester.tap(input);
        await wait(tester);
        await tester.enterText(input, words);
        await wait(tester);
      }
      expect(find.text(words), findsWidgets, reason: '입력칸에 글자가 안 들어감');
      await shot(tester, '${name}_typed');
      await tapKey('ai.tab.send');
      await agree(before);
      await until(tester, '$name 보냄', () => c.read(aiThreadProvider).length > before, sec: 30);
      await shot(tester, '${name}_making');
      bool over() {
        final t = c.read(aiThreadProvider).last;
        return t.status != AiTurnStatus.sending && t.status != AiTurnStatus.making;
      }

      await until(tester, '$name 끝남', over, sec: 300);
      await wait(tester, 2500);
      final t = c.read(aiThreadProvider).last;
      _say(
        'TURN $name: status=${t.status.name} job=${t.jobId} photos=${t.photos.length} '
        'reply=${jsonEncode(t.reply)} thinking=${jsonEncode(t.thinking)} '
        'remember=${jsonEncode([for (final r in t.remember) r.text])} forget=${jsonEncode(t.forget)}',
      );
      await shot(tester, '${name}_done');
      for (final h in c.read(aiHistoryProvider).where((h) => h.jobId == t.jobId)) {
        for (final (i, p) in h.paths.indexed) {
          _say('RESULT_FILE:${name}_result_$i=$p');
        }
      }
      return t;
    }

    // 1) 사진 넣고(앱 안 격자에서 직접 고른다), 자기 취향을 말하며 고쳐 달라고 한다.
    final granted = File('${(await getTemporaryDirectory()).path}/granted_photos');
    _say('GRANT:photos');
    await until(tester, '사진 권한', granted.existsSync);
    await tapKey('ai.tab.photo');
    // 지우기 템플릿이 있으면 작은 메뉴가 먼저 뜬다 (사진 넣기 · 칠해서 지우기).
    if (find.byKey(const ValueKey('ai.plus.photo')).evaluate().isNotEmpty) {
      await tapKey('ai.plus.photo');
    }
    // 격자 칸 (이름표 기능은 기기 시험에서 꺼져 있을 수 있어 칸 자체를 찾는다).
    final tile = find.descendant(
      of: find.byType(SliverGrid),
      matching: find.byType(GestureDetector),
    );
    await wait(tester, 2500);
    await shot(tester, 'a1_sheet');
    await until(tester, '격자에 사진', () => tile.evaluate().length >= 2, sec: 30);
    await wait(tester, 1500);
    await shot(tester, 'a1_grid');
    // 앨범은 새 것부터: 0번 = 머리 견본(나중에 넣음), 1번 = 얼굴 사진. 얼굴을 먼저 골라 1번 사진이 되게.
    Future<void> pick(int i, int n) async {
      await tester.tap(tile.at(i));
      await wait(tester, 800);
      await until(
        tester,
        '$n장 고름',
        () => find.textContaining('완료 $n/').evaluate().isNotEmpty,
        sec: 10,
      );
    }

    if (_step == 'second') {
      // 앨범 1번(오래된 것) = 얼굴 사진 한 장.
      await pick(1, 1);
      await tester.tap(find.textContaining('완료 1/').last);
      await wait(tester, 2500);
      await shot(tester, 'a1_photo');
      _say('MEMORY_NOTES: ${jsonEncode(c.read(aiMemoryProvider).sendable)}');
      final only = await turn('조금 더 밝고 따뜻한 느낌으로 해 줘', 't2');
      expect(only.status, AiTurnStatus.done);
      c.read(routerProvider).go(Routes.aiMemory);
      await wait(tester, 1500);
      await shot(tester, 't3_memory_page');
      _say('AI_LIVE_DONE');
      return;
    }
    await pick(1, 1);
    await pick(0, 2);
    await shot(tester, 'a1_grid_two');
    await pick(0, 1); // 같은 사진을 다시 누르면 풀린다.
    await shot(tester, 'a1_grid_undo');
    await pick(0, 2);
    await tester.tap(find.textContaining('완료 2/').last);
    await wait(tester, 2500);
    await shot(tester, 'a1_photo');
    final first = await turn('나는 앞머리 있는 단발이 좋아. 1번 사진 사람 머리를 2번 사진처럼 앞머리 있는 단발로 바꿔 줘', 't1');
    expect(first.status, AiTurnStatus.done);

    // 기억이 꺼져 있으니 '기억해 둘까요?' → [기억하기] → 켜기 동의 → 적힘.
    final offer = find.byKey(ValueKey('ai.turn.memoryYes.${first.id}'));
    if (offer.evaluate().isNotEmpty) {
      await tester.ensureVisible(offer);
      await wait(tester);
      await tester.tap(offer);
      await wait(tester, 1500);
      await shot(tester, 't1_memory_ask');
      await tester.tap(find.text('기억하기').last);
      await wait(tester, 1500);
      await shot(tester, 't1_memory_kept');
    } else {
      _say('MEMORY: 이번 말에서 뽑은 취향 없음');
    }
    _say('MEMORY_NOTES: ${jsonEncode(c.read(aiMemoryProvider).sendable)}');

    // 2) 이어서 — 방금 결과가 image 1 로 붙고, 적어 둔 취향도 같이 간다.
    final second = await turn('조금 더 밝고 따뜻한 느낌으로 해 줘', 't2');
    expect(second.status, AiTurnStatus.done);

    c.read(routerProvider).go(Routes.aiMemory);
    await wait(tester, 1500);
    await shot(tester, 't3_memory_page');
    _say('AI_LIVE_DONE');
  });
}
