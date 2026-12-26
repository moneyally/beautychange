// 말로 만들기 (ADR 0068): 적으면 → 바로 얼굴에 → 이어서 바꾸기 → 되돌리기 → 저장.
import 'dart:convert';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/fx/fx_mix.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Finder key(String k) => find.byKey(ValueKey(k));

void main() {
  const heart = EffectMix({
    MixSlot.glasses: MixPiece('heart_sun', color: '#FF8FC4'),
    MixSlot.glitter: MixPiece('silver_dew'),
  });

  late TestApp app;
  late FakeAiApi api;
  EffectMix? worn() => app.container.read(cameraControllerProvider).faceEffect?.mix;

  Future<void> tap(WidgetTester tester, String k) async {
    await tester.ensureVisible(key(k));
    await tester.pumpAndSettle();
    await tester.tap(key(k));
    await settle(tester);
  }

  Future<void> open(WidgetTester tester, {bool server = true}) async {
    api = FakeAiApi()..wordsAnswer = (mix: heart, leftOut: false);
    app = TestApp(aiApi: server ? api : null);
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.byTooltip(en.faceEffectTray));
    await settle(tester);
    await tap(tester, 'faceFx.make');
  }

  Future<void> say(WidgetTester tester, String words) async {
    await tester.enterText(key('words.input'), words);
    await tester.pump();
    await tap(tester, 'words.send');
  }

  testWidgets('처음엔 말만 보낸다고 묻고, 보내면 얼굴에 바로 · 이어서 바꾸고 되돌리고 저장한다', (tester) async {
    await open(tester);
    await tap(tester, 'maker.words');
    expect(find.text(en.effectWordsPrivacy), findsOneWidget);
    await say(tester, '분홍 하트 안경');
    expect(find.text(en.aiWordsConsentTitle), findsOneWidget);
    expect(find.text(en.aiConsentTitle), findsNothing);
    expect(api.words, isEmpty, reason: '묻기 전에는 안 보낸다');
    await tester.tap(find.text(en.commonLater));
    await settle(tester);
    expect(api.words, isEmpty);
    expect(find.text('분홍 하트 안경'), findsOneWidget, reason: '적은 말은 남는다');
    await tap(tester, 'words.send');
    await tester.tap(find.text(en.aiConsentAccept));
    await settle(tester);
    expect(api.words.single.$1, '분홍 하트 안경');
    expect(api.words.single.$2, const EffectMix({}));
    expect(worn(), heart);
    expect(find.text(en.effectWordsMade), findsOneWidget);
    expect(app.container.read(aiConsentProvider), isFalse, reason: '사진까지 동의한 것은 아니다');

    // 이어서 바꾸면 지금 것을 같이 보낸다. 앱에 없는 것이 있으면 말해 준다.
    final bigger = heart.put(MixSlot.glasses, const MixPiece('heart_sun', size: 82));
    api.wordsAnswer = (mix: bigger, leftOut: true);
    await say(tester, '안경 더 크게, 토끼 이빨도');
    expect(api.words.last.$2, heart);
    expect(worn(), bigger);
    expect(find.text(en.effectWordsLeftOut), findsOneWidget);
    await tap(tester, 'words.undo');
    expect(worn(), heart);

    // 닫으면 조각 판에 그대로 놓여 있다.
    await tap(tester, 'words.close');
    expect(key('maker.slot.glasses.on'), findsOneWidget);
    expect(key('maker.slot.glitter.on'), findsOneWidget);
    await tap(tester, 'maker.save');
    expect(app.container.read(cameraControllerProvider).slot.saved?.faceEffect, heart.id);
    expect(app.analytics.named('effect_make_words').map((e) => e['outcome']), ['made', 'left_out']);
  });

  testWidgets('못 알아들었거나 안 될 때: 적은 말은 남고 얼굴도 그대로, 왜 안 됐는지 말한다', (tester) async {
    await open(tester);
    await app.container.read(aiWordsConsentProvider.notifier).set(on: true);
    await tap(tester, 'maker.piece.browline');
    final before = worn();
    await tap(tester, 'maker.words');
    for (final (Object answer, String text, String outcome) in [
      ((mix: const EffectMix({}), leftOut: true), en.effectWordsNothing, 'nothing'),
      (const AiApiException('daily_limit', 429), en.effectWordsLimit, 'limit'),
      (const AiApiException('ai_busy', 503), en.effectWordsBusy, 'failed'),
      (const AiApiException('network'), en.aiErrorNetwork, 'failed'),
    ]) {
      api.wordsAnswer = answer;
      await say(tester, '안녕');
      expect(find.text(text), findsOneWidget);
      expect(find.text('안녕'), findsOneWidget, reason: '다시 안 적어도 되게');
      expect(worn(), before);
      expect(app.analytics.named('effect_make_words').last['outcome'], outcome);
    }
    expect(key('words.undo'), findsNothing);
  });

  testWidgets('보기를 누르면 바로 만든다', (tester) async {
    await open(tester);
    await app.container.read(aiWordsConsentProvider.notifier).set(on: true);
    await tap(tester, 'maker.words');
    await tap(tester, 'words.example.0');
    expect(api.words.single.$1, en.effectWordsExample1);
    expect(worn(), heart);
    expect(key('words.example.0'), findsNothing);
  });

  testWidgets('서버가 없는 앱에는 단추가 없다', (tester) async {
    await open(tester, server: false);
    expect(key('maker.shuffle'), findsOneWidget);
    expect(key('maker.words'), findsNothing);
  });

  testWidgets('말만 동의해도 설정에서 거둘 수 있다', (tester) async {
    app = TestApp(aiApi: FakeAiApi(), extraPrefs: {'ai.words_consent.v1': true});
    await app.pump(tester, location: Routes.settings);
    await tester.scrollUntilVisible(
      key('settings.aiConsent'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tap(tester, 'settings.aiConsent');
    expect(app.container.read(aiWordsConsentProvider), isFalse);
    expect(key('settings.aiConsent'), findsNothing);
  });

  test('서버가 고를 수 있는 조각은 만들기 판의 조각과 같다', () {
    final j = jsonDecode(
      File('../../server/crates/bc_api/src/ai/effect_words.g.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final slots = j['slots']! as Map<String, Object?>;
    expect(slots.keys, [for (final s in MixSlot.values) s.name]);
    for (final s in MixSlot.values) {
      expect(
        [for (final p in slots[s.name]! as List) (p as Map)['id']],
        [for (final e in FxMix.choices(s)) e.id],
      );
    }
    expect(j['max_chars'], effectWordsMax);
    expect(j['colors'], effectColors);
  });
}
