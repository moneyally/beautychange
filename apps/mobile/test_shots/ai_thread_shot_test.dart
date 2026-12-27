// AI 탭 대화 화면 찍기 (디자인 점검용).
//   flutter test test_shots/ai_thread_shot_test.dart --update-goldens
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_ai_api.dart';
import '../test/support/test_app.dart';

const _dark = bool.fromEnvironment('SHOT_DARK');

class _Seed extends AiThread {
  new(this.turns);

  final List<AiTurn> turns;

  @override
  List<AiTurn> build() => turns;
}

void main() {
  setUpAll(() async {
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        final bytes = File(f).readAsBytesSync();
        loader.addFont(Future.syncValue(ByteData.sublistView(bytes)));
      }
      await loader.load();
    }

    await load('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await load('Pretendard', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Pretendard-$w.otf',
    ]);
  });

  final root = Directory.current.path;
  final before = '$root/assets/ai_covers/cafe_snap.webp';
  final after = '$root/assets/ai_covers/snow_day.webp';
  const long =
      '지금 사진에서 얼굴이랑 머리는 그대로 두고, 뒤에 있는 창밖 풍경만 눈이 펑펑 오는 겨울 거리로 바꿔 줘. '
      '가로등 불빛이 노랗게 번지고, 창문에 김이 살짝 서린 느낌이면 좋겠어. 옷은 크림색 니트 그대로, '
      '전체 색은 차분하고 포근하게, 필름 카메라로 찍은 것처럼 해 줘';
  AiTurn turn(AiTurnStatus s, {String prompt = '창밖에 눈이 오게 바꿔 줘'}) =>
      AiTurn(id: 0, photos: [before], prompt: prompt, clientKey: 'k', status: s, jobId: 'j');

  final cases = <(String, List<AiTurn>, String)>[
    ('ai_0_empty', const [], ''),
    ('ai_1_typing', const [], '뒤 배경을 바닷가로 바꿔 줘'),
    ('ai_2_long', const [], long),
    ('ai_3_making', [turn(AiTurnStatus.making)], ''),
    ('ai_4_done', [turn(AiTurnStatus.done)], ''),
    ('ai_5_stopped', [turn(AiTurnStatus.stopped, prompt: long)], ''),
    (
      'ai_6_ask',
      [
        AiTurn(
          id: 0,
          photos: [before],
          prompt: '앞머리 자연스럽게 해 줘',
          clientKey: 'k',
          status: AiTurnStatus.done,
          jobId: 'j-ask',
          agent: true,
          reply: '어떤 느낌으로 할지 하나만 여쭤볼게요.',
          ask: const [
            AiAsk(
              question: '앞머리는 어떤 느낌이 좋아요?',
              options: [
                AiAskOption(label: '시스루', detail: '이마가 살짝 비치게 가볍게'),
                AiAskOption(label: '풀뱅', detail: '눈썹을 덮는 도톰한 앞머리'),
                AiAskOption(label: '옆으로 넘기기', detail: '한쪽으로 자연스럽게'),
              ],
            ),
            AiAsk(
              question: '머리 색도 바꿀까요?',
              options: [
                AiAskOption(label: '그대로'),
                AiAskOption(label: '애쉬 브라운'),
              ],
            ),
          ],
        ),
      ],
      '',
    ),
  ];
  for (final (name, turns, typed) in cases) {
    testWidgets(name, (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
      tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = TestApp(
        settings: const AppSettings(
          onboardingDone: true,
          birthYear: 1998,
          themeMode: _dark ? AppThemeMode.dark : AppThemeMode.light,
        ),
        aiApi: FakeAiApi(),
        history: [
          AiHistoryEntry(
            jobId: 'j',
            template: 'free_edit',
            createdAt: DateTime(2026, 12, 25),
            paths: [after],
            status: 'done',
          ),
        ],
        extraOverrides: [aiThreadProvider.overrideWith(() => _Seed(turns))],
      );
      await app.pump(tester);
      app.router.go(Routes.ai); // 만드는 중 그림은 계속 움직여 settle 이 안 끝난다
      await tester.pump();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      if (typed.isNotEmpty) {
        await tester.enterText(find.byKey(const ValueKey('ai.tab.input')), typed);
      }
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('out/$name${_dark ? '_dark' : ''}.png'),
      );
      await tester.pumpWidget(const SizedBox());
      expect(
        img.decodePng(File('test_shots/out/$name${_dark ? '_dark' : ''}.png').readAsBytesSync()),
        isNotNull,
      );
    });
  }
}
