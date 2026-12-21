import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_erase_page.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/erase_mask.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 가로 [w] × 세로 [h] 회색 PNG (서버로 갈 사진 대신).
Uint8List photoPng(int w, int h) =>
    img.encodePng(img.Image(width: w, height: h)..clear(img.ColorRgb8(120, 130, 140)));

/// 사진 읽기를 정해진 PNG 로 바꿔 끼운다 (실제 파일·사진 줄이기 없이).
Override eraseLoader(Uint8List png) =>
    aiErasePhotoLoaderProvider.overrideWithValue((_) async => png);

void main() {
  group('마스크 그림', () {
    testWidgets('칠한 곳은 완전 투명, 나머지는 불투명, 크기는 사진과 같다', (tester) async {
      final png = await tester.runAsync(
        () => renderEraseMask(
          const [
            EraseStroke([Offset(0.1, 0.5), Offset(0.5, 0.5)], 0.2),
            EraseStroke([Offset(0.9, 0.1)], 0.1),
          ],
          80,
          40,
        ),
      );
      expect(pngSize(png!), (80, 40));
      expect(png[25], 6, reason: 'RGBA — 서버 mask_ok 의 투명도 검사');
      final m = img.decodePng(png)!;
      expect(m.getPixel(20, 20).a, 0, reason: '칠한 선 위');
      expect(m.getPixel(72, 4).a, 0, reason: '한 번 톡 찍은 점');
      expect(m.getPixel(70, 35).a, 255, reason: '안 칠한 곳');
      expect(m.getPixel(2, 2).a, 255);
    });

    test('PNG 머리에서 크기를 읽고, PNG 가 아니면 null', () {
      expect(pngSize(photoPng(33, 17)), (33, 17));
      expect(pngSize(Uint8List.fromList([1, 2, 3])), isNull);
    });

    test('서버 마스크 오류는 다시 칠하라는 문구로', () {
      for (final c in ['mask_required', 'bad_mask', 'mask_not_allowed']) {
        expect(aiProblemOf(AiApiException(c, 400)), AiProblem.mask);
      }
    });
  });

  group('지우기 화면', () {
    testWidgets('칠하기 전엔 흐리고, 칠한 뒤 누르면 사진과 같은 크기 마스크를 함께 보낸다', (tester) async {
      final api = FakeAiApi();
      final photo = photoPng(60, 40);
      final app = TestApp(
        aiApi: api,
        extraPrefs: {'ai.consent.v1': true},
        extraOverrides: [eraseLoader(photo)],
      );
      await app.pump(tester, location: Routes.aiEraseWith('/fake/p.jpg'));
      FilledButton send() =>
          tester.widget<FilledButton>(find.byKey(const ValueKey('ai.erase.send')));
      expect(send().onPressed, isNull, reason: '칠하기 전엔 흐림');
      await tester.drag(find.byKey(const ValueKey('ai.erase.canvas')), const Offset(80, 10));
      await tester.pumpAndSettle();
      expect(send().onPressed, isNotNull);
      // 되돌리면 칠한 게 없어 다시 흐림.
      await tester.tap(find.byKey(const ValueKey('ai.erase.undo')));
      await tester.pumpAndSettle();
      expect(send().onPressed, isNull);
      await tester.drag(find.byKey(const ValueKey('ai.erase.canvas')), const Offset(80, 10));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('ai.erase.send')));
        for (var i = 0; i < 50 && api.created.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      // 만드는 중 화면은 계속 움직여서 끝까지 기다리지 않고 몇 장만 그린다.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(api.created, hasLength(1));
      final req = api.created.single;
      expect(req.template, 'erase');
      expect(req.images.single, photo, reason: '화면에 띄운 사진 그대로 보낸다');
      expect(req.prompt, isNull);
      expect(pngSize(req.mask!), (60, 40));
      final m = img.decodePng(req.mask!)!;
      expect(m.data!.any((p) => p.a == 0), isTrue, reason: '칠한 곳이 있다');
      expect(m.data!.any((p) => p.a == 255), isTrue, reason: '안 칠한 곳도 있다');
      expect(app.router.state.matchedLocation, Routes.aiJob);
    });

    testWidgets('사진을 못 읽으면 그 이유를 보여 주고 보내기를 막는다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        extraOverrides: [
          aiErasePhotoLoaderProvider.overrideWithValue((_) async => throw StateError('깨짐')),
        ],
      );
      await app.pump(tester, location: Routes.aiEraseWith('/fake/broken.jpg'));
      expect(find.byKey(const ValueKey('ai.erase.failed')), findsOneWidget);
      final send = tester.widget<FilledButton>(find.byKey(const ValueKey('ai.erase.send')));
      expect(send.onPressed, isNull);
    });
  });

  group('AI 탭 지우기 줄', () {
    testWidgets('어른에게는 지우기 줄이 보인다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi(), extraOverrides: [eraseLoader(photoPng(30, 30))])
        ..systemPickResult = '/fake/picked.jpg';
      await app.pump(tester, location: Routes.ai);
      final tile = find.byKey(const ValueKey('ai.tab.erase'));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('ai.tab.list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text(en.aiTplErase), findsOneWidget);
    });

    testWidgets('만 14세 미만에게는 지우기가 없다', (tester) async {
      final kid = DateTime.now().year - 10;
      final app = TestApp(
        aiApi: FakeAiApi(),
        settings: AppSettings(onboardingDone: true, birthYear: kid),
      );
      await app.pump(tester);
      expect(app.container.read(aiEraseProvider), isNull);
    });
  });
}
